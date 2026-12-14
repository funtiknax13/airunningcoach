"""P0.1 regression fixtures contain synthetic facts only; no configured database."""
import csv
import io
import json
import zipfile
from collections import Counter
from datetime import datetime, timedelta, timezone

import pytest

from app.analytics.report import build, core_events
from app.analytics.archive import zip_bytes, HEADERS, DICTIONARY
from app.analytics.behavior import tables, bucket, USAGE_BUCKETS, INACTIVITY_BUCKETS
from app.analytics.summary import summary
from app.analytics import version
from app.core.config import settings
from tests.test_analytics_p0 import client, person, auth

AS_OF = datetime(2026, 12, 15, 12, tzinfo=timezone.utc)
START = AS_OF - timedelta(days=200)


def user(uid, birth=START):
    return dict(id=uid, created_at=birth, is_verified=True, onboarding_completed=True,
        attribution_status='unknown', utm_source=None, utm_medium=None, utm_campaign=None, utm_content=None)


def fixture(n=1):
    return dict(as_of=AS_OF, users=[user(i + 1) for i in range(n)], payments=[], activities=[],
        messages=[], events=[], sessions=[], usage=[], workouts=[], losses=[],
        collection={k: START for k in ('registered', 'email_verified', 'google_verified', 'activity_saved', 'plan_applied')},
        include_excluded=False, excluded_accounts=0, included_accounts=n)


def saved(uid, n, at):
    return dict(id=n, user_id=uid, created_at=at)


def message(uid, n, at, context=None, role='user'):
    return dict(id=n, user_id=uid, created_at=at, role=role, context_type=context)


def payment(uid, n, at=None, **extra):
    return dict(id=n, user_id=uid, status='succeeded', paid_at=at, provider_test=False,
        created_at=START, amount=499, verified_amount_kopecks=49900, verified_currency='RUB',
        verification_category='provider_confirmed', amount_origin='provider', plan='month', **extra)


def event(uid, key, kind, at, **attributes):
    return dict(user_id=uid, business_key=key, event_name=kind, occurred_at=at,
        session_key=None, attributes=attributes)


def row(data, name, **criteria):
    return next(r for r in data[name] if all(r[k] == v for k, v in criteria.items()))


@pytest.mark.parametrize('days', [7, 14, 30, 90])
def test_exact_preset_manifest_daily_and_boundary_events(days):
    f = fixture()
    end = AS_OF.replace(hour=0)
    start = end - timedelta(days=days)
    f['activities'] = [saved(1, i, at) for i, at in enumerate(
        (start - timedelta(microseconds=1), start, end - timedelta(microseconds=1), end), 1)]
    report = build(f, start.date().isoformat(), end.date().isoformat())
    with zipfile.ZipFile(io.BytesIO(zip_bytes(report, 'qa-release'))) as z:
        m = json.loads(z.read('manifest.json'))
        daily = list(csv.DictReader(io.StringIO(z.read('daily.csv').decode())))
        assert m['period']['calendar_days'] == m['period']['daily_rows'] == m['row_counts']['daily.csv'] == len(daily) == days
        assert daily[0]['day_utc'] == start.date().isoformat()
        assert daily[-1]['day_utc'] == (end - timedelta(days=1)).date().isoformat()
        assert m['totals']['activity_saved'] == 2
        assert m['period']['requested_from'] == m['period']['from'] == start.date().isoformat()
        assert m['period']['requested_to_exclusive'] == m['period']['to_exclusive'] == end.date().isoformat()
        assert m['app_version'] == 'qa-release'


def test_custom_all_time_and_partial_day():
    f = fixture()
    assert len(build(f, '2026-07-01', '2026-07-19')['tables']['daily.csv']) == 18
    all_time = build(f)
    assert all_time['period']['mode'] == 'all_time'
    assert all_time['period']['from'] == START.date().isoformat()
    assert all_time['period']['requested_from'] is None
    assert all_time['period']['incomplete']
    assert all_time['tables']['daily.csv'][-1]['incomplete_day']
    partial = build(f, '2026-12-14', '2026-12-20')
    assert partial['period']['calendar_days'] == 6
    assert partial['period']['daily_rows'] == 2
    assert partial['period']['observed_to'] == AS_OF.isoformat()
    for lo, hi in [(None, '2026-12-15'), ('2026-12-01', None), ('2026-12-15', '2026-12-01')]:
        with pytest.raises(ValueError): build(f, lo, hi)


