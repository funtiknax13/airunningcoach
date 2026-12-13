"""Native login verifies Google proof and preserves application identities."""
import json
import time
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient
from google.auth import jwt
from google.auth.crypt import RSASigner
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import NameOID

from app.core.config import settings
from app.auth import create_access_token
from app.database import get_db
from app.main import app
from app.models import User
from app.services import google_mobile_auth as service


@pytest.fixture
def claims():
    return dict(sub="google-user-1", email="runner@gmail.com", email_verified=True,
                iss="https://accounts.google.com", aud="web-client", name="Runner")


@pytest.fixture
def client(db, monkeypatch, claims):
    monkeypatch.setattr(settings, "GOOGLE_CLIENT_ID", "web-client")
    monkeypatch.setattr(settings, "GOOGLE_IOS_CLIENT_ID", "")
    monkeypatch.setattr(service, "_verified_payload", lambda token: dict(claims))
    app.dependency_overrides[get_db] = lambda: db
    with TestClient(app) as result:
        yield result
    app.dependency_overrides.clear()


def user(db, **values):
    result = User(email="runner@gmail.com", password_hash="password-hash", name="Existing",
                  onboarding_completed=True, weekly_km=60, **values)
    db.add(result)
    db.commit()
    return result


def login(client):
    return client.post("/api/auth/google/mobile", json={"id_token": "google-proof", "timezone": "Asia/Yekaterinburg"})


def authorization(person):
    return {"Authorization": "Bearer " + create_access_token({"sub": str(person.id)})}


def test_existing_google_identity_preserves_profile_and_subscription(client, db, claims):
    existing = user(db, google_id=claims["sub"], is_premium=False)
    claims["email"] = "renamed@gmail.com"
    result = login(client)
    assert result.status_code == 200
    me = client.get("/api/auth/me", headers={"Authorization": "Bearer " + result.json()["access_token"]})
    assert me.status_code == 200
    assert me.json()["id"] == existing.id
    assert me.json()["weekly_km"] == 60
    assert me.json()["onboarding_completed"] is True
    assert me.json()["google_linked"] is True
    assert "google_id" not in me.json()
    assert db.query(User).count() == 1
    assert not existing.is_premium  # No repeat trial on login.


def test_existing_gmail_links_without_duplicate_account(client, db):
    existing = user(db)
    assert login(client).status_code == 200
    db.refresh(existing)
    assert existing.google_id == "google-user-1"
    assert existing.is_verified
    assert db.query(User).count() == 1


def test_new_account_gets_onboarding_timezone_and_one_trial(client, db):
    assert login(client).status_code == 200
    person = db.query(User).one()
    assert person.google_id == "google-user-1"
    assert person.password_hash == ""
    assert not person.onboarding_completed
    assert person.timezone == "Asia/Yekaterinburg"
    assert person.premium_until.replace(tzinfo=timezone.utc) > datetime.now(timezone.utc) + timedelta(hours=47)
    first_trial = person.premium_until
    assert login(client).status_code == 200
    db.refresh(person)
    assert person.premium_until == first_trial


@pytest.mark.parametrize("field,value", [("email_verified", False), ("aud", "wrong-client"),
    ("iss", "attacker"), ("email", "invalid"), ("sub", "")])
def test_rejected_claims_do_not_create_accounts(client, db, claims, field, value):
    claims[field] = value
    assert login(client).status_code == 401
    assert db.query(User).count() == 0


def test_no_silent_rebinding(client, db):
    existing = user(db, google_id="other-google-id")
    assert login(client).status_code == 409
    db.refresh(existing)
    assert existing.google_id == "other-google-id"


def test_third_party_email_requires_authenticated_link(client, db, claims):
    claims["email"] = "runner@example.com"
    existing = User(email=claims["email"], password_hash="password", name="Runner")
    db.add(existing)
    db.commit()
    response = login(client)
    assert response.status_code == 409
    assert response.json()["detail"]["error"] == "google_link_required"
    linked = client.post("/api/auth/google/mobile/link", json={"id_token": "proof"}, headers=authorization(existing))
    assert linked.status_code == 200
    assert linked.json()["id"] == existing.id
    assert linked.json()["google_linked"] is True


