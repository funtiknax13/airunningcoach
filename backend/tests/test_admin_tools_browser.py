"""Opt-in acceptance against local SQLite and compiled SPA; no external traffic."""
import os
import socket
import threading
import time
from contextlib import asynccontextmanager

import pytest

pytestmark = pytest.mark.skipif(
    os.environ.get('ANALYTICS_BROWSER') != '1', reason='Opt-in local browser',
)


def test_admin_tools_mobile_list_thread_actions(monkeypatch, tmp_path):
    from playwright.sync_api import sync_playwright, expect
    from sqlalchemy import create_engine
    from sqlalchemy.orm import sessionmaker
    import uvicorn
    from app.main import app
    from app.database import Base, get_db
    from app.models import User, SupportTicket, SupportMessage
    from app.auth import create_access_token

    engine = create_engine(
        'sqlite:///' + (tmp_path / 'admin-tools.db').as_posix(),
        connect_args={'check_same_thread': False, 'timeout': 30},
    )
    Base.metadata.create_all(engine)
    sessions = sessionmaker(bind=engine)
    with sessions() as db:
        admin = User(email='admin@example.invalid', name='QA Admin', password_hash='synthetic',
                     is_admin=True, is_verified=True, onboarding_completed=True)
        user = User(email='runner@example.invalid', name='Runner_' + 'LongName' * 12,
                    password_hash='synthetic', is_verified=True, onboarding_completed=True)
        db.add_all([admin, user])
        db.flush()
        for n in range(27):
            ticket = SupportTicket(created_by_user_id=user.id, status='open')
            db.add(ticket)
            db.flush()
            db.add(SupportMessage(ticket_id=ticket.id, sender_user_id=user.id,
                                  is_staff=False, body='QA message ' + 'LongUnbrokenText' * 100))
        db.commit()
        aid = admin.id

    def request_db():
        with sessions() as db:
            yield db

    app.dependency_overrides[get_db] = request_db

    @asynccontextmanager
    async def no_scheduler(application):
        yield

    monkeypatch.setattr(app.router, 'lifespan_context', no_scheduler)
    sock = socket.socket()
    sock.bind(('127.0.0.1', 0))
    port = sock.getsockname()[1]
    sock.close()
    origin = f'http://127.0.0.1:{port}'
    server = uvicorn.Server(uvicorn.Config(app, host='127.0.0.1', port=port,
                                          log_level='error', access_log=False))
    thread = threading.Thread(target=server.run, daemon=True)
    thread.start()
    try:
        for _ in range(100):
            if server.started:
                break
            time.sleep(.05)
        assert server.started
        with sync_playwright() as pw:
            executable = os.environ.get('ANALYTICS_BROWSER_EXECUTABLE')
            if not executable and os.name == 'nt':
                executable = 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe'
            browser = pw.chromium.launch(executable_path=executable, headless=True)
            context = browser.new_context(viewport={'width': 390, 'height': 850}, service_workers='block')
            context.route('**/*', lambda route: route.continue_()
                          if route.request.url.startswith(origin + '/') else route.abort())
            token = create_access_token({'sub': str(aid)})
            context.add_init_script("localStorage.setItem('access_token'," + repr(token) + ")")
            page = context.new_page()
            page.goto(origin + '/admin')
            expect(page.locator('.ticket-row')).to_have_count(25)

            def no_overflow():
                assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
                assert page.locator('.page-header-title').inner_text() == 'Admin Tools'

            for width in (320, 360, 390, 430, 768, 1280):
                page.set_viewport_size({'width': width, 'height': 850})
                for theme in ('light', 'dark'):
                    page.evaluate('(theme) => document.documentElement.setAttribute("data-theme", theme)', theme)
                    # Let the shared theme transition finish before visual review.
                    page.wait_for_timeout(300)
                    no_overflow()
                    page.evaluate('window.scrollTo(0, 0)')
                    page.screenshot(path=str(tmp_path / f'admin-tools-{width}-{theme}.png'))
                    page.locator('.ticket-row').first.click()
                    expect(page.locator('.thread-messages')).to_be_visible()
                    no_overflow()
                    page.locator('textarea').fill('QA reply ' + 'LongReply' * 50)
                    page.evaluate('window.scrollTo(0, 0)')
                    page.screenshot(path=str(tmp_path / f'admin-thread-{width}-{theme}.png'))
                    page.locator('.back-button').click()
                    expect(page.locator('.ticket-row')).to_have_count(25)

            page.set_viewport_size({'width': 390, 'height': 850})
            page.locator('.pager button').last.click()
            expect(page.locator('.ticket-row')).to_have_count(2)
            page.locator('.ticket-row').first.click()
            expect(page.locator('.thread-messages .msg')).to_have_count(1)
            page.locator('textarea').fill('QA reply saved')
            page.locator('.reply-card button').click()
            expect(page.locator('.thread-messages .msg')).to_have_count(2)
            expect(page.locator('textarea')).to_have_value('')
            page.locator('.thread-status-button').click()
            expect(page.locator('.closed-note')).to_be_visible()
            page.locator('.thread-status-button').click()
            expect(page.locator('textarea')).to_be_visible()
            page.locator('.thread-status-button').click()
            expect(page.locator('.closed-note')).to_be_visible()
            page.locator('.back-button').click()
            page.locator('.ticket-filters button').nth(2).click()
            expect(page.locator('.ticket-row')).to_have_count(1)
            no_overflow()
            expect(page.locator('.admin-section').first).to_have_attribute('href', '/admin/analytics')
            expect(page.locator('.admin-section').last).to_have_attribute('href', '/sqladmin/')
            with sessions() as db:
                assert db.query(SupportMessage).filter_by(body='QA reply saved', is_staff=True).count() == 1
                assert db.query(SupportTicket).filter_by(status='closed').count() == 1
            context.close()
            browser.close()
    finally:
        server.should_exit = True
        thread.join(timeout=10)
        app.dependency_overrides.clear()
        engine.dispose()
