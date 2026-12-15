from typing import Literal
from uuid import UUID
from datetime import timedelta
from fastapi import APIRouter, Depends, HTTPException, Response, Query
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy.orm import Session
from app.database import get_db
from app.dependencies import get_current_user, get_current_admin
from app.models import User, SurveyCampaignState, SurveyResponse
from app.core.config import settings
from app.surveys import service
from app.surveys.campaigns import CAMPAIGNS, public, admin_details, COMMENT_RETENTION_DAYS

router = APIRouter(tags=['surveys'])

class Strict(BaseModel):
    model_config = ConfigDict(extra='forbid')

class Visit(Strict):
    visit_key: UUID

class Answers(Strict):
    answers: dict[str, str] = Field(max_length=2)
    comment: str = Field(default='', max_length=500)

class Toggle(Strict):
    enabled: bool

@router.post('/surveys/visits')
def open_app(body: Visit, db:Session=Depends(get_db), user:User=Depends(get_current_user)):
    if settings.SURVEYS_ENABLED and not user.is_admin and not user.analytics_excluded:
        service.visit(db,user,str(body.visit_key)); db.commit()
    return {'ok':True}

@router.get('/surveys/available')
def available(response:Response, db:Session=Depends(get_db), user:User=Depends(get_current_user)):
    response.headers['Cache-Control']='no-store, private'
    result=service.available(db,user); db.commit()
    return result

@router.post('/surveys/{identifier}/{kind}')
def action(identifier:int, kind:Literal['shown','opened','snooze','dismiss','submit'], body:Answers|None=None,
           db:Session=Depends(get_db), user:User=Depends(get_current_user)):
    if kind=='submit':
        if body is None: raise HTTPException(422,'Ответы обязательны')
        result=service.submit(db,user,identifier,body.answers,body.comment)
    else: result=service.action(db,user,identifier,kind)
    db.commit()
    return result

@router.get('/admin/surveys/stats')
def stats(response:Response, db:Session=Depends(get_db), admin:User=Depends(get_current_admin)):
    from app.analytics.report import capture
    from app.surveys.reporting import tables
    response.headers['Cache-Control']='no-store, private'
    f=capture(db.get_bind())
    report=tables(f,f['as_of']-timedelta(days=3660),f['as_of'])
    return {'enabled':settings.SURVEYS_ENABLED,'as_of':f['as_of'].isoformat(),
        'campaigns':[{**public(code),**admin_details(code),'enabled':service.enabled(db,code)} for code in CAMPAIGNS],**report}

@router.patch('/admin/surveys/campaigns/{code}')
def toggle(code:str, body:Toggle, db:Session=Depends(get_db), admin:User=Depends(get_current_admin)):
    if code not in CAMPAIGNS: raise HTTPException(404)
    service.lock_user(db,admin.id)
    state=db.get(SurveyCampaignState,code)
    if not state:
        state=SurveyCampaignState(campaign_code=code); db.add(state)
    state.enabled=body.enabled; db.commit()
    return {'enabled':state.enabled,'global_enabled':settings.SURVEYS_ENABLED}

@router.get('/admin/surveys/preview/{code}')
def preview(code:str, admin:User=Depends(get_current_admin)):
    if code not in CAMPAIGNS: raise HTTPException(404)
    return {**public(code),'id':0,'preview':True,'eligibility_basis':'preview','expires_at':None}

@router.get('/admin/surveys/responses')
def comments(response:Response, page:int=Query(default=1,ge=1), campaign_code:str|None=None,
             db:Session=Depends(get_db), admin:User=Depends(get_current_admin)):
    response.headers['Cache-Control']='no-store, private'
    q=db.query(SurveyResponse).join(User,User.id==SurveyResponse.user_id).filter(
        User.is_admin.is_(False),User.analytics_excluded.is_(False),SurveyResponse.comment.is_not(None),
        SurveyResponse.created_at > service.now()-timedelta(days=COMMENT_RETENTION_DAYS))
    if campaign_code is not None:
        if campaign_code not in CAMPAIGNS: raise HTTPException(422,'Неизвестная кампания')
        q=q.filter(SurveyResponse.campaign_code==campaign_code)
    return {'page':page,'total':q.count(),'items':[{'id':r.id,'campaign_code':r.campaign_code,
        'created_at':r.created_at,'comment':r.comment} for r in q.order_by(SurveyResponse.id.desc()).offset((page-1)*25).limit(25)]}

@router.delete('/admin/surveys/responses/{identifier}/comment')
def delete_comment(identifier:int, db:Session=Depends(get_db), admin:User=Depends(get_current_admin)):
    r=db.get(SurveyResponse,identifier)
    if r is None: raise HTTPException(404)
    r.comment=None; r.comment_deleted_at=service.now(); db.commit()
    return {'deleted':True}
