"""Typed lap/split geometry and bounded estimates within planned windows. No GPS output."""
from math import isfinite


def number(value,zero=False):
    return value if isinstance(value,(int,float)) and not isinstance(value,bool) and isfinite(value) and (value>=0 if zero else value>0) else None


def recording_rows(raw,kind,total_distance=None):
    rows=[]; cursor=0.0; clock=0.0
    values=raw if isinstance(raw,list) else []
    for i,source in enumerate(values):
        s=source if isinstance(source,dict) else {}
        distance=number(s.get('dist_km',s.get('distance_km')),zero=True)
        duration=number(s.get('dur_min',s.get('duration_min')))
        lo=number(s.get('start_km'),zero=True); hi=number(s.get('end_km'),zero=True)
        basis='stored_distance'
        if lo is not None and hi is not None and hi>=lo:
            distance=hi-lo
        elif distance is not None and cursor is not None:
            lo,hi=cursor,cursor+distance
        elif (kind=='splits' and all(isinstance(v,dict) and v.get('km')==j+1 for j,v in enumerate(values))
              and (number(total_distance) is None or len(values)-1<total_distance<=len(values)*1.1)):
            # Old importers retained ordinal but discarded actual threshold-crossing distance.
            # Nominal bounds are estimates, never exact phase observations.
            lo=float(i)
            hi=min(float(i+1),total_distance) if number(total_distance) is not None else float(i+1)
            if hi<=lo: lo=hi=distance=None
            else: distance=hi-lo
            basis='nominal_kilometre_estimate'
        else:
            basis='unknown_distance'
        cursor=hi
        row={k:number(s.get(k)) for k in ('km','num','pace','avg_hr','max_hr') if k in s}
        row.update(ordinal=i+1,distance_km=None if distance is None else round(distance,6),
            start_km=None if lo is None else round(lo,6),end_km=None if hi is None else round(hi,6),
            duration_min=duration,distance_basis=basis,
            start_s=clock,end_s=clock+duration*60 if clock is not None and duration is not None else None)
        clock=row['end_s']
        if kind=='laps': row['dist_km']=distance; row['dur_min']=duration
        rows.append(row)
    return rows


def lap_window(rows,lo,hi,axis='distance'):
    start,end=('start_km','end_km') if axis=='distance' else ('start_s','end_s')
    selected=[r for r in rows if r[start] is not None and r[end] is not None and r[end]>lo+1e-6 and r[start]<hi-1e-6]
    tolerance=.002 if axis=='distance' else .01
    if not selected or abs(selected[0][start]-lo)>tolerance or abs(selected[-1][end]-hi)>tolerance: return None
    if any(r['distance_basis']!='stored_distance' or number(r['duration_min']) is None or
           number(r['distance_km']) is None for r in selected): return None
    if any(abs(a[end]-b[start])>tolerance for a,b in zip(selected,selected[1:])): return None
    distance=sum(r['distance_km'] for r in selected); seconds=sum(r['duration_min']*60 for r in selected)
    hr_rows=[r for r in selected if number(r.get('avg_hr')) is not None]
    hr_time=sum(r['duration_min']*60 for r in hr_rows)
    return {'status':'recorded_lap_aggregate','source':'laps_aligned_to_planned_window',
        'distance_km':round(distance,3),'duration_seconds':round(seconds,2),
        'pace_min_per_km':round(seconds/60/distance,3),'avg_hr':round(sum(r['avg_hr']*r['duration_min']*60 for r in hr_rows)/seconds,1) if len(hr_rows)==len(selected) else None,
        'hr_time_coverage':round(hr_time/seconds,4),'lap_ordinals':[r['ordinal'] for r in selected],
        'note':'Window follows the plan, not identified execution phases. HR uses duration-weighted lap means; recorded timer/elapsed duration depends on file source.'}


def track_window(raw,lo,hi,axis='distance'):
    points=raw if isinstance(raw,list) else []
    if len(points)<2: return {'status':'unavailable','reason':'insufficient_track_points'}
    field='dist' if axis=='distance' else 't'
    covered=seconds=distance=hr_integral=hr_time=0.0; gaps=0
    for p,q in zip(points,points[1:]):
        if not isinstance(p,dict) or not isinstance(q,dict): gaps+=1; continue
        vals=[number(p.get(k),zero=True) for k in ('t','dist')]+[number(q.get(k),zero=True) for k in ('t','dist')]
        if any(v is None for v in vals): gaps+=1; continue
        t0,d0,t1,d1=vals; dt=t1-t0; dd=d1-d0
        if dt<0 or dd<0: return {'status':'unavailable','reason':'non_monotonic_track'}
        a,b=p[field],q[field]
        if dt==0 or dt>120 or dd/dt>12:
            if b>=lo and a<=hi: gaps+=1
            continue
        if b==a:
            if not lo<=a<hi: continue
            left,right=0.0,1.0
        else:
            lower,upper=max(lo,a),min(hi,b)
            if upper<=lower: continue
            left,right=(lower-a)/(b-a),(upper-a)/(b-a)
        fraction=right-left; elapsed=dt*fraction
        covered+=(b-a)*fraction; seconds+=elapsed; distance+=dd*fraction
        h0,h1=number(p.get('hr')),number(q.get('hr'))
        if h0 is not None and h1 is not None:
            hr_integral+=(h0+(h1-h0)*(left+right)/2)*elapsed
            hr_time+=elapsed
    coverage=min(1.0,covered/(hi-lo)); complete=coverage>=.999 and gaps==0
    return {'status':'sampled_track_estimate' if complete else 'partial_track' if covered else 'unavailable',
        'source':'sampled_track_interpolation_at_planned_boundaries','coverage':round(coverage,4),'gaps_or_invalid_pairs':gaps,
        'distance_km':round(distance,3) if complete else None,'duration_seconds':round(seconds,2) if complete else None,
        'pace_min_per_km':round(seconds/60/distance,3) if complete and distance>0 else None,
        'avg_hr':round(hr_integral/hr_time,1) if complete and hr_time>0 and hr_time/seconds>=.999 else None,
        'hr_time_coverage':round(hr_time/seconds,4) if seconds else None,
        'note':'Estimate from stored samples; elapsed time includes pauses. Planned alignment does not prove actual phase changes. Gaps over 120s and invalid jumps are not interpolated.'}
