import io
import json
import zipfile
import uuid
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
import pytest
from fastapi import HTTPException
from app.models import (User, Activity, ChatMessage, Payment, Workout, AnalyticsEvent, AnalyticsCollection,
    SurveyInvitation, SurveyVisit, SurveyResponse, SurveyReward, SurveyCampaignState)
from app.surveys import service
from app.surveys.campaigns import CAMPAIGNS, COMMENT_RETENTION_DAYS
from app.analytics.events import aware
from app.analytics.report import capture, build
from app.analytics.archive import zip_bytes
from app.core.config import settings
from app.services.premium import extend, settle
from tests.test_analytics_p0 import client, person, auth

NOW=datetime(2026,12,15,12,tzinfo=timezone.utc)

@pytest.fixture(autouse=True)
def clock(monkeypatch):
    monkeypatch.setattr(service,'now',lambda:NOW)
    for k in ('SURVEYS_ENABLED','SURVEYS_ACTIVE_FREE_ENABLED','SURVEYS_RETURNING_USER_ENABLED','SURVEYS_ACTIVATION_BARRIER_ENABLED'):
        monkeypatch.setattr(settings,k,True)

def runner(db,days=30,**kw):
    return person(db,created_at=NOW-timedelta(days=days),is_verified=True,onboarding_completed=True,**kw)

def activity(db,u,days):
    a=Activity(user_id=u.id,date=NOW-timedelta(days=days),created_at=NOW-timedelta(days=days),distance_km=5,duration_min=30)
    db.add(a); db.commit(); return a

def visited(db,u):
    service.visit(db,u,str(uuid.uuid4())); db.commit()

def active_free(db):
    u=runner(db)
    for d in (1,2,3,4): activity(db,u,d)
    visited(db,u)
    return u

def invitation(db,u,code='active_free_v1',**kw):
    at=NOW-timedelta(hours=1)
    values=dict(user_id=u.id,campaign_code=code,campaign_version=1,status='invited',eligibility_basis='observed_actions',
        reward_days=CAMPAIGNS[code]['days'],created_at=at,expires_at=at+timedelta(days=7),
        first_shown_at=at,last_shown_at=at,opened_at=at,show_count=1,snooze_count=0)
    values.update(kw); inv=SurveyInvitation(**values); db.add(inv); db.commit(); return inv

def answers(code='active_free_v1'):
    return {q['code']:q['choices'][0]['code'] for q in CAMPAIGNS[code]['questions']}

def test_campaign_a_uses_real_days_not_auto_messages(db):
    u=active_free(db)
    result=service.available(db,u); db.commit()
    assert result['campaign_code']=='active_free_v1' and result['reward_days']==3
    assert service.available(db,u)['id']==result['id']
    assert db.query(SurveyInvitation).count()==1
    assert db.query(AnalyticsEvent).filter_by(event_name='survey_invited').count()==1

def test_campaign_b_requires_reliable_coverage_and_real_return(db):
    u=runner(db,days=1.5,is_premium=True,premium_until=NOW+timedelta(hours=12),trial_ends_at=NOW+timedelta(hours=12))
    for k in ('activity_saved','plan_applied'): db.add(AnalyticsCollection(event_name=k,reliable_from=NOW-timedelta(days=2)))
    db.commit()
    assert service.available(db,u) is None
    visited(db,u)
    assert service.available(db,u)['campaign_code']=='activation_barrier_v1'

@pytest.mark.parametrize('obstacle',['coverage_missing','coverage_late','existing_workout','existing_activity','paid_premium','paid','auto_only'])
def test_activation_guards(db,obstacle):
    u=runner(db,days=2)
    if obstacle!='coverage_missing':
        for k in ('activity_saved','plan_applied'):
            db.add(AnalyticsCollection(event_name=k,reliable_from=NOW-timedelta(days=1 if obstacle=='coverage_late' else 3)))
    if obstacle=='existing_workout': db.add(Workout(user_id=u.id,day_of_week='mon',workout_type='rest',description='Rest'))
    if obstacle=='existing_activity': activity(db,u,1)
    if obstacle=='paid_premium': u.is_premium=True; u.premium_until=NOW+timedelta(days=20)
    if obstacle=='paid': db.add(Payment(user_id=u.id,yookassa_id='local-test',plan='month',amount=490,status='succeeded'))
    if obstacle=='auto_only':
        # Automated coach prompts are not activation; with reliable history B is appropriate.
        db.add(ChatMessage(user_id=u.id,role='user',context_type='auto_analysis',content='PRIVATE',created_at=NOW-timedelta(hours=1)))
    db.commit(); visited(db,u)
    result=service.available(db,u)
    if obstacle=='auto_only': assert result['campaign_code']=='activation_barrier_v1'
    else: assert result is None

