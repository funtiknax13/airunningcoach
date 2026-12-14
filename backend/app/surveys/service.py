from datetime import datetime, timezone, timedelta
import hashlib
from fastapi import HTTPException
from sqlalchemy import select
from app.models import (User, Activity, ChatMessage, Payment, Workout, PlanJob, AnalyticsEvent,
    AnalyticsCollection, SurveyCampaignState, SurveyVisit, SurveyInvitation, SurveyResponse, SurveyReward)
from app.analytics.events import aware, record
from app.analytics.report import core_events
from app.core.config import settings
from app.services.premium import lock_user, extend
from app.surveys.campaigns import (CAMPAIGNS, public, INVITATION_DAYS, FREQUENCY_DAYS, SNOOZE_DAYS,
    COMMENT_RETENTION_DAYS, CHECKOUT_DAYS)


def now(): return datetime.now(timezone.utc)


def meaningful(db, user, at):
    # Reuse P0.1 definitions without loading the complete database or chat contents.
    f = {'as_of': at, 'users': [{'id':user.id, 'created_at':user.created_at}]}
    for name, model, fields in (
        ('activities', Activity, ('id','user_id','created_at')),
        ('messages', ChatMessage, ('id','user_id','created_at','role','context_type')),
        ('events', AnalyticsEvent, ('user_id','business_key','event_name','occurred_at'))):
        f[name] = [dict(r) for r in db.execute(select(*(getattr(model,k) for k in fields)).where(model.user_id == user.id)).mappings()]
    return core_events(f)


def enabled(db, code):
    state = db.get(SurveyCampaignState, code)
    return state.enabled if state else getattr(settings, CAMPAIGNS[code]['setting'])


def active(user, at):
    return bool(user.is_premium and (user.premium_until is None or aware(user.premium_until) > at))


def busy(db, uid, at):
    return bool(db.query(Payment.id).filter(Payment.user_id == uid, Payment.status.in_(['pending','waiting_for_capture']),
        Payment.created_at >= at - timedelta(days=CHECKOUT_DAYS)).first() or
        db.query(PlanJob.id).filter(PlanJob.user_id == uid, PlanJob.status == 'running').first())


def visit(db, user, key):
    user = lock_user(db, user.id)
    at = now()
    hashed = hashlib.sha256(key.encode()).hexdigest()
    v = db.get(SurveyVisit, user.id)
    if v and (v.visit_key == hashed or at - aware(v.current_at) < timedelta(minutes=30)):
        return v
    core = meaningful(db, user, at)
    previous = aware(v.current_at) if v else None
    if not v:
        v = SurveyVisit(user_id=user.id)
        db.add(v)
    v.previous_at, v.current_at, v.visit_key = previous, at, hashed
    gap_days=CAMPAIGNS['returning_user_v1']['min_gap_days']
    if previous and at - previous >= timedelta(days=gap_days) and any(t <= previous for _, t, _ in core):
        v.return_detected_at, v.return_previous_at, v.return_basis = at, previous, 'verified_visit_gap'
    elif previous is None and core and at - max(t for _, t, _ in core) >= timedelta(days=gap_days):
        v.return_detected_at, v.return_previous_at, v.return_basis = at, max(t for _, t, _ in core), 'activity_gap_proxy'
    db.flush()
    return v


