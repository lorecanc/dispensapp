import anyio.to_thread
import logging
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Path
from sqlalchemy.orm import Session

from backend.database import get_db
from backend.models import ScanHistory
from backend.schemas import ScanRequest, ScanResponse
from backend.services.compartment import _log_safe, suggest_category
from backend.services.off import fetch_product

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/api", tags=["scan"])


@router.post("/scan", response_model=ScanResponse)
async def scan_barcode(body: ScanRequest, db: Session = Depends(get_db)):
    return await _lookup(body.barcode, db)


@router.get("/products/{barcode}", response_model=ScanResponse)
async def product_details(barcode: str = Path(pattern=r"^[0-9]{8,14}$")):
    """Apertura esplicita della scheda, senza registrare una nuova scansione."""
    return await _lookup(barcode, None)


async def _lookup(code: str, db: Session | None):
    result = await fetch_product(code)

    if result is None:
        raise HTTPException(
            status_code=502,
            detail="Errore di comunicazione con i database dei prodotti. Riprova tra poco.",
        )

    if result.get("found") is False:
        return ScanResponse(
            found=False,
            barcode=code,
            message="Prodotto non trovato nei database dei prodotti",
        )

    # Suggerimento categoria interna (tag OFF + gruppo PNNS + source); None-safe:
    # suggest_category tollera input mancanti e ritorna None senza match.
    suggested = suggest_category(
        result.get("categories"),
        result.get("pnns_group"),
        source=result.get("source"),
        product_type=result.get("product_type"),
    )

    # Hook ScanHistory: increment times_scanned or create
    def persist_history() -> None:
        try:
            barcode = result.get("barcode") or code
            name = result.get("name") or ""
            categories = result.get("categories") or []
            category = suggested or (categories[0] if categories else None)
            source = result.get("source")
            product_type = result.get("product_type")
            existing = db.query(ScanHistory).filter(ScanHistory.barcode == barcode).first()
            now = datetime.now(timezone.utc)
            if existing:
                existing.times_scanned = (existing.times_scanned or 0) + 1
                # update name/category to latest OFF data if provided
                if name:
                    existing.name = name
                if category:
                    existing.category = category
                if source:
                    existing.source = source
                if product_type:
                    existing.product_type = product_type
                existing.last_scanned_at = now
            else:
                # ensure name not empty for NOT NULL constraint; fallback to barcode
                hist = ScanHistory(
                    barcode=barcode,
                    name=name or barcode,
                    category=category,
                    source=source,
                    product_type=product_type,
                    times_scanned=1,
                    last_scanned_at=now,
                )
                db.add(hist)
            db.commit()
        except Exception:
            # ScanHistory non deve bloccare la scansione
            try:
                db.rollback()
            except Exception:
                pass
            logger.exception("Errore salvataggio ScanHistory per %s", code)

    # Session SQLAlchemy sincrona: eseguita in un worker thread per non
    # bloccare l'event loop; nessun oggetto ORM esce dal thread.
    if db is not None:
        await anyio.to_thread.run_sync(persist_history)

    if suggested is None:
        # Audit fallback: solo barcode + source, nessun PII (no name/brand).
        logger.warning(
            "scan suggest fallback None barcode=%s source=%s",
            _log_safe(code, 32),
            _log_safe(result.get("source"), 32),
        )

    return ScanResponse(
        found=True,
        nova_group=result.get("nova_group"),
        nutriscore_grade=result.get("nutriscore_grade"),
        ingredients=result.get("ingredients"),
        package_quantity=result.get("package_quantity"),
        fdc_id=result.get("fdc_id"),
        provider=result.get("provider"),
        barcode=result["barcode"],
        name=result.get("name", ""),
        brand=result.get("brand"),
        categories=result.get("categories", []),
        image_url=result.get("image_url"),
        suggested_category=suggested,
        source=result.get("source"),
        product_type=result.get("product_type"),
        pnns_group=result.get("pnns_group"),
    )