@pytest.mark.parametrize('basis',['verified_visit_gap','activity_gap_proxy'])
def test_returning_campaign_and_priority(db,basis):
    u=runner(db,days=50)
    activity(db,u,25)
    if basis=='verified_visit_gap':
        db.add(SurveyVisit(user_id=u.id,current_at=NOW-timedelta(days=20),visit_key='old')); db.commit()
    visited(db,u)
    # Become active again after return: C retains the original gap snapshot and outranks A.
    for d in (0.1,1,2,3): activity(db,u,d)
    r=service.available(db,u)
    assert r['campaign_code']=='returning_user_v1' and r['eligibility_basis']==basis
    if basis=='activity_gap_proxy': assert 'перерыв' not in r['questions'][0]['title'].lower()

@pytest.mark.parametrize('flag',['is_admin','analytics_excluded','unverified','onboarding','premium','checkout','plan_job'])
def test_ineligible_accounts_and_busy_work(db,flag):
    u=active_free(db)
    if flag in {'is_admin','analytics_excluded'}: setattr(u,flag,True)
    elif flag=='unverified': u.is_verified=False
    elif flag=='onboarding': u.onboarding_completed=False
    elif flag=='premium': u.is_premium=True; u.premium_until=None
    elif flag=='checkout': db.add(Payment(user_id=u.id,yookassa_id='qa',plan='month',amount=490,status='pending',created_at=NOW))
    else:
        from app.models import PlanJob
        db.add(PlanJob(user_id=u.id,weeks=1,status='running'))
    db.commit()
    assert service.available(db,u) is None

def test_polling_refresh_and_navigation_do_not_create_visits(db,monkeypatch):
    u=active_free(db); v=db.get(SurveyVisit,u.id); old=aware(v.current_at)
    for _ in range(3): service.visit(db,u,str(uuid.uuid4()))
    assert aware(v.current_at)==old and v.previous_at is None
    monkeypatch.setattr(service,'now',lambda:NOW+timedelta(hours=1))
    service.visit(db,u,'new-open'); db.commit()
    assert aware(v.previous_at)==old

def test_snooze_reshow_once_and_dismiss_no_repeat(db,monkeypatch):
    u=active_free(db); p=service.available(db,u); db.commit(); n=p['id']
    for _ in range(3): service.action(db,u,n,'shown')
    db.commit(); inv=db.get(SurveyInvitation,n)
    assert inv.show_count==1
    service.action(db,u,n,'snooze'); db.commit()
    service.action(db,u,n,'snooze'); db.commit()
    assert inv.snooze_count==1 and service.available(db,u) is None
    monkeypatch.setattr(service,'now',lambda:NOW+timedelta(days=3))
    assert service.available(db,u)['id']==n
    service.action(db,u,n,'shown'); service.action(db,u,n,'shown'); db.commit()
    assert inv.show_count==2
    service.action(db,u,n,'snooze'); db.commit()
    assert inv.status=='dismissed' and service.available(db,u) is None

def test_frequency_and_expired_campaign_never_reinvited(db,monkeypatch):
    u=active_free(db); inv=invitation(db,u)
    service.action(db,u,inv.id,'dismiss'); db.commit()
    assert service.available(db,u) is None
    monkeypatch.setattr(service,'now',lambda:NOW+timedelta(days=22))
    assert all(c!='active_free_v1' for c,_ in service.eligible(db,u,service.now()))  # No recent action now.
    activity(db,u,0.1)
    assert service.available(db,u) is None  # Same campaign terminal, even outside cooldown.

def test_submit_once_retry_reward_history_comment_and_no_payment(db):
    u=runner(db); inv=invitation(db,u)
    r=service.submit(db,u,inv.id,answers(),'<script>PRIVATE_COMMENT</script>'); db.commit()
    assert aware(u.premium_until)==NOW+timedelta(days=3)
    assert r==service.submit(db,u,inv.id,answers(),'ignored retry')
    db.commit()
    assert db.query(SurveyReward).count()==db.query(SurveyResponse).count()==1
    assert db.query(Payment).count()==0
    assert db.query(SurveyResponse).one().comment=='<script>PRIVATE_COMMENT</script>'
    assert db.query(AnalyticsEvent).filter_by(event_name='survey_reward_granted').count()==1

