"""One read-only snapshot and one set of definitions for HTTP, CLI and ZIP."""
from collections import defaultdict
from datetime import datetime, date, time, timedelta, timezone

from sqlalchemy import select, text
from sqlalchemy.orm import Session

from app.models import (User, Payment, Activity, ChatMessage, ApiUsage, Workout,
    AnalyticsEvent, AnalyticsSession, AnalyticsCollection, AnalyticsLoss,
    SurveyInvitation, SurveyResponse, SurveyReward)
from app.analytics.events import aware, attribution, UTM

SCHEMA_VERSION = '1.2.0'


def rows(db, model, names):
    # Explicit projection: no passwords, addresses, tokens, GPS or message content.
    return [dict(row) for row in db.execute(select(*(getattr(model, n) for n in names))).mappings()]


def capture(bind, include_excluded=False):
    with bind.connect() as connection:
        if bind.dialect.name == 'postgresql':
            connection = connection.execution_options(isolation_level='REPEATABLE READ')
        with connection.begin():
            if bind.dialect.name == 'postgresql':
                connection.exec_driver_sql('SET TRANSACTION READ ONLY')
            as_of = aware(connection.execute(select(__import__('sqlalchemy').func.current_timestamp())).scalar())
            if bind.dialect.name == 'sqlite':
                as_of = datetime.now(timezone.utc)  # SQLite CURRENT_TIMESTAMP has only second precision.
            db = Session(bind=connection)
            users = rows(db, User, ('id', 'created_at', 'is_verified', 'onboarding_completed',
                'is_admin', 'analytics_excluded', 'is_premium', 'premium_until', 'last_active_at',
                'utm_source', 'utm_medium', 'utm_campaign', 'utm_content', 'attribution_status'))
            excluded = {u['id'] for u in users if u['is_admin'] or u['analytics_excluded']}
            users = [u for u in users if include_excluded or u['id'] not in excluded]
            ids = {u['id'] for u in users}
            specs = {
                'payments': (Payment, ('id', 'user_id', 'plan', 'amount', 'status', 'created_at', 'paid_at',
                    'verified_amount_kopecks', 'verified_currency', 'provider_test', 'verification_category', 'amount_origin')),
                'activities': (Activity, ('id', 'user_id', 'created_at')),
                'messages': (ChatMessage, ('id', 'user_id', 'created_at', 'role', 'context_type')),
                'usage': (ApiUsage, ('id', 'user_id', 'created_at', 'action')),
                'workouts': (Workout, ('user_id',)),
                'survey_invitations': (SurveyInvitation, ('id','user_id','campaign_code','campaign_version','created_at',
                    'first_shown_at','last_shown_at','opened_at','snooze_count','dismissed_at','completed_at','eligibility_basis')),
                'survey_responses': (SurveyResponse, ('invitation_id','user_id','campaign_code','campaign_version','answers','created_at')),
                'survey_rewards': (SurveyReward, ('invitation_id','user_id','campaign_code','reward_days','granted_at')),
                'events': (AnalyticsEvent, ('user_id', 'business_key', 'event_name', 'occurred_at', 'session_key', 'attributes')),
                'sessions': (AnalyticsSession, ('session_key', 'user_id', 'created_at', 'attributes')),
            }
            facts = {'users': users, 'as_of': as_of, 'excluded_accounts': len(excluded),
                'included_accounts': len(users), 'include_excluded': include_excluded}
            for name, (model, fields) in specs.items():
                data = rows(db, model, fields)
                facts[name] = [r for r in data if r.get('user_id') in ids or
                    (name in {'sessions', 'events'} and r.get('user_id') is None)]
            facts['collection'] = {r.event_name: aware(r.reliable_from) for r in db.query(AnalyticsCollection).all()}
            facts['losses'] = rows(db, AnalyticsLoss, ('event_name', 'day', 'count'))
            db.close()
            return facts


def in_window(value, start, end):
    return value is not None and start <= aware(value) < end


def ratio(n, d):
    return round(n / d, 6) if d else None


def campaign(user):
    attrs = attribution(user)
    return tuple(attrs.get(k, 'unknown') for k in UTM)


