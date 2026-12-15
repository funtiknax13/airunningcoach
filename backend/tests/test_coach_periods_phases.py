import json
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
import pytest
from sqlalchemy import inspect
from app.models import User, Activity, Workout
from app.services.coach_periods import week_context
from app.services.coach_phases import phase_rows, plan_context
from app.services.activity_intervals import recording_rows, lap_window, track_window
from app.services.activity_details import ActivityDetailsArgs, get_activity_details

NOW=datetime(2026,12,15,12,tzinfo=timezone.utc)

@pytest.fixture
def user(db):
    u=User(email='periods-phases@example.invalid',password_hash='synthetic',name='QA',timezone='Asia/Yekaterinburg')
    db.add(u); db.commit(); return u

def run(db,user,at,km,kind='run',**kw):
    a=Activity(user_id=user.id,date=at,distance_km=km,duration_min=km*6,pace_min_per_km=6,activity_type=kind,**kw)
    db.add(a); db.commit(); return a

def planned(db,user,day,km=5,**kw):
    w=Workout(user_id=user.id,planned_date=datetime(2026,12,day),day_of_week='tue',
        workout_type=kw.pop('workout_type','easy'),description='Synthetic',distance_km=km,**kw)
    db.add(w); db.commit(); return w

def test_current_previous_and_rolling_are_separate_and_projection_excludes_done(db,user):
    run(db,user,datetime(2026,12,12,10,tzinfo=timezone.utc),10.3)
    run(db,user,datetime(2026,12,13,10,tzinfo=timezone.utc),5.2)
    done=run(db,user,datetime(2026,12,15,10,tzinfo=timezone.utc),5.196)
    planned(db,user,15,5,activity_id=done.id,completed=True,completion_status='completed')
    planned(db,user,14,7)  # Missed Monday is not future mileage.
    planned(db,user,18,9)
    planned(db,user,20,workout_type='rest')
    planned(db,user,22,50)  # Next week's plan is not part of this week.
    run(db,user,NOW+timedelta(days=1),100)
    run(db,user,NOW-timedelta(days=1),100,kind='ride')
    result=week_context(user,db,NOW)
    current=result['current_calendar_week']
    assert current['from_local']=='2026-12-14' and current['to_exclusive_local']=='2026-12-21'
    assert current['actual_km']==5.196 and result['previous_calendar_week']['actual_km']==15.5
    assert result['rolling_7_days']['actual_km']==20.696
    assert current['remaining_planned_km']==9 and current['projected_total_km']==14.196

def test_calendar_boundary_uses_local_midnight_and_168h_is_exact(db,user):
    run(db,user,datetime(2026,12,13,18,59,tzinfo=timezone.utc),2)
    run(db,user,datetime(2026,12,13,19,1,tzinfo=timezone.utc),3)
    r=week_context(user,db,NOW)
    assert r['current_calendar_week']['actual_km']==3 and r['previous_calendar_week']['actual_km']==2
    assert r['current_calendar_week']['from_utc']=='2026-12-13T19:00:00+00:00'
    assert datetime.fromisoformat(r['rolling_7_days']['to_exclusive_utc'])-datetime.fromisoformat(r['rolling_7_days']['from_inclusive_utc'])==timedelta(hours=168)

def test_calendar_week_across_dst_is_not_168_hours(db,user):
    user.timezone='Europe/Berlin'; db.commit()
    r=week_context(user,db,datetime(2026,3,30,12,tzinfo=timezone.utc))
    previous=r['previous_calendar_week']
    assert datetime.fromisoformat(previous['to_exclusive_utc'])-datetime.fromisoformat(previous['from_utc'])==timedelta(hours=167)

@pytest.mark.parametrize('case',['same_day_unlinked','unknown_distance','manual_done_unlinked'])
def test_projection_marks_ambiguity_instead_of_double_counting(db,user,case):
    if case=='same_day_unlinked':
        run(db,user,NOW-timedelta(hours=1),5); planned(db,user,15,5)
    elif case=='unknown_distance': planned(db,user,18,None,duration_min=40)
    else: planned(db,user,14,5,completed=True)
    r=week_context(user,db,NOW)['current_calendar_week']
    assert r['projected_total_km'] is None and r['projection_status']=='incomplete_or_ambiguous'

