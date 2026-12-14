# app/main.py
import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from pathlib import Path

# Uvicorn configures its own loggers, not application INFO records. Keep AI timing
# visible in container logs without enabling verbose SDK/HTTP logging.
logging.basicConfig(format="%(asctime)s %(levelname)s %(name)s %(message)s")
for _ai_logger in ("app.services.ai_agent", "app.services.coach_agent"):
    logging.getLogger(_ai_logger).setLevel(logging.INFO)

from app.routers import analytics, auth, activities, goals, training, chat, ai_insights, payments, support, admin_support, admin_analytics, tools, push, achievements
from app.core.config import settings
from app.analytics.events import install as install_analytics
from app.routers import analytics_export
from app.routers import surveys
install_analytics()
from app.services.trial_emails import start_scheduler, stop_scheduler

# Схема БД теперь полностью под alembic (entrypoint.sh запускает `alembic upgrade
# head` перед стартом uvicorn) — раньше здесь ещё были Base.metadata.create_all()
# и хендролленный _migrate() с ручными ALTER TABLE, из-за чего часть таблиц
# (personal_records, user_achievements, push_subscriptions) и колонок никогда не
# попадала в alembic-историю и `alembic upgrade head` не мог поднять схему с нуля.
# См. backend/alembic/versions/0017_untracked_schema.py — эта миграция подобрала
# всё, что раньше делали create_all()/_migrate().


@asynccontextmanager
async def lifespan(app: FastAPI):
    start_scheduler()
    yield
    stop_scheduler()


app = FastAPI(
    title="AI Running Coach API",
    description="AI-тренер по бегу с персонализированными планами и аналитикой",
    version="1.0.0",
    lifespan=lifespan,
)

# Реальный трафик приложения всегда same-origin (nginx отдаёт SPA+API с одного
# домена в проде, Vite-прокси делает то же самое локально — см. vite.config.ts) —
# браузер никогда не делает настоящий кросс-origin запрос к этому API. Поэтому
# credentials (куки) не нужны вообще (auth — Bearer-токен в заголовке, не куки —
# см. api/client.ts), и держать allow_origins=["*"] вместе с allow_credentials=True
# было чистым риском без функциональной необходимости.
_CORS_ORIGINS = list({
    settings.APP_BASE_URL,
    "https://airunningcoach.pro",
    "https://www.airunningcoach.pro",
    "http://localhost:5173",   # Vite dev server — прямые запросы мимо прокси
    "http://localhost",
})

app.add_middleware(
    CORSMiddleware,
    allow_origins=_CORS_ORIGINS,
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)

# SQLAdmin монтируется ПЕРВЫМ — до любых роутеров и маршрутов
from app.admin import create_admin
create_admin(app)

# API роутеры — все под /api чтобы не конфликтовать с SPA-маршрутами
app.include_router(analytics.router, prefix="/api")
app.include_router(analytics_export.router, prefix="/api")
app.include_router(surveys.router, prefix="/api")
app.include_router(auth.router,        prefix="/api")
app.include_router(activities.router,  prefix="/api")
app.include_router(goals.router,       prefix="/api")
app.include_router(training.router,    prefix="/api")
app.include_router(chat.router,        prefix="/api")
app.include_router(ai_insights.router, prefix="/api")
app.include_router(payments.router,    prefix="/api")
app.include_router(support.router,     prefix="/api")
app.include_router(admin_support.router, prefix="/api")
app.include_router(admin_analytics.router, prefix="/api")
app.include_router(tools.router,       prefix="/api")
app.include_router(push.router,        prefix="/api")
app.include_router(achievements.router, prefix="/api")


@app.get("/health")
def health_check():
    return {"status": "healthy"}


# Статика фронтенда
CURRENT_FILE = Path(__file__).resolve()
# frontend-v2-dist — сборка Vue (приоритет), fallback на старый vanilla JS
_v2_dist = CURRENT_FILE.parent.parent.parent / "frontend-v2-dist"
_v1_dir  = CURRENT_FILE.parent.parent.parent / "frontend"
FRONTEND_DIR = _v2_dist if _v2_dist.exists() else _v1_dir

# Пути, которые обрабатывает API (с обязательным / после префикса или точное совпадение)
# SPA-маршруты типа /training, /goals и т.д. НЕ начинаются с этих паттернов
API_PREFIXES = (
    "/api/", "/sqladmin/", "/health", "/docs", "/openapi.json",
)

if FRONTEND_DIR.exists():
    @app.get('/analytics-p0.js')
    def analytics_script():
        return FileResponse(FRONTEND_DIR / 'analytics-p0.js', media_type='application/javascript',
                            headers={'Cache-Control': 'no-cache'})

    if (FRONTEND_DIR / 'tools').exists():
        app.mount('/tools', StaticFiles(directory=str(FRONTEND_DIR / 'tools'), html=True), name='public-tools')

    css_dir = FRONTEND_DIR / "css"
    js_dir  = FRONTEND_DIR / "js"
    if css_dir.exists():
        app.mount("/css", StaticFiles(directory=str(css_dir)), name="css")
    if js_dir.exists():
        app.mount("/js", StaticFiles(directory=str(js_dir)), name="js")
    img_dir    = FRONTEND_DIR / "images"
    assets_dir = FRONTEND_DIR / "assets"
    if img_dir.exists():
        app.mount("/images", StaticFiles(directory=str(img_dir)), name="images")
    if assets_dir.exists():
        app.mount("/assets", StaticFiles(directory=str(assets_dir)), name="assets")

    @app.get("/")
    async def serve_frontend():
        return FileResponse(str(FRONTEND_DIR / "index.html"))

    # Catch-all для SPA: любой GET-запрос, не попадающий в API, отдаёт index.html.
    # Это стандартный способ поддержки history-режима Vue Router / React Router.
    # Важно: этот маршрут должен быть ПОСЛЕДНИМ — после всех API-роутеров.
    @app.get("/{full_path:path}")
    async def spa_fallback(request: Request, full_path: str):
        path = "/" + full_path
        # API и ресурсы — пропускаем (вернётся реальный 404 от роутера)
        if any(path.startswith(p) for p in API_PREFIXES):
            return JSONResponse({"detail": "Not found"}, status_code=404)
        index = FRONTEND_DIR / "index.html"
        if index.exists():
            return FileResponse(str(index))
        return JSONResponse({"detail": "Not found"}, status_code=404)

else:
    @app.get("/")
    def root():
        return {"message": "AI Running Coach API", "status": "running"}


if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8000, reload=True)