def payment_category(p):
    if p['provider_test'] is True:
        return 'provider_test'
    value = p['verification_category'] or 'legacy_unverified'
    return value if value in {'legacy_unverified', 'provider_confirmed', 'provider_test',
        'provider_test_unknown', 'amount_mismatch'} else 'unknown'


def money(p):
    return (p['verified_amount_kopecks'] if p['verified_amount_kopecks'] is not None else p['amount'] * 100)


def confirmed_money(p):
    return (p['status'] == 'succeeded' and p['provider_test'] is False
        and p['verified_currency'] == 'RUB' and p['verified_amount_kopecks'] is not None)


def core_events(f):
    result = {}
    for row in f['activities']:
        result[f"activity:{row['id']}"] = (row['user_id'], aware(row['created_at']), 'activity_saved')
    for row in f['messages']:
        if row['role'] == 'user' and row['context_type'] not in {'auto_analysis', 'workout_check'}:
            result[f"message:{row['id']}"] = (row['user_id'], aware(row['created_at']), 'coach_message_sent')
    for row in f['events']:
        if row['user_id'] and row['event_name'] in {'activity_saved', 'coach_message_sent', 'plan_applied'}:
            result.setdefault(row['business_key'], (row['user_id'], aware(row['occurred_at']), row['event_name']))
    users = {u['id']: aware(u['created_at']) for u in f['users']}
    return [r for r in result.values() if r[1] and r[1] < f['as_of']
            and r[0] in users and (users[r[0]] is None or r[1] >= users[r[0]])]


def totals(f, start, end):
    users = [u for u in f['users'] if in_window(u['created_at'], start, end)]
    payments = [p for p in f['payments'] if p['status'] == 'succeeded' and p['provider_test'] is not True
                and in_window(p['paid_at'], start, end)]
    core = [r for r in core_events(f) if in_window(r[1], start, end)]
    return {'registrations': len(users), 'meaningful_active_users': len({r[0] for r in core}),
        'payers': len({p['user_id'] for p in payments}), 'successful_payments': len(payments),
        'gross_confirmed_kopecks': sum(money(p) for p in payments if confirmed_money(p)),
        'gross_unverified_kopecks': sum(money(p) for p in payments if not confirmed_money(p)
            and (p['verified_currency'] or 'RUB') == 'RUB'),
        'activity_saved': sum(r[2] == 'activity_saved' for r in core),
        'plan_applied': (sum(r[2] == 'plan_applied' for r in core)
            if f['collection'].get('plan_applied') and end > f['collection']['plan_applied'] else None),
        'coach_message_sent': sum(r[2] == 'coach_message_sent' for r in core)}


