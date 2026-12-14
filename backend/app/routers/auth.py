# app/routers/auth.py
import logging
from datetime import datetime, timezone, timedelta

import httpx
from fastapi import Request, APIRouter, Depends, HTTPException, status, Query
from fastapi.responses import RedirectResponse
from pydantic import BaseModel
from sqlalchemy.orm import Session
from sqlalchemy.exc import IntegrityError
from typing import Optional

from app.database import get_db
from app.dependencies import get_current_user
from app.models import User, Goal
from app.schemas import (
    UserCreate, UserLogin, Token, UserResponse,
    UserUpdate, PasswordChange,
    PasswordResetRequest, PasswordResetConfirm,
)
from app.auth import (
    get_password_hash, verify_password, create_access_token,
    generate_verification_token, verification_token_expiry,
)
from app.services.email import send_verification_email, send_password_reset_email
from app.services.rate_limit import get_usage, _is_premium_active
from app.services import chat_prefs, plan_service
from app.services import altcha
from app.core.config import settings
from app.analytics import events as analytics_events
from app.analytics import oauth as analytics_oauth
from sqlalchemy import inspect
from app.services import google_mobile_auth

logger = logging.getLogger(__name__)
router = APIRouter(prefix="/auth", tags=["authentication"])


# ── Капча ─────────────────────────────────────────────────────────────────────

@router.get("/altcha/challenge")
def altcha_challenge():
    """Свежий ALTCHA-челлендж для виджета на регистрации/логине."""
    return altcha.create_challenge()


def _verify_captcha(payload: str | None) -> None:
    ok, _ = altcha.verify_solution(payload)
    if not ok:
        raise HTTPException(status_code=400, detail="Подтвердите, что вы не робот")


# ── Регистрация ───────────────────────────────────────────────────────────────

@router.post("/register", response_model=dict, status_code=status.HTTP_201_CREATED)
async def register(user_data: UserCreate, db: Session = Depends(get_db)):
    _verify_captcha(user_data.altcha)
    if db.query(User).filter(User.email == user_data.email).first():
        raise HTTPException(status_code=400, detail="Email уже зарегистрирован")

    token, expires = generate_verification_token(), verification_token_expiry()
    trial_until = datetime.now(timezone.utc) + timedelta(hours=48)
    db_user = User(
        email=user_data.email,
        password_hash=get_password_hash(user_data.password),
        name=user_data.name, age=user_data.age,
        weight=user_data.weight, height=user_data.height,
        timezone=user_data.timezone,
        is_verified=False,
        verification_token=token, verification_token_expires=expires,
        is_premium=True, premium_until=trial_until, trial_ends_at=trial_until,
        onboarding_completed=False,
        utm_source=user_data.utm_source, utm_medium=user_data.utm_medium, utm_campaign=user_data.utm_campaign,
    )
    analytics_events.attach_registration(db_user, user_data.model_dump(), db)
    db.add(db_user)
    db.commit()

    try:
        await send_verification_email(user_data.email, user_data.name, token, lang=user_data.lang or "ru")
    except Exception as exc:
        logger.error("Verification email failed: %s", exc)

    return {"message": f"Аккаунт создан. Письмо отправлено на {user_data.email}.", "email": user_data.email}


# ── Подтверждение email ───────────────────────────────────────────────────────

@router.get("/verify-email")
def verify_email(token: str, db: Session = Depends(get_db)):
    user = db.query(User).filter(User.verification_token == token).first()
    if not user:
        raise HTTPException(status_code=400, detail="Неверная или устаревшая ссылка")

    expires = user.verification_token_expires
    if expires and expires.tzinfo is None:
        expires = expires.replace(tzinfo=timezone.utc)
    if not expires or datetime.now(timezone.utc) > expires:
        raise HTTPException(status_code=400, detail="Ссылка истекла. Запросите новую.")

    user.is_verified = True
    user.verification_token = user.verification_token_expires = None
    db.commit()
    return RedirectResponse(url="/?verified=1", status_code=302)


class ResendVerificationRequest(BaseModel):
    email: str
    password: Optional[str] = None

