import hashlib
import logging
import re
import uuid
from datetime import datetime, timedelta, timezone

from sqlalchemy import event, inspect, select, update
from sqlalchemy.exc import IntegrityError

from app.models import (AnalyticsEvent, AnalyticsLoss, AnalyticsSession, User,
                        Activity, ChatMessage)

logger = logging.getLogger(__name__)
UTM = ('utm_source', 'utm_medium', 'utm_campaign', 'utm_content')
VALUE = re.compile(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,99}$')
SESSION = re.compile(r'^[a-f0-9]{32}$')
STATUSES = {'tagged', 'unknown', 'no_consent', 'storage_unavailable', 'native_unknown'}


def now():
    return datetime.now(timezone.utc)


def aware(value):
    if value is None:
        return None
    return (value.replace(tzinfo=timezone.utc) if value.tzinfo is None else value).astimezone(timezone.utc)


def attribution(values):
    """Never retain arbitrary query values, URLs, email addresses or free text."""
    status = values.get('attribution_status')
    if status in {'no_consent', 'storage_unavailable', 'native_unknown'}:
        return {'attribution_status': status}
    result = {k: v for k in UTM if isinstance(v := values.get(k), str) and VALUE.fullmatch(v)}
    result['attribution_status'] = ('tagged' if result.get('utm_source') else
        status if status in STATUSES - {'tagged'} else 'unknown')
    if result['attribution_status'] != 'tagged':
        result = {'attribution_status': result['attribution_status']}
    return result


def session_hash(key):
    return hashlib.sha256(key.encode()).hexdigest() if isinstance(key, str) and SESSION.fullmatch(key) else None


def record_connection(connection, name, key, user_id=None, session_key=None, attributes=None):
    """Savepoint isolates telemetry failure from domain transaction. No PII logs."""
    try:
        with connection.begin_nested():
            connection.execute(AnalyticsEvent.__table__.insert().values(event_id=str(uuid.uuid4()),
                business_key=key, event_name=name, schema_version=1, occurred_at=now(),
                user_id=user_id, session_key=session_key, actor='user', attributes=attributes or {}))
        return True
    except Exception as exc:
        if isinstance(exc, IntegrityError):
            try:
                with connection.begin_nested():
                    duplicate = connection.execute(select(AnalyticsEvent.id).where(AnalyticsEvent.business_key == key)).first()
                if duplicate:
                    return False
            except Exception:
                pass
        logger.warning('analytics_event_lost event=%s', name)
        try:
            day = now().date().isoformat()
            loss_key = f'{day}:{name}'
            with connection.begin_nested():
                table = AnalyticsLoss.__table__
                existing = connection.execute(update(table).where(table.c.key == loss_key)
                    .values(count=table.c.count + 1))
                if not existing.rowcount:
                    connection.execute(table.insert().values(key=loss_key, event_name=name, day=day, count=1))
        except Exception:
            logger.warning('analytics_loss_counter_unavailable')
        return False


def record(db, name, key, user_id=None, **kwargs):
    db.flush()
    return record_connection(db.connection(), name, key, user_id, **kwargs)


def attach_registration(user, values, db):
    attrs = attribution(values)
    for key in UTM:
        setattr(user, key, attrs.get(key))
    user.attribution_status = attrs['attribution_status']
    key = session_hash(values.get('analytics_session')) if attrs['attribution_status'] not in {
        'no_consent', 'storage_unavailable', 'native_unknown'} else None
    user._analytics_session_claimed = key is not None
    if key:
        # An expired/unknown session never becomes a claimed acquisition link.
        try:
            with db.connection().begin_nested():
                session = db.connection().execute(select(AnalyticsSession.__table__).where(
                    AnalyticsSession.session_key == key)).mappings().first()
        except Exception:
            logger.warning('analytics_registration_link_unavailable')
            session = None
        if session and aware(session['expires_at']) > now() and session['user_id'] is None:
            # Compare-and-set: one anonymous session cannot silently be rebound.
            user._analytics_session = key
            attrs = attribution(session['attributes'])
            for name in UTM:
                setattr(user, name, attrs.get(name))
            user.attribution_status = attrs['attribution_status']


def _insert_user(mapper, connection, user):
    key = getattr(user, '_analytics_session', None)
    if key:
        try:
            with connection.begin_nested():
                linked = connection.execute(update(AnalyticsSession).where(AnalyticsSession.session_key == key,
                    AnalyticsSession.user_id.is_(None)).values(user_id=user.id))
            if linked.rowcount != 1:
                key = None
        except Exception:
            logger.warning('analytics_registration_link_unavailable')
            key = None
    record_connection(connection, 'registered', f'registered:{user.id}', user.id,
                      session_key=key, attributes={'method': 'google' if user.google_id else 'email',
                      'session_claimed': getattr(user, '_analytics_session_claimed', False)})
    if user.is_verified:
        record_connection(connection, 'google_verified' if user.google_id else 'email_verified',
                          f'verified:{user.id}', user.id)


def _update_user(mapper, connection, user):
    state = inspect(user)
    if state.attrs.is_verified.history.has_changes() and user.is_verified:
        record_connection(connection, 'google_verified' if user.google_id else 'email_verified',
                          f'verified:{user.id}', user.id)
    if state.attrs.onboarding_completed.history.has_changes() and user.onboarding_completed:
        record_connection(connection, 'onboarding_completed', f'onboarded:{user.id}', user.id)


def _insert_activity(mapper, connection, activity):
    record_connection(connection, 'activity_saved', f'activity:{activity.id}', activity.user_id)


def _insert_message(mapper, connection, message):
    if message.role == 'user' and message.context_type not in {'auto_analysis', 'workout_check'}:
        record_connection(connection, 'coach_message_sent', f'message:{message.id}', message.user_id)


_installed = False
def install():
    global _installed
    if _installed:
        return
    for model, trigger, handler in ((User, 'after_insert', _insert_user),
        (User, 'after_update', _update_user), (Activity, 'after_insert', _insert_activity),
        (ChatMessage, 'after_insert', _insert_message)):
        event.listen(model, trigger, handler)
    _installed = True