def test_calendar_revision_selection_ownership_and_multiple_actual_runs(db,user):
    planned(db,user,18,5); planned(db,user,18,9)
    other=User(email='other-week@example.invalid',name='QA',password_hash='x'); db.add(other); db.commit()
    planned(db,other,19,100); run(db,other,NOW-timedelta(hours=1),100)
    run(db,user,NOW-timedelta(hours=1),5); run(db,user,NOW-timedelta(hours=2),4)
    r=week_context(user,db,NOW)['current_calendar_week']
    assert r['actual_km']==9 and r['actual_run_count']==2
    assert r['remaining_planned_km']==9 and r['projected_total_km']==18

def structure():
    return {'version':2,'segments':[
        {'kind':'warmup','zone':'easy','distance_km':1.5},
        {'kind':'steady','zone':'tempo','distance_km':2},
        {'kind':'cooldown','zone':'easy','distance_km':1.5}],
        'resolved':{'avg_pace':5.82,'segments':[
            {'kind':'warmup','zone':'easy','pace':[6.3,6.8],'hr':[140,160]},
            {'kind':'steady','zone':'tempo','pace':[5.0,5.3],'hr':[170,180]},
            {'kind':'cooldown','zone':'easy','pace':[6.3,6.8],'hr':[140,160]}]}}

@pytest.fixture
def session(db,user):
    laps=[{'num':i+1,'dist_km':.5,'dur_min':3.3 if i<3 else 2.6 if i<7 else 3.4,
           'pace':6.6 if i<3 else 5.2 if i<7 else 6.8,'avg_hr':145 if i<3 else 175 if i<7 else 150} for i in range(10)]
    a=run(db,user,NOW-timedelta(hours=1),5,laps=laps,
        splits=[{'km':i+1,'pace':6,'avg_hr':155} for i in range(5)])
    w=planned(db,user,15,5,activity_id=a.id,plan_structure=structure(),target_pace_min_km=5.82)
    db.expire(a,['track_points'])
    return a,w

def details(db,user,a,**kw):
    return get_activity_details(db,user.id,ActivityDetailsArgs(activity_id=a.id,**kw))

def test_500m_laps_are_ordinals_and_phase_targets_are_not_session_average(db,user,session):
    a,w=session
    result=details(db,user,a)
    laps=result['laps']
    assert laps[3]['ordinal']==4 and laps[3]['distance_km']==.5
    assert laps[3]['start_km']==1.5 and laps[3]['end_km']==2
    plan=result['planned_workouts'][0]
    assert plan['session_average_pace_min_per_km']==5.82
    main=plan['phases'][1]
    assert main['start_km']==1.5 and main['end_km']==3.5
    assert main['pace_range_min_per_km']==[5.0,5.3] and main['hr_range_bpm']==[170,180]
    assert main['observation']['pace_min_per_km']==5.2 and main['observation']['avg_hr']==175
    assert main['observation']['lap_ordinals']==[4,5,6,7]
    assert 'track_points' in inspect(a).unloaded
    assert len(json.dumps(result,default=str))<30000

def test_laps_of_arbitrary_lengths_and_partial_last_lap():
    rows=recording_rows([{'num':1,'dist_km':.7,'dur_min':4},{'num':2,'dist_km':.8,'dur_min':5},
        {'num':3,'dist_km':2,'dur_min':10},{'num':4,'dist_km':1.5,'dur_min':9},
        {'num':5,'dist_km':.196,'dur_min':1.2}],'laps')
    assert rows[-1]['start_km']==5 and rows[-1]['end_km']==5.196
    observed=lap_window(rows,1.5,3.5)
    assert observed['lap_ordinals']==[3] and observed['pace_min_per_km']==5
    assert lap_window(rows,1.25,3.5) is None  # Never interpolate a fraction of a lap mean as fact.

def test_unknown_lap_distance_does_not_invent_kilometre_bounds():
    rows=recording_rows([{'num':1,'pace':5},{'num':2,'dist_km':.5,'dur_min':2.5}],'laps')
    assert all(r['start_km'] is None and r['end_km'] is None for r in rows)

def test_old_split_bounds_are_marked_approximate_and_cannot_prove_phase_execution():
    rows=recording_rows([{'km':1,'pace':6},{'km':2,'pace':5},{'km':3,'pace':6}],'splits',2.196)
    assert rows[-1]['distance_km']==.196
    assert all(r['distance_basis']=='nominal_kilometre_estimate' for r in rows)
    assert lap_window(rows,0,1) is None
    ambiguous=recording_rows([{'km':i+1,'pace':6} for i in range(10)],'splits',5)
    assert all(r['start_km'] is None and r['distance_basis']=='unknown_distance' for r in ambiguous)

