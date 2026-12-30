"""Test degli endpoint di health check (/health, /health/ready)."""

import pytest
from fastapi.testclient import TestClient

from backend.main import app


@pytest.fixture
def client():
    return TestClient(app)


def test_liveness_returns_ok(client):
    r = client.get("/health")
    assert r.status_code == 200
    assert r.json() == {"status": "ok"}


def test_liveness_is_public_no_auth(client):
    # nessun header X-Pantry-Token / Authorization: deve rispondere comunque 200
    r = client.get("/health")
    assert r.status_code == 200


def test_readiness_checks_db(client, db_session):
    # db_session attivo sull'engine in-memory condiviso col client di conftest
    r = client.get("/health/ready")
    assert r.status_code == 200
    body = r.json()
    assert body["status"] == "ready"
    assert body["db"] == "ok"


def test_health_brings_security_headers(client):
    r = client.get("/health")
    assert r.headers.get("X-Content-Type-Options") == "nosniff"
