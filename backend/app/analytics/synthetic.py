"""Generate an aggregate ZIP from in-memory synthetic data, never the configured DB."""
import argparse
import os


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', default='./private_exports')
    args = parser.parse_args(argv)
    # Override before importing application settings/models, even if a local .env exists.
    os.environ['DATABASE_URL'] = 'sqlite://'
    os.environ['SECRET_KEY'] = 'synthetic-analytics-key-never-production'
    from datetime import datetime, timedelta, timezone
    import uuid
    from types import SimpleNamespace
    from sqlalchemy import create_engine
    from sqlalchemy.orm import Session
    from app.database import Base
    from app.models import (User, Activity, ChatMessage, Payment, AnalyticsCollection, AnalyticsEvent, AnalyticsSession,
        SurveyInvitation, SurveyResponse, SurveyReward)
    from app.surveys.campaigns import CAMPAIGNS
    from app.analytics.events import session_hash
    from app.analytics.report import capture, build
    from app.analytics.payments import observe
    from app.analytics.archive import write
    engine = create_engine('sqlite://')
    Base.metadata.create_all(engine)
    start = datetime(2026, 12, 1, tzinfo=timezone.utc)
    with Session(engine) as db:
        for name in ('registered', 'email_verified', 'google_verified', 'onboarding_completed',
                     'plan_applied', 'activity_saved', 'coach_message_sent', 'campaign_landing', 'registration_started',
                     'survey_eligible','survey_invited','survey_shown','survey_opened','survey_snoozed',
                     'survey_dismissed','survey_completed','survey_reward_granted'):
            db.add(AnalyticsCollection(event_name=name, reliable_from=start))
        # Core inserts intentionally bypass ORM hooks: these represent historical dated facts.
        for n in range(10):
            uid = n + 1
            db.execute(User.__table__.insert().values(id=uid, email=f'synthetic{n}@example.invalid',
                name='Synthetic only', password_hash='NOT_A_REAL_HASH', created_at=start + timedelta(days=n),
                is_verified=n % 3 != 0, onboarding_completed=n % 2 == 0, is_admin=n == 0,
                analytics_excluded=n == 1, utm_source='threads', utm_medium='organic',
                utm_campaign='coach_return_202612', utm_content='qa_001' if n == 1 else 'post_001',
                attribution_status='tagged'))
            key = session_hash(f'{uid:032x}')
            attrs = dict(utm_source='threads', utm_medium='organic', utm_campaign='coach_return_202612',
                         utm_content='qa_001' if n == 1 else 'post_001', attribution_status='tagged')
            db.add(AnalyticsSession(session_key=key, user_id=uid, attributes=attrs,
                created_at=start + timedelta(days=n, minutes=1), expires_at=start + timedelta(days=n, minutes=31)))
            for kind, minute in (('campaign_landing', 1), ('registration_started', 2), ('registered', 3)):
                db.add(AnalyticsEvent(event_id=str(uuid.uuid4()), business_key=f'{kind}:synthetic:{uid}',
                    event_name=kind, schema_version=1, occurred_at=start + timedelta(days=n, minutes=minute),
                    user_id=uid if kind == 'registered' else None, session_key=key, actor='user',
                    attributes={'session_claimed': True} if kind == 'registered' else attrs))
            if n % 2:
                db.add(Activity(user_id=uid, date=start - timedelta(days=100),
                    created_at=start + timedelta(days=n, hours=1), distance_km=5, duration_min=30))
            if n % 3 == 0:
                db.add(AnalyticsEvent(event_id=str(uuid.uuid4()), business_key=f'apply:synthetic:{uid}',
                    event_name='plan_applied', schema_version=1, occurred_at=start + timedelta(days=n, hours=2),
                    user_id=uid, actor='user', attributes={}))
            db.add(ChatMessage(user_id=uid, role='user', content='SYNTHETIC_NOT_EXPORTED',
                context_type='auto_analysis', created_at=start + timedelta(days=n)))
            if n in (1, 3, 5, 7):
                p = Payment(user_id=uid, yookassa_id=f'synthetic-only-{n}', plan='month', amount=490,
                    status='succeeded', created_at=start + timedelta(days=n + 2), paid_at=start + timedelta(days=n + 2))
                if n != 7:
                    observe(p, SimpleNamespace(amount=SimpleNamespace(value='490.00', currency='RUB'), test=n == 1))
                db.add(p)
        for i,(code,c) in enumerate(CAMPAIGNS.items()):
            uid=5+i
            at=start+timedelta(days=12+i)
            inv=SurveyInvitation(user_id=uid,campaign_code=code,campaign_version=1,status='completed',
                eligibility_basis='activity_gap_proxy' if i==0 else 'observed_actions',reward_days=c['days'],
                created_at=at,expires_at=at+timedelta(days=7),first_shown_at=at,last_shown_at=at,
                opened_at=at,completed_at=at+timedelta(minutes=1),show_count=1,snooze_count=0)
            db.add(inv); db.flush()
            db.add(SurveyResponse(invitation_id=inv.id,user_id=uid,campaign_code=code,campaign_version=1,
                answers={q['code']:q['choices'][0]['code'] for q in c['questions']},
                comment='SYNTHETIC_COMMENT_NEVER_EXPORTED',created_at=inv.completed_at))
            db.add(SurveyReward(invitation_id=inv.id,user_id=uid,campaign_code=code,reward_days=c['days'],
                previous_premium_until=None,new_premium_until=at+timedelta(days=c['days']),
                granted_at=inv.completed_at,source='survey_reward'))
        db.commit()
    f = capture(engine)
    f['as_of'] = datetime(2027, 2, 1, 12, tzinfo=timezone.utc)
    report = build(f)
    path = write(report, args.out, synthetic=True, app_version='synthetic-p2-mvp')
    print(f'Synthetic-only aggregate ZIP: {path.name}')
    engine.dispose()
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
