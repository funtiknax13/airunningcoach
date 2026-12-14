"""P0.1: aggregate observed behavior. No identity or free text leaves this module."""
from collections import Counter, defaultdict
from datetime import timedelta
from math import ceil
from statistics import mean, median

from app.analytics.events import aware

USAGE_BUCKETS = ((0, 0, '0'), (1, 1, '1'), (2, 3, '2-3'), (4, 10, '4-10'),
                (11, 25, '11-25'), (26, 50, '26-50'), (51, 100, '51-100'), (101, None, '101+'))
INACTIVITY_BUCKETS = ((0, 0, 'today'), (1, 3, '1-3_days'), (4, 7, '4-7_days'),
    (8, 14, '8-14_days'), (15, 30, '15-30_days'), (31, 60, '31-60_days'),
    (61, 90, '61-90_days'), (91, None, 'over_90_days'))
BASIS = 'observed_saves_real_messages_and_p0_plan_applied_lower_bound'


def bucket(value, intervals):
    return next(label for lo, hi, label in intervals if value >= lo and (hi is None or value <= hi))


def fraction(n, d):
    return round(n / d, 6) if d else None


def average(values, fn):
    return round(float(fn(values)), 6) if values else None


def tables(f, core, start, end, share=False):
    as_of = f['as_of']
    users = {u['id']: u for u in f['users'] if u['created_at'] is None or aware(u['created_at']) < as_of}
    paid = Counter()
    for p in f['payments']:
        if (p['user_id'] in users and p['status'] == 'succeeded' and p['provider_test'] is not True
                and (p['paid_at'] is None or aware(p['paid_at']) < as_of)):
            paid[p['user_id']] += 1
    recent7, recent30, latest = set(), set(), {}
    for uid, at, kind in core:
        if uid not in users:
            continue
        latest[uid] = max(latest.get(uid, at), at)
        if as_of - timedelta(hours=168) <= at < as_of:
            recent7.add(uid)
        if as_of - timedelta(hours=720) <= at < as_of:
            recent30.add(uid)

    # A missing save time cannot be assigned to an arbitrary day or period.
    missing = defaultdict(set)
    undated = {'activities': Counter(), 'messages': Counter()}
    for name in ('activities', 'messages'):
        for r in f[name]:
            if name == 'messages' and (r['role'] != 'user' or r['context_type'] in {'auto_analysis', 'workout_check'}):
                continue
            if r['user_id'] in users and r['created_at'] is None:
                missing[name].add(r['user_id'])
                undated[name][r['user_id']] += 1

    usage, engagement = [], []
    for scope in ('selected_period', 'all_history'):
        # Don't assign accounts born later to an earlier selected period's zero bucket.
        population = {uid for uid, u in users.items() if scope == 'all_history' or
                      (u['created_at'] is not None and aware(u['created_at']) < end)}
        counts = {name: Counter() for name in ('activities', 'messages', 'actions')}
        days = defaultdict(set)
        for uid, at, kind in core:
            if uid not in population or (scope == 'selected_period' and not start <= at < end):
                continue
            counts['actions'][uid] += 1
            days[uid].add(at.date())
            if kind == 'activity_saved': counts['activities'][uid] += 1
            if kind == 'coach_message_sent': counts['messages'][uid] += 1
        if scope == 'all_history':
            for name in undated:
                counts[name].update(undated[name])
        values = {'saved_activities': counts['activities'], 'real_user_messages': counts['messages'],
                  'active_days': Counter({uid: len(value) for uid, value in days.items()})}
        unavailable = {
            'saved_activities': (missing['activities'] & population) if scope == 'selected_period' else set(),
            'real_user_messages': (missing['messages'] & population) if scope == 'selected_period' else set(),
            'active_days': (missing['activities'] | missing['messages']) & population,
        }
        for metric, metric_values in values.items():
            observable = population - unavailable[metric]
            groups = {label: set() for _, _, label in USAGE_BUCKETS}
            for uid in observable: groups[bucket(metric_values[uid], USAGE_BUCKETS)].add(uid)
            for label, members in groups.items():
                usage.append({'scope': scope, 'metric': metric, 'bucket': label,
                    'users_total': len(population), 'observable_users': len(observable),
                    'unavailable_users': len(unavailable[metric]), 'users': len(members),
                    'users_ratio': fraction(len(members), len(observable)),
                    'ever_paid_users': sum(paid[uid] > 0 for uid in members),
                    'never_paid_users': sum(paid[uid] == 0 for uid in members),
                    'repeat_paid_users': sum(paid[uid] >= 2 for uid in members),
                    'active_last_7d_users': len(members & recent7),
                    'active_last_30d_users': len(members & recent30), 'basis': BASIS, 'data_status': 'observed'})
        for segment in ('all', 'ever_paid', 'never_paid'):
            members = {uid for uid in population if segment == 'all' or
                (paid[uid] > 0 if segment == 'ever_paid' else paid[uid] == 0)}
            known_days = members - unavailable['active_days']
            active = {uid for uid in members if days[uid]}
            day_values = [len(days[uid]) for uid in known_days]
            activity_values = [counts['activities'][uid] for uid in members - unavailable['saved_activities']]
            message_values = [counts['messages'][uid] for uid in members - unavailable['real_user_messages']]
            action_counts = sorted((counts['actions'][uid] for uid in active), reverse=True)
            top_n = ceil(len(action_counts) * .1)
            total_actions, top_actions = sum(action_counts), sum(action_counts[:top_n])
            engagement.append({'scope': scope, 'segment': segment, 'users_total': len(members),
                'active_users': len(active), 'no_observed_activity_users': len(members - active),
                'active_1_day_users': sum(len(days[uid]) == 1 for uid in members),
                'active_2_3_days_users': sum(2 <= len(days[uid]) <= 3 for uid in members),
                'active_4_7_days_users': sum(4 <= len(days[uid]) <= 7 for uid in members),
                'active_8_14_days_users': sum(8 <= len(days[uid]) <= 14 for uid in members),
                'active_15plus_days_users': sum(len(days[uid]) >= 15 for uid in members),
                'days_observable_users': len(known_days), 'days_unavailable_users': len(members - known_days),
                'mean_active_days': average(day_values, mean), 'median_active_days': average(day_values, median),
                'mean_active_days_among_active': average([len(days[uid]) for uid in known_days & active], mean),
                'median_active_days_among_active': average([len(days[uid]) for uid in known_days & active], median),
                'activities_observable_users': len(activity_values),
                'activities_unavailable_users': len(members & unavailable['saved_activities']),
                'median_saved_activities': average(activity_values, median),
                'messages_observable_users': len(message_values),
                'messages_unavailable_users': len(members & unavailable['real_user_messages']),
                'median_real_user_messages': average(message_values, median),
                'concentration_top_percent': 10, 'top_users_count': top_n,
                'top_action_count': top_actions, 'total_action_count': total_actions,
                'top_action_share': fraction(top_actions, total_actions), 'basis': BASIS, 'data_status': 'observed'})

    inactivity = []
    labels = [v[2] for v in INACTIVITY_BUCKETS] + ['no_observed_activity']
    groups = {label: set() for label in labels}
    for uid in users:
        label = bucket((as_of.date() - latest[uid].date()).days, INACTIVITY_BUCKETS) if uid in latest else 'no_observed_activity'
        groups[label].add(uid)
    for label, members in groups.items():
        inactivity.append({'scope': 'as_of', 'bucket': label, 'users_total': len(users),
            'users': len(members), 'users_ratio': fraction(len(members), len(users)),
            'ever_paid_users': sum(paid[uid] > 0 for uid in members),
            'never_paid_users': sum(paid[uid] == 0 for uid in members),
            'repeat_paid_users': sum(paid[uid] >= 2 for uid in members),
            'users_missing_activity_time': len(members & (missing['activities'] | missing['messages'])),
            'basis': BASIS, 'data_status': 'observed'})
    result = {'usage_distribution.csv': usage, 'engagement.csv': engagement, 'inactivity.csv': inactivity}
    if share:
        # Complementary suppression avoids deriving one small group by subtraction.
        for name, data in result.items():
            sizes = [value for row in data for key, value in row.items()
                     if (key == 'users' or key.endswith('_users') or key.endswith('_count') or key == 'users_total')
                     and isinstance(value, int)]
            if any(0 < n < 5 for n in sizes):
                for row in data:
                    for key, value in list(row.items()):
                        if isinstance(value, (int, float)) and not isinstance(value, bool): row[key] = None
                    row['data_status'] = 'suppressed_small_groups'
    return result
