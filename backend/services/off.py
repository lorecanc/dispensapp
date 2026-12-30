import asyncio
import logging
import time
from collections import OrderedDict
import re
from typing import Optional
from urllib.parse import urlparse

import httpx

from backend.config import (
    FDC_API_KEY,
    OFF_APP_NAME,
    OFF_APP_VERSION,
    OFF_PASS,
    OFF_PRODUCT_TYPE_DEFAULT,
    OFF_USER,
    OFF_V3_BASE_URL,
    OFF_V3_HOSTS,
    OFF_WRITE_BASE_URL,
    is_off_staging_base_url,
    off_basic_auth,
    off_user_agent,
)

logger = logging.getLogger(__name__)


def _normalize_lang(lang: str) -> str:
    raw = (lang or "it").strip().lower().replace("_", "-") or "it"
    return (raw.split("-")[0][:2] or "it")


def _parse_off_status(data: dict) -> int:
    status = data.get("status", 0)
    if isinstance(status, str):
        norm = status.strip().lower()
        if norm in ("ok", "status ok", "success"):
            return 1
        if norm == "failure":
            return 0
        result = data.get("result")
        if isinstance(result, dict):
            rid = result.get("id")
            if isinstance(rid, str) and rid.strip().lower() == "product_found":
                return 1
    try:
        return int(status)
    except (TypeError, ValueError):
        return 0


_read_client: Optional[httpx.AsyncClient] = None


def _get_client() -> httpx.AsyncClient:
    """Client httpx condiviso per le letture OFF, creato alla prima richiesta."""
    global _read_client
    if _read_client is None:
        _read_client = httpx.AsyncClient(timeout=4.0, headers={"User-Agent": off_user_agent()})
    return _read_client


def _resolve_product_source(data: dict, requested: str) -> str:
    """Deriva source/product_type da payload v3 o dal tipo richiesto.

    Cerca product_type/istanza nel payload (top-level o product); mappa
    host/istanze contenenti food/beauty/petfood/productsfacts al gemello
    corrispondente. Fallback al tipo richiesto se specifico, altrimenti
    "product" (mai "all").
    """
    candidates: list[str] = []
    if isinstance(data, dict):
        for key in ("product_type", "instance", "source"):
            val = data.get(key)
            if isinstance(val, str) and val.strip():
                candidates.append(val.strip().lower())
        product = data.get("product")
        if isinstance(product, dict):
            for key in ("product_type", "instance"):
                val = product.get(key)
                if isinstance(val, str) and val.strip():
                    candidates.append(val.strip().lower())
    for cand in candidates:
        if "beauty" in cand:
            return "beauty"
        if "petfood" in cand or "pet-food" in cand or "pet_food" in cand:
            return "petfood"
        if "productsfacts" in cand or cand == "product":
            return "product"
        if "food" in cand:
            return "food"
    if requested in ("food", "beauty", "petfood", "product"):
        return requested
    return "product"