def sampled_track():
    result=[]
    for i in range(21):
        d=i*.25
        minutes=min(d,1.5)*6.5+max(0,min(d-1.5,2))*5+max(0,d-3.5)*6.5
        result.append({'dist':d,'t':minutes*60,'hr':175,'lat':55.1,'lon':60.1})
    return result

def test_mixed_kilometre_splits_use_sampled_boundaries_not_whole_split_averages(db,user,session):
    a,w=session
    a.laps=[{'num':i+1,'dist_km':1,'dur_min':6,'pace':6} for i in range(5)]
    a.track_points=sampled_track(); db.commit(); db.expire(a,['track_points'])
    overview=details(db,user,a)
    assert overview['planned_workouts'][0]['phases'][1]['observation']['status']=='unavailable'
    assert 'track_points' in inspect(a).unloaded
    observed=details(db,user,a,section='phase_analysis',offset=1,limit=1)
    assert observed['total']==3 and observed['next_offset']==2
    main=observed['data'][0]
    assert main['observation']['status']=='sampled_track_estimate'
    assert main['observation']['pace_min_per_km']==5 and main['observation']['avg_hr']==175
    assert '"lat":' not in json.dumps(observed) and '"lon":' not in json.dumps(observed)

@pytest.mark.parametrize('case',['partial','gap','reset','missing_hr','empty'])
def test_track_quality_never_becomes_a_precise_whole_phase_claim(case):
    points=sampled_track()
    if case=='partial': points=points[:14]
    elif case=='gap': points=points[:8]+points[10:]
    elif case=='reset': points[9]['dist']=0
    elif case=='missing_hr': points[9].pop('hr')
    else: points=[]
    r=track_window(points,1.5,3.5)
    if case=='missing_hr':
        assert r['pace_min_per_km']==5 and r['avg_hr'] is None and r['hr_time_coverage']<1
    else:
        assert r.get('pace_min_per_km') is None and r['status']!='sampled_track_estimate'

def test_time_based_and_mixed_units_do_not_use_estimated_pace_for_actual_boundaries():
    s={'version':2,'segments':[{'kind':'warmup','zone':'easy','duration_min':10},
        {'kind':'steady','zone':'tempo','distance_km':2}], 'resolved':{'segments':[]}}
    rows,_=phase_rows(s)
    assert rows[0]['start_s']==0 and rows[0]['end_s']==600 and rows[0]['end_km'] is None
    assert rows[1]['alignment']=='unavailable_mixed_units'
    time_rows=recording_rows([{'num':1,'dist_km':.5,'dur_min':3},{'num':2,'dist_km':.5,'dur_min':3}],'laps')
    assert lap_window(time_rows,0,360,axis='time')['pace_min_per_km']==6

def test_distance_intervals_expand_work_and_recovery_with_their_own_targets():
    s={'version':2,'segments':[{'kind':'intervals','zone':'interval','reps':2,'distance_m':500,
        'recovery':{'zone':'recovery','distance_m':250}}], 'resolved':{'segments':[
        {'kind':'intervals','zone':'interval','pace':[4.5,4.8],'hr':[180,190],
         'recovery_pace':[6.5,7],'recovery_hr':[130,150]}]}}
    rows,truncated=phase_rows(s)
    assert not truncated and len(rows)==4
    assert rows[0]['end_km']==.5 and rows[1]['end_km']==.75 and rows[-1]['end_km']==1.5
    assert rows[2]['repeat_number']==2 and rows[1]['pace_range_min_per_km']==[6.5,7]

def test_phase_pagination_target_availability_and_owned_workout(db,user,session):
    a,w=session
    p=details(db,user,a,section='plan',offset=1,limit=1,workout_id=w.id)
    assert p['data'][0]['kind']=='steady' and p['next_offset']==2
    unrelated=planned(db,user,16,5,plan_structure=structure())
    with pytest.raises(ValueError): details(db,user,a,section='plan',workout_id=unrelated.id)
    other=User(email='other-plan@example.invalid',password_hash='x',name='QA'); db.add(other); db.commit()
    with pytest.raises(ValueError): details(db,other,a,section='phase_analysis')
    w.plan_structure={'version':2,'segments':structure()['segments']}; db.commit()
    p=details(db,user,a,section='plan')
    assert all(r['pace_range_min_per_km'] is None for r in p['data'])
    w.plan_structure=None; db.commit()
    p=details(db,user,a,section='plan')
    assert p['session_average_pace_min_per_km'] is None and p['legacy_unclassified_pace_min_per_km']==5.82