@pytest.mark.parametrize('days', [7, 14, 30, 90, 18, None])
def test_http_dates_reach_saved_zip_unchanged(client, db, days):
    from app.routers import analytics_export
    admin = person(db, is_admin=True)
    f = fixture()
    # Route capture is fixed to a synthetic snapshot, never a production connection.
    original = analytics_export.capture
    analytics_export.capture = lambda *a: f
    try:
        end = AS_OF.replace(hour=0)
        body = {'period_mode': 'all_time' if days is None else 'range'}
        if days:
            body.update(from_date=(end - timedelta(days=days)).date().isoformat(), to_exclusive=end.date().isoformat())
        result = client.post('/api/admin/analytics/p0/snapshot', headers=auth(admin), json=body)
        assert result.status_code == 200
        response = result.json()
        download = client.get('/api/admin/analytics/p0/archives/' + response['archive'], headers=auth(admin))
        assert download.status_code == 200
        with zipfile.ZipFile(io.BytesIO(download.content)) as z:
            manifest = json.loads(z.read('manifest.json'))
            assert manifest['period'] == response['report']['period']
            assert manifest['period']['daily_rows'] == len(list(csv.DictReader(io.StringIO(z.read('daily.csv').decode()))))
            if days: assert manifest['period']['daily_rows'] == days
    finally:
        analytics_export.capture = original


@pytest.mark.parametrize('body', [dict(period_mode='range'), dict(from_date='2026-12-01'),
    dict(to_exclusive='2026-12-15'), dict(period_mode='all_time', from_date='2026-12-01', to_exclusive='2026-12-15')])
def test_http_rejects_ambiguous_dates(client, db, body):
    admin = person(db, is_admin=True)
    assert client.post('/api/admin/analytics/p0/snapshot', headers=auth(admin), json=body).status_code == 422


@pytest.mark.parametrize('value,label', [(0,'0'), (1,'1'), (2,'2-3'), (3,'2-3'), (4,'4-10'), (10,'4-10'),
    (11,'11-25'), (25,'11-25'), (26,'26-50'), (50,'26-50'), (51,'51-100'), (100,'51-100'), (101,'101+'), (900,'101+')])
def test_usage_boundaries(value, label):
    assert bucket(value, USAGE_BUCKETS) == label


def test_distribution_counts_denominators_payers_recency_and_auto_exclusion():
    values = [0, 1, 2, 3, 4, 10, 11, 25, 26, 50, 51, 100, 101]
    f = fixture(len(values))
    for uid, value in enumerate(values, 1):
        f['activities'] += [saved(uid, uid * 1000 + n, AS_OF - timedelta(days=2)) for n in range(value)]
        f['messages'] += [message(uid, uid * 1000 + n, AS_OF - timedelta(days=2)) for n in range(value)]
    f['messages'] += [message(1, 99999, AS_OF - timedelta(days=1), 'auto_analysis'),
        message(1, 99998, AS_OF - timedelta(days=1), 'workout_check'),
        message(1, 99997, AS_OF - timedelta(days=1), role='assistant')]
    f['activities'].append(saved(2, 99999, AS_OF - timedelta(days=40)))
    f['events'] += [event(2, 'activity:2000', 'activity_saved', AS_OF - timedelta(days=2))]
    f['payments'] = [payment(2, 1), payment(2, 2), payment(3, 3)]
    f['payments'][-1]['provider_test'] = True
    data = build(f, '2026-12-01', '2026-12-15')['tables']
    expected = Counter(bucket(v, USAGE_BUCKETS) for v in values)
    for metric in ('saved_activities', 'real_user_messages'):
        rows = [r for r in data['usage_distribution.csv'] if r['scope'] == 'selected_period' and r['metric'] == metric]
        assert {r['bucket']:r['users'] for r in rows} == dict(expected)
        assert sum(r['users'] for r in rows) == len(values)
        assert sum(r['users_ratio'] for r in rows) == pytest.approx(1, abs=1e-5)
        one = next(r for r in rows if r['bucket'] == '1')
        assert one['ever_paid_users'] == one['repeat_paid_users'] == one['active_last_7d_users'] == one['active_last_30d_users'] == 1
        assert one['never_paid_users'] == 0
    historic = row(data, 'usage_distribution.csv', scope='all_history', metric='saved_activities', bucket='2-3')
    assert historic['users'] == 3
    engage = row(data, 'engagement.csv', scope='selected_period', segment='all')
    assert engage['active_users'] == 12 and engage['active_1_day_users'] == 12
    assert engage['median_saved_activities'] == engage['median_real_user_messages'] == 11
    assert engage['median_active_days'] == 1 and engage['mean_active_days'] == pytest.approx(12/13, abs=1e-6)
    assert engage['top_users_count'] == 2
    assert engage['top_action_share'] == pytest.approx((101 + 100) / sum(values), abs=1e-6)
    assert row(data, 'engagement.csv', scope='selected_period', segment='ever_paid')['users_total'] == 1
    assert row(data, 'engagement.csv', scope='selected_period', segment='never_paid')['users_total'] == 12