def test_link_requires_session_and_matching_email(client, db, claims):
    existing = user(db)
    assert client.post("/api/auth/google/mobile/link", json={"id_token": "proof"}).status_code in (401, 403)
    claims["email"] = "someone@gmail.com"
    assert client.post("/api/auth/google/mobile/link", json={"id_token": "proof"}, headers=authorization(existing)).status_code == 409
    db.refresh(existing)
    assert existing.google_id is None


def test_bad_google_proof_does_not_invalidate_app_session(client, db, monkeypatch):
    existing = user(db)
    headers = authorization(existing)
    def reject(token):
        raise ValueError("bad signature")
    monkeypatch.setattr(service, "_verified_payload", reject)
    assert client.post("/api/auth/google/mobile/link", json={"id_token": "proof"}, headers=headers).status_code == 400
    assert client.get("/api/auth/me", headers=headers).status_code == 200


def test_config_has_public_id_only_and_disabled_login_fails(client, monkeypatch):
    monkeypatch.setattr(settings, "GOOGLE_CLIENT_SECRET", "never-send-this")
    assert client.get("/api/auth/google/mobile/config").json() == {"enabled": True, "server_client_id": "web-client"}
    # Existing web redirect still uses its existing endpoint and client.
    redirect = client.get("/api/auth/google", follow_redirects=False)
    assert redirect.status_code in (302, 307)
    assert "client_id=web-client" in redirect.headers["location"]
    assert "never-send-this" not in redirect.headers["location"]
    monkeypatch.setattr(settings, "GOOGLE_CLIENT_ID", "")
    assert login(client).status_code == 503
    assert client.get("/api/auth/google/mobile/config").json()["enabled"] is False


@pytest.fixture
def signed_token(monkeypatch, claims):
    """Use a real ephemeral RSA signature and the official Google verifier."""
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "Test Google signer")])
    now = datetime.now(timezone.utc)
    cert = (x509.CertificateBuilder().subject_name(name).issuer_name(name).public_key(key.public_key())
            .serial_number(1).not_valid_before(now - timedelta(minutes=1))
            .not_valid_after(now + timedelta(days=1)).sign(key, hashes.SHA256()))
    payload = json.dumps({"test-key": cert.public_bytes(serialization.Encoding.PEM).decode()}).encode()
    class Transport:
        def __init__(self, **kwargs):
            pass
        def __call__(self, url, method, **kwargs):
            assert kwargs["timeout"] == 8
            return SimpleNamespace(status=200, data=payload)
    monkeypatch.setattr(service, "Request", Transport)
    monkeypatch.setattr(settings, "GOOGLE_CLIENT_ID", "web-client")
    monkeypatch.setattr(settings, "GOOGLE_IOS_CLIENT_ID", "")
    pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
    signer = RSASigner.from_string(pem, key_id="test-key")
    def sign(**changes):
        values = {**claims, "iat": int(time.time()) - 10, "exp": int(time.time()) + 600, **changes}
        return jwt.encode(signer, values).decode()
    return sign


def test_real_signature_verified(signed_token):
    assert service.verify(signed_token())["sub"] == "google-user-1"


@pytest.mark.parametrize("changes", [{"aud": "attacker"}, {"iss": "attacker"}, {"exp": 1}])
def test_real_verifier_rejects_bad_token(signed_token, changes):
    with pytest.raises(HTTPException) as error:
        service.verify(signed_token(**changes))
    assert error.value.status_code == 401


def test_real_verifier_rejects_tampered_signature(signed_token):
    parts = signed_token().split(".")
    parts[2] = ("A" if parts[2][0] != "A" else "B") + parts[2][1:]
    with pytest.raises(HTTPException) as error:
        service.verify(".".join(parts))
    assert error.value.status_code == 401
