"""Compatibility adapters for the existing cards; shared filtered snapshot reader."""
from collections import defaultdict
from datetime import timedelta
from app.analytics.events import aware
from app.analytics.report import core_events, in_window


def overview(f):
    now = f['as_of']; today = now.replace(hour=0, minute=0, second=0, microsecond=0)
    users = f['users']
    payments = [p for p in f['payments'] if p['status'] == 'succeeded' and p['provider_test'] is not True]
    return {'total_users': len(users), 'verified_users': sum(u['is_verified'] for u in users),
        'premium_active': sum(u['is_premium'] and (u['premium_until'] is None or aware(u['premium_until']) > now) for u in users),
        'signups_today': sum(in_window(u['created_at'], today, now) for u in users),
        'signups_7d': sum(in_window(u['created_at'], now - timedelta(days=7), now) for u in users),
        'signups_30d': sum(in_window(u['created_at'], now - timedelta(days=30), now) for u in users),
        'dau': sum(in_window(u['last_active_at'], today, now) for u in users),
        'wau': sum(in_window(u['last_active_at'], now - timedelta(days=7), now) for u in users),
        'mau': sum(in_window(u['last_active_at'], now - timedelta(days=30), now) for u in users),
        'revenue_total_rub': sum(p['amount'] for p in payments),
        'revenue_30d_rub': sum(p['amount'] for p in payments if in_window(p['paid_at'], now - timedelta(days=30), now))}


def registrations(f, days):
    start = (f['as_of'] - timedelta(days=days - 1)).replace(hour=0, minute=0, second=0, microsecond=0)
    counts, sources = defaultdict(int), defaultdict(int)
    from app.analytics.report import campaign
    for u in f['users']:
        if in_window(u['created_at'], start, f['as_of']):
            counts[aware(u['created_at']).date().isoformat()] += 1
            sources[campaign(u)[0]] += 1
    return {'series': [{'date': (start + timedelta(days=n)).date().isoformat(),
                        'count': counts[(start + timedelta(days=n)).date().isoformat()]} for n in range(days)],
            'by_source': [{'utm_source': k, 'count': v} for k, v in sorted(sources.items())]}


def usage(f, days):
    start = (f['as_of'] - timedelta(days=days - 1)).replace(hour=0, minute=0, second=0, microsecond=0)
    counts, users = defaultdict(lambda: defaultdict(int)), defaultdict(set)
    for r in f['usage']:
        if in_window(r['created_at'], start, f['as_of']):
            day = aware(r['created_at']).date().isoformat()
            counts[day][r['action']] += 1; users[day].add(r['user_id'])
    return {'series': [dict(date=(d := (start + timedelta(days=n)).date().isoformat()),
        chat=counts[d]['chat'], plan=counts[d]['plan'], unique_users=len(users[d])) for n in range(days)]}


def funnel(f):
    steps = [('registered', len(f['users'])), ('verified', sum(u['is_verified'] for u in f['users'])),
        ('onboarded', sum(bool(u['onboarding_completed']) for u in f['users'])),
        ('logged_activity', len({r['user_id'] for r in f['activities']})),
        ('sent_ai_message', len({uid for uid, _, kind in core_events(f) if kind == 'coach_message_sent'})),
        ('paid', len({p['user_id'] for p in f['payments'] if p['status'] == 'succeeded' and p['provider_test'] is not True}))]
    base = len(f['users'])
    return {'steps': [{'step': key, 'count': n, 'pct_of_registered': round(100 * n / base, 1) if base else None} for key, n in steps]}


def retention(f, weeks):
    cohorts = defaultdict(list)
    events = defaultdict(list)
    for uid, at, _ in core_events(f):
        events[uid].append(at)
    for u in f['users']:
        at = aware(u['created_at'])
        if at:
            monday = (at - timedelta(days=at.weekday())).replace(hour=0, minute=0, second=0, microsecond=0)
            cohorts[monday].append(u['id'])
    result = []
    for start, ids in sorted(cohorts.items())[-weeks:]:
        values = []
        for n in range(5):
            lo, hi = start + timedelta(weeks=n), start + timedelta(weeks=n + 1)
            values.append(None if hi > f['as_of'] else round(100 * sum(any(lo <= at < hi for at in events[uid]) for uid in ids) / len(ids), 1))
        result.append({'cohort_week': start.date().isoformat(), 'size': len(ids), 'retention': values})
    return {'cohorts': result}
