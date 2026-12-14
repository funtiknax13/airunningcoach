"""Aggregate survey export. No comments are loaded; outcomes are completion cohorts."""
from datetime import timedelta
from app.analytics.events import aware
from app.surveys.campaigns import CAMPAIGNS

HEADERS = {
 'surveys.csv':'campaign_code campaign_version invited_users shown_users opened_users snoozed_users dismissed_users completed_users completion_ratio rewarded_users premium_days_granted eligibility_verified_visit_gap_users eligibility_activity_gap_proxy_users data_status'.split(),
 'survey_answers.csv':'campaign_code campaign_version question_code answer_code answer_label response_count response_ratio data_status'.split(),
 'survey_outcomes.csv':'campaign_code campaign_version payer_segment completed_users eligible_for_d7 active_within_7d paid_within_7d first_paid_within_7d repeat_paid_within_7d eligible_for_d14 active_within_14d paid_within_14d first_paid_within_14d repeat_paid_within_14d pending_observation pending_d7 pending_d14 unknown_payment_time_users data_status'.split()
}

def ratio(n,d): return round(n/d,6) if d else None

def tables(f,start,end,share=False):
    from app.analytics.report import core_events
    as_of=f['as_of']; core=core_events(f)
    invitations=[r for r in f.get('survey_invitations',[]) if aware(r['created_at']) < as_of]
    responses=[r for r in f.get('survey_responses',[]) if aware(r['created_at']) < as_of]
    rewards=[r for r in f.get('survey_rewards',[]) if aware(r['granted_at']) < as_of]
    result={name:[] for name in HEADERS}
    for code,c in CAMPAIGNS.items():
        inv=[r for r in invitations if r['campaign_code']==code and start <= aware(r['created_at']) < end]
        ids={r['id'] for r in inv}
        done=[r for r in responses if r['campaign_code']==code and start<=aware(r['created_at'])<end]
        gift=[r for r in rewards if r['invitation_id'] in ids]
        shown=sum(r['first_shown_at'] is not None and aware(r['first_shown_at'])<as_of for r in inv)
        completed=sum(r['completed_at'] is not None and aware(r['completed_at'])<as_of for r in inv)
        result['surveys.csv'].append(dict(campaign_code=code,campaign_version=c['version'],
            invited_users=len(inv), shown_users=shown, opened_users=sum(r['opened_at'] is not None and aware(r['opened_at'])<as_of for r in inv),
            snoozed_users=sum(r['snooze_count']>0 for r in inv), dismissed_users=sum(r['dismissed_at'] is not None and aware(r['dismissed_at'])<as_of for r in inv),
            completed_users=completed,completion_ratio=ratio(completed,shown),rewarded_users=len(gift),
            premium_days_granted=sum(r['reward_days'] for r in gift),
            eligibility_verified_visit_gap_users=sum(r['eligibility_basis']=='verified_visit_gap' for r in inv),
            eligibility_activity_gap_proxy_users=sum(r['eligibility_basis']=='activity_gap_proxy' for r in inv),data_status='observed'))
        for q in c['questions']:
            known=[r for r in done if r['answers'].get(q['code']) in {a['code'] for a in q['choices']}]
            for a in q['choices']:
                n=sum(r['answers'].get(q['code'])==a['code'] for r in known)
                result['survey_answers.csv'].append(dict(campaign_code=code,campaign_version=c['version'],question_code=q['code'],
                    answer_code=a['code'],answer_label=a['label'],response_count=n,response_ratio=ratio(n,len(known)),data_status='observed'))
        payment_rows=[p for p in f['payments'] if p['status']=='succeeded' and p['provider_test'] is not True]
        def segment(r):
            uid=r['user_id']; at=aware(r['created_at'])
            if any(p['user_id']==uid and p['paid_at'] is None for p in payment_rows): return 'unknown_payment_time'
            return 'paid_before' if any(p['user_id']==uid and aware(p['paid_at'])<at for p in payment_rows) else 'never_paid_before'
        for seg in ('all','paid_before','never_paid_before','unknown_payment_time'):
            members=[r for r in done if seg=='all' or segment(r)==seg]
            row={'campaign_code':code,'campaign_version':c['version'],'payer_segment':seg,'completed_users':len(members),
                'unknown_payment_time_users':sum(segment(r)=='unknown_payment_time' for r in members),'data_status':'observed'}
            for days in (7,14):
                mature=[r for r in members if aware(r['created_at'])+timedelta(days=days)<=as_of]
                row[f'eligible_for_d{days}']=len(mature)
                row[f'pending_d{days}']=len(members)-len(mature)
                active=paid=first=repeat=0
                for r in mature:
                    at=aware(r['created_at']); until=at+timedelta(days=days); uid=r['user_id']
                    active+=int(any(u==uid and at<t<until for u,t,_ in core))
                    payments=sorted(aware(p['paid_at']) for p in payment_rows if p['user_id']==uid and p['paid_at'] is not None and aware(p['paid_at'])<as_of)
                    after=[t for t in payments if at<t<until]
                    paid+=bool(after)
                    if segment(r)!='unknown_payment_time':
                        first+=bool(after and payments[0] in after)
                        repeat+=bool(after and any(i>0 and t in after for i,t in enumerate(payments)))
                row[f'active_within_{days}d']=active if mature else None
                row[f'paid_within_{days}d']=paid if mature else None
                row[f'first_paid_within_{days}d']=first if mature else None
                row[f'repeat_paid_within_{days}d']=repeat if mature else None
            row['pending_observation']=row['pending_d14']
            result['survey_outcomes.csv'].append(row)
    if share and any(0<v<5 for data in result.values() for r in data for k,v in r.items()
               if isinstance(v,int) and k!='campaign_version'):
        for data in result.values():
            for r in data:
                for k,v in list(r.items()):
                    if isinstance(v,(int,float)) and k!='campaign_version': r[k]=None
                r['data_status']='suppressed_small_groups'
    reliable=f.get('collection',{}).get('survey_invited')
    for data in result.values():
        for r in data:
            if r['data_status']=='suppressed_small_groups': continue
            observed=any(i['campaign_code']==r['campaign_code'] for i in invitations)
            if not observed and (not reliable or end<=reliable):
                r['data_status']='historically_unavailable'
                for k,v in list(r.items()):
                    if isinstance(v,(int,float)) and k!='campaign_version': r[k]=None
            elif reliable and start<reliable:
                r['data_status']='partial_history'
            if r.get('payer_segment')=='unknown_payment_time':
                for days in (7,14):
                    r[f'first_paid_within_{days}d']=r[f'repeat_paid_within_{days}d']=None
    return result
