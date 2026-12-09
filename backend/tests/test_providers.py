import asyncio
import logging
from types import SimpleNamespace
from unittest.mock import Mock

import pytest

from app.services import ai_agent


@pytest.fixture(autouse=True)
def configured_keys(monkeypatch):
    # Old production credentials must never reactivate a retired provider.
    for name in ("GROQ_API_KEY", "CUSTOM_AI_API_KEY", "GEMINI_API_KEY"):
        monkeypatch.setattr(ai_agent.settings, name, "retired-key")
    monkeypatch.setattr(ai_agent.settings, "CUSTOM_AI_BASE_URL", "https://retired.test/v1")
    monkeypatch.setattr(ai_agent.settings, "CUSTOM_AI_MODEL", "retired-model")
    monkeypatch.setattr(ai_agent.settings, "GROQ_PROXY", "http://retired-proxy.test:8080")
    monkeypatch.setattr(ai_agent.settings, "DEEPSEEK_API_KEY", "deepseek-test-key")
    monkeypatch.setattr(ai_agent, "_clients", {})


def test_only_deepseek_is_enabled():
    assert [p["name"] for p in ai_agent._providers()] == ["deepseek"]
    assert "proxy" not in ai_agent._providers()[0]


@pytest.mark.parametrize("key", ["", "your-deepseek-api-key-here"])
def test_retired_keys_cannot_replace_missing_deepseek(monkeypatch, key):
    monkeypatch.setattr(ai_agent.settings, "DEEPSEEK_API_KEY", key)
    assert ai_agent._providers() == []
    with pytest.raises(RuntimeError):
        ai_agent._chat_sync([], 100, 0.2)


def test_client_has_no_proxy_or_hidden_retries(monkeypatch):
    factory = Mock()
    monkeypatch.setattr(ai_agent, "OpenAI", factory)
    provider = ai_agent._providers()[0]
    client = ai_agent._client_for(provider)
    assert ai_agent._client_for(provider) is client
    factory.assert_called_once()
    kwargs = factory.call_args.kwargs
    assert kwargs["base_url"] == ai_agent.settings.DEEPSEEK_BASE_URL
    assert kwargs["max_retries"] == 0
    assert kwargs["timeout"].connect == 5
    assert kwargs["timeout"].read == 45
    assert "http_client" not in kwargs


@pytest.mark.parametrize("async_request", [False, True])
def test_requests_use_full_context_and_only_deepseek(monkeypatch, async_request):
    create = Mock(return_value=SimpleNamespace(usage=None))
    client = SimpleNamespace(chat=SimpleNamespace(completions=SimpleNamespace(create=create)))
    factory = Mock(return_value=client)
    monkeypatch.setattr(ai_agent, "_client_for", factory)
    messages = [{"role": "user", "content": "full context"}]
    if async_request:
        result = asyncio.run(ai_agent._chat(messages, 700, 0.3,
            response_format={"type": "json_object"}, compact_messages=[], prefer="groq"))
    else:
        result = ai_agent._chat_sync(messages, 700, 0.3, {"type": "json_object"})
    assert result is create.return_value
    assert factory.call_args.args[0]["name"] == "deepseek"
    create.assert_called_once()
    assert create.call_args.kwargs == dict(model=ai_agent.settings.DEEPSEEK_MODEL,
        messages=messages, max_tokens=700, temperature=0.3,
        response_format={"type": "json_object"}, extra_body={"thinking": {"type": "disabled"}})


@pytest.mark.parametrize("async_request", [False, True])
def test_failure_never_falls_back_to_retired_provider(monkeypatch, async_request, caplog):
    create = Mock(side_effect=TimeoutError("timed out"))
    client = SimpleNamespace(chat=SimpleNamespace(completions=SimpleNamespace(create=create)))
    factory = Mock(return_value=client)
    monkeypatch.setattr(ai_agent, "_client_for", factory)
    with caplog.at_level(logging.INFO), pytest.raises(TimeoutError):
        if async_request:
            asyncio.run(ai_agent._chat([], 100, 0.2))
        else:
            ai_agent._chat_sync([], 100, 0.2)
    create.assert_called_once()
    factory.assert_called_once()
    assert "elapsed_s=" in caplog.text and "status=error" in caplog.text