def test_missing_dates_unknown_birth_and_population_do_not_invent_zeroes():
    f = fixture(4)
    f['activities'] = [saved(1, 1, None)]
    f['messages'] = [message(2, 1, None)]
    f['users'][2]['created_at'] = None
    f['users'][3]['created_at'] = AS_OF - timedelta(days=1)
    data = build(f, '2026-12-01', '2026-12-10')['tables']
    current = row(data, 'usage_distribution.csv', scope='selected_period', metric='active_days', bucket='0')
    assert current['users_total'] == 2 and current['observable_users'] == current['users'] == 0
    assert current['unavailable_users'] == 2 and current['users_ratio'] is None
    historic = row(data, 'usage_distribution.csv', scope='all_history', metric='saved_activities', bucket='1')
    assert historic['users'] == 1 and historic['unavailable_users'] == 0 and historic['users_total'] == 4
    missing = row(data, 'inactivity.csv', bucket='no_observed_activity')
    assert missing['users'] == 4 and missing['users_missing_activity_time'] == 2
    text = summary(build(f, '2026-12-01', '2026-12-10'))
    assert '0/0' not in text and 'None' not in text


@pytest.mark.parametrize('age,label', [(0,'today'), (1,'1-3_days'), (3,'1-3_days'), (4,'4-7_days'),
    (7,'4-7_days'), (8,'8-14_days'), (14,'8-14_days'), (15,'15-30_days'), (30,'15-30_days'),
    (31,'31-60_days'), (60,'31-60_days'), (61,'61-90_days'), (90,'61-90_days'), (91,'over_90_days')])
def test_inactivity_boundaries_relative_to_as_of(age, label):
    f = fixture(2)
    f['activities'] = [saved(1, 1, AS_OF - timedelta(days=age, hours=1))]
    f['payments'] = [payment(1, 1)]
    data = build(f, '2026-12-01', '2026-12-15')['tables']
    assert sum(r['users'] for r in data['inactivity.csv']) == 2
    r = row(data, 'inactivity.csv', bucket=label)
    assert r['users'] == r['ever_paid_users'] == 1
    assert row(data, 'inactivity.csv', bucket='no_observed_activity')['users'] == 1


def test_active_day_groups_and_plan_actions_and_utc_normalization():
    f = fixture(6)
    for uid, n in enumerate((0, 1, 2, 4, 8, 15), 1):
        f['events'] += [event(uid, f'plan:{uid}:{day}', 'plan_applied', AS_OF - timedelta(days=day + 1)) for day in range(n)]
    f['events'] += [event(1, 'irrelevant', 'registered', AS_OF - timedelta(hours=2))]
    f['activities'] += [saved(1, 1, AS_OF + timedelta(seconds=1))]  # Future facts aren't activity.
    data = build(f, '2026-11-15', '2026-12-15')['tables']
    r = row(data, 'engagement.csv', scope='selected_period', segment='all')
    assert r['active_users'] == 5
    assert [r[k] for k in ('active_1_day_users','active_2_3_days_users','active_4_7_days_users',
        'active_8_14_days_users','active_15plus_days_users')] == [1, 1, 1, 1, 1]
    assert r['median_active_days'] == 3
    f['activities'] = [saved(1, 1, datetime.fromisoformat('2026-12-15T01:00:00+05:00'))]
    normalized = core_events(f)
    assert next(at for uid, at, kind in normalized if kind == 'activity_saved').date().isoformat() == '2026-12-14'


