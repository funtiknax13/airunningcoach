"""Explicit local calendar windows for coach reads; no training decisions or writes."""
from datetime import datetime, time, timedelta, timezone
from math import isfinite
from zoneinfo import ZoneInfo
from sqlalchemy import select
from app.models import Activity, Workout


def utc(value):
    return (value.replace(tzinfo=timezone.utc) if value.tzinfo is None else value).astimezone(timezone.utc)


def local_zone(name):
    try: return ZoneInfo(name or 'UTC')
    except (ValueError, KeyError): return timezone.utc


def positive(value):
    return isinstance(value, (int,float)) and not isinstance(value,bool) and isfinite(value) and value>0


def calendar_selection(workouts):
    """Same one-slot-per-day selection as the existing coach calendar, not a sum of revisions."""
    by_date={}
    for w in workouts:
        d=w.planned_date.date()  # Plan dates are local wall dates, unlike UTC activity instants.
        prior=by_date.get(d)
        if (prior is None or w.completed or w.completion_status in {'completed','approximate'}
                or not (prior.completed or prior.completion_status in {'completed','approximate'})):
            by_date[d]=w
    return by_date


def week_context(user,db,as_of=None):
    at=utc(as_of or datetime.now(timezone.utc)); tz=local_zone(user.timezone)
    today=at.astimezone(tz).date(); monday=today-timedelta(days=today.weekday())
    previous=monday-timedelta(days=7); next_monday=monday+timedelta(days=7)
    def midnight(day): return datetime.combine(day,time.min,tz).astimezone(timezone.utc)
    earliest=min(midnight(previous),at-timedelta(days=7))
    rows=[dict(r) for r in db.execute(select(Activity.id,Activity.date,Activity.distance_km).where(
        Activity.user_id==user.id,Activity.activity_type=='run',Activity.date>=earliest,Activity.date<at)).mappings()]
    runs=[r for r in rows if positive(r['distance_km'])]
    def facts(start,end):
        selected=[r for r in runs if start<=utc(r['date'])<end]
        return {'actual_km':round(sum(r['distance_km'] for r in selected),3),'actual_run_count':len(selected)}
    current={**facts(midnight(monday),at),'from_local':monday.isoformat(),
        'to_exclusive_local':next_monday.isoformat(),'from_utc':midnight(monday).isoformat(),
        'to_exclusive_utc':midnight(next_monday).isoformat(),'observed_until_utc':at.isoformat()}
    current_dates={utc(r['date']).astimezone(tz).date() for r in runs if midnight(monday)<=utc(r['date'])<at}
    workouts=db.query(Workout).filter(Workout.user_id==user.id,
        Workout.planned_date>=datetime.combine(monday,time.min),
        Workout.planned_date<datetime.combine(next_monday,time.min)).order_by(Workout.id).all()
    remaining=[]; ambiguous=[]; unknown_distance=[]; completed_unlinked=[]
    for day,w in calendar_selection(workouts).items():
        if w.workout_type=='rest': continue
        if w.completed or w.completion_status in {'completed','approximate'} or w.activity_id is not None:
            if w.activity_id is None and (w.completed or w.completion_status in {'completed','approximate'}):
                completed_unlinked.append(w.id)
            continue
        if day<today: continue  # Unperformed past plans aren't future mileage.
        item={'id':w.id,'date':day.isoformat(),'distance_km':w.distance_km if positive(w.distance_km) else None}
        if day in current_dates: ambiguous.append(item)  # Could be the same run or an additional session.
        elif not positive(w.distance_km): unknown_distance.append(item)
        else: remaining.append(item)
    remaining_km=round(sum(r['distance_km'] for r in remaining),3)
    partial=bool(ambiguous or unknown_distance or completed_unlinked)
    current.update(remaining_planned_km=remaining_km,remaining_planned_runs=remaining,
        ambiguous_same_day_plans=ambiguous,remaining_plans_unknown_distance=unknown_distance,
        completed_plans_without_activity_ids=completed_unlinked,
        projected_total_km=None if partial else round(current['actual_km']+remaining_km,3),
        projection_status='incomplete_or_ambiguous' if partial else 'actual_plus_remaining_saved_plan',
        plan_selection='current_calendar_slot_per_day; performed linked plans are not counted twice')
    return {'as_of_utc':at.isoformat(),'timezone':str(tz),'current_calendar_week':current,
        'previous_calendar_week':{**facts(midnight(previous),midnight(monday)),
            'from_local':previous.isoformat(),'to_exclusive_local':monday.isoformat(),
            'from_utc':midnight(previous).isoformat(),'to_exclusive_utc':midnight(monday).isoformat()},
        'rolling_7_days':{**facts(at-timedelta(days=7),at),'from_inclusive_utc':(at-timedelta(days=7)).isoformat(),
            'to_exclusive_utc':at.isoformat(),'meaning':'rolling 168 hours, not the current calendar week'},
        'data_note':'Run distance only. Future activities excluded. Calendar dates follow user timezone; no inference from a flat recent-run list.'}