def test_large_interval_count_is_bounded():
    rows,truncated=phase_rows({'version':2,'segments':[{'kind':'intervals','zone':'interval','reps':10**8,'distance_m':500}]})
    assert truncated and len(rows)==500

def test_new_fit_splits_preserve_actual_crossing_distance_and_partial_tail():
    from app.services.fit_parser import _compute_splits
    data=_compute_splits([{'distance':d*1000,'timestamp':NOW+timedelta(minutes=d*6)} for d in (0,.5,1.02,1.5,2.04,2.196)])
    assert [r['end_km'] for r in data]==[1.02,2.04,2.196]
    normalized=recording_rows(data,'splits',2.196)
    assert normalized[-1]['start_km']==2.04 and normalized[-1]['distance_basis']=='stored_distance'

def test_new_gpx_splits_preserve_actual_distance(monkeypatch):
    from app.services import gpx_parser
    monkeypatch.setattr(gpx_parser,'_haversine',lambda *args:510)
    points=[{'lat':i,'lon':0,'time':NOW+timedelta(minutes=i*3),'hr':150} for i in range(6)]
    data=gpx_parser._compute_splits(points)
    assert [r['end_km'] for r in data]==[1.02,2.04,2.55]
    assert data[-1]['dist_km']==.51

def test_auto_agent_can_request_phase_analysis_and_receives_explicit_weeks(db,user,session,monkeypatch):
    import asyncio
    from app.services import coach_agent
    from tests.test_activity_details import scripted, response
    a,w=session
    seen=scripted(monkeypatch,
        response(('get_activity_details',{'activity_id':a.id,'section':'phase_analysis','offset':1,'limit':1})),
        response(text='Разбор'))
    assert not asyncio.run(coach_agent.analyze_activity(user,db,a.id,'Разбери')).unavailable
    context=json.loads(seen[0][1]['content'].split('\nДанные приложения:\n',1)[1])
    assert 'current_calendar_week' in context['training_context']['week_context']
    assert 'previous_calendar_week' in context['training_context']['week_context']
    tool=next(m for m in seen[-1] if m['role']=='tool')
    phase=json.loads(tool['content'])['data'][0]
    assert phase['start_km']==1.5 and phase['end_km']==3.5 and phase['observation']['pace_min_per_km']==5.2

def test_chat_receives_week_windows_even_without_summary_tool(db,user,monkeypatch):
    import asyncio
    from app.services import coach_agent
    from tests.test_coach_agent import script, model_response
    seen=script(monkeypatch,model_response(text='Ответ'))
    assert not asyncio.run(coach_agent.respond(user,db,[])).unavailable
    data=json.loads(seen[0][1]['content'].split('\n',1)[1])
    assert set(('current_calendar_week','previous_calendar_week','rolling_7_days'))<=set(data['week_context'])

def test_workout_completion_prompt_separates_mean_pace_and_phase_targets(db,user,session,monkeypatch):
    from app.services import ai_agent
    a,w=session
    seen=[]
    def complete(**kwargs):
        seen.append(kwargs['messages'])
        return SimpleNamespace(choices=[SimpleNamespace(message=SimpleNamespace(content='Разбор готов'))])
    monkeypatch.setattr(ai_agent,'SessionLocal',lambda:db)
    monkeypatch.setattr(ai_agent,'_STUB_MODE',False)
    monkeypatch.setattr(ai_agent,'_chat_sync',complete)
    monkeypatch.setattr(ai_agent,'_check_ai_verdict_against_code',lambda *args:None)
    assert ai_agent.analyze_workout_completion(w.id,a.id,user.id)=='Разбор готов'
    prompt=seen[0][1]['content']
    assert 'расчётный средний темп всего занятия' in prompt
    assert 'pace_range_min_per_km' in prompt and '[5.0, 5.3]' in prompt
    assert 'current_calendar_week' in seen[0][0]['content']
