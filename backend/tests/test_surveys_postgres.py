"""Concurrency and migration checks only against guarded local QA databases."""
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
import pytest
from sqlalchemy import text
from sqlalchemy.orm import Session
from app.models import User, Payment, SurveyInvitation, SurveyReward, SurveyResponse
from app.analytics.events import aware
from app.surveys import service
from app.services import premium
from app.core.config import settings
from tests.test_analytics_postgres import pg, command
from tests.test_surveys import runner, invitation, answers, active_free, NOW


@pytest.mark.parametrize('kind',['two_answers','payment_and_answer','two_payments','two_invitations','expiry_and_answer','sweep_and_answer'])
def test_real_row_locks_preserve_grants(pg,monkeypatch,kind):
    engine,url=pg
    assert command(url,'-m','alembic','upgrade','head').returncode==0
    monkeypatch.setattr(service,'now',lambda:NOW)
    class Clock:
        @staticmethod
        def now(tz=None): return NOW
    monkeypatch.setattr(premium,'datetime',Clock)
    from app.services import rate_limit, trial_emails
    monkeypatch.setattr(rate_limit,'datetime',Clock)
    monkeypatch.setattr(trial_emails,'datetime',Clock)
    monkeypatch.setattr(trial_emails,'SessionLocal',lambda:Session(engine))
    for k in ('SURVEYS_ENABLED','SURVEYS_ACTIVE_FREE_ENABLED','SURVEYS_RETURNING_USER_ENABLED','SURVEYS_ACTIVATION_BARRIER_ENABLED'):
        monkeypatch.setattr(settings,k,True)
    with Session(engine) as db:
        u=active_free(db) if kind=='two_invitations' else runner(db)
        inv=None if kind=='two_invitations' else invitation(db,u)
        p=Payment(user_id=u.id,yookassa_id='qa-concurrent-only',plan='month',amount=490,status='pending')
        db.add(p)
        if kind in {'expiry_and_answer','sweep_and_answer'}: u.is_premium=True; u.premium_until=NOW-timedelta(days=1)
        db.commit(); uid=u.id; pid=p.id; iid=inv.id if inv else None
    barrier=Barrier(2)
    provider=SimpleNamespace(status='succeeded',amount=SimpleNamespace(value='490.00',currency='RUB'),test=False)
    def perform(index):
        with Session(engine) as db:
            u=db.get(User,uid)  # Deliberately load a potentially stale identity before the race.
            p=db.get(Payment,pid)
            barrier.wait(timeout=10)
            if kind=='two_invitations':
                # Avoid the deliberately pending fixture payment blocking invitation eligibility.
                p.created_at=NOW-timedelta(days=10); db.flush()
                result=service.available(db,u)
            elif kind=='two_answers' or index==0 and kind in {'payment_and_answer','expiry_and_answer','sweep_and_answer'}:
                result=service.submit(db,u,iid,answers(),'QA_COMMENT')
            elif kind=='expiry_and_answer':
                from app.services.rate_limit import _is_premium_active
                result=_is_premium_active(u,db)
            elif kind=='sweep_and_answer':
                import asyncio
                result=asyncio.run(trial_emails._run_premium_expiry_sweep())
            else: result=premium.settle(db,p,provider)
            db.commit(); return result
    with ThreadPoolExecutor(max_workers=2) as pool:
        outcomes=list(pool.map(perform,(0,1)))
    with Session(engine) as db:
        u=db.get(User,uid)
        if kind=='two_invitations':
            assert outcomes[0]['id']==outcomes[1]['id']
            assert db.query(SurveyInvitation).count()==1
        else:
            days={'two_answers':3,'payment_and_answer':33,'two_payments':30,'expiry_and_answer':3,'sweep_and_answer':3}[kind]
            assert aware(u.premium_until)==NOW+timedelta(days=days)
            assert db.query(SurveyReward).count()==(0 if kind=='two_payments' else 1)
            assert db.query(SurveyResponse).count()==(0 if kind=='two_payments' else 1)


def test_survey_migration_roundtrip_preserves_access(pg):
    engine,url=pg
    assert command(url,'-m','alembic','upgrade','0021_analytics_p0').returncode==0
    with engine.begin() as conn:
        conn.execute(text("INSERT INTO users (email,password_hash,name,is_premium,premium_until) VALUES ('survey-migration@example.invalid','synthetic','QA',true,'2027-01-01T00:00:00Z')"))
        before=conn.execute(text('SELECT is_premium,premium_until,created_at FROM users')).one()
    for _ in range(2):
        assert command(url,'-m','alembic','upgrade','head').returncode==0
        with engine.connect() as conn:
            assert conn.execute(text('SELECT count(*) FROM survey_rewards')).scalar()==0
            assert conn.execute(text('SELECT trial_ends_at FROM users')).scalar() is None
            assert conn.execute(text('SELECT is_premium,premium_until,created_at FROM users')).one()==before
        assert command(url,'-m','alembic','downgrade','0021_analytics_p0').returncode==0