async def _fetch_single_v3(url: str, params: dict, barcode: str) -> Optional[dict]:
    """Singolo GET v3 con max 1 retry su timeout/5xx/trasporto (~300ms)."""
    response: Optional[httpx.Response] = None
    for attempt in range(2):
        redirect_host = ""
        try:
            response = await _get_client().get(url, params=params)
        except httpx.HTTPError as exc:
            if attempt == 0:
                await asyncio.sleep(0.3)
                continue
            logger.warning("OFF fetch failed for %s: %s", barcode, exc)
            return None
        # Universal endpoint resolves sub-DBs server-side via 302 + Location
        # (live 2026-09-06: .../8001280013973?product_type=all -> 302 to
        # world.openbeautyfacts.org with the same query, which returns 200;
        # unknown barcodes get 404 directly, no redirect and no 500 quirk).
        # httpx doesn't follow redirects by default, so follow once manually,
        # only to allowlisted OFF hosts; Location already carries the query.
        if response.status_code in (301, 302, 303, 307, 308):
            location = response.headers.get("Location")
            redirect_host = (urlparse(location or "").hostname or "").lower()
            if location and urlparse(location).scheme == "https" and redirect_host in OFF_V3_HOSTS.values():
                try:
                    response = await _get_client().get(location)
                except httpx.HTTPError as exc:
                    if attempt == 0:
                        await asyncio.sleep(0.3)
                        continue
                    logger.warning("OFF fetch failed for %s: %s", barcode, exc)
                    return None
        if response.status_code >= 500:
            if attempt == 0:
                await asyncio.sleep(0.3)
                continue
            logger.warning("OFF fetch failed for %s: 5xx %s", barcode, response.status_code)
            return None
        break
    if response is None:
        return None
    if response.status_code == 404:
        return {"found": False}
    try:
        response.raise_for_status()
        data = response.json()
    except (httpx.HTTPError, ValueError) as exc:
        logger.warning("OFF fetch failed for %s: %s", barcode, exc)
        return None
    if not isinstance(data, dict):
        return None

    product = data.get("product")
    if _parse_off_status(data) != 1 or not isinstance(product, dict):
        return {"found": False}

    # pnns_groups_1: testo libero ("Milk and dairy products") o tag "en:…";
    # normalizziamo a slug lowercase con trattini per combaciare con le chiavi
    # di PNNS_TO_INTERNAL (config). Le enumerazioni con virgola ("Fish, meat
    # and eggs") perdono virgole e connettore "and": la tassonomia OFF live
    # canonizza quel gruppo come "Fish Meat Eggs" -> slug "fish-meat-eggs".
    # None se assente/vuoto/non stringa (atteso per non-food).
    raw_pnns = product.get("pnns_groups_1")
    pnns_group = None
    if isinstance(raw_pnns, str):
        slug = raw_pnns.split(":")[-1].strip().lower()
        if "," in slug:
            slug = slug.replace(",", "").replace(" and ", " ")
        pnns_group = slug.replace(" ", "-") or None

    requested = str(params.get("product_type", "all")).strip().lower() or "all"
    fallback = next((kind for kind, host in OFF_V3_HOSTS.items() if host == redirect_host), requested)
    resolved = _resolve_product_source(data, fallback)
    logger.info("OFF fetch %s requested=%s resolved=%s", barcode, requested, resolved)
    tags = product.get("categories_tags") or []
    if not isinstance(tags, list):
        tags = []

    def first(*keys: str) -> Optional[str]:
        for key in keys:
            value = product.get(key)
            if isinstance(value, str) and value.strip():
                return value.strip()
        return None

    image = first("image_front_small_url", "image_front_url", "image_url")
    if image:
        try:
            if not httpx.URL(image).host or httpx.URL(image).scheme not in ("http", "https"):
                image = None
        except httpx.InvalidURL:
            image = None
    result = {
        "barcode": barcode,
        "name": first("product_name_it", "product_name", "generic_name_it", "generic_name") or "",
        "brand": first("brands"),
        "categories": [c.split(":")[-1] for c in tags if isinstance(c, str)],
        "pnns_group": pnns_group[:64] if pnns_group else None,
        "image_url": image,
        "source": resolved,
        "product_type": resolved,
    }
    if quantity := first("quantity"):
        result["package_quantity"] = quantity
    if ingredients := first("ingredients_text_it", "ingredients_text"):
        result["ingredients"] = ingredients
    if resolved == "food":
        grade = (first("nutriscore_grade") or "").upper()
        if grade in ("A", "B", "C", "D", "E"):
            result["nutriscore_grade"] = grade
        if str(product.get("nova_group")) in ("1", "2", "3", "4"):
            result["nova_group"] = int(product["nova_group"])
    return result


_FIELDS = (
    "code,product_type,product_name_it,product_name,generic_name_it,generic_name,brands,"
    "categories_tags,pnns_groups_1,image_front_small_url,image_front_url,image_url,"
    "quantity,ingredients_text_it,ingredients_text,nutriscore_grade,nova_group"
)
# Solo dati pubblici, mai informazioni della dispensa. Ogni scansione aggiorna comunque lo storico.
_cache: OrderedDict[tuple[str, str], tuple[float, dict]] = OrderedDict()


