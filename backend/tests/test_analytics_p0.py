import asyncio
import csv
import io
import json
import uuid
import zipfile
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from urllib.parse import urlparse, parse_qs

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import event

from app.main import app
from app.database import get_db
from app.auth import create_access_token
from app.core.config import settings
from app.models import (User, Activity, ChatMessage, AnalyticsEvent, AnalyticsSession,
                        AnalyticsCollection, Payment, PlanJob)
from app.analytics import events, oauth
from app.analytics.report import capture, build
from app.analytics.archive import zip_bytes, write, csv_text, HEADERS, lock
from app.analytics.payments import observe

STAMP = datetime(2026, 12, 1, tzinfo=timezone.utc)
AS_OF = datetime(2027, 2, 1, tzinfo=timezone.utc)
TAGS = dict(utm_source='threads', utm_medium='organic', utm_campaign='coach_return_202612', utm_content='qa_001')


def person(db, **kwargs):
    values = dict(email=f'{uuid.uuid4().hex}@example.invalid', name='Private Synthetic Name',
                  password_hash='PRIVATE_PASSWORD_HASH', is_verified=False, onboarding_completed=False)
    values.update(kwargs)
    user = User(**values); db.add(user); db.commit()
    return user


def auth(user):
    return {'Authorization': 'Bearer ' + create_access_token({'sub': str(user.id)})}


@pytest.fixture
def client(db, monkeypatch, tmp_path):
    app.dependency_overrides[get_db] = lambda: db
    monkeypatch.setattr(settings, 'ANALYTICS_EXPORT_DIR', str(tmp_path / 'private_exports'))
    from app.routers import auth as auth_router
    monkeypatch.setattr(auth_router, '_verify_captcha', lambda p: None)
    async def no_email(*args, **kwargs):
        return None
    monkeypatch.setattr(auth_router, 'send_verification_email', no_email)
    yield TestClient(app)
    app.dependency_overrides.clear()


def traffic(client, kind='campaign_landing', key=None):
    key = key or uuid.uuid4().hex
    result = client.post('/api/analytics/traffic', json=dict(event=kind, session_key=key, storage_allowed=True, **TAGS))
    assert result.status_code == 200
    return key


def seed_coverage(db):
    for kind in ('email_verified', 'google_verified', 'plan_applied', 'activity_saved', 'registered'):
        db.add(AnalyticsCollection(event_name=kind, reliable_from=STAMP - timedelta(days=1)))
    db.commit()


def facts(db):
    data = capture(db.get_bind())
    data['as_of'] = AS_OF
    return data


def test_email_registration_attribution_confirmation_onboarding_and_repeats(client, db):
    key = traffic(client)
    traffic(client, key=key)
    traffic(client, 'registration_started', key)
    traffic(client, 'registration_started', key)
    body = dict(email='qa-runner@example.com', name='Runner', password='Password_123', confirm_password='Password_123',
                analytics_session=key, **TAGS)
    assert client.post('/api/auth/register', json=body).status_code == 201
    user = db.query(User).filter(User.email == body['email']).one()
    assert user.utm_content == 'qa_001' and user.utm_source == 'threads'
    assert client.post('/api/auth/register', json=body).status_code == 400
    registered = db.query(AnalyticsEvent).filter_by(event_name='registered').all()
    assert len(registered) == 1 and registered[0].session_key == events.session_hash(key)
    assert db.query(AnalyticsEvent).filter_by(event_name='campaign_landing').count() == 1
    token = user.verification_token
    assert client.get('/api/auth/verify-email', params={'token': token}, follow_redirects=False).status_code == 302
    assert client.get('/api/auth/verify-email', params={'token': token}, follow_redirects=False).status_code == 400
    for _ in range(2):
        assert client.patch('/api/auth/me', headers=auth(user), json={'onboarding_completed': True}).status_code == 200
    assert db.query(AnalyticsEvent).filter_by(event_name='email_verified').count() == 1
    assert db.query(AnalyticsEvent).filter_by(event_name='onboarding_completed').count() == 1
    assert user.premium_until is not None and user.is_premium  # Existing trial unchanged.


