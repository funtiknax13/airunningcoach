"""Local compiled SPA with synthetic API responses, no database or model calls."""
import json
import os
import threading
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse

import pytest

pytestmark = pytest.mark.skipif(os.environ.get('ANALYTICS_BROWSER') != '1', reason='Opt-in local browser')


def test_effort_buttons_prepare_editable_draft_without_sending(tmp_path):
    from playwright.sync_api import sync_playwright, expect

    dist = Path(__file__).resolve().parents[2] / 'frontend-v2-dist'

    class SpaHandler(SimpleHTTPRequestHandler):
        def do_GET(self):
            if not (dist / urlparse(self.path).path.lstrip('/')).is_file():
                self.path = '/index.html'
            super().do_GET()

        def log_message(self, *args):
            pass

    server = ThreadingHTTPServer(('127.0.0.1', 0), partial(SpaHandler, directory=str(dist)))
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    origin = f'http://127.0.0.1:{server.server_port}'
    history = [{'id': 1, 'role': 'ai', 'content': 'Длинная выполнена. Как ощущалась тренировка?',
                'context_type': 'auto_analysis', 'created_at': '2026-12-18T10:00:00Z'}]
    sent = []

    def network(route):
        url = route.request.url
        if not url.startswith(origin + '/'):
            return route.abort()
        path = urlparse(url).path
        if not path.startswith('/api/'):
            return route.continue_()
        if path == '/api/auth/me':
            data = {'id': 1, 'email': 'qa@example.invalid', 'name': 'QA Runner', 'is_verified': True,
                    'onboarding_completed': True, 'is_admin': False, 'is_premium': False}
        elif path == '/api/chat/history':
            data = history
        elif path == '/api/chat/message':
            sent.append(route.request.post_data_json)
            data = {'id': 3, 'role': 'ai', 'content': 'Учту самочувствие.',
                    'context_type': 'general', 'created_at': '2026-12-18T10:01:00Z'}
        elif path == '/api/auth/me/limits':
            data = {'is_premium': False, 'chat': {'used': 0, 'limit': 10, 'window': 'day'},
                    'plan': {'used': 0, 'limit': 1, 'window': 'day'}}
        else:
            data = {'count': 0, 'ai_insights': []}
        route.fulfill(status=200, content_type='application/json', body=json.dumps(data))

    try:
        with sync_playwright() as pw:
            executable = os.environ.get('ANALYTICS_BROWSER_EXECUTABLE')
            if not executable and os.name == 'nt':
                executable = 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe'
            browser = pw.chromium.launch(executable_path=executable, headless=True)
            context = browser.new_context(viewport={'width': 390, 'height': 850}, service_workers='block')
            context.route('**/*', network)
            context.add_init_script("localStorage.setItem('access_token','synthetic-token')")
            page = context.new_page()
            page.goto(origin + '/coach')
            group = page.locator('.effort-replies')
            expect(group).to_be_visible()
            for width in (320, 390, 430, 1280):
                page.set_viewport_size({'width': width, 'height': 850})
                for theme in ('light', 'dark'):
                    page.evaluate('(theme) => document.documentElement.setAttribute("data-theme",theme)', theme)
                    page.wait_for_timeout(300)
                    assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
                    if width < 1025:
                        assert page.locator('.chat-input-row').evaluate(
                            '(el) => el.getBoundingClientRect().bottom <= document.querySelector(".bottom-nav").getBoundingClientRect().top')
                    page.screenshot(path=str(tmp_path / f'coach-replies-{width}-{theme}.png'))
            for option in ('Легко', 'Умеренно', 'Тяжело', 'Был дискомфорт'):
                group.get_by_role('button', name=option, exact=True).click()
                expect(page.locator('.chat-input')).to_be_focused()
                assert page.locator('.chat-input').input_value()
                assert sent == []
                expect(group).to_have_count(0)
                page.locator('.chat-input').fill('')
                expect(group).to_be_visible()
            page.locator('.chat-input').fill('Мой собственный ответ')
            expect(group).to_have_count(0)
            page.locator('.chat-input').fill('')
            group.get_by_role('button', name='Разобрать подробнее', exact=True).click()
            expect(page.locator('.chat-input')).to_be_focused()
            draft = page.locator('.chat-input').input_value()
            assert 'подробнее' in draft and sent == []
            expect(group).to_have_count(0)
            page.locator('.chat-input').fill(draft + ' Особенно интересует восстановление.')
            page.locator('.chat-input').press('Enter')
            expect(page.get_by_text('Учту самочувствие.', exact=True)).to_be_visible()
            assert len(sent) == 1 and sent[0]['message'] == draft + ' Особенно интересует восстановление.'
            expect(group).to_have_count(0)
            context.close()
            browser.close()
    finally:
        server.shutdown()
        server.server_close()
        thread.join(timeout=5)