@router.post("/resend-verification")
async def resend_verification(body: ResendVerificationRequest, db: Session = Depends(get_db)):
    user = db.query(User).filter(User.email == body.email).first()
    # Если пароль передан — проверяем (защита от отправки на чужой адрес)
    owns_account = False
    if body.password:
        if not user or not verify_password(body.password, user.password_hash):
            raise HTTPException(status_code=401, detail="Неверный email или пароль")
        owns_account = True
    elif not user:
        return {"message": "Если такой email зарегистрирован, письмо будет отправлено."}
    if user.is_verified:
        raise HTTPException(status_code=400, detail="Email уже подтверждён")

    expires = user.verification_token_expires
    if expires and expires.tzinfo is None:
        expires = expires.replace(tzinfo=timezone.utc)
    token_still_valid = bool(user.verification_token and expires and datetime.now(timezone.utc) < expires)

    # Без пароля (анонимный вызов зная только email) НЕ инвалидируем уже выданную
    # и ещё не истёкшую ссылку — иначе зная чужой email можно сорвать верификацию,
    # которую жертва вот-вот откроет (грифинг). Просто пересылаем ту же ссылку;
    # новый токен выдаём только если старого нет или он реально истёк. С паролем
    # (доказанное владение аккаунтом) — как раньше, всегда новый токен.
    if not owns_account and token_still_valid:
        token = user.verification_token
    else:
        token = generate_verification_token()
        user.verification_token = token
        user.verification_token_expires = verification_token_expiry()
        db.commit()

    try:
        await send_verification_email(user.email, user.name, token)
    except Exception as exc:
        logger.error("Resend verification failed: %s", exc)
        raise HTTPException(status_code=500, detail="Не удалось отправить письмо.")

    return {"message": "Письмо отправлено повторно."}


# ── Вход ──────────────────────────────────────────────────────────────────────

@router.post("/login", response_model=Token)
def login(user_data: UserLogin, db: Session = Depends(get_db)):
    _verify_captcha(user_data.altcha)
    user = db.query(User).filter(User.email == user_data.email).first()
    if user and user.google_id and not user.password_hash:
        raise HTTPException(status_code=400, detail="Этот аккаунт создан через Google. Войдите через Google.")
    if not user or not verify_password(user_data.password, user.password_hash):
        raise HTTPException(status_code=401, detail="Неверный email или пароль")
    if not user.is_verified:
        raise HTTPException(status_code=403, detail="Email не подтверждён. Проверьте почту.")
    return {"access_token": create_access_token({"sub": str(user.id)}), "token_type": "bearer"}


# ── Профиль ───────────────────────────────────────────────────────────────────

@router.get("/me", response_model=UserResponse)
def get_profile(current_user: User = Depends(get_current_user)):
    return current_user