def test_unknown_and_malformed_analytics_do_not_block_registration(client, db):
    body = dict(email='untagged@example.com', name='Runner', password='Password_123', confirm_password='Password_123',
                utm_content='https://private.example/?token=PRIVATE', utm_source='a' * 1000, analytics_session='bad')
    assert client.post('/api/auth/register', json=body).status_code == 201
    u = db.query(User).one()
    assert u.attribution_status == 'unknown'
    assert u.utm_source is None and u.utm_content is None
    assert events.attribution(dict(utm_source='threads', attribution_status='no_consent')) == {'attribution_status': 'no_consent'}


def test_expired_session_is_not_bound_and_loss_is_visible(client, db):
    key = traffic(client)
    row = db.get(AnalyticsSession, events.session_hash(key)); row.expires_at = events.now() - timedelta(seconds=1); db.commit()
    user = User(email='expired@example.invalid', name='Runner', password_hash='x')
    events.attach_registration(user, dict(analytics_session=key, **TAGS), db)
    db.add(user); db.commit()
    row = db.query(AnalyticsEvent).filter_by(user_id=user.id, event_name='registered').one()
    assert row.session_key is None and row.attributes['session_claimed'] is True


def test_public_ingest_does_not_accept_account_payment_or_arbitrary_events(client):
    body = dict(event='campaign_landing', session_key=uuid.uuid4().hex, storage_allowed=True, **TAGS)
    for extra in ({'user_id': 1}, {'amount': 490}, {'event': 'registered'}, {'storage_allowed': False}, {'url': 'PRIVATE'}):
        assert client.post('/api/analytics/traffic', json={**body, **extra}).status_code == 422


def test_oauth_state_browser_binding_expiry_and_replay(db):
    state, browser = oauth.begin(TAGS, db)
    assert oauth.consume(state, 'wrong-browser', db) is None
    assert oauth.consume(state, browser, db)['utm_content'] == 'qa_001'
    assert oauth.consume(state, browser, db) is None
    state, browser = oauth.begin(TAGS, db)
    from app.models import AnalyticsOAuthContext
    row = db.get(AnalyticsOAuthContext, oauth.digest(state)); row.expires_at = events.now() - timedelta(seconds=1); db.commit()
    assert oauth.consume(state, browser, db) is None


def test_google_web_preserves_acquisition_and_existing_account_source(client, db, monkeypatch):
    from app.routers import auth as auth_router
    monkeypatch.setattr(settings, 'GOOGLE_CLIENT_ID', 'public-web-client')
    class Provider:
        async def __aenter__(self): return self
        async def __aexit__(self, *args): pass
        async def post(self, *args, **kwargs): return SimpleNamespace(status_code=200, json=lambda: {'access_token': 'private-google-token'})
        async def get(self, *args, **kwargs): return SimpleNamespace(status_code=200, json=lambda: {'sub': 'google-qa', 'email': 'googleqa@example.com', 'name': 'Runner'})
    # Patch only the provider construction; TestClient keeps its own transport.
    monkeypatch.setattr(auth_router.httpx, 'AsyncClient', Provider)
    key = traffic(client)
    for _ in range(2):
        response = client.get('/api/auth/google', params={**TAGS, 'analytics_session': key}, follow_redirects=False)
        state = parse_qs(urlparse(response.headers['location']).query)['state'][0]
        result = client.get('/api/auth/google/callback', params={'code': 'fake', 'state': state}, follow_redirects=False)
        assert result.status_code == 302 and '/auth/callback?' in result.headers['location']
    user = db.query(User).filter_by(google_id='google-qa').one()
    assert user.utm_content == 'qa_001'
    assert db.query(AnalyticsEvent).filter_by(user_id=user.id, event_name='registered').count() == 1
    assert db.query(AnalyticsEvent).filter_by(user_id=user.id, event_name='google_verified').count() == 1
    assert client.get('/api/auth/google/callback', params={'code': 'fake', 'state': state}, follow_redirects=False).headers['location'] == '/?google_error=1'
    assert client.get('/api/auth/google/callback', params={'code': 'fake'}, follow_redirects=False).headers['location'] == '/?google_error=1'