@pytest.mark.parametrize('kind',['trial','paid','lifetime'])
def test_gift_preserves_existing_access_and_trial_email_origin(db,kind):
    u=runner(db,is_premium=True,premium_until=None if kind=='lifetime' else NOW+timedelta(days=10))
    if kind=='trial': u.trial_ends_at=u.premium_until
    db.commit(); inv=invitation(db,u)
    service.submit(db,u,inv.id,answers(),''); db.commit()
    assert u.is_premium
    assert u.premium_until is None if kind=='lifetime' else aware(u.premium_until)==NOW+timedelta(days=13)
    from app.services.trial_emails import _is_trial_user
    assert not _is_trial_user(u)

def test_atomic_rollback_and_disabled_campaign_honors_promise(db,monkeypatch):
    u=runner(db); inv=invitation(db,u)
    db.add(SurveyCampaignState(campaign_code=inv.campaign_code,enabled=False)); db.commit()
    original=service.telemetry
    def fail(*a,**kw): raise RuntimeError('transaction-test')
    monkeypatch.setattr(service,'telemetry',fail)
    with pytest.raises(RuntimeError): service.submit(db,u,inv.id,answers(),'')
    db.rollback(); db.refresh(u)
    assert db.query(SurveyResponse).count()==db.query(SurveyReward).count()==0 and not u.is_premium
    monkeypatch.setattr(service,'telemetry',original)
    service.submit(db,u,inv.id,answers(),''); db.commit()
    assert db.query(SurveyReward).count()==1

@pytest.mark.parametrize('problem',['foreign','expired','bad_answer','missing_answer','version'])
def test_validation(db,problem):
    u=runner(db); inv=invitation(db,u); a=answers()
    who=u
    if problem=='foreign': who=runner(db)
    if problem=='expired': inv.expires_at=NOW; db.commit()
    if problem=='version': inv.campaign_version=99; db.commit()
    if problem=='bad_answer': a['purchase_barrier']='invented'
    if problem=='missing_answer': a.pop('missing_feature')
    with pytest.raises(HTTPException): service.submit(db,who,inv.id,a,'')
    db.rollback()
    assert db.query(SurveyReward).count()==0

def test_api_extra_fields_comment_limit_admin_preview_and_deletion(client,db):
    u=runner(db); admin=runner(db,is_admin=True); inv=invitation(db,u)
    path=f'/api/surveys/{inv.id}/submit'
    for extra in ({'reward_days':99},{'user_id':u.id},{'comment':'x'*501}):
        assert client.post(path,headers=auth(u),json={'answers':answers(),**extra}).status_code==422
    assert client.get('/api/admin/surveys/stats',headers=auth(u)).status_code==403
    assert client.get('/api/surveys/available').status_code in (401,403)
    for code in CAMPAIGNS:
        assert client.get('/api/admin/surveys/preview/'+code,headers=auth(admin)).json()['preview']
    assert db.query(SurveyReward).count()==db.query(SurveyResponse).count()==0
    assert client.post(path,headers=auth(u),json={'answers':answers(),'comment':'PRIVATE_COMMENT'}).status_code==200
    data=client.get('/api/admin/surveys/responses',headers=auth(admin)).json()
    assert data['total']==1 and data['items'][0]['comment']=='PRIVATE_COMMENT'
    assert client.delete('/api/admin/surveys/responses/'+str(data['items'][0]['id'])+'/comment',headers=auth(admin)).status_code==200
    assert db.query(SurveyResponse).one().comment is None

def test_comment_retention_cleanup(db):
    u=runner(db); inv=invitation(db,u)
    service.submit(db,u,inv.id,answers(),'PRIVATE'); db.commit()
    r=db.query(SurveyResponse).one(); r.created_at=NOW-timedelta(days=COMMENT_RETENTION_DAYS); db.commit()
    assert service.purge_comments(db)==1
    db.commit(); db.refresh(r)
    assert r.comment is None and r.answers==answers()

def test_export_stats_maturity_privacy_and_no_meaningful_survey_actions(db):
    u=runner(db); inv=invitation(db,u)
    service.submit(db,u,inv.id,answers(),'PRIVATE_COMMENT'); db.commit()
    f=capture(db.get_bind()); f['as_of']=NOW+timedelta(seconds=1)
    report=build(f)
    assert report['totals']['meaningful_active_users']==report['totals']['successful_payments']==0
    out=[r for r in report['tables']['survey_outcomes.csv'] if r['campaign_code']==inv.campaign_code and r['payer_segment']=='all'][0]
    assert out['eligible_for_d7']==0 and out['active_within_7d'] is None and out['pending_observation']==1
    with zipfile.ZipFile(io.BytesIO(zip_bytes(report,'synthetic-surveys'))) as z:
        assert {'surveys.csv','survey_answers.csv','survey_outcomes.csv'} <= set(z.namelist())
        text='\n'.join(z.read(n).decode() for n in z.namelist())
        assert 'PRIVATE_COMMENT' not in text and u.email not in text and 'user_id' not in text
    f['as_of']=NOW+timedelta(days=14)
    result=build(f)['tables']
    r=next(r for r in result['surveys.csv'] if r['campaign_code']==inv.campaign_code)
    assert r['completed_users']==r['rewarded_users']==1 and r['premium_days_granted']==3
    out=next(r for r in result['survey_outcomes.csv'] if r['campaign_code']==inv.campaign_code and r['payer_segment']=='all')
    assert out['eligible_for_d14']==1 and out['active_within_14d']==0 and out['pending_observation']==0

