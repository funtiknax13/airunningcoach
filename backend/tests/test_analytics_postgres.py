"""Opt-in ephemeral schemas on an explicitly LOCAL PostgreSQL analytics_qa DB."""
import io
import json
import os
import subprocess
import sys
import uuid
import zipfile
from datetime import datetime, timezone

import pytest
from sqlalchemy import create_engine, text, event
from sqlalchemy.engine import make_url


@pytest.fixture
def pg():
    raw = os.environ.get('ANALYTICS_TEST_DATABASE_URL')
    if not raw:
        pytest.skip('Set explicitly local ANALYTICS_TEST_DATABASE_URL')
    url = make_url(raw)
    assert url.host in {'127.0.0.1', 'localhost'} and url.database == 'analytics_qa', 'Only dedicated local QA DB permitted'
    schema = 'p0_qa_' + uuid.uuid4().hex
    admin = create_engine(url, isolation_level='AUTOCOMMIT')
    with admin.connect() as conn:
        conn.exec_driver_sql(f'CREATE DATABASE {schema}')
    schema_url = url.set(database=schema)
    engine = create_engine(schema_url)
    try:
        yield engine, schema_url
    finally:
        engine.dispose()
        with admin.connect() as conn:
            conn.exec_driver_sql(f'DROP DATABASE {schema} WITH (FORCE)')
        admin.dispose()


def command(url, *args):
    env = dict(os.environ, DATABASE_URL=url.render_as_string(hide_password=False), SECRET_KEY='local-analytics-test-only')
    return subprocess.run([sys.executable, *args], env=env, capture_output=True, timeout=60)


def test_real_migration_roundtrip_preserves_existing_business_fields(pg):
    engine, url = pg
    assert command(url, '-m', 'alembic', 'upgrade', '0020_plan_pref_note').returncode == 0
    with engine.begin() as conn:
        conn.execute(text("INSERT INTO users (email, password_hash, name, is_premium, premium_until) VALUES ('migration@example.invalid','synthetic','QA',true,'2027-01-01T00:00:00Z')"))
        before = conn.execute(text('SELECT is_premium,premium_until,created_at FROM users')).one()
    assert command(url, '-m', 'alembic', 'upgrade', 'head').returncode == 0
    with engine.connect() as conn:
        assert conn.execute(text('SELECT count(*) FROM analytics_collection')).scalar() == 17
        assert conn.execute(text('SELECT count(*) FROM analytics_events')).scalar() == 0
        assert conn.execute(text('SELECT analytics_excluded FROM users')).scalar() is False
        assert conn.execute(text('SELECT is_premium,premium_until,created_at FROM users')).one() == before
    assert command(url, '-m', 'alembic', 'downgrade', '0020_plan_pref_note').returncode == 0
    with engine.connect() as conn:
        assert conn.execute(text('SELECT is_premium,premium_until,created_at FROM users')).one() == before
    assert command(url, '-m', 'alembic', 'upgrade', 'head').returncode == 0


def test_read_only_repeatable_snapshot_and_cli_without_browser(pg, tmp_path):
    engine, url = pg
    assert command(url, '-m', 'alembic', 'upgrade', 'head').returncode == 0
    with engine.begin() as conn:
        uid = conn.execute(text("INSERT INTO users (email,password_hash,name,created_at) VALUES ('snapshot@example.invalid','synthetic','QA','2026-12-01T00:00:00Z') RETURNING id")).scalar()
    fired = False
    def concurrent_write(conn, cursor, statement, params, context, many):
        nonlocal fired
        if not fired and statement.startswith('SELECT users.id'):
            fired = True
            with engine.begin() as writer:
                writer.execute(text("INSERT INTO payments (user_id,yookassa_id,plan,amount,status,paid_at) VALUES (:uid,'local-snapshot','month',490,'succeeded',now())"), {'uid': uid})
    from app.analytics.report import capture
    event.listen(engine, 'after_cursor_execute', concurrent_write)
    try:
        f = capture(engine)
        assert fired and len(f['payments']) == 0  # Commit after snapshot is invisible.
    finally:
        event.remove(engine, 'after_cursor_execute', concurrent_write)
    assert len(capture(engine)['payments']) == 1
    out = str(tmp_path / 'private_exports')
    for _ in range(2):
        result = command(url, '-m', 'app.analytics.export', '--weekly', '--out', out)
        assert result.returncode == 0, 'Weekly CLI must succeed without browser'
    files = list((tmp_path / 'private_exports').glob('*.zip'))
    assert len(files) == 4  # Unique archives; previous successes not replaced.
    periods = []
    for path in files:
        with zipfile.ZipFile(path) as z:
            manifest = json.loads(z.read('manifest.json'))
            periods.append((datetime.fromisoformat(manifest['period']['to_exclusive']) - datetime.fromisoformat(manifest['period']['from'])).days)
    assert sorted(periods) == [7, 7, 35, 35]