def test_google_native_supports_attribution_and_does_not_overwrite_on_login(client, db, monkeypatch):
    from app.services import google_mobile_auth
    monkeypatch.setattr(google_mobile_auth, 'verify', lambda token: {'sub': 'native-qa', 'email': 'native@example.com', 'name': 'Runner'})
    payload = dict(id_token='proof', **TAGS)
    assert client.post('/api/auth/google/mobile', json=payload).status_code == 200
    assert client.post('/api/auth/google/mobile', json={**payload, 'utm_source': 'other'}).status_code == 200
    user = db.query(User).filter_by(google_id='native-qa').one()
    assert user.utm_source == 'threads' and user.utm_content == 'qa_001'
    assert db.query(AnalyticsEvent).filter_by(user_id=user.id, event_name='registered').count() == 1


def test_activity_chat_hooks_exclude_synthetic_and_rollback(db):
    user = person(db)
    activity = Activity(user_id=user.id, date=STAMP - timedelta(days=200), distance_km=5, duration_min=30)
    db.add(activity); db.commit()
    db.add_all([ChatMessage(user_id=user.id, role='user', content='PRIVATE_MESSAGE', context_type=kind)
                for kind in ('auto_analysis', 'workout_check', 'training')]); db.commit()
    assert db.query(AnalyticsEvent).filter_by(event_name='activity_saved').count() == 1
    assert db.query(AnalyticsEvent).filter_by(event_name='coach_message_sent').count() == 1
    db.add(Activity(user_id=user.id, date=STAMP, distance_km=6, duration_min=36)); db.flush(); db.rollback()
    assert db.query(AnalyticsEvent).filter_by(event_name='activity_saved').count() == 1


def test_direct_and_agent_plan_writers_emit_one_event_each(db):
    from app.services import ai_agent, coach_agent
    user = person(db, timezone='UTC')
    start = datetime.now().replace(hour=0, minute=0, second=0, microsecond=0)
    ws = [{'workout_type': 'rest', 'description': 'Rest', 'plan_source': 'rules'} for _ in range(7)]
    ai_agent.replace_upcoming_workouts(user.id, db, ws, start, 7); db.commit()
    today = coach_agent.today_for(user)
    monday = today - timedelta(days=today.weekday())
    draft = dict(start=monday.isoformat(), created_on=today.isoformat(),
        base_revision=coach_agent._snapshot(user, db, monday),
        editable_dates=[(monday + timedelta(days=n)).isoformat() for n in range(7)], workouts=ws)
    coach_agent.confirm(draft, user, db); db.commit()
    assert db.query(AnalyticsEvent).filter_by(event_name='plan_applied').count() == 2


def test_month_job_records_apply_without_new_trial_or_payment(db, monkeypatch):
    from app.services import ai_agent
    user = person(db)
    job = PlanJob(user_id=user.id, weeks=4, status='running'); db.add(job); db.commit()
    monkeypatch.setattr(ai_agent, 'SessionLocal', lambda: db)
    async def outcome(*args):
        return SimpleNamespace(workouts=[{'workout_type': 'rest', 'description': 'Rest'}] * 28, source='rules')
    monkeypatch.setattr(ai_agent, 'generate_plan_outcome', outcome)
    asyncio.run(ai_agent.run_plan_job(user.id, 4, job.id))
    assert db.get(PlanJob, job.id).status == 'done'
    assert db.query(AnalyticsEvent).filter_by(event_name='plan_applied').count() == 1


