"""Existing card routes backed by the common, exclusion-aware P0 snapshot reader."""
from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session
from app.database import get_db
from app.dependencies import get_current_admin
from app.models import User
from app.analytics.report import capture
from app.analytics import legacy

router = APIRouter(prefix='/admin/analytics', tags=['admin-analytics'])

@router.get('/overview')
def overview(db: Session = Depends(get_db), _admin: User = Depends(get_current_admin)):
    return legacy.overview(capture(db.get_bind()))

@router.get('/registrations')
def registrations(days: int = Query(30, ge=1, le=365), db: Session = Depends(get_db), _admin: User = Depends(get_current_admin)):
    return legacy.registrations(capture(db.get_bind()), days)

@router.get('/ai-usage')
def ai_usage(days: int = Query(30, ge=1, le=365), db: Session = Depends(get_db), _admin: User = Depends(get_current_admin)):
    return legacy.usage(capture(db.get_bind()), days)

@router.get('/retention')
def retention(weeks_back: int = Query(8, ge=1, le=26), db: Session = Depends(get_db), _admin: User = Depends(get_current_admin)):
    return legacy.retention(capture(db.get_bind()), weeks_back)

@router.get('/funnel')
def funnel(db: Session = Depends(get_db), _admin: User = Depends(get_current_admin)):
    return legacy.funnel(capture(db.get_bind()))
