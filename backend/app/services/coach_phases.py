"""Read-only explanation of saved plan phases; never interpret whole-session pace as a work target."""
from app.services.activity_intervals import number, recording_rows, lap_window, track_window

MAX_PHASES=500

INTERPRETATION_RULES = """Используй week_context: current_calendar_week — текущая Пн–Вс,
previous_calendar_week — прошлая Пн–Вс, rolling_7_days — последние 168 часов. Не смешивай
эти окна и не складывай recent_runs в «эту неделю». Нагрузка прошлой недели полезна
для оценки восстановления, но не входит в километраж текущей. Прогноз — projected_total_km;
при null объясни недостающие/неоднозначные данные, не считай выполненный план второй раз.
Круги laps имеют произвольную длину: номер круга не равен километру и не обозначает этап.
Используй distance_km и границы, включая 500 м и неполные круги. Темп круга указан в мин/км.
Километровые splits могут пересекать разминку, основную часть и заминку. Не объявляй
весь такой сплит темповым. Для сравнения используй phases и при необходимости phase_analysis.
Границы phases — ожидаемые по плану, а не доказанные переключения этапов пользователем.
Сравнивай этап только с его pace_range_min_per_km/hr_range_bpm из сохранённого плана.
session_average_pace_min_per_km — расчётное среднее ВСЕГО занятия, включая разминку и заминку,
а не целевой темп основного отрезка. Старое target_pace_min_km у плана v2 имеет этот же смысл.
При неизвестной цели этапа не подменяй её средним темпом занятия или новой зоной.
Неполные данные/приближение трека не дают точной оценки выполнения этапа. Общий negative split
и статус completed сами по себе не доказывают правильное выполнение структуры.
"""


def phase_rows(structure):
    if not isinstance(structure,dict) or structure.get('version')!=2:
        return [],False
    raw=structure.get('segments'); snapshot=structure.get('resolved')
    resolved=snapshot.get('segments') if isinstance(snapshot,dict) else None
    if not isinstance(raw,list): return [],False
    resolved=resolved if isinstance(resolved,list) else []
    rows=[]; distance=seconds=0.0; truncated=False
    def add(kind,zone,km,duration,pace,hr,parent,repeat=None):
        nonlocal distance,seconds,truncated
        if len(rows)>=MAX_PHASES: truncated=True; return False
        pace=pace if isinstance(pace,(list,tuple)) and len(pace)==2 and all(number(v) is not None for v in pace) else None
        hr=hr if isinstance(hr,(list,tuple)) and len(hr)==2 and all(number(v) is not None for v in hr) else None
        end_km=distance+km if distance is not None and km is not None else None
        end_s=seconds+duration if seconds is not None and duration is not None else None
        rows.append({'ordinal':len(rows)+1,'kind':kind,'zone':zone,'parent_segment':parent,'repeat_number':repeat,
            'planned_distance_km':km,'planned_duration_seconds':duration,
            'start_km':None if distance is None else round(distance,6),'end_km':None if end_km is None else round(end_km,6),
            'start_s':None if seconds is None else round(seconds,3),'end_s':None if end_s is None else round(end_s,3),
            'pace_range_min_per_km':list(pace) if pace else None,'hr_range_bpm':list(hr) if hr else None,
            'target_source':'saved_plan_resolved_snapshot' if pace or hr else 'unavailable',
            'alignment':'planned_distance' if distance is not None and end_km is not None else
                'planned_time' if seconds is not None and end_s is not None else 'unavailable_mixed_units'})
        distance,seconds=end_km,end_s
        return True
    for i,seg in enumerate(raw):
        if not isinstance(seg,dict): truncated=True; break
        r=resolved[i] if i<len(resolved) and isinstance(resolved[i],dict) else {}
        if r.get('kind')!=seg.get('kind') or r.get('zone')!=seg.get('zone'): r={}
        kind=seg.get('kind'); zone=seg.get('zone'); pace=r.get('pace'); hr=r.get('hr')
        if kind in {'run','steady','warmup','cooldown','walk'}:
            km=number(seg.get('distance_km'))
            duration=number(seg.get('duration_min'))
            if not add(kind,zone,km,duration*60 if duration is not None else None,pace,hr,i+1): break
        elif kind in {'intervals','run_walk'}:
            reps=seg.get('reps')
            if not isinstance(reps,int) or isinstance(reps,bool) or reps<=0: truncated=True; break
            for rep in range(min(reps,MAX_PHASES+1)):
                if kind=='intervals':
                    km=number(seg.get('distance_m')); duration=number(seg.get('duration_s'))
                    ok=add('interval_work',zone,km/1000 if km is not None else None,duration,pace,hr,i+1,rep+1)
                    recovery=seg.get('recovery')
                    if ok and isinstance(recovery,dict):
                        km=number(recovery.get('distance_m')); duration=number(recovery.get('duration_s'))
                        if km is not None or duration is not None:
                            # Same convention as plan_format: recovery after every repetition, including the last.
                            ok=add('interval_recovery',recovery.get('zone'),km/1000 if km is not None else None,
                                duration,r.get('recovery_pace'),r.get('recovery_hr'),i+1,rep+1)
                else:
                    ok=add('run',zone,None,number(seg.get('run_s')),pace,hr,i+1,rep+1)
                    duration=number(seg.get('walk_s'))
                    if ok and duration is not None: ok=add('walk',None,None,duration,None,None,i+1,rep+1)
                if not ok: break
            if truncated: break
        else: truncated=True; break
    return rows,truncated


def plan_context(workout):
    rows,truncated=phase_rows(workout.plan_structure)
    v2=isinstance(workout.plan_structure,dict) and workout.plan_structure.get('version')==2
    comment=workout.plan_structure.get('comment') if isinstance(workout.plan_structure,dict) else None
    return {'workout_id':workout.id,'session_average_pace_min_per_km':number(workout.target_pace_min_km) if v2 else None,
        'session_average_pace_meaning':'estimated average of the entire session including warmup, work, recovery and cooldown; NOT a work-phase target',
        'legacy_unclassified_pace_min_per_km':None if v2 else number(workout.target_pace_min_km),
        'comment':comment[:1000] if isinstance(comment,str) else None,
        'phases':rows,'phases_truncated':truncated,'phase_alignment_note':
            'Planned cumulative boundaries, not detected execution phases. Lap ordinals, kilometre splits and planned phases are different. '
            'Distance inferred from target pace is not an actual boundary. Missing phase targets are unknown; never substitute the session average.'}


def observe_phases(phases,activity,include_track=False):
    laps=recording_rows(activity.laps,'laps')
    stored=None
    out=[]
    for phase in phases:
        row=dict(phase)
        axis='distance' if phase['alignment']=='planned_distance' else 'time'
        lo,hi=(phase['start_km'],phase['end_km']) if axis=='distance' else (phase['start_s'],phase['end_s'])
        if lo is None or hi is None or hi<=lo:
            row['observation']={'status':'unavailable','reason':'planned_boundary_not_known_without_assuming_actual_pace'}
        else:
            observed=lap_window(laps,lo,hi,axis)
            if observed is None and include_track:
                if stored is None: stored=activity.track_points or []
                observed=track_window(stored,lo,hi,axis)
            row['observation']=observed or {'status':'unavailable','reason':'lap_boundaries_do_not_align; request phase_analysis for a sampled-track estimate'}
        out.append(row)
    return out
