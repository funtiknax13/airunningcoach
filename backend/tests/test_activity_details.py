import asyncio
import json
from datetime import datetime, timezone
from types import SimpleNamespace

import pytest
from openai.types.chat import ChatCompletionMessage
from sqlalchemy import inspect

from app.models import Activity, ChatMessage, User, Workout
from app.services import ai_agent, coach_agent
from app.services.activity_details import ActivityDetailsArgs, get_activity_details


@pytest.fixture
def activity(db):
    user = User(email="details@example.com", password_hash="x", name="Runner", timezone="UTC",
                weekly_km=25, fitness_level="intermediate", training_days=4, easy_pace_min_km=6.5)
    db.add(user)
    db.flush()
    activity = Activity(user_id=user.id, date=datetime.now(timezone.utc), distance_km=35,
        duration_min=210, pace_min_per_km=6, avg_heart_rate=145, max_heart_rate=165,
        avg_cadence=170, elevation_gain=200, calories=900, effort="easy", source="fit",
        notes="Felt good", splits=[{"km": i, "pace": 6, "avg_hr": 145} for i in range(1, 36)],
        laps=[{"num": i, "dist_km": 1, "pace": 6} for i in range(1, 41)],
        analysis={"hr_decoupling": 3.2, "intervals": {"segments": [
            {"number": i, "pace_min_km": 5.5} for i in range(80)]}},
        track_points=[{"t": i * 30, "dist": i / 10, "ele": 100 + i, "hr": 140 + i,
                       "cad": 170, "lat": 55.123, "lon": 60.123} for i in range(12)])
    db.add(activity)
    db.flush()
    db.add(Workout(user_id=user.id, activity_id=activity.id, planned_date=activity.date,
        day_of_week=activity.date.weekday(), workout_type="long", description="Easy long run",
        distance_km=30, completion_status="approximate", notes_after="More than planned", rpe="easy"))
    db.commit()
    return user, activity


def details(db, user, activity, **kwargs):
    return get_activity_details(db, user.id, ActivityDetailsArgs(activity_id=activity.id, **kwargs))


def test_overview_has_metrics_laps_analysis_and_explicit_plan_without_loading_track(db, activity):
    user, run = activity
    result = details(db, user, run)
    assert result["effort"] == "easy" and result["max_heart_rate"] == 165
    assert result["analysis"]["hr_decoupling"] == 3.2
    assert result["laps_page"]["total"] == 40
    assert result["splits_page"]["next_offset"] == 8
    assert result["planned_workouts"][0]["distance_km"] == 30
    assert "track_points" in inspect(run).unloaded
    assert "lat" not in result and "track_points" not in result


@pytest.mark.parametrize("section,total", [("splits", 35), ("laps", 40)])
def test_pages_can_read_beyond_old_thirty_item_limit(db, activity, section, total):
    user, run = activity
    result = details(db, user, run, section=section, offset=30, limit=3)
    assert result["total"] == total and result["next_offset"] == 33
    assert len(result["data"]) == 3
    assert details(db, user, run, section=section, offset=total)["next_offset"] is None


def test_large_analysis_remains_retrievable_by_path_and_page(db, activity):
    user, run = activity
    run.analysis = {"huge": {"segments": [{"n": i, "extra": "x" * 2000} for i in range(200)]},
                    "a/b": {"~value": 42}}
    db.commit()
    overview = details(db, user, run)
    assert overview["analysis"] is not None
    assert len(json.dumps(overview, default=str)) < 30000
    page = details(db, user, run, section="analysis", analysis_path="/huge/segments", offset=150, limit=2)
    assert page["data"][0]["n"] == 150 and page["next_offset"] == 152
    nested = details(db, user, run, section="analysis", analysis_path="/huge/segments/150/extra", offset=1000, limit=100)
    assert nested["data"] == "x" * 100
    assert details(db, user, run, section="analysis", analysis_path="/a~1b/~0value")["data"] == 42
    with pytest.raises(ValueError):
        details(db, user, run, section="analysis", analysis_path="/missing")


def test_track_window_uses_km_and_never_returns_coordinates(db, activity):
    user, run = activity
    page = details(db, user, run, section="track", start_km=0.3, end_km=0.7, limit=2)
    assert page["total"] == 5
    assert [p["index"] for p in page["data"]] == [3, 4]
    assert page["data"][0]["segment_pace_min_km"] == 5
    assert page["next_offset"] == 2
    assert all("lat" not in p and "lon" not in p for p in page["data"])
    assert page["sampled_recording"]


@pytest.mark.parametrize("section", ["overview", "splits", "laps", "analysis", "track", "notes", "plan", "phase_analysis"])
def test_every_section_checks_ownership(db, activity, section):
    _, run = activity
    other = User(email="other-details@example.com", password_hash="x", name="Other")
    db.add(other)
    db.commit()
    with pytest.raises(ValueError, match="не найдена"):
        details(db, other, run, section=section)