def test_share_and_archive_privacy_schema_and_human_money():
    f = fixture(3)
    f['activities'] = [saved(1, 123456, AS_OF - timedelta(days=1))]
    f['messages'] = [message(1, 654321, AS_OF - timedelta(days=1))]
    f['payments'] = [payment(1, 987654, AS_OF - timedelta(days=1))]
    report = build(f, '2026-12-01', '2026-12-15')
    with zipfile.ZipFile(io.BytesIO(zip_bytes(report, 'p01-test', synthetic=True))) as z:
        assert len(z.namelist()) == 14
        assert set(z.namelist()) == set(HEADERS) | {'manifest.json','summary.md','dictionary.md'}
        for name, headers in HEADERS.items():
            assert next(csv.reader(io.StringIO(z.read(name).decode()))) == headers
        text = '\n'.join(z.read(n).decode() for n in z.namelist())
        assert all(secret not in text for secret in ('123456','654321','987654','user_id','@example','password','route_coordinates'))
        assert '499,00 ₽' in text and '0/0' not in text
        assert json.loads(z.read('manifest.json'))['schema_version'] == '1.2.0'
        assert 'usage_distribution' in DICTIONARY
    shared = build(f, '2026-12-01', '2026-12-15', share=True)
    for name in ('usage_distribution.csv', 'engagement.csv', 'inactivity.csv'):
        for r in shared['tables'][name]:
            assert r['data_status'] == 'suppressed_small_groups'
            assert not any(isinstance(v, (int, float)) for v in r.values())
    assert 'None' not in summary(shared)


def test_utm_diagnostics_observed_methods_and_actions():
    f = fixture(3)
    for u in f['users'][:2]:
        u.update(utm_source='threads', utm_medium='organic', utm_campaign='release', utm_content='qa_001', attribution_status='tagged')
    f['events'] = [event(1,'reg:1','registered',START,method='email'), event(2,'reg:2','registered',START,method='google'),
        event(1,'plan:1','plan_applied',AS_OF - timedelta(days=1))]
    f['activities'] = [saved(2,1,AS_OF - timedelta(days=1))]
    r = build(f)['utm_diagnostics']
    assert r['tagged_registration_users'] == 2 and r['unknown_registration_users'] == 1
    assert r['known_email_registration_users'] == r['known_google_registration_users'] == 1
    assert r['tagged_cohort_plan_applied_users'] == r['tagged_cohort_activity_saved_users'] == 1


def test_version_configuration_image_fallback_and_unavailable(tmp_path, monkeypatch):
    module = tmp_path / 'backend/app/analytics/version.py'
    module.parent.mkdir(parents=True)
    monkeypatch.setattr(version, '__file__', str(module))
    assert version.release_version('release-1.2.3') == ('release-1.2.3','configuration')
    assert version.release_version('unknown') == ('unknown','unavailable')
    (tmp_path / 'backend/BUILD_VERSION').write_text('abc123def\n')
    assert version.release_version('unknown') == ('abc123def','image_build_argument')
    assert version.release_version('https://private/?token=secret') == ('abc123def','image_build_argument')


@pytest.mark.parametrize('kind', ['empty', 'pending', 'historical', 'observed_zero'])
def test_summary_distinguishes_empty_pending_historical_and_observed_zero(kind):
    f = fixture(0 if kind == 'empty' else 1)
    if kind == 'pending': f['users'][0]['created_at'] = AS_OF - timedelta(days=1)
    if kind == 'historical': f['collection'] = {}
    report = build(f)
    text = summary(report)
    assert '0/0' not in text and 'None' not in text
    if kind == 'empty':
        assert report['metric_data_status']['first_value_d7']['cohort_users'] == 0
        assert report['tables']['engagement.csv'][0]['median_active_days'] is None
    elif kind == 'pending': assert report['metric_data_status']['first_value_d7']['pending_users'] == 1
    elif kind == 'historical': assert report['metric_data_status']['first_value_d7']['historically_unavailable_users'] == 1
    else:
        assert report['metric_data_status']['first_value_d7']['mature_users'] == 1
        assert report['tables']['campaigns.csv'][0]['first_value_d7'] == 0