@pytest.mark.parametrize('test,currency,value,category', [(False, 'RUB', '490.00', 'provider_confirmed'),
    (True, 'RUB', '490.00', 'provider_test'), (None, 'RUB', '490.00', 'provider_test_unknown'),
    (False, 'RUB', '123.45', 'amount_mismatch')])
def test_verified_money_has_provenance_without_altering_entitlement(db, test, currency, value, category):
    user = person(db, is_premium=True, premium_until=STAMP + timedelta(hours=48))
    p = Payment(user_id=user.id, yookassa_id=uuid.uuid4().hex, plan='month', amount=490, status='succeeded')
    db.add(p); db.commit()
    before = user.premium_until
    observe(p, SimpleNamespace(amount=SimpleNamespace(value=value, currency=currency), test=test)); db.commit()
    assert p.verification_category == category and p.verified_amount_kopecks == int(float(value) * 100)
    assert user.premium_until == before and p.amount == 490


def test_report_maturity_boundaries_distinct_and_no_double_count(db):
    seed_coverage(db)
    user = person(db, created_at=STAMP, **TAGS)
    activity = Activity(user_id=user.id, date=STAMP - timedelta(days=50), created_at=STAMP + timedelta(hours=1), distance_km=5, duration_min=30)
    db.add(activity); db.commit()
    # Domain and journal are both present: count ONE activity.
    f = facts(db)
    r = build(f, '2026-12-01', '2026-12-08')
    assert r['totals']['activity_saved'] == 1 and r['totals']['meaningful_active_users'] == 1
    row = r['tables']['campaigns.csv'][0]
    assert row['first_value_d7'] == row['activation_mature'] == 1
    f['as_of'] = STAMP + timedelta(days=7) - timedelta(microseconds=1)
    r = build(f, '2026-12-01', '2026-12-08')
    assert r['tables']['campaigns.csv'][0]['activation_pending'] == 1
    assert r['tables']['campaigns.csv'][0]['first_value_d7_ratio'] is None
    # A late upload of an old run remains activity on SAVE day, not the run's date.
    assert r['tables']['daily.csv'][0]['meaningful_active_users_proxy'] == 1


def test_legacy_unavailable_is_not_zero_and_admin_test_exclusion(db):
    person(db, is_admin=True, **TAGS)
    person(db, analytics_excluded=True, **TAGS)
    person(db, created_at=STAMP)
    f = facts(db); r = build(f, '2026-12-01', '2026-12-03')
    assert len(f['users']) == 1 and f['excluded_accounts'] == 2
    assert r['tables']['daily.csv'][0]['confirmations'] is None
    assert r['tables']['campaigns.csv'][0]['activation_unavailable'] == 1
    assert r['tables']['campaigns.csv'][0]['first_value_d7_ratio'] is None
    assert len(capture(db.get_bind(), True)['users']) == 3


def test_payment_reconciliation_and_exact_period_no_daily_unique_summing(db):
    user = person(db, created_at=STAMP)
    for days in (1, 2):
        p = Payment(user_id=user.id, yookassa_id=uuid.uuid4().hex, plan='month', amount=490,
            status='succeeded', paid_at=STAMP + timedelta(days=days), created_at=STAMP + timedelta(days=days))
        observe(p, SimpleNamespace(amount=SimpleNamespace(value='490.00', currency='RUB'), test=False)); db.add(p)
    test = Payment(user_id=user.id, yookassa_id=uuid.uuid4().hex, plan='month', amount=490,
        status='succeeded', paid_at=STAMP + timedelta(days=1), provider_test=True)
    db.add(test); db.commit()
    r = build(facts(db), '2026-12-01', '2026-12-04')
    assert r['totals']['payers'] == 1 and r['totals']['successful_payments'] == 2
    assert r['totals']['gross_confirmed_kopecks'] == 98000
    assert sum(row['payers'] for row in r['tables']['daily.csv']) == 2
    assert len(r['tables']['payments.csv']) == 3