def eligible(db, user, at):
    if (not user.is_verified or not user.onboarding_completed or user.is_admin or user.analytics_excluded
            or user.created_at is None or busy(db, user.id, at)):
        return []
    v = db.get(SurveyVisit, user.id)
    current_visit=bool(v and aware(v.current_at)<=at and at-aware(v.current_at)<=timedelta(days=7))
    core = meaningful(db, user, at)
    paid = db.query(Payment.id).filter(Payment.user_id == user.id, Payment.status == 'succeeded',
                                     Payment.provider_test.is_not(True)).first() is not None
    age = at - aware(user.created_at)
    result = []
    for code, c in sorted(CAMPAIGNS.items(), key=lambda item:item[1]['priority']):
        if not enabled(db, code): continue
        basis = 'observed_actions'
        if code == 'returning_user_v1':
            if not current_visit: continue
            ok = (not active(user, at) and v.return_detected_at is not None
                and at - aware(v.return_detected_at) < timedelta(days=7))
            basis = v.return_basis
        elif code == 'active_free_v1':
            ok = (not active(user, at) and not paid and age >= timedelta(days=c['min_age_days'])
                and len({t.date() for _,t,_ in core}) >= c['min_active_days']
                and any(t >= at - timedelta(days=c['recent_days']) for _,t,_ in core))
        else:
            if not current_visit: continue
            coverage = {r.event_name: aware(r.reliable_from) for r in db.query(AnalyticsCollection).filter(
                AnalyticsCollection.event_name.in_(['activity_saved','plan_applied'])).all()}
            known = len(coverage) == 2 and aware(user.created_at) >= max(coverage.values())
            ordinary_premium = active(user, at) and not (user.trial_ends_at is not None
                and aware(user.premium_until) == aware(user.trial_ends_at))
            # A visit recorded after the first 24 hours is required; API polling does not create one.
            ok = (timedelta(days=c['min_age_days']) <= age <= timedelta(days=c['max_age_days']) and known
                and aware(v.current_at) >= aware(user.created_at) + timedelta(days=c['min_age_days'])
                and not paid and not ordinary_premium
                and not db.query(Activity.id).filter(Activity.user_id == user.id).first()
                and not db.query(Workout.id).filter(Workout.user_id == user.id).first()
                and not any(k in {'activity_saved','plan_applied'} for _,_,k in core))
            basis = 'reliable_activation_history'
        if ok: result.append((code, basis))
    return result


def payload(inv):
    return {**public(inv.campaign_code, inv.eligibility_basis), 'id':inv.id,
        'eligibility_basis':inv.eligibility_basis, 'expires_at':aware(inv.expires_at).isoformat()}


def telemetry(db, inv, name, suffix=''):
    record(db, name, f'{name}:{inv.id}{suffix}', inv.user_id,
        attributes={'campaign_code':inv.campaign_code, 'campaign_version':inv.campaign_version,
            'eligibility_basis':inv.eligibility_basis})


def available(db, user):
    user = lock_user(db, user.id)
    at = now()
    if user.is_admin or user.analytics_excluded or not user.is_verified or not user.onboarding_completed or busy(db,user.id,at): return None
    invitations = db.query(SurveyInvitation).filter_by(user_id=user.id).order_by(SurveyInvitation.created_at.desc()).all()
    for inv in invitations:
        if inv.status not in {'invited','snoozed'}: continue
        if aware(inv.expires_at) <= at:
            inv.status = 'expired'
            continue
        if inv.snoozed_until and aware(inv.snoozed_until) > at: return None
        return payload(inv)  # Existing promises survive campaign switch-off and a later purchase.
    if not settings.SURVEYS_ENABLED: return None
    if invitations and at - aware(invitations[0].created_at) < timedelta(days=FREQUENCY_DAYS): return None
    existing = {i.campaign_code for i in invitations}
    for code, basis in eligible(db,user,at):
        if code in existing: continue
        c = CAMPAIGNS[code]
        inv = SurveyInvitation(user_id=user.id, campaign_code=code, campaign_version=c['version'],
            eligibility_basis=basis, reward_days=c['days'], created_at=at, expires_at=at+timedelta(days=INVITATION_DAYS))
        db.add(inv); db.flush()
        telemetry(db,inv,'survey_eligible'); telemetry(db,inv,'survey_invited')
        return payload(inv)
    return None


def owned(db,user,identifier):
    lock_user(db,user.id)
    inv = db.query(SurveyInvitation).filter_by(id=identifier,user_id=user.id).with_for_update().populate_existing().first()
    if inv is None: raise HTTPException(404,'Приглашение не найдено')
    c = CAMPAIGNS.get(inv.campaign_code)
    if not c or inv.campaign_version != c['version']: raise HTTPException(409,'Версия анкеты недоступна')
    return inv