def build(f, from_date=None, to_date=None, share=False):
    if (from_date is None) != (to_date is None):
        raise ValueError('Provide both range boundaries or neither for all history')
    as_of = f['as_of']
    dated = [aware(u['created_at']) for u in f['users'] if u['created_at']]
    dated += [aware(r['created_at']) for r in f['activities'] if r['created_at']]
    dated += [aware(r['paid_at'] or r['created_at']) for r in f['payments'] if r['paid_at'] or r['created_at']]
    dated += [aware(r['created_at']) for r in f['messages'] if r['created_at']]
    dated += [aware(r['occurred_at']) for r in f['events'] if r['occurred_at']]
    for name,field in (('survey_invitations','created_at'),('survey_responses','created_at'),('survey_rewards','granted_at')):
        dated += [aware(r[field]) for r in f.get(name,[]) if r[field]]
    dated = [value for value in dated if value < as_of]
    start_day = date.fromisoformat(from_date) if from_date else min(dated, default=as_of).date()
    end_day = date.fromisoformat(to_date) if to_date else as_of.date() + timedelta(days=1)
    if end_day <= start_day or (end_day - start_day).days > 3660:
        raise ValueError('Period must be positive and no longer than 3660 days')
    start = datetime.combine(start_day, time.min, timezone.utc)
    requested_end = datetime.combine(end_day, time.min, timezone.utc)
    end = min(requested_end, as_of)
    if end < start:
        raise ValueError('Period begins after the snapshot')
    users = {u['id']: u for u in f['users']}
    cohort = [u for u in users.values() if in_window(u['created_at'], start, end)]
    current = totals(f, start, end)
    previous_start = start - (requested_end - start)
    previous_end = min(start, previous_start + (end - start))
    previous = totals(f, previous_start, previous_end)
    previous_available = any(at < previous_end for at in dated)
    if not previous_available:
        previous = {key: None for key in previous}
    core = core_events(f)
    first_value, first_paid = {}, {}
    for uid, at, kind in core:
        if kind in {'activity_saved', 'plan_applied'}:
            first_value[uid] = min(first_value.get(uid, at), at)
    for p in f['payments']:
        at = aware(p['paid_at'])
        if p['status'] == 'succeeded' and p['provider_test'] is not True and at and at < as_of:
            first_paid[p['user_id']] = min(first_paid.get(p['user_id'], at), at)
    collection = f['collection']
    activation_start = max((collection[k] for k in ('activity_saved', 'plan_applied') if k in collection), default=None)
    activation_known = all(k in collection for k in ('activity_saved', 'plan_applied'))

    daily = []
    day = start_day
    while day < end_day and datetime.combine(day, time.min, timezone.utc) < as_of:
        lo = datetime.combine(day, time.min, timezone.utc)
        hi = min(lo + timedelta(days=1), end)
        t = totals(f, lo, hi)
        verify_start = max((collection[k] for k in ('email_verified', 'google_verified') if k in collection), default=None)
        available = verify_start is not None and all(k in collection for k in ('email_verified', 'google_verified')) and hi > verify_start
        confirmations = {e['user_id'] for e in f['events'] if e['event_name'] in {'email_verified', 'google_verified'}
                         and e['user_id'] in users and in_window(e['occurred_at'], lo, hi)}
        daily.append({'day_utc': day.isoformat(), 'registrations': t['registrations'],
            'confirmations': len(confirmations) if available else None,
            'confirmation_coverage': 'unavailable' if not available else 'partial' if lo < verify_start else 'available',
            'meaningful_active_users_proxy': t['meaningful_active_users'], 'payers': t['payers'],
            'successful_payments': t['successful_payments'], 'gross_confirmed_kopecks': t['gross_confirmed_kopecks'],
            'gross_unverified_kopecks': t['gross_unverified_kopecks'], 'currency': 'RUB',
            'incomplete_day': hi < lo + timedelta(days=1)})
        day += timedelta(days=1)

    groups = defaultdict(list)
    for u in cohort:
        day = aware(u['created_at']).date()
        cohort_week = day - timedelta(days=day.weekday())
        key = ('all', *('all',) * 4) if share else (cohort_week.isoformat(), *campaign(u))
        groups[key].append(u)
    campaigns = []
    for key, members in sorted(groups.items()):
        mature7, pending7, unknown7, valuable, mature30, pending30, paid30 = 0, 0, 0, 0, 0, 0, 0
        for u in members:
            birth = aware(u['created_at'])
            if not activation_known or birth < activation_start:
                unknown7 += 1
            elif birth + timedelta(days=7) > as_of:
                pending7 += 1
            else:
                mature7 += 1
                valuable += int(birth <= first_value.get(u['id'], as_of) < birth + timedelta(days=7))
            if birth + timedelta(days=30) > as_of:
                pending30 += 1
            else:
                mature30 += 1
                paid30 += int(birth <= first_paid.get(u['id'], as_of) < birth + timedelta(days=30))
        campaigns.append(dict(zip(('cohort_week_utc', *UTM), key), registrations=len(members),
            verified_now=sum(bool(u['is_verified']) for u in members), activation_mature=mature7,
            activation_pending=pending7, activation_unavailable=unknown7, first_value_d7=valuable,
            first_value_d7_ratio=ratio(valuable, mature7), payment_mature=mature30, payment_pending=pending30,
            first_paid_d30=paid30, first_paid_d30_ratio=ratio(paid30, mature30)))

    traffic_groups = defaultdict(lambda: {'landed': set(), 'started': set(), 'linked': set(), 'claimed': set(), 'lost': set()})
    sessions = {s['session_key']: s for s in f['sessions']}
    for e in f['events']:
        if e['event_name'] not in {'campaign_landing', 'registration_started'} or not in_window(e['occurred_at'], start, end):
            continue
        session = sessions.get(e['session_key'])
        if not session:
            continue
        key = ('all', *('all',) * 4) if share else (aware(session['created_at']).date().isoformat(), *campaign(session['attributes']))
        group = traffic_groups[key]
        group['landed' if e['event_name'] == 'campaign_landing' else 'started'].add(e['session_key'])
        if session['user_id'] in users:
            group['linked'].add(e['session_key'])
    for e in f['events']:
        if e['event_name'] != 'registered' or e['user_id'] not in users or not in_window(e['occurred_at'], start, end):
            continue
        if not e['attributes'].get('session_claimed'):
            continue
        u = users[e['user_id']]
        key = ('all', *('all',) * 4) if share else (aware(e['occurred_at']).date().isoformat(), *campaign(u))
        group = traffic_groups[key]
        group['claimed'].add(e['user_id'])
        if e['session_key'] not in sessions or sessions[e['session_key']]['user_id'] != e['user_id']:
            group['lost'].add(e['user_id'])
    traffic = []
    for key, group in sorted(traffic_groups.items()):
        traffic.append(dict(zip(('day_utc', *UTM), key), tagged_sessions=len(group['landed']),
            registration_started_sessions=len(group['started']), linked_sessions=len(group['linked']),
            claimed_registration_accounts=len(group['claimed']), unlinked_claimed_accounts=len(group['lost']),
            linkage_loss_ratio=ratio(len(group['lost']), len(group['claimed']))))

    payment_groups = defaultdict(list)
    for p in f['payments']:
        at = p['paid_at'] if p['status'] == 'succeeded' else p['created_at']
        if not in_window(at, start, end):
            continue
        key = ('all', 'all', 'all', 'all', p['verified_currency'] or 'RUB', 'coarsened') if share else (
            aware(at).date().isoformat(), p['plan'] if p['plan'] in {'month', 'quarter', 'year'} else 'unknown',
            'canceled' if p['status'] in {'canceled', 'cancelled'} else p['status'] if p['status'] in {'pending', 'succeeded'} else 'unknown',
            payment_category(p), p['verified_currency'] or 'RUB',
            p['amount_origin'] if p['amount_origin'] in {'provider', 'local_tariff', 'legacy_local_tariff'} else 'legacy_local_tariff')
        payment_groups[key].append(p)
    payments = []
    for key, members in sorted(payment_groups.items()):
        payments.append(dict(zip(('day_utc', 'plan', 'status', 'verification_category', 'currency', 'amount_origin'), key),
            payment_count=len(members), unique_payment_count=len({p['id'] for p in members}),
            accounts=len({p['user_id'] for p in members}),
            payers=len({p['user_id'] for p in members if p['status'] == 'succeeded' and p['provider_test'] is not True}),
            recorded_amount_kopecks=sum(money(p) for p in members),
            gross_confirmed_kopecks=sum(money(p) for p in members if confirmed_money(p))))

    quality = []
    def issue(check, count, impact, fix, scope='snapshot_all_time'):
        quality.append({'check': check, 'period_from': start_day.isoformat(), 'to_exclusive': end_day.isoformat(),
                        'scope': scope, 'affected_records': count, 'impact': impact, 'available_fix': fix})
    issue('excluded_accounts', f['excluded_accounts'], 'excluded_by_default', 'explicit_admin_or_test_flag_only')
    issue('unknown_attribution', sum(campaign(u)[0] == 'unknown' for u in cohort), 'channel_unavailable', 'future_consent_and_tagged_links')
    issue('registrations_no_consent', sum(u['attribution_status'] == 'no_consent' for u in cohort), 'session_and_source_unavailable', 'respect_browser_choice', 'registration_cohort')
    issue('registrations_storage_unavailable', sum(u['attribution_status'] == 'storage_unavailable' for u in cohort), 'session_and_source_unavailable', 'no_fingerprinting', 'registration_cohort')
    issue('registrations_native_unknown', sum(u['attribution_status'] == 'native_unknown' for u in cohort), 'native_attribution_unavailable', 'explicit_consented_campaign_link', 'registration_cohort')
    issue('legacy_attribution_without_touch_time', sum(u['attribution_status'] is None and campaign(u)[0] != 'unknown' for u in cohort), 'legacy_source_not_proven_30_day_first_touch', 'do_not_invent_historical_touch_time', 'registration_cohort')
    issue('legacy_unverified_success', sum(p['status'] == 'succeeded' and not confirmed_money(p) and p['provider_test'] is not True for p in f['payments']), 'not_confirmed_revenue', 'authenticated_provider_reconciliation_separate_task')
    issue('succeeded_missing_paid_at', sum(p['status'] == 'succeeded' and p['paid_at'] is None for p in f['payments']), 'excluded_from_dated_money', 'provider_evidence_required')
    issue('provider_test_payments', sum(p['provider_test'] is True for p in f['payments']), 'excluded_from_real_revenue', 'no_guessing_for_legacy')
    issue('unknown_payment_status', sum(p['status'] not in {'pending', 'succeeded', 'canceled', 'cancelled'} for p in f['payments']), 'status_unknown', 'provider_evidence_required')
    issue('payment_amount_mismatch', sum(p['verification_category'] == 'amount_mismatch' for p in f['payments']), 'provider_amount_differs_from_local_tariff', 'inspect_authenticated_provider_snapshot')
    issue('missing_signup_time', sum(u['created_at'] is None for u in f['users']), 'cohort_unavailable', 'no_invented_signup_date')
    issue('unknown_provider_test_status', sum(p['provider_test'] is None for p in f['payments']), 'test_vs_live_unknown', 'future_provider_observation')
    issue('anonymous_session_account_unknown', sum(s['user_id'] is None for s in f['sessions']), 'cannot_exclude_unknown_admin_browser', 'authenticated_or_registration_link')
    issue('recorded_telemetry_losses', sum(r['count'] for r in f['losses'] if start_day.isoformat() <= r['day'] < end_day.isoformat()), 'new_events_may_be_incomplete', 'inspect_event_lost_logs_without_personal_data')
    issue('ai_cost_unavailable', None, 'quota_is_not_cost', 'P1_request_ledger_not_implemented_in_P0')
    issue('historical_plan_applied_unavailable', sum(u['created_at'] is None or aware(u['created_at']) < activation_start for u in cohort) if activation_start else len(cohort), 'old_activation_not_zero', 'no_reconstruction_from_planned_date')
    tables = {'daily.csv': daily, 'campaigns.csv': campaigns, 'traffic.csv': traffic,
              'payments.csv': payments, 'quality.csv': quality}
    if share:
        # Coarsen periods/channels BEFORE distinct counting; don't sum daily uniques.
        tables['daily.csv'] = [{'day_utc': 'all', 'registrations': current['registrations'],
            'meaningful_active_users_proxy': current['meaningful_active_users'], 'payers': current['payers'],
            'successful_payments': current['successful_payments'], 'gross_confirmed_kopecks': current['gross_confirmed_kopecks'],
            'gross_unverified_kopecks': current['gross_unverified_kopecks'], 'confirmation_coverage': 'coarsened',
            'confirmations': None, 'currency': 'RUB', 'incomplete_day': end < requested_end}]
        for name, data in tables.items():
            for row in data:
                population = row.get('registrations', row.get('tagged_sessions', row.get('accounts', len(cohort))))
                if population < 5:
                    for key, value in list(row.items()):
                        if isinstance(value, (int, float)) and not isinstance(value, bool):
                            row[key] = None
        if len(cohort) < 5:
            current = {key: None for key in current}
            previous = {key: None for key in previous}
    from app.analytics.behavior import tables as behavior_tables
    tables.update(behavior_tables(f, core, start, end, share))
    from app.surveys.reporting import tables as survey_tables
    tables.update(survey_tables(f,start,end,share))
    def cohort_sum(key):
        values = [r.get(key) for r in campaigns]
        return sum(values) if all(v is not None for v in values) else None
    metric_status = {
        'first_value_d7': {'cohort_users': len(cohort), 'mature_users': cohort_sum('activation_mature'),
            'pending_users': cohort_sum('activation_pending'), 'historically_unavailable_users': cohort_sum('activation_unavailable')},
        'first_paid_d30': {'cohort_users': len(cohort), 'mature_users': cohort_sum('payment_mature'),
            'pending_users': cohort_sum('payment_pending'), 'unknown_payment_time_users': len({p['user_id'] for p in f['payments']
                if p['status'] == 'succeeded' and p['provider_test'] is not True and p['paid_at'] is None
                and p['user_id'] in {u['id'] for u in cohort}})},
    }
    tagged = {u['id'] for u in cohort if campaign(u)[0] != 'unknown'}
    registered_events = [e for e in f['events'] if e['event_name'] == 'registered' and e['user_id'] in {u['id'] for u in cohort}]
    utm_diagnostics = {'registration_cohort_users': len(cohort), 'tagged_registration_users': len(tagged),
        'unknown_registration_users': len(cohort) - len(tagged),
        'content_present_users': sum(campaign(u)[3] != 'unknown' for u in cohort),
        'known_email_registration_users': len({e['user_id'] for e in registered_events if e['attributes'].get('method') == 'email'}),
        'known_google_registration_users': len({e['user_id'] for e in registered_events if e['attributes'].get('method') == 'google'}),
        'tagged_cohort_plan_applied_users': len({uid for uid, at, kind in core if uid in tagged and start <= at < end and kind == 'plan_applied'}),
        'tagged_cohort_activity_saved_users': len({uid for uid, at, kind in core if uid in tagged and start <= at < end and kind == 'activity_saved'}),
        'basis': 'registration_cohort_and_actions_in_selected_period; historical_methods_unknown'}
    if share:
        for values in metric_status.values():
            for key in values: values[key] = None
        for key in utm_diagnostics:
            if isinstance(utm_diagnostics[key], int): utm_diagnostics[key] = None
    return {'schema_version': SCHEMA_VERSION, 'as_of': as_of.isoformat(), 'timezone': 'UTC',
        'period': {'from': start_day.isoformat(), 'to_exclusive': end_day.isoformat(),
                   'observed_to': end.isoformat(), 'incomplete': end < requested_end,
                   'mode': 'all_time' if from_date is None else 'range',
                   'requested_from': from_date, 'requested_to_exclusive': to_date,
                   'calendar_days': (end_day - start_day).days, 'daily_rows': len(tables['daily.csv'])},
        'previous_period': {'from': previous_start.isoformat(), 'observed_to': previous_end.isoformat()},
        'previous_period_available': previous_available,
        'filters': {'include_excluded': f['include_excluded'], 'excluded_accounts': f['excluded_accounts'],
                    'share_mode': share, 'small_group_threshold': 5 if share else None},
        'collection_started_at': {k: v.isoformat() for k, v in collection.items()},
        'availability': {name: ('unavailable' if name not in collection or end <= collection[name]
            else 'partial' if start < collection[name] else 'available')
            for name in ('registered', 'email_verified', 'google_verified', 'plan_applied', 'campaign_landing', 'registration_started')},
        'totals': current, 'previous_totals': previous, 'tables': tables,
        'metric_data_status': metric_status, 'utm_diagnostics': utm_diagnostics,
        'survey_definition': {'invitation_counts':'invitation cohort by created_at; subsequent states observed as_of',
            'answers_and_outcomes':'completion cohort by response created_at; only fully mature 168/336h outcomes',
            'activity':'same P0.1 meaningful core; surveys and rewards excluded',
            'causality':'post-survey outcomes are observational, not causal; only returning users can answer',
            'comments':'not projected, never included in ZIP'},
        'behavior_definition': {'population': 'eligible_snapshot_accounts; selected_period excludes accounts born after observed_to and unknown birth times',
            'activity': 'observed activity_saved + real coach_message_sent + P0 plan_applied; UTC distinct days; polling and synthetic prompts excluded',
            'payer_segments': 'ever succeeded as_of, including unknown payment time, excluding known provider tests; not payer status at event time',
            'concentration': 'top ceil(10% of observed active accounts), share of observed actions, no identities',
            'inactivity': 'UTC calendar-day difference from as_of, snapshot scope independent from selected period',
            'historical_limit': 'observed lower bounds; deleted pre-P0 data and historical plan applications not reconstructable'},
        'limitations': ['Historical confirmations and plan application unavailable before collection start.',
            'Active users are meaningful-action proxies, not visits; no AI costs in P0.',
            'Legacy payments have unknown test/verification status; only provider-confirmed live RUB is confirmed gross.',
            'Anonymous browsers cannot always be classified as admin/test; no fingerprinting.',
            'Linkage loss uses claimed registration accounts on registration day, not visits as conversion denominator.',
            'Snapshot states are current; database deletion and telemetry loss can reduce history.']}
