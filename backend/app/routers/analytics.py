"""Anonymous traffic: no arbitrary event types, client user IDs or payment facts."""
from datetime import timedelta
from typing import Literal

from fastapi import APIRouter, Depends, Request, HTTPException
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy.orm import Session

from app.database import get_db
from app.auth import decode_token
from app.models import AnalyticsSession, User
from app.analytics.events import now, aware, attribution, session_hash, record
import time
import hashlib
from collections import defaultdict, deque

router = APIRouter(prefix='/analytics', tags=['analytics'])
_hits = defaultdict(deque)


class Traffic(BaseModel):
    model_config = ConfigDict(extra='forbid')
    event: Literal['campaign_landing', 'registration_started']
    session_key: str = Field(pattern=r'^[a-f0-9]{32}$')
    storage_allowed: Literal[True]
    utm_source: str | None = Field(None, max_length=100)
    utm_medium: str | None = Field(None, max_length=100)
    utm_campaign: str | None = Field(None, max_length=100)
    utm_content: str | None = Field(None, max_length=100)


@router.post('/traffic')
def traffic(body: Traffic, request: Request, db: Session = Depends(get_db)):
    # Existing process-local limiter; IP used transiently, never in the journal.
    ip_key = hashlib.sha256((request.client.host if request.client else 'unknown').encode()).hexdigest()
    current = time.monotonic()
    hits = _hits[ip_key]
    while hits and hits[0] < current - 60:
        hits.popleft()
    if len(hits) >= 120:
        raise HTTPException(429, 'Analytics traffic limit')
    hits.append(current)
    if len(_hits) > 2048:
        for key in list(_hits):
            if not _hits[key] or _hits[key][-1] < current - 60:
                del _hits[key]
    attrs = attribution(body.model_dump())
    if body.event == 'campaign_landing' and attrs['attribution_status'] != 'tagged':
        return {'accepted': False, 'reason': 'missing_campaign'}
    key = session_hash(body.session_key)
    user_id = None
    authorization = request.headers.get('authorization', '')
    if authorization.startswith('Bearer '):
        try:
            decoded = decode_token(authorization[7:])
            user = db.get(User, decoded['user_id']) if decoded else None
            user_id = user.id if user else None
        except Exception:
            pass
    try:
        row = db.get(AnalyticsSession, key)
        if row and aware(row.expires_at) <= now():
            return {'accepted': False, 'reason': 'expired_session'}
        if row is None:
            row = AnalyticsSession(session_key=key, user_id=user_id, attributes=attrs,
                                   expires_at=now() + timedelta(minutes=30))
            db.add(row)
        elif user_id and row.user_id is None:
            row.user_id = user_id
        # Attribution is fixed on the server when this session is created.
        record(db, body.event, f'{body.event}:{key}', row.user_id,
               session_key=key, attributes=row.attributes)
        db.commit()
        return {'accepted': True}
    except Exception:
        db.rollback()
        return {'accepted': False, 'reason': 'collection_unavailable'}