def test_global_off_no_new_invitation_but_existing_answer_honored(db,monkeypatch):
    u=active_free(db)
    monkeypatch.setattr(settings,'SURVEYS_ENABLED',False)
    assert service.available(db,u) is None
    assert db.query(SurveyInvitation).count()==0
    inv=invitation(db,u)
    assert service.available(db,u)['id']==inv.id
    service.submit(db,u,inv.id,answers(),''); db.commit()
    assert db.query(SurveyReward).count()==1

def test_active_free_not_dependent_on_new_visit_instrumentation(db):
    u=runner(db)
    for day in (1,2,3,4): activity(db,u,day)
    assert service.available(db,u)['campaign_code']=='active_free_v1'

def test_admin_stale_form_cannot_shorten_access(db):
    import asyncio
    from app.admin import UserAdmin
    u=runner(db,is_premium=True,premium_until=NOW+timedelta(days=40))
    view=UserAdmin()
    with pytest.raises(ValueError):
        asyncio.run(view.on_model_change({'is_premium':True,'premium_until':NOW+timedelta(days=20)},u,False,None))
    db.rollback()

def test_outcome_cohorts_mature_return_first_and_repeat_payment(db):
    u=runner(db); inv=invitation(db,u)
    service.submit(db,u,inv.id,answers(),''); db.commit()
    activity(db,u,-2)  # Two days after response.
    for i,day in enumerate((2,9),1):
        db.add(Payment(user_id=u.id,yookassa_id=f'qa-outcome-{i}',plan='month',amount=490,status='succeeded',
            paid_at=NOW+timedelta(days=day),created_at=NOW+timedelta(days=day),provider_test=False))
    db.commit()
    f=capture(db.get_bind()); f['as_of']=NOW+timedelta(days=14)
    r=next(r for r in build(f)['tables']['survey_outcomes.csv'] if r['campaign_code']==inv.campaign_code and r['payer_segment']=='never_paid_before')
    assert r['eligible_for_d7']==r['eligible_for_d14']==r['active_within_7d']==r['paid_within_7d']==1
    assert r['first_paid_within_7d']==1 and r['repeat_paid_within_7d']==0 and r['repeat_paid_within_14d']==1

def test_precollection_survey_metrics_unavailable(db):
    u=runner(db)
    f=capture(db.get_bind()); f['as_of']=NOW
    data=build(f,'2026-11-01','2026-11-03')['tables']
    assert all(r['data_status']=='historically_unavailable' and r['invited_users'] is None for r in data['surveys.csv'])


def test_admin_conditions_and_campaign_scoped_comments(client,db):
    admin=runner(db,is_admin=True)
    first=runner(db); second=runner(db)
    a=invitation(db,first,'active_free_v1'); b=invitation(db,second,'activation_barrier_v1')
    service.submit(db,first,a.id,answers('active_free_v1'),'Comment A')
    service.submit(db,second,b.id,answers('activation_barrier_v1'),'Comment B'); db.commit()
    response=client.get('/api/admin/surveys/stats',headers=auth(admin))
    assert response.status_code==200
    campaigns=response.json()['campaigns']
    assert {c['priority'] for c in campaigns}=={1,2,3}
    for c in campaigns:
        assert c['description'] and c['conditions'] and c['shared_conditions'] and c['participation_rules']
        assert c['reward_days']==CAMPAIGNS[c['campaign_code']]['days']
    for code,expected in [('active_free_v1',['Comment A']),('activation_barrier_v1',['Comment B']),('returning_user_v1',[])]:
        response=client.get('/api/admin/surveys/responses',params={'campaign_code':code},headers=auth(admin))
        assert response.status_code==200 and response.json()['total']==len(expected)
        assert [r['comment'] for r in response.json()['items']]==expected
    assert client.get('/api/admin/surveys/responses?campaign_code=invalid',headers=auth(admin)).status_code==422
    assert client.get('/api/admin/surveys/responses?campaign_code=active_free_v1',headers=auth(first)).status_code==403
