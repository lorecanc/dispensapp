"""Test unitari del rate-limit in-memory di contribute (Retry-After e cleanup)."""

import time

import pytest
from fastapi import HTTPException

import backend.routes.contribute as contribute_module


@pytest.fixture(autouse=True)
def _clean_rate_limit():
    contribute_module._RATE_LIMIT.clear()
    yield
    contribute_module._RATE_LIMIT.clear()


def test_rate_limit_allows_under_threshold():
    for _ in range(contribute_module._RATE_LIMIT_MAX):
        contribute_module._check_rate_limit("1.2.3.4")  # non deve sollevare


def test_rate_limit_429_has_retry_after_header():
    ip = "1.2.3.4"
    for _ in range(contribute_module._RATE_LIMIT_MAX):
        contribute_module._check_rate_limit(ip)
    with pytest.raises(HTTPException) as ei:
        contribute_module._check_rate_limit(ip)
    assert ei.value.status_code == 429
    retry = ei.value.headers.get("Retry-After")
    assert retry is not None, "429 deve esporre Retry-After"
    assert 1 <= int(retry) <= int(contribute_module._RATE_LIMIT_WINDOW) + 1


def test_rate_limit_is_per_ip():
    ip_a, ip_b = "10.0.0.1", "10.0.0.2"
    for _ in range(contribute_module._RATE_LIMIT_MAX):
        contribute_module._check_rate_limit(ip_a)
    # ip_a è oltre soglia, ma ip_b (diverso) non deve essere bloccato
    with pytest.raises(HTTPException):
        contribute_module._check_rate_limit(ip_a)
    contribute_module._check_rate_limit(ip_b)  # non solleva


def test_cleanup_rimuove_solo_entry_scadute(monkeypatch):
    now = time.monotonic()
    contribute_module._RATE_LIMIT["old.ip"] = [
        now - contribute_module._RATE_LIMIT_WINDOW - 10
    ]  # fuori finestra
    contribute_module._RATE_LIMIT["live.ip"] = [now]  # nella finestra
    # forza il cleanup alla prossima verifica abbassando la soglia di entry
    monkeypatch.setattr(contribute_module, "_RATE_LIMIT_MAX_ENTRIES", 0)
    contribute_module._check_rate_limit("new.ip")
    assert "old.ip" not in contribute_module._RATE_LIMIT
    assert "live.ip" in contribute_module._RATE_LIMIT
    assert "new.ip" in contribute_module._RATE_LIMIT
