"""All concurrent access extensions serialize on User, then on their source row."""
from datetime import datetime, timezone, timedelta
from app.models import User, Payment
from app.analytics.events import aware


def lock_user(db, uid):
    return db.query(User).filter(User.id == uid).with_for_update().populate_existing().one()


def extend(user, days, at=None):
    at = at or datetime.now(timezone.utc)
    previous = aware(user.premium_until)
    if user.is_premium and previous is None:
        return previous, None  # Lifetime access must remain lifetime.
    # Preserve the existing payment rule of extending a future expiry.
    user.premium_until = max(previous or at, at) + timedelta(days=days)
    user.is_premium = True
    return previous, user.premium_until


def settle(db, payment, provider):
    from app.analytics.payments import observe
    from app.routers.payments import PLANS
    user = lock_user(db, payment.user_id)
    payment = db.query(Payment).filter(Payment.id == payment.id).with_for_update().populate_existing().one()
    observe(payment, provider)
    if payment.status == 'succeeded': return False
    payment.status = 'succeeded'
    payment.paid_at = datetime.now(timezone.utc)
    extend(user, PLANS[payment.plan][0] * 30)
    return True


def cancel(db,payment,provider):
    from app.analytics.payments import observe
    lock_user(db,payment.user_id)
    payment=db.query(Payment).filter(Payment.id==payment.id).with_for_update().populate_existing().one()
    observe(payment,provider)
    if payment.status!='succeeded': payment.status='cancelled'