def ensure_live(inv):
    if inv.status not in {'invited','snoozed'} or aware(inv.expires_at) <= now():
        raise HTTPException(409,'Приглашение закрыто или истекло')
    if inv.snoozed_until and aware(inv.snoozed_until) > now(): raise HTTPException(409,'Приглашение отложено')


def action(db,user,identifier,kind):
    inv = owned(db,user,identifier)
    if kind == 'dismiss' and inv.status == 'dismissed': return {'status':inv.status}
    if kind == 'snooze' and inv.status in {'snoozed','dismissed'}: return {'status':inv.status}
    ensure_live(inv)
    if kind == 'shown':
        if busy(db,user.id,now()): raise HTTPException(409,'Сейчас выполняется оплата или генерация плана')
        if inv.first_shown_at is None or (inv.snooze_count == 1 and inv.show_count == 1):
            inv.first_shown_at = inv.first_shown_at or now()
            inv.last_shown_at = now(); inv.show_count += 1
            inv.status = 'invited'
            telemetry(db,inv,'survey_shown',f':{inv.show_count}')
    elif kind == 'opened':
        if inv.first_shown_at is None: raise HTTPException(409,'Приглашение ещё не показано')
        if inv.opened_at is None:
            inv.opened_at = now(); telemetry(db,inv,'survey_opened')
    elif kind == 'snooze':
        if inv.first_shown_at is None: raise HTTPException(409,'Приглашение ещё не показано')
        inv.snooze_count += 1
        telemetry(db,inv,'survey_snoozed',f':{inv.snooze_count}')
        if inv.snooze_count >= 2:
            inv.status = 'dismissed'; inv.dismissed_at = now(); telemetry(db,inv,'survey_dismissed')
        else:
            inv.status = 'snoozed'; inv.snoozed_until = now()+timedelta(days=SNOOZE_DAYS)
    else:
        inv.status = 'dismissed'; inv.dismissed_at = now(); telemetry(db,inv,'survey_dismissed')
    return {'status':inv.status}


def submit(db,user,identifier,answers,comment):
    inv = owned(db,user,identifier)
    reward = db.query(SurveyReward).filter_by(invitation_id=inv.id).first()
    if reward: return result(reward, user)
    ensure_live(inv)
    if not inv.opened_at: raise HTTPException(409,'Сначала откройте анкету')
    questions = CAMPAIGNS[inv.campaign_code]['questions']
    if set(answers) != {q['code'] for q in questions} or any(
        answers[q['code']] not in {a['code'] for a in q['choices']} for q in questions):
        raise HTTPException(422,'Выберите по одному допустимому ответу на каждый вопрос')
    previous,new = extend(user,inv.reward_days,now())
    db.add(SurveyResponse(invitation_id=inv.id,user_id=user.id,campaign_code=inv.campaign_code,
        campaign_version=inv.campaign_version,answers=answers,comment=comment.strip() or None,created_at=now()))
    reward = SurveyReward(user_id=user.id,invitation_id=inv.id,campaign_code=inv.campaign_code,
        reward_days=inv.reward_days,previous_premium_until=previous,new_premium_until=new,granted_at=now(),source='survey_reward')
    db.add(reward); inv.status='completed'; inv.completed_at=now()
    telemetry(db,inv,'survey_completed'); telemetry(db,inv,'survey_reward_granted')
    return result(reward,user)


def result(reward,user):
    return {'status':'completed','reward_days':reward.reward_days,
        'premium_until':aware(reward.new_premium_until).isoformat() if reward.new_premium_until else None,
        'is_premium':user.is_premium}


def purge_comments(db):
    cutoff = now()-timedelta(days=COMMENT_RETENTION_DAYS)
    return db.query(SurveyResponse).filter(SurveyResponse.created_at <= cutoff, SurveyResponse.comment.is_not(None)).update(
        {'comment':None,'comment_deleted_at':now()},synchronize_session=False)
