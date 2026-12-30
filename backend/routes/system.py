"""Endpoint di sistema: health check per monitoring e load balancer (HF Spaces).

Esposti senza autenticazione: sono sonda di infraestructura, non parte dell'API
dominio. `/health` è la liveness (l'app gira), `/health/ready` la readiness
(l'app gira e il database risponde).
"""

from fastapi import APIRouter, Depends
from sqlalchemy import text
from sqlalchemy.orm import Session

from backend.database import get_db

router = APIRouter(tags=["system"])


@router.get("/health")
def liveness() -> dict:
    """Liveness probe: restituisce 200 finché il processo risponde."""
    return {"status": "ok"}


@router.get("/health/ready")
def readiness(db: Session = Depends(get_db)) -> dict:
    """Readiness probe: 200 solo se il database esegue una query banale."""
    db.execute(text("SELECT 1"))
    return {"status": "ready", "db": "ok"}
