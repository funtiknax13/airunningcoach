"""Local-only mobile/desktop acceptance with real Vue and API; all external traffic blocked."""
import os
import socket
import threading
import time
from contextlib import asynccontextmanager
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.parse import urlparse
import pytest

pytestmark=pytest.mark.skipif(os.environ.get('ANALYTICS_BROWSER')!='1',reason='Opt-in local browser')


def test_survey_mobile_desktop_submit_retry_admin_preview(monkeypatch,tmp_path):
    from playwright.sync_api import sync_playwright, expect
    from sqlalchemy import create_engine
    from sqlalchemy.orm import sessionmaker
    import uvicorn
    from app.main import app
    from app.database import Base, get_db
    from app.models import User, Activity, SurveyReward, SurveyResponse, SurveyInvitation
    from app.auth import create_access_token
    from app.core.config import settings
    from app.surveys import service
    for k in ('SURVEYS_ENABLED','SURVEYS_ACTIVE_FREE_ENABLED','SURVEYS_RETURNING_USER_ENABLED','SURVEYS_ACTIVATION_BARRIER_ENABLED'):
        monkeypatch.setattr(settings,k,True)
    at=datetime.now(timezone.utc)
    monkeypatch.setattr(service,'now',lambda:at)
    engine=create_engine('sqlite:///'+(tmp_path/'survey-browser-qa.db').as_posix(),connect_args={'check_same_thread':False,'timeout':30})
    Base.metadata.create_all(engine); sessions=sessionmaker(bind=engine)
    ids=[]
    with sessions() as db:
        for width in (360,390,430,1280):
            u=User(email=f'qa-{width}@example.invalid',name='Private QA',password_hash='synthetic',created_at=at-timedelta(days=30),
                is_verified=True,onboarding_completed=True,is_premium=False,
                utm_source='source_'+('long_campaign_label_'*4))
            if width==360: u.created_at=at-timedelta(days=5)
            db.add(u); db.flush()
            for d in (1,2,3,4): db.add(Activity(user_id=u.id,date=at-timedelta(days=d),created_at=at-timedelta(days=d),distance_km=5,duration_min=30,pace_min_per_km=6))
            ids.append(u.id)
        admin=User(email='qa-owner@example.invalid',name='QA Owner',password_hash='synthetic',is_verified=True,onboarding_completed=True,is_admin=True)
        db.add(admin); db.commit(); aid=admin.id
    def request_db():
        with sessions() as db: yield db
    app.dependency_overrides[get_db]=request_db
    @asynccontextmanager
    async def no_scheduler(application): yield
    monkeypatch.setattr(app.router,'lifespan_context',no_scheduler)
    sock=socket.socket(); sock.bind(('127.0.0.1',0)); port=sock.getsockname()[1]; sock.close()
    origin=f'http://127.0.0.1:{port}'
    server=uvicorn.Server(uvicorn.Config(app,host='127.0.0.1',port=port,log_level='error',access_log=False))
    thread=threading.Thread(target=server.run,daemon=True); thread.start()
    for _ in range(100):
        if server.started: break
        time.sleep(.05)
    assert server.started
    try:
        with sync_playwright() as pw:
            executable=os.environ.get('ANALYTICS_BROWSER_EXECUTABLE')
            if not executable and os.name=='nt': executable='C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe'
            browser=pw.chromium.launch(executable_path=executable,headless=True)
            for width,uid in zip((360,390,430,1280),ids):
                context=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
                def network(route):
                    if route.request.url.startswith(origin): return route.continue_()
                    return route.abort()
                context.route('**/*',network)
                token=create_access_token({'sub':str(uid)})
                context.add_init_script("localStorage.setItem('access_token',"+repr(token)+");localStorage.setItem('theme','dark')")
                page=context.new_page(); page.goto(origin+'/dashboard')
                assert page.get_by_test_id('survey-card').count()==0
                expect(page.get_by_test_id('survey-card')).to_be_visible(timeout=15000)
                page.get_by_test_id('survey-card').scroll_into_view_if_needed()
                page.get_by_role('button',name='Ответить и получить Premium',exact=True).click()
                expect(page.get_by_role('dialog')).to_be_visible()
                assert page.evaluate('document.documentElement.scrollWidth <= window.innerWidth')
                page.get_by_label('Мне хватает бесплатной версии',exact=True).check()
                page.get_by_role('button',name='Далее',exact=True).click()
                page.get_by_label('Более гибкой корректировки тренировочного плана',exact=True).check()
                page.get_by_role('button',name='Назад',exact=True).click()
                expect(page.get_by_label('Мне хватает бесплатной версии',exact=True)).to_be_checked()
                page.get_by_role('button',name='Далее',exact=True).click()
                text='<script>window.SURVEY_XSS=true</script> PRIVATE_QA_COMMENT '+('x'*300)
                page.get_by_placeholder('Например, что хотелось бы изменить в приложении').fill(text)
                assert page.locator('textarea.ym-disable-keys').count()==1
                # Retry after the server committed but the client lost the response.
                lost=[False]
                def lose_first_response(route):
                    response=route.fetch()
                    if not lost[0]: lost[0]=True; route.abort()
                    else: route.fulfill(response=response)
                page.route('**/api/surveys/*/submit',lose_first_response)
                page.get_by_role('button',name='Получить 3 дня Premium',exact=True).click()
                expect(page.get_by_role('dialog').get_by_role('alert')).to_be_visible()
                expect(page.get_by_placeholder('Например, что хотелось бы изменить в приложении')).to_have_value(text)
                page.screenshot(path=str(tmp_path/f'survey-{width}.png'),full_page=True)
                page.get_by_role('button',name='Получить 3 дня Premium',exact=True).click()
                expect(page.get_by_text('Спасибо за помощь!',exact=True)).to_be_visible()
                page.get_by_role('button',name='Отлично',exact=True).click()
                with sessions() as db:
                    assert db.query(SurveyReward).filter_by(user_id=uid).count()==1
                    assert db.query(SurveyResponse).filter_by(user_id=uid).count()==1
                    assert db.get(User,uid).is_premium
                page.reload(); page.wait_for_timeout(5500)
                assert page.get_by_test_id('survey-card').count()==0
                context.close()
            context=browser.new_context(service_workers='block',viewport={'width':390,'height':900})
            context.route('**/*',network)
            token=create_access_token({'sub':str(aid)})
            context.add_init_script("localStorage.setItem('access_token',"+repr(token)+")")
            monkeypatch.setattr(settings,'ANALYTICS_EXPORT_DIR',str(tmp_path/'private_exports'))
            page=context.new_page()
            requests=[]
            page.on('request',lambda r:requests.append(r.url))
            page.goto(origin+'/admin/analytics?tab=surveys')
            expect(page.locator('.survey-tile')).to_have_count(3)
            assert not any('/api/admin/analytics/p0/snapshot' in url for url in requests)
            with sessions() as db: before=(db.query(SurveyReward).count(),db.query(SurveyResponse).count(),db.query(SurveyInvitation).count())
            def no_horizontal_overflow():
                assert page.evaluate('document.documentElement.scrollWidth <= window.innerWidth'), page.evaluate('({width:innerWidth,scroll:document.documentElement.scrollWidth})')
                if page.get_by_role('dialog').count():
                    assert page.get_by_role('dialog').evaluate('(el) => el.scrollWidth <= el.clientWidth')
                if page.locator('.dialog-content').count():
                    assert page.locator('.dialog-content').evaluate('(el) => el.scrollWidth <= el.clientWidth')
            for width in (360,390,430,1280):
                page.set_viewport_size({'width':width,'height':900})
                for theme in ('light','dark'):
                    page.evaluate('(theme) => document.documentElement.setAttribute("data-theme",theme)',theme)
                    page.locator('[data-campaign="active_free_v1"]').click()
                    expect(page.get_by_role('dialog',name='Активный бесплатный пользователь')).to_be_visible()
                    expect(page.get_by_text('Кому показывается',exact=True)).to_be_visible()
                    no_horizontal_overflow()
                    page.screenshot(path=str(tmp_path/f'admin-campaign-{width}-{theme}.png'))
                    page.get_by_role('tab',name='Результаты',exact=True).click(); no_horizontal_overflow()
                    page.get_by_role('tab',name='Комментарии',exact=True).click()
                    expect(page.get_by_text('PRIVATE_QA_COMMENT',exact=False).first).to_be_visible()
                    assert page.evaluate('window.SURVEY_XSS !== true')
                    no_horizontal_overflow()
                    page.get_by_role('tab',name='Вопросы',exact=True).click()
                    page.get_by_role('button',name='Предпросмотр',exact=True).click()
                    expect(page.get_by_role('dialog').get_by_text('Вопрос 1 из 2',exact=True)).to_be_visible()
                    page.get_by_role('button',name='Закрыть анкету',exact=True).click()
                    expect(page.get_by_role('dialog',name='Активный бесплатный пользователь')).to_be_visible()
                    page.get_by_role('button',name='Закрыть кампанию',exact=True).click()
                    expect(page.get_by_role('dialog')).to_have_count(0)
                    assert page.evaluate('document.body.style.overflow !== "hidden"')
                    page.screenshot(path=str(tmp_path/f'admin-surveys-{width}-{theme}.png'),full_page=True)
                    page.get_by_role('tab',name='Обзор',exact=True).click()
                    expect(page.get_by_test_id('archive-period')).to_be_visible()
                    no_horizontal_overflow()
                    page.screenshot(path=str(tmp_path/f'admin-overview-{width}-{theme}.png'),full_page=True)
                    page.get_by_role('tab',name='Опросы',exact=True).click()
            # Comments are selected on the server, not filtered from a global page.
            page.locator('[data-campaign="returning_user_v1"]').click()
            page.get_by_role('tab',name='Комментарии',exact=True).click()
            expect(page.get_by_text('Комментариев пока нет',exact=False)).to_be_visible()
            page.get_by_role('button',name='Закрыть кампанию',exact=True).click()
            # Configuration enabled is different from the effective launch state.
            monkeypatch.setattr(settings,'SURVEYS_ENABLED',False)
            page.get_by_role('button',name='Обновить',exact=True).click()
            expect(page.locator('[data-campaign="active_free_v1"]').get_by_text('Готов к запуску',exact=True)).to_be_visible()
            page.locator('[data-campaign="active_free_v1"]').click()
            page.get_by_role('button',name='Выключить кампанию',exact=True).click()
            expect(page.get_by_role('button',name='Подготовить кампанию',exact=True)).to_be_visible()
            page.get_by_role('button',name='Закрыть кампанию',exact=True).click()
            expect(page.locator('[data-campaign="active_free_v1"]').get_by_text('Выключен',exact=True)).to_be_visible()
            with sessions() as db: assert before==(db.query(SurveyReward).count(),db.query(SurveyResponse).count(),db.query(SurveyInvitation).count())
            context.close(); browser.close()
    finally:
        server.should_exit=True; thread.join(timeout=10)
        app.dependency_overrides.clear(); engine.dispose()