def response(*calls, text=None):
    payload = {"role": "assistant", "content": text}
    if calls:
        payload["tool_calls"] = [{"id": str(i), "type": "function", "function": {
            "name": name, "arguments": json.dumps(args)}} for i, (name, args) in enumerate(calls)]
    return SimpleNamespace(choices=[SimpleNamespace(message=ChatCompletionMessage(**payload))], usage=None)


def scripted(monkeypatch, *replies):
    pending = list(replies)
    seen = []

    async def complete(messages):
        seen.append(json.loads(json.dumps(messages)))
        return pending.pop(0)

    monkeypatch.setattr(coach_agent, "_analysis_completion", complete)
    return seen


def test_background_analysis_reads_sections_and_saves_existing_chat_contract(db, activity, monkeypatch):
    user, run = activity
    seen = scripted(monkeypatch,
        response(("get_activity_details", {"activity_id": run.id, "section": "track", "start_km": 0.8})),
        response(text="Разбор готов: темп ровный."))
    monkeypatch.setattr(ai_agent, "SessionLocal", lambda: db)
    monkeypatch.setattr(ai_agent, "_STUB_MODE", False)
    before = db.query(Workout).count()
    assert ai_agent.analyze_new_activity(run.id, user.id) == "Разбор готов: темп ровный."
    initial = seen[0][1]["content"]
    assert '"planned_workouts"' in initial and '"hr_decoupling"' in initial
    tool = next(m for m in seen[-1] if m["role"] == "tool")
    assert json.loads(tool["content"])["data"][0]["index"] == 8
    messages = db.query(ChatMessage).order_by(ChatMessage.id).all()
    assert [m.role for m in messages] == ["user", "ai"]
    assert all(m.context_type == "auto_analysis" for m in messages)
    assert messages[-1].read is False
    assert db.query(Workout).count() == before


def test_analysis_rejects_calendar_tools_and_different_activity(db, activity, monkeypatch):
    user, run = activity
    seen = scripted(monkeypatch,
        response(("preview_calendar_change", {}), ("get_activity_details", {"activity_id": run.id + 1})),
        response(text="Разбор текущей тренировки."))
    result = asyncio.run(coach_agent.analyze_activity(user, db, run.id, "Analyze"))
    assert not result.unavailable
    tool_results = [json.loads(m["content"]) for m in seen[-1] if m["role"] == "tool"]
    assert len(tool_results) == 2 and all(r["status"] == "error" for r in tool_results)
    assert db.query(ChatMessage).count() == 0


def test_analysis_can_answer_immediately_from_overview(db, activity, monkeypatch):
    user, run = activity
    seen = scripted(monkeypatch, response(text="Данных сводки достаточно."))
    result = asyncio.run(coach_agent.analyze_activity(user, db, run.id, "Analyze"))
    assert result.reply == "Данных сводки достаточно." and not result.unavailable
    assert len(seen) == 1


def test_analysis_budget_does_not_save_partial_answer(db, activity, monkeypatch):
    user, run = activity
    scripted(monkeypatch, *[response(("get_activity_details", {"activity_id": run.id, "section": "laps"})) for _ in range(4)])
    result = asyncio.run(coach_agent.analyze_activity(user, db, run.id, "Analyze"))
    assert result.unavailable
    assert db.query(ChatMessage).count() == 0


@pytest.mark.parametrize("args", [
    {"limit": 0}, {"limit": 101}, {"offset": -1}, {"section": "track_points"},
    {"start_km": 5, "end_km": 2}, {"analysis_path": "../secret"}, {"user_id": 123},
])
def test_invalid_tool_arguments_are_rejected(args):
    with pytest.raises(ValueError):
        ActivityDetailsArgs(activity_id=1, **args)


def test_background_failure_preserves_unavailable_notice(db, activity, monkeypatch):
    user, run = activity

    async def fail(messages):
        raise RuntimeError("network unavailable")

    monkeypatch.setattr(coach_agent, "_analysis_completion", fail)
    monkeypatch.setattr(ai_agent, "SessionLocal", lambda: db)
    monkeypatch.setattr(ai_agent, "_STUB_MODE", False)
    result = ai_agent.analyze_new_activity(run.id, user.id)
    assert "недоступен" in result
    assert db.query(ChatMessage).filter(ChatMessage.role == "ai").count() == 1


def test_auto_transport_exposes_only_read_only_tool(monkeypatch):
    captured = {}
    monkeypatch.setattr(ai_agent, "_providers", lambda: [{"name": "deepseek", "model": "model"}])
    monkeypatch.setattr(ai_agent, "_client_for", lambda p: None)

    async def create(client, **kwargs):
        captured.update(kwargs)

    monkeypatch.setattr(ai_agent, "_acreate", create)
    asyncio.run(coach_agent._analysis_completion([]))
    assert [t["function"]["name"] for t in captured["tools"]] == ["get_activity_details"]
