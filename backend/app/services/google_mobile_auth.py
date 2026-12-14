"""Native Google ID tokens are verified on the server, never trusted as user IDs."""
from datetime import datetime, timedelta, timezone

import requests
from fastapi import HTTPException
from google.auth import exceptions as google_errors
from google.auth.transport.requests import Request
from google.oauth2 import id_token
from pydantic import BaseModel, ConfigDict, EmailStr, Field, ValidationError, field_validator
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.core.config import settings
from app.models import User


class MobileGoogleRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    id_token: str = Field(min_length=1, max_length=16384)
    timezone: str | None = Field(None, max_length=50)
    utm_source: str | None = None
    utm_medium: str | None = None
    utm_campaign: str | None = None
    utm_content: str | None = None
    attribution_status: str | None = None
    analytics_session: str | None = None

    @field_validator('utm_source', 'utm_medium', 'utm_campaign', 'utm_content', 'attribution_status', 'analytics_session', mode='before')
    @classmethod
    def safe_analytics(cls, value):
        import re
        return value if isinstance(value, str) and re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.-]{0,99}', value) else None


def audiences() -> list[str]:
    return [v for v in (settings.GOOGLE_CLIENT_ID, settings.GOOGLE_IOS_CLIENT_ID) if v]


def _verified_payload(token: str) -> dict:
    # Request is per-call: its requests.Session is not shared across worker threads.
    with requests.Session() as session:
        transport = Request(session=session)

        def bounded_request(url, method="GET", **kwargs):
            kwargs.setdefault("timeout", 8)
            return transport(url, method=method, **kwargs)

        return id_token.verify_oauth2_token(token, bounded_request, audience=audiences())


class _Claims(BaseModel):
    sub: str = Field(min_length=1, max_length=128)
    email: EmailStr


def verify(token: str) -> dict:
    if not settings.GOOGLE_CLIENT_ID:
        raise HTTPException(503, "Google-вход пока не настроен на сервере")
    try:
        claims = _verified_payload(token)
        checked = _Claims.model_validate(claims)
        if claims.get("email_verified") is not True:
            raise ValueError("Unverified Google email")
        # Defense in depth: the official verifier already checks issuer/audience/expiry.
        if claims.get("iss") not in {"accounts.google.com", "https://accounts.google.com"}:
            raise ValueError("Invalid Google issuer")
        aud = claims.get("aud")
        if not isinstance(aud, str) or aud not in audiences():
            raise ValueError("Invalid Google audience")
        return {**claims, "sub": checked.sub, "email": str(checked.email).lower()}
    except (google_errors.TransportError, requests.RequestException) as exc:
        raise HTTPException(503, "Не удалось проверить Google-вход. Попробуйте ещё раз") from exc
    except (ValueError, ValidationError, google_errors.GoogleAuthError) as exc:
        # Never put a credential, verifier error string or claims into the response/log.
        raise HTTPException(401, "Неверный или устаревший токен Google") from exc


def _conflict(message: str, code="google_account_conflict"):
    return HTTPException(409, {"error": code, "message": message})


def _bind(user: User, claims: dict, db: Session):
    if user.google_id and user.google_id != claims["sub"]:
        raise _conflict("Этот аккаунт уже связан с другим Google-аккаунтом")
    other = db.query(User).filter(User.google_id == claims["sub"], User.id != user.id).first()
    if other:
        raise _conflict("Google-аккаунт уже связан с другим аккаунтом приложения")
    user.google_id = claims["sub"]
    user.is_verified = True
    return user


def login_user(claims: dict, db: Session, timezone_name: str | None = None) -> User:
    user = db.query(User).filter(User.google_id == claims["sub"]).first()
    if user:
        return user
    user = db.query(User).filter(func.lower(User.email) == claims["email"]).first()
    if user:
        # Google is authoritative for Gmail and verified Workspace domains, not
        # for continued ownership of an arbitrary third-party email address.
        authoritative = claims["email"].endswith("@gmail.com") or bool(claims.get("hd"))
        if not authoritative and not user.google_id:
            raise _conflict("Сначала войдите по паролю и привяжите Google в профиле", "google_link_required")
        return _bind(user, claims, db)
    user = User(email=claims["email"], google_id=claims["sub"], password_hash="",
        name=(str(claims.get("name") or claims["email"].split("@")[0]))[:100],
        is_verified=True, onboarding_completed=False, is_premium=True,
        premium_until=datetime.now(timezone.utc) + timedelta(hours=48))
    user.trial_ends_at = user.premium_until
    if timezone_name:
        from zoneinfo import ZoneInfo, ZoneInfoNotFoundError
        try:
            ZoneInfo(timezone_name)
            user.timezone = timezone_name
        except (ValueError, ZoneInfoNotFoundError):
            pass
    db.add(user)
    return user


def link_user(user: User, claims: dict, db: Session) -> User:
    if user.email.lower() != claims["email"]:
        raise _conflict("Выберите Google-аккаунт с тем же email, что у вашего профиля")
    return _bind(user, claims, db)
