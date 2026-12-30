"""Test degli header di sicurezza HTTP esposti dal middleware in backend/main.py."""

import pytest
from fastapi.testclient import TestClient

import backend.main as main_module
from backend.main import app


@pytest.fixture
def client():
    return TestClient(app)


def test_security_headers_present_on_success(client):
    r = client.get("/openapi.json")
    assert r.status_code == 200
    assert r.headers.get("X-Content-Type-Options") == "nosniff"
    assert r.headers.get("X-Frame-Options") == "DENY"
    assert r.headers.get("Referrer-Policy") == "no-referrer"
    assert r.headers.get("X-Permitted-Cross-Domain-Policies") == "none"


def test_security_headers_present_on_error(client):
    # anche le risposte di errore devono portare gli header di sicurezza
    r = client.get("/api/pantries")
    assert r.status_code == 401
    assert r.headers.get("X-Content-Type-Options") == "nosniff"
    assert r.headers.get("X-Frame-Options") == "DENY"


def test_hsts_not_set_by_default(client):
    r = client.get("/openapi.json")
    assert "Strict-Transport-Security" not in r.headers


def test_hsts_set_when_enabled(client, monkeypatch):
    monkeypatch.setattr(main_module, "SECURE_HSTS", True)
    monkeypatch.setattr(main_module, "SECURE_HSTS_MAX_AGE", 12345)
    r = client.get("/openapi.json")
    hsts = r.headers.get("Strict-Transport-Security")
    assert hsts is not None
    assert "max-age=12345" in hsts
