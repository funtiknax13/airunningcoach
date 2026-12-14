from datetime import date
from typing import Optional, Literal

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import FileResponse, JSONResponse
from pydantic import BaseModel, ConfigDict, model_validator
from sqlalchemy.orm import Session

from app.core.config import settings
from app.database import get_db
from app.dependencies import get_current_admin
from app.models import User
from app.analytics.report import capture, build
from app.analytics.archive import write, directory, ARCHIVE

router = APIRouter(prefix='/admin/analytics/p0', tags=['admin-analytics'])
NO_CACHE = {'Cache-Control': 'no-store, private', 'Pragma': 'no-cache', 'X-Content-Type-Options': 'nosniff'}


class Options(BaseModel):
    model_config = ConfigDict(extra='forbid')
    from_date: Optional[date] = None
    to_exclusive: Optional[date] = None
    include_excluded: bool = False
    share: bool = False
    period_mode: Optional[Literal['range', 'all_time']] = None

    @model_validator(mode='after')
    def consistent_period(self):
        if (self.from_date is None) != (self.to_exclusive is None):
            raise ValueError('Both boundaries required')
        if self.period_mode == 'range' and self.from_date is None:
            raise ValueError('Range must include dates')
        if self.period_mode == 'all_time' and self.from_date is not None:
            raise ValueError('All time must not contain range dates')
        return self


@router.post('/snapshot')
def snapshot(body: Options, db: Session = Depends(get_db), admin: User = Depends(get_current_admin)):
    try:
        facts = capture(db.get_bind(), body.include_excluded)
        report = build(facts, body.from_date.isoformat() if body.from_date else None,
                       body.to_exclusive.isoformat() if body.to_exclusive else None, body.share)
        path = write(report, settings.ANALYTICS_EXPORT_DIR, settings.ANALYTICS_EXPORT_RETENTION_DAYS,
                     settings.ANALYTICS_APP_VERSION)
        return JSONResponse({'archive': path.name, 'report': report}, headers=NO_CACHE)
    except ValueError:
        raise HTTPException(400, 'Invalid analytics period or private export configuration') from None
    except Exception:
        raise HTTPException(503, 'Analytics export unavailable; previous archives retained') from None


@router.get('/archives/{name}')
def download(name: str, admin: User = Depends(get_current_admin)):
    if not ARCHIVE.fullmatch(name):
        raise HTTPException(404)
    path = directory(settings.ANALYTICS_EXPORT_DIR) / name
    if not path.is_file() or path.is_symlink():
        raise HTTPException(404)
    return FileResponse(path, filename=name, media_type='application/zip', headers=NO_CACHE)


class Exclusion(BaseModel):
    model_config = ConfigDict(extra='forbid')
    excluded: bool


@router.patch('/exclusions/{user_id}')
def exclude(user_id: int, body: Exclusion, db: Session = Depends(get_db), admin: User = Depends(get_current_admin)):
    user = db.get(User, user_id)
    if not user:
        raise HTTPException(404)
    user.analytics_excluded = body.excluded
    db.commit()
    return {'excluded': user.analytics_excluded}