@router.get("/me/limits")
def get_limits(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Текущее использование и лимиты AI-запросов."""
    from datetime import timezone
    premium_active = _is_premium_active(current_user, db)
    db.commit()  # сохраняем сброс флага, если он произошёл
    until = current_user.premium_until
    if until and until.tzinfo is None:
        until = until.replace(tzinfo=timezone.utc)
    return {
        "is_premium":    premium_active,
        "premium_until": until.isoformat() if until else None,
        "chat":  get_usage(current_user, "chat", db),
        "plan":  get_usage(current_user, "plan", db),
    }


_ZONE_FIELDS = {"max_hr", "rest_hr", "easy_pace_min_km", "race_distance_km", "race_time_min", "age"}

_RUNNING_GOAL_TO_GOAL_TYPE = {
    "5k":            "5k",
    "10k":           "10k",
    "half_marathon": "half_marathon",
    "marathon":      "full_marathon",
}

@router.patch("/me", response_model=UserResponse)
def update_profile(
    data: UserUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    payload = data.model_dump(exclude_unset=True)
    for field, value in payload.items():
        setattr(current_user, field, value)

    # Пользователь сам пересмотрел число дней в профиле — пожелание из чата больше не
    # перебивает профиль (см. services/chat_prefs.py).
    if "training_days" in payload:
        chat_prefs.clear_training_days(db, current_user.id)

    # При завершении онбординга автоматически создаём цель (если есть running_goal и ещё нет такой цели)
    completing_onboarding = payload.get("onboarding_completed") is True
    running_goal = payload.get("running_goal") or current_user.running_goal
    goal_type = _RUNNING_GOAL_TO_GOAL_TYPE.get(running_goal) if running_goal else None

    if completing_onboarding and goal_type:
        existing = db.query(Goal).filter(
            Goal.user_id == current_user.id,
            Goal.goal_type == goal_type,
            Goal.is_active == True,
        ).first()
        if not existing:
            db.add(Goal(user_id=current_user.id, goal_type=goal_type, is_active=True))

    db.commit()
    db.refresh(current_user)
    if payload.keys() & _ZONE_FIELDS:
        plan_service.refresh_after_change(current_user, db)   # числа будущих тренировок по новым зонам
    return current_user


@router.post("/me/change-password")
def change_password(
    data: PasswordChange,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    if not verify_password(data.current_password, current_user.password_hash):
        raise HTTPException(status_code=400, detail="Неверный текущий пароль")
    current_user.password_hash = get_password_hash(data.new_password)
    db.commit()
    return {"message": "Пароль успешно изменён"}


# ── Сброс пароля ──────────────────────────────────────────────────────────────

@router.post("/forgot-password")
async def forgot_password(data: PasswordResetRequest, db: Session = Depends(get_db)):
    user = db.query(User).filter(User.email == data.email).first()
    # Всегда возвращаем одно сообщение — не раскрываем наличие email
    if user and user.is_verified:
        token = generate_verification_token()
        user.reset_token = token
        user.reset_token_expires = datetime.now(timezone.utc) + timedelta(hours=1)
        db.commit()
        try:
            await send_password_reset_email(user.email, user.name, token, lang=data.lang or "ru")
        except Exception as exc:
            logger.error("Password reset email failed: %s", exc)

    return {"message": "Если аккаунт с таким email существует, письмо отправлено."}


@router.post("/reset-password")
def reset_password(data: PasswordResetConfirm, db: Session = Depends(get_db)):
    user = db.query(User).filter(User.reset_token == data.token).first()
    if not user:
        raise HTTPException(status_code=400, detail="Неверная или устаревшая ссылка")

    expires = user.reset_token_expires
    if expires and expires.tzinfo is None:
        expires = expires.replace(tzinfo=timezone.utc)
    if not expires or datetime.now(timezone.utc) > expires:
        raise HTTPException(status_code=400, detail="Ссылка истекла. Запросите новую.")

    user.password_hash = get_password_hash(data.new_password)
    user.reset_token = user.reset_token_expires = None
    db.commit()
    return {"message": "Пароль успешно изменён. Теперь вы можете войти."}


# ── Google OAuth ──────────────────────────────────────────────────────────────

GOOGLE_AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
GOOGLE_TOKEN_URL = "https://oauth2.googleapis.com/token"
GOOGLE_USERINFO_URL = "https://www.googleapis.com/oauth2/v3/userinfo"


@router.get("/google/mobile/config")
def google_mobile_config():
    # OAuth client IDs are public identifiers. No client secret goes to the app.
    return {"enabled": bool(settings.GOOGLE_CLIENT_ID), "server_client_id": settings.GOOGLE_CLIENT_ID}


@router.post("/google/mobile", response_model=Token)
def google_mobile_login(payload: google_mobile_auth.MobileGoogleRequest,
                        db: Session = Depends(get_db)):
    claims = google_mobile_auth.verify(payload.id_token)
    user = google_mobile_auth.login_user(claims, db, payload.timezone)
    if inspect(user).pending:
        analytics_events.attach_registration(user, payload.model_dump(), db)
    try:
        db.commit()
        db.refresh(user)
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "Вход выполнен параллельно. Попробуйте ещё раз") from None
    return Token(access_token=create_access_token({"sub": str(user.id)}), token_type="bearer")


@router.post("/google/mobile/link", response_model=UserResponse)
def google_mobile_link(payload: google_mobile_auth.MobileGoogleRequest,
                       current_user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    try:
        claims = google_mobile_auth.verify(payload.id_token)
    except HTTPException as exc:
        # A bad Google proof is not an expired application session. Keep the
        # caller's valid app JWT rather than making clients log out on this 401.
        if exc.status_code == 401:
            raise HTTPException(400, exc.detail) from None
        raise
    user = google_mobile_auth.link_user(current_user, claims, db)
    try:
        db.commit()
        db.refresh(user)
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "Google-аккаунт уже привязан. Обновите профиль") from None
    return user


@router.get("/google")
def google_login(request: Request, db: Session = Depends(get_db)):
    """Перенаправляет пользователя на экран согласия Google."""
    if not settings.GOOGLE_CLIENT_ID:
        raise HTTPException(status_code=501, detail="Google OAuth не настроен")
    state, browser = analytics_oauth.begin(request.query_params, db)
    params = {
        "state": state,
        "client_id": settings.GOOGLE_CLIENT_ID,
        "redirect_uri": f"{settings.APP_BASE_URL}/auth/google/callback",
        "response_type": "code",
        "scope": "openid email profile",
        "access_type": "online",
    }
    from urllib.parse import urlencode
    response = RedirectResponse(url=GOOGLE_AUTH_URL + "?" + urlencode(params), status_code=302)
    response.set_cookie('oauth_browser', browser, httponly=True, samesite='lax', max_age=600,
                        secure=settings.APP_BASE_URL.startswith('https://'), path='/')
    return response


@router.get("/google/callback")
async def google_callback(request: Request, code: str = "", state: str = "", db: Session = Depends(get_db)):
    """Принимает код от Google, находит/создаёт пользователя, возвращает JWT."""
    if not settings.GOOGLE_CLIENT_ID:
        raise HTTPException(status_code=501, detail="Google OAuth не настроен")

    # Обмен кода на токен
    acquisition = analytics_oauth.consume(state, request.cookies.get('oauth_browser', ''), db)
    if acquisition is None or not code:
        return RedirectResponse(url="/?google_error=1", status_code=302)
    async with httpx.AsyncClient() as client:
        token_resp = await client.post(GOOGLE_TOKEN_URL, data={
            "code": code,
            "client_id": settings.GOOGLE_CLIENT_ID,
            "client_secret": settings.GOOGLE_CLIENT_SECRET,
            "redirect_uri": f"{settings.APP_BASE_URL}/auth/google/callback",
            "grant_type": "authorization_code",
        })
    if token_resp.status_code != 200:
        logger.warning("Google token exchange failed")
        return RedirectResponse(url="/?google_error=1", status_code=302)

    access_token = token_resp.json().get("access_token")

    # Получаем информацию о пользователе
    async with httpx.AsyncClient() as client:
        info_resp = await client.get(
            GOOGLE_USERINFO_URL,
            headers={"Authorization": f"Bearer {access_token}"},
        )
    if info_resp.status_code != 200:
        return RedirectResponse(url="/?google_error=1", status_code=302)

    info = info_resp.json()
    google_id = info.get("sub")
    email = info.get("email", "")
    name = info.get("name") or email.split("@")[0]

    if not google_id:
        return RedirectResponse(url="/?google_error=1", status_code=302)

    # Ищем существующего пользователя по google_id или email
    was_registered = False
    user = db.query(User).filter(User.google_id == google_id).first()
    if not user and email:
        user = db.query(User).filter(User.email == email).first()
        if user:
            # Привязываем google_id к существующему аккаунту
            user.google_id = google_id
            user.is_verified = True
            db.commit()

    if not user:
        # Создаём нового пользователя без пароля
        trial_until = datetime.now(timezone.utc) + timedelta(hours=48)
        user = User(
            email=email,
            password_hash="",          # Google-пользователи не входят по паролю
            name=name,
            google_id=google_id,
            is_verified=True,           # Верификация не нужна — Google уже подтвердил
            is_premium=True, premium_until=trial_until, trial_ends_at=trial_until,
            onboarding_completed=False,
        )
        was_registered = True
        analytics_events.attach_registration(user, acquisition, db)
        db.add(user)
        db.commit()
        db.refresh(user)

    jwt = create_access_token({"sub": str(user.id)})
    return RedirectResponse(
        url=f"{settings.APP_BASE_URL}/auth/callback?token={jwt}" + ("&registered=1" if was_registered else ""),
        status_code=302,
    )