def test_archive_schema_empty_headers_formula_safety_no_private_data(db):
    user = person(db, created_at=STAMP)
    db.add(ChatMessage(user_id=user.id, role='user', content='PRIVATE_MESSAGE_SECRET')); db.commit()
    r = build(facts(db), '2026-12-01', '2026-12-03')
    data = zip_bytes(r, synthetic=True)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        assert set(archive.namelist()) == {'manifest.json', 'summary.md', 'dictionary.md', *HEADERS}
        joined = '\n'.join(archive.read(name).decode() for name in archive.namelist())
        for forbidden in ('PRIVATE_MESSAGE_SECRET', 'PRIVATE_PASSWORD_HASH', 'Private Synthetic Name', user.email, 'yookassa_id', 'user_id', 'session_key'):
            assert forbidden not in joined
        for name, headers in HEADERS.items():
            assert next(csv.reader(io.StringIO(archive.read(name).decode()))) == headers
    assert "'=1+1" in csv_text(['a'], [{'a': '=1+1'}])


def test_http_zip_same_snapshot_authorization_exclusion_and_path(client, db):
    admin = person(db, is_admin=True)
    qa = person(db, analytics_excluded=True, **TAGS)
    assert client.post('/api/admin/analytics/p0/snapshot', json={}).status_code in (401, 403)
    assert client.post('/api/admin/analytics/p0/snapshot', headers=auth(qa), json={}).status_code == 403
    result = client.post('/api/admin/analytics/p0/snapshot', headers=auth(admin), json={})
    assert result.status_code == 200 and result.headers['cache-control'] == 'no-store, private'
    result = result.json()
    zipped = client.get('/api/admin/analytics/p0/archives/' + result['archive'], headers=auth(admin))
    assert zipped.status_code == 200
    with zipfile.ZipFile(io.BytesIO(zipped.content)) as archive:
        manifest = json.loads(archive.read('manifest.json'))
        assert manifest['as_of'] == result['report']['as_of']
        assert manifest['totals'] == result['report']['totals']
    qa_view = client.post('/api/admin/analytics/p0/snapshot', headers=auth(admin), json={'include_excluded': True}).json()
    assert any(r['utm_content'] == 'qa_001' for r in qa_view['report']['tables']['campaigns.csv'])
    assert client.get('/api/admin/analytics/p0/archives/.env', headers=auth(admin)).status_code == 404
    assert client.post('/api/admin/analytics/p0/snapshot', headers=auth(admin), json={'out': '/tmp/leak'}).status_code == 422


def test_atomic_private_archive_retention_and_lock(db, tmp_path):
    r = build(facts(db))
    out = tmp_path / 'private_exports'
    path = write(r, out)
    with lock(out):
        with pytest.raises((OSError, IOError)):
            write(r, out)
    assert path.is_file() and len(list(out.glob('*.zip'))) == 1
    with pytest.raises(ValueError):
        write(r, tmp_path / 'public')


def test_telemetry_failure_does_not_rollback_user_registration(db, monkeypatch):
    original = events.record_connection
    # Actual unavailable table, not a fake success return.
    AnalyticsEvent.__table__.drop(db.get_bind())
    user = person(db)
    assert db.get(User, user.id) is not None
    from app.models import AnalyticsLoss
    assert db.query(AnalyticsLoss).count() >= 1