async def _lookup_fdc(barcode: str) -> Optional[dict]:
    """USDA Branded Food Products. La ricerca testuale può restituire codici simili."""
    try:
        response = await _get_client().post(
            "https://api.nal.usda.gov/fdc/v1/foods/search",
            headers={"X-Api-Key": FDC_API_KEY},
            json={"query": barcode, "dataType": ["Branded"], "pageSize": 10},
            timeout=3.0,
        )
        response.raise_for_status()
        payload = response.json()
    except (httpx.HTTPError, ValueError):
        return None
    foods = payload.get("foods") if isinstance(payload, dict) else None
    if not isinstance(foods, list):
        return None
    for food in foods:
        if not isinstance(food, dict) or food.get("dataType") != "Branded":
            continue
        code = str(food.get("gtinUpc", ""))
        if not re.fullmatch("[0-9]{12,14}", code) or code.zfill(14) != barcode.zfill(14):
            continue
        name = food.get("description")
        if not isinstance(name, str) or not name.strip():
            continue
        result = dict(barcode=barcode, name=name.strip(), source="food", product_type="food",
                      categories=[], provider="usda")
        for key, value in (("brand", food.get("brandName") or food.get("brandOwner")),
                           ("ingredients", food.get("ingredients")),
                           ("package_quantity", food.get("packageWeight"))):
            if isinstance(value, str) and value.strip():
                result[key] = value.strip()
        if isinstance(food.get("fdcId"), int):
            result["fdc_id"] = food["fdcId"]
        return result
    return {"found": False}


async def fetch_product(
    barcode: str, product_type: str = OFF_PRODUCT_TYPE_DEFAULT
) -> Optional[dict]:
    if not re.fullmatch("[0-9]{8,14}", barcode or ""):
        return None
    requested = (product_type or OFF_PRODUCT_TYPE_DEFAULT).strip().lower() or "all"
    key = (barcode, requested)
    cached = _cache.get(key)
    if cached and time.monotonic() < cached[0]:
        return cached[1]
    params = {"product_type": requested, "fields": _FIELDS}
    try:
        result = await asyncio.wait_for(
            _fetch_single_v3(f"{OFF_V3_BASE_URL}/{barcode}", params, barcode), timeout=9
        )
        if (result == {"found": False} and requested in ("food", "all")
                and FDC_API_KEY and len(barcode) >= 12):
            result = await asyncio.wait_for(_lookup_fdc(barcode), timeout=4)
    except asyncio.TimeoutError:
        return None
    if result and result.get("found") is not False:
        _cache[key] = (time.monotonic() + 600, result)
        _cache.move_to_end(key)
        if len(_cache) > 512:
            _cache.popitem(last=False)
    return result


def resolve_write_url(product_type: Optional[str], base: str = OFF_WRITE_BASE_URL) -> str:
    pt = (product_type or "food").strip().lower() or "food"
    if is_off_staging_base_url(base):
        if pt in ("beauty", "petfood", "product"):
            # TODO(staging-twins): gemelli .net non verificati, per ora tutto a food staging.
            logger.warning(
                "OFF staging non-food POST a food staging con product_type=%s (gemelli .net non verificati)",
                pt,
            )
        return "https://world.openfoodfacts.net/cgi"
    host = {
        "food": "world.openfoodfacts.org",
        "beauty": "world.openbeautyfacts.org",
        "petfood": "world.openpetfoodfacts.org",
        "product": "world.openproductsfacts.org",
    }.get(pt, "world.openfoodfacts.org")
    return f"https://{host}/cgi"


