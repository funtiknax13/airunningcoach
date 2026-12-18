"""Local provider-contract tests: no real keys, external calls or database."""
import httpx
import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from app.routers import tools


@pytest.fixture
def route_client(monkeypatch):
    monkeypatch.setattr(tools.settings, 'ORS_API_KEY', 'synthetic-key')
    monkeypatch.setattr(tools, '_hits', {})
    original = httpx.AsyncClient

    def setup(response):
        def provider(request):
            if isinstance(response, Exception):
                raise response
            return response
        monkeypatch.setattr(tools.httpx, 'AsyncClient', lambda **kwargs:
                            original(transport=httpx.MockTransport(provider), **kwargs))
        app = FastAPI()
        app.include_router(tools.router, prefix='/api')
        return TestClient(app)
    return setup


PAYLOAD = {'km': 5, 'start': {'lat': 55.75, 'lng': 37.61}}


@pytest.mark.parametrize('upstream,expected', [
    (httpx.Response(401, text='unauthorized'), 503),
    (httpx.Response(403, json={'error': 'forbidden'}), 503),
    (httpx.Response(429, text='rate limit'), 503),
    (httpx.Response(502, text='<html>gateway error</html>'), 502),
    (httpx.Response(200, text='<html>not GeoJSON</html>'), 502),
    (httpx.Response(200, json=[]), 502),
    (httpx.Response(200, json={'features': [None]}), 502),
    (httpx.Response(200, json={'features': [{'properties': {}, 'geometry': {}}]}), 502),
    (httpx.ConnectError('synthetic unavailable'), 502),
    (httpx.ReadTimeout('synthetic timeout'), 502),
])
def test_provider_failures_are_safe_json(route_client, upstream, expected, caplog):
    response = route_client(upstream).post('/api/tools/route', json=PAYLOAD)
    assert response.status_code == expected
    assert isinstance(response.json()['detail'], str)
    assert 'synthetic-key' not in response.text + caplog.text
    assert '55.75' not in caplog.text


def test_missing_key_and_local_limit(route_client, monkeypatch):
    client = route_client(httpx.Response(200, json={}))
    monkeypatch.setattr(tools.settings, 'ORS_API_KEY', '')
    assert client.post('/api/tools/route', json=PAYLOAD).status_code == 503
    monkeypatch.setattr(tools.settings, 'ORS_API_KEY', 'synthetic-key')
    monkeypatch.setattr(tools, 'RATE_LIMIT', 0)
    assert client.post('/api/tools/route', json=PAYLOAD).status_code == 429


def test_parameter_error_preserved(route_client):
    client = route_client(httpx.Response(400, json={'error': {'message': 'No routable point'}}))
    response = client.post('/api/tools/route', json=PAYLOAD)
    assert response.status_code == 400
    assert response.json()['detail'] == 'No routable point'


@pytest.mark.parametrize('finish', [None, {'lat': 55.76, 'lng': 37.62}])
def test_success_for_loop_and_point_to_point(route_client, finish):
    coords = [[37.61, 55.75], [37.62, 55.76]]
    client = route_client(httpx.Response(200, json={'features': [{
        'geometry': {'type': 'LineString', 'coordinates': coords},
        'properties': {'summary': {'distance': 5000}, 'ascent': 42},
    }]}))
    response = client.post('/api/tools/route', json={**PAYLOAD, 'finish': finish})
    assert response.status_code == 200
    assert response.json() == {'coords': coords, 'distance_m': 5000, 'ascent': 42, 'loop': finish is None}
