"""Opt-in local browser acceptance. Provider, email and AI are replaced; no external traffic.

Run with Playwright available on PYTHONPATH and ANALYTICS_BROWSER=1.
Uses installed Edge; never a production URL/database.
"""
import io
import csv
import json
import os
import re
from pathlib import Path
import socket
import threading
import time
import zipfile
from contextlib import asynccontextmanager
from datetime import datetime, timezone, timedelta
from types import SimpleNamespace
from urllib.parse import parse_qs, urlparse

import pytest

pytestmark = pytest.mark.skipif(os.environ.get('ANALYTICS_BROWSER') != '1', reason='Opt-in local browser')


def test_local_browser_email_google_tools_archive(monkeypatch, tmp_path):
    from playwright.sync_api import sync_playwright
    import uvicorn
    from app.main import app
    from app.database import get_db, Base
    from sqlalchemy import create_engine
    from sqlalchemy.orm import sessionmaker
    from app.auth import create_access_token
    from app.core.config import settings
    from app.models import User, AnalyticsEvent
    from app.routers import auth as auth_router, activities, training

    sock = socket.socket(); sock.bind(('127.0.0.1', 0)); port = sock.getsockname()[1]; sock.close()
    origin = f'http://127.0.0.1:{port}'
    monkeypatch.setattr(settings, 'APP_BASE_URL', origin)
    monkeypatch.setattr(settings, 'GOOGLE_CLIENT_ID', 'public-local-client')
    monkeypatch.setattr(settings, 'DEEPSEEK_API_KEY', '')
    from app.services import ai_agent
    monkeypatch.setattr(ai_agent, '_STUB_MODE', True)
    monkeypatch.setattr(settings, 'ANALYTICS_EXPORT_DIR', str(tmp_path / 'private_exports'))
    monkeypatch.setattr(auth_router, '_verify_captcha', lambda p: None)
    async def no_email(*args, **kwargs): pass
    monkeypatch.setattr(auth_router, 'send_verification_email', no_email)
    monkeypatch.setattr(activities, 'analyze_new_activity', lambda *args: None)
    async def outcome(*args):
        return SimpleNamespace(workouts=[{'workout_type': 'rest', 'description': 'Rest'}] * 7,
                               source='rules', reason='local QA')
    monkeypatch.setattr(training, 'generate_plan_outcome', outcome)
    class Google:
        async def __aenter__(self): return self
        async def __aexit__(self, *args): pass
        async def post(self, *args, **kwargs): return SimpleNamespace(status_code=200, json=lambda: {'access_token': 'local-proof'})
        async def get(self, *args, **kwargs): return SimpleNamespace(status_code=200, json=lambda: {'sub': 'browser-google', 'email': 'google-browser@example.com', 'name': 'QA'})
    monkeypatch.setattr(auth_router.httpx, 'AsyncClient', Google)
    @asynccontextmanager
    async def no_scheduler(application): yield
    monkeypatch.setattr(app.router, 'lifespan_context', no_scheduler)
    # Real browser pages issue parallel reads. Give every request its own connection
    # and Session instead of sharing the unit fixture's in-memory StaticPool session.
    local_engine = create_engine('sqlite:///' + (tmp_path / 'browser-qa.db').as_posix(),
        connect_args={'check_same_thread': False, 'timeout': 30})
    Base.metadata.create_all(local_engine)
    local_sessions = sessionmaker(bind=local_engine)
    db = local_sessions()
    def request_db():
        with local_sessions() as session:
            yield session
    app.dependency_overrides[get_db] = request_db
    server = uvicorn.Server(uvicorn.Config(app, host='127.0.0.1', port=port, log_level='error', access_log=False))
    thread = threading.Thread(target=server.run, daemon=True); thread.start()
    for _ in range(100):
        if server.started: break
        time.sleep(.05)
    assert server.started
    try:
        with sync_playwright() as pw:
            executable = os.environ.get('ANALYTICS_BROWSER_EXECUTABLE')
            if not executable and os.name == 'nt':
                executable = 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe'
            browser = pw.chromium.launch(executable_path=executable, headless=True)
            context = browser.new_context(accept_downloads=True, service_workers='block')
            def network(route):
                url = route.request.url
                if urlparse(url).path == '/' and url.startswith(origin):
                    # Match nginx's exact / location, which serves static landing.html.
                    return route.fulfill(status=200, content_type='text/html',
                        body=Path('../frontend-v2-dist/landing.html').read_text(encoding='utf-8'))
                if url.startswith(origin + '/auth/google/callback?'):
                    # Emulate the native nginx rewrite used in deployment.
                    target = url.replace('/auth/google/callback?', '/api/auth/google/callback?', 1)
                    response = route.request.frame.page.context.request.get(target, max_redirects=0)
                    return route.fulfill(status=response.status, headers=dict(response.headers), body=response.body())
                if url.startswith(origin + '/api/auth/google?'):
                    # Intercept BEFORE a browser follows the external 302. Context
                    # request shares the secure state cookie, but follows no redirects.
                    response = route.request.frame.page.context.request.get(url, max_redirects=0)
                    state = parse_qs(urlparse(response.headers['location']).query)['state'][0]
                    return route.fulfill(status=200, content_type='text/html', body=f'<script>location.href="{origin}/auth/google/callback?code=local&state={state}"</script>')
                if url.startswith(origin): return route.continue_()
                if url.startswith('https://accounts.google.com/'):
                    state = parse_qs(urlparse(url).query)['state'][0]
                    return route.fulfill(status=200, content_type='text/html', body=f'<script>location.href="{origin}/auth/google/callback?code=local&state={state}"</script>')
                return route.abort()  # Includes Metrika, CDN and every external API.
            context.route('**/*', network)
            page = context.new_page()
            tags = '?utm_source=threads&utm_medium=organic&utm_campaign=coach_return_202612&utm_content=qa_001'
            page.goto(origin + '/tools/kalkulyator-tempa/' + tags)
            page.get_by_role('button', name='Разрешить', exact=True).click()
            page.evaluate('() => window.CoachAnalytics.flush()')
            page.reload()
            page.goto(origin + '/?register=1')
            page.locator('#reg-name').fill('QA Browser')
            page.locator('#reg-email').fill('email-browser@example.com')
            page.locator('#reg-password').fill('LocalPassword123')
            page.locator('#reg-confirm').fill('LocalPassword123')
            page.locator('#reg-consent').check()
            page.locator('#reg-altcha').evaluate("el => el.dispatchEvent(new CustomEvent('statechange', { detail: { state: 'verified', payload: 'local' } }))")
            with page.expect_response(lambda r: r.url.endswith('/api/auth/register') and r.request.method == 'POST') as registered:
                page.locator('#reg-btn').click()
            assert registered.value.status == 201
            qa = db.query(User).filter_by(email='email-browser@example.com').one()
            assert qa.utm_content == 'qa_001' and qa.utm_source == 'threads'
            qa.analytics_excluded = True; db.commit()
            headers = {'Authorization': 'Bearer ' + create_access_token({'sub': str(qa.id)})}
            assert context.request.post(origin + '/api/training/plans/generate', headers=headers).status == 200
            assert context.request.post(origin + '/api/activities', headers=headers, data={
                'date': datetime.now(timezone.utc).isoformat(), 'distance_km': 5, 'duration_min': 30}).status == 200
            # A second browser retains its own first touch and completes Google through a fake provider.
            google_context = browser.new_context(service_workers='block')
            google_context.route('**/*', network)
            google_page = google_context.new_page()
            google_page.goto(origin + '/?register=1&' + tags[1:])
            google_page.get_by_role('button', name='Разрешить', exact=True).click()
            google_page.locator('#reg-consent').check()
            google_page.locator('.auth-btn-google').last.click()
            google_page.wait_for_url(re.compile(r'/(dashboard|onboarding)$'), timeout=20000)
            google_user = db.query(User).filter_by(google_id='browser-google').one()
            assert google_user.utm_content == 'qa_001'
            google_user.analytics_excluded = True; db.commit()
            google_headers = {'Authorization': 'Bearer ' + create_access_token({'sub': str(google_user.id)})}
            assert context.request.post(origin + '/api/training/plans/generate', headers=google_headers).status == 200
            assert context.request.post(origin + '/api/activities', headers=google_headers, data={
                'date': datetime.now(timezone.utc).isoformat(), 'distance_km': 5, 'duration_min': 30}).status == 200
            assert db.query(AnalyticsEvent).filter_by(event_name='registered').count() == 2
            # Admin page and its downloaded ZIP use the SAME stored snapshot.
            admin = User(email='owner-browser@example.invalid', name='Owner QA', password_hash='x', is_verified=True, onboarding_completed=True, is_admin=True)
            db.add(admin); db.commit()
            historic = User(email='historic-fixture@example.invalid', name='QA', password_hash='x',
                created_at=datetime(2026, 6, 12, tzinfo=timezone.utc), is_verified=True)
            db.add(historic); db.commit()
            token = create_access_token({'sub': str(admin.id)})
            page.evaluate('(token) => localStorage.setItem("access_token", token)', token)
            with page.expect_response(lambda r: r.url.endswith('/api/admin/analytics/p0/snapshot')) as snapshot:
                page.goto(origin + '/admin/analytics')
            initial = snapshot.value.json()
            assert initial['report']['period']['mode'] == 'range'
            assert initial['report']['period']['daily_rows'] == 14
            assert not any(row['utm_content'] == 'qa_001' for row in initial['report']['tables']['campaigns.csv'])
            page.get_by_label('Включить исключённые (QA)').check()
            with page.expect_response(lambda r: r.url.endswith('/api/admin/analytics/p0/snapshot')) as snapshot:
                page.get_by_role('button', name='Всё доступное время', exact=True).click()
            result = snapshot.value.json()
            assert any(row['utm_content'] == 'qa_001' for row in result['report']['tables']['campaigns.csv'])
            diagnostics = result['report']['utm_diagnostics']
            assert diagnostics['known_email_registration_users'] >= 1  # Includes explicit owner/fixture inserts.
            assert diagnostics['known_google_registration_users'] == 1
            assert diagnostics['tagged_registration_users'] == 2
            assert diagnostics['tagged_cohort_plan_applied_users'] == diagnostics['tagged_cohort_activity_saved_users'] == 2
            with page.expect_download() as downloaded:
                page.get_by_role('button', name='Выгрузить для анализа', exact=True).click()
            data = open(downloaded.value.path(), 'rb').read()
            with zipfile.ZipFile(io.BytesIO(data)) as archive:
                manifest = json.loads(archive.read('manifest.json'))
                assert manifest['as_of'] == result['report']['as_of']
                assert manifest['totals'] == result['report']['totals']
                assert 'email-browser@example.com' not in '\n'.join(archive.read(n).decode() for n in archive.namelist())
            # Every UI preset must reach the immutable downloaded ZIP, never the all-time file.
            for days in (7, 14, 30, 90):
                with page.expect_response(lambda r: r.url.endswith('/api/admin/analytics/p0/snapshot')) as response:
                    page.get_by_role('button', name=f'{days} дней', exact=True).click()
                payload = response.value.json()
                assert payload['report']['period']['calendar_days'] == days
                assert payload['report']['period']['daily_rows'] == days
                with page.expect_download() as downloaded:
                    page.get_by_role('button', name='Выгрузить для анализа', exact=True).click()
                with zipfile.ZipFile(downloaded.value.path()) as archive:
                    manifest = json.loads(archive.read('manifest.json'))
                    assert manifest['period'] == payload['report']['period']
                    assert len(list(csv.DictReader(io.StringIO(archive.read('daily.csv').decode())))) == days
                assert page.get_by_test_id('archive-period').get_attribute('data-from') == payload['report']['period']['from']
            dates = page.locator('input[type=date]')
            dates.nth(0).fill('2026-07-01')
            assert page.get_by_role('button', name='Выгрузить для анализа', exact=True).count() == 0
            dates.nth(1).fill('2026-07-18')
            with page.expect_response(lambda r: r.url.endswith('/api/admin/analytics/p0/snapshot')) as response:
                page.get_by_role('button', name='Рассчитать период', exact=True).click()
            assert response.value.json()['report']['period']['daily_rows'] == 18
            with page.expect_download() as downloaded:
                page.get_by_role('button', name='Выгрузить для анализа', exact=True).click()
            with zipfile.ZipFile(downloaded.value.path()) as archive:
                assert json.loads(archive.read('manifest.json'))['period']['to_exclusive'] == '2026-07-19'
            # A response arriving after another edit cannot resurrect the previous archive.
            def edit_while_response_pending(route):
                old_response = route.fetch()
                page.evaluate("""async () => {
                    const input = document.querySelectorAll('input[type=date]')[0];
                    input.value = '2026-07-02'; input.dispatchEvent(new Event('input', { bubbles:true }));
                    await new Promise(resolve => setTimeout(resolve, 20));
                }""")
                route.fulfill(response=old_response)
            page.route('**/api/admin/analytics/p0/snapshot', edit_while_response_pending)
            with page.expect_response(lambda r: r.url.endswith('/api/admin/analytics/p0/snapshot')):
                page.get_by_role('button', name='Рассчитать период', exact=True).click()
            page.wait_for_timeout(100)
            assert page.get_by_role('button', name='Выгрузить для анализа', exact=True).count() == 0
            page.unroute('**/api/admin/analytics/p0/snapshot', edit_while_response_pending)
            with page.expect_response(lambda r: r.url.endswith('/api/admin/analytics/p0/snapshot')):
                page.get_by_role('button', name='Рассчитать период', exact=True).click()
            unexpected_downloads = []
            page.on('download', unexpected_downloads.append)
            def edit_while_archive_pending(route):
                archive_response = route.fetch()
                page.evaluate("""async () => {
                    const input = document.querySelectorAll('input[type=date]')[0];
                    input.value = '2026-07-03'; input.dispatchEvent(new Event('input', { bubbles:true }));
                    await new Promise(resolve => setTimeout(resolve, 20));
                }""")
                route.fulfill(response=archive_response)
            page.route('**/api/admin/analytics/p0/archives/*', edit_while_archive_pending)
            with page.expect_response(lambda r: '/api/admin/analytics/p0/archives/' in r.url):
                page.get_by_role('button', name='Выгрузить для анализа', exact=True).click()
            page.wait_for_timeout(200)
            assert not unexpected_downloads
            assert page.get_by_role('button', name='Выгрузить для анализа', exact=True).count() == 0
            google_context.close(); context.close(); browser.close()
    finally:
        server.should_exit = True; thread.join(timeout=10)
        app.dependency_overrides.clear()
        db.close(); local_engine.dispose()