async def contribute_product(
    code: str,
    product_name: Optional[str] = None,
    brands: Optional[str] = None,
    categories: Optional[str] = None,
    labels: Optional[str] = None,
    quantity: Optional[str] = None,
    generic_name: Optional[str] = None,
    lang: str = "it",
    comment: Optional[str] = None,
    app_uuid: Optional[str] = None,
    product_type: str = "food",
) -> dict:
    """Invia metadati a OFF (staging di default) via product_jqm2.pl.

    Usa solo campi add_* per brands/categories/labels, mai quelli nudi.
    Non logga mai la password. Ritorna {"status": int, "reason": str | None}.
    Solleva httpx.HTTPError su errori di trasporto (il chiamante mappa a 502).
    """
    base_url = resolve_write_url(product_type)
    pt = (product_type or "food").strip().lower() or "food"
    url = f"{base_url}/product_jqm2.pl"
    lang = _normalize_lang(lang)
    form: dict[str, str] = {
        "code": code,
        "user_id": OFF_USER,
        "password": OFF_PASS,
        "lc": lang,
        "lang": lang,
        "comment": comment or f"Contributo via {OFF_APP_NAME} {OFF_APP_VERSION}",
        "app_name": OFF_APP_NAME,
        "app_version": OFF_APP_VERSION,
        "product_type": pt,
    }
    if app_uuid:
        form["app_uuid"] = app_uuid
    if product_name:
        form[f"product_name_{lang}"] = product_name
    if generic_name:
        form[f"generic_name_{lang}"] = generic_name
    if brands:
        form["add_brands"] = brands
    if categories:
        form["add_categories"] = categories
    if labels:
        form["add_labels"] = labels
    if quantity:
        form["quantity"] = quantity
    user_agent = off_user_agent()
    basic_auth = off_basic_auth(base_url)
    post_kwargs: dict = {"headers": {"User-Agent": user_agent}}
    if basic_auth is not None:
        post_kwargs["auth"] = basic_auth
    try:
        async with httpx.AsyncClient(timeout=15.0) as client:
            response = await client.post(url, data=form, **post_kwargs)
            response.raise_for_status()
            data = response.json()
            if not isinstance(data, dict):
                raise ValueError("OFF unexpected response")
    except (httpx.HTTPError, ValueError) as exc:
        # Mai includere la password nei log
        logger.warning("OFF contribute failed for %s: %s", code, exc)
        raise
    status = _parse_off_status(data)
    reason = data.get("status_verbose") or data.get("reason")
    logger.info("OFF contribute for %s: status=%s", code, status)
    if status == 1:
        for key in list(_cache):
            if key[0] == code:
                _cache.pop(key, None)
    return {"status": status, "reason": reason}


async def upload_product_image(
    code: str,
    image_bytes: bytes,
    filename: str,
    mime: str,
    imagefield: str,
    product_type: str = "food",
) -> dict:
    """Invia una foto a OFF (staging di default) via product_image_upload.pl.

    Riusa credenziali OFF_USER/OFF_PASS e User-Agent app. Non logga mai
    la password né i bytes dell'immagine. Ritorna {"status": int, "reason": str | None}.
    Solleva httpx.HTTPError su errori di trasporto (il chiamante mappa a 502).
    """
    base_url = resolve_write_url(product_type)
    url = f"{base_url}/product_image_upload.pl"
    form: dict[str, str] = {
        "code": code,
        "imagefield": imagefield,
        "user_id": OFF_USER,
        "password": OFF_PASS,
    }
    user_agent = off_user_agent()
    files = {f"imgupload_{imagefield}": (filename or "upload", image_bytes, mime)}
    basic_auth = off_basic_auth(base_url)
    post_kwargs = {"data": form, "files": files, "headers": {"User-Agent": user_agent}}
    if basic_auth is not None:
        post_kwargs["auth"] = basic_auth
    try:
        async with httpx.AsyncClient(timeout=30.0) as client:
            response = await client.post(url, **post_kwargs)
            response.raise_for_status()
            data = response.json()
            if not isinstance(data, dict):
                raise ValueError("OFF unexpected response")
    except (httpx.HTTPError, ValueError) as exc:
        # Mai includere password o bytes nei log
        logger.warning("OFF image upload failed for %s (%s): %s", code, imagefield, exc)
        raise
    status = _parse_off_status(data)
    reason = data.get("status_verbose") or data.get("reason")
    logger.info("OFF image upload for %s (%s): status=%s", code, imagefield, status)
    if status == 1:
        for key in list(_cache):
            if key[0] == code:
                _cache.pop(key, None)
    return {"status": status, "reason": reason}
