"""CSRF context is mandatory; optional analytics never weakens state validation."""
import hashlib
import secrets
from datetime import timedelta

from sqlalchemy import update

from app.models import AnalyticsOAuthContext
from app.analytics.events import attribution, now


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def begin(values, db):
    state, browser = secrets.token_urlsafe(32), secrets.token_urlsafe(32)
    attrs = attribution(values)
    session = values.get('analytics_session')
    if isinstance(session, str) and len(session) == 32:
        from app.analytics.events import SESSION
        if SESSION.fullmatch(session):
            attrs['analytics_session'] = session
    db.add(AnalyticsOAuthContext(state_hash=digest(state), browser_hash=digest(browser),
        expires_at=now() + timedelta(minutes=10), attributes=attrs))
    db.commit()
    return state, browser


def consume(state, browser, db):
    if not state or not browser or len(state) > 100 or len(browser) > 100:
        return None
    row = db.get(AnalyticsOAuthContext, digest(state))
    if row is None or not secrets.compare_digest(row.browser_hash, digest(browser)):
        return None
    changed = db.execute(update(AnalyticsOAuthContext).where(
        AnalyticsOAuthContext.state_hash == digest(state),
        AnalyticsOAuthContext.browser_hash == digest(browser),
        AnalyticsOAuthContext.consumed_at.is_(None),
        AnalyticsOAuthContext.expires_at > now()).values(consumed_at=now()).execution_options(synchronize_session=False))
    attrs = dict(row.attributes)
    db.commit()
    return attrs if changed.rowcount == 1 else None