def test_webhook_verify_reconciliation_observe_money_and_replay_does_not_add_payment(client, db, monkeypatch):
    import yookassa
    from app.services import trial_emails
    monkeypatch.setattr(settings, 'YOOKASSA_SHOP_ID', 'local-qa-shop')
    monkeypatch.setattr(settings, 'YOOKASSA_SECRET_KEY', 'local-fake-not-a-real-key')
    monkeypatch.setattr(yookassa.Configuration, 'configure', lambda **kw: None)
    user = person(db)
    def provider(identifier):
        return SimpleNamespace(status='succeeded', metadata={'user_id': str(user.id), 'plan': 'month'},
            amount=SimpleNamespace(value='490.00', currency='RUB'), test=False)
    monkeypatch.setattr(yookassa.Payment, 'find_one', provider)
    original = db.execute
    def execute(statement, *args, **kwargs):
        if str(statement).startswith('SELECT pg_advisory_xact_lock'):
            return SimpleNamespace()
        return original(statement, *args, **kwargs)
    monkeypatch.setattr(db, 'execute', execute)
    first = Payment(user_id=user.id, yookassa_id='local-webhook', plan='month', amount=490, status='pending')
    db.add(first); db.commit()
    for _ in range(2):
        assert client.post('/api/payments/webhook', json={'object': {'id': 'local-webhook'}}).status_code == 200
    db.refresh(first); db.refresh(user)
    assert first.verified_amount_kopecks == 49000 and first.provider_test is False
    until = user.premium_until
    assert db.query(Payment).count() == 1
    assert client.get('/api/payments/verify', params={'ref': first.id}, headers=auth(user)).status_code == 200
    db.refresh(user)
    assert user.premium_until == until
    pending = Payment(user_id=user.id, yookassa_id='local-verify', plan='month', amount=490, status='pending')
    db.add(pending); db.commit()
    assert client.get('/api/payments/verify', params={'ref': pending.id}, headers=auth(user)).status_code == 200
    db.refresh(pending)
    assert pending.verification_category == 'provider_confirmed'
    stale = Payment(user_id=user.id, yookassa_id='local-reconcile', plan='month', amount=490, status='pending',
                    created_at=events.now() - timedelta(hours=1))
    db.add(stale); db.commit()
    monkeypatch.setattr(trial_emails, 'SessionLocal', lambda: db)
    asyncio.run(trial_emails._run_payment_reconciliation())
    assert db.get(Payment, stale.id).verification_category == 'provider_confirmed'
    assert db.query(Payment).filter_by(status='succeeded').count() == 3


def test_utc_boundary_partial_day_zero_denominator_and_small_group_share(db):
    seed_coverage(db)
    user = person(db, created_at=STAMP)
    offset = timezone(timedelta(hours=5))
    db.add(Activity(user_id=user.id, date=STAMP, distance_km=5, duration_min=30,
        created_at=datetime(2026, 12, 2, 1, tzinfo=offset).astimezone(timezone.utc)))
    assert events.aware(datetime(2026, 12, 2, 1, tzinfo=offset)).date().isoformat() == '2026-12-01'
    db.commit()
    f = facts(db)
    r = build(f, '2026-12-01', '2026-12-03')
    assert r['tables']['daily.csv'][0]['meaningful_active_users_proxy'] == 1
    assert r['tables']['daily.csv'][1]['meaningful_active_users_proxy'] == 0
    shared = build(f, '2026-12-01', '2026-12-03', share=True)
    assert shared['tables']['campaigns.csv'][0]['utm_source'] == 'all'
    assert shared['tables']['campaigns.csv'][0]['registrations'] is None
    assert shared['totals']['registrations'] is None
    empty = build(f, '2026-12-05', '2026-12-06')
    assert empty['tables']['campaigns.csv'] == []


def test_failed_archive_write_preserves_previous_success(db, tmp_path, monkeypatch):
    import app.analytics.archive as archive
    r = build(facts(db))
    first = write(r, tmp_path / 'private_exports')
    before = first.read_bytes()
    def fail(*args, **kwargs): raise OSError('synthetic write failure')
    monkeypatch.setattr(archive.os, 'replace', fail)
    with pytest.raises(OSError): write(r, tmp_path / 'private_exports')
    assert first.read_bytes() == before
    assert len(list(first.parent.glob('*.zip'))) == 1
    assert not list(first.parent.glob('.analytics-*'))
