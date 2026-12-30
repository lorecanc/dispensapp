import logging
import os
from pathlib import Path
from urllib.parse import urlparse

logger = logging.getLogger(__name__)

DEFAULT_SHELF_LIFE = {
    "yogurts": 14,
    "fresh-milk": 7,
    "pasta": 365,
    "canned-vegetables": 730,
    "rice": 365,
    "cheeses": 30,
    "eggs": 21,
    "fresh-fruits": 7,
    "fresh-vegetables": 7,
    "frozen-foods": 90,
    # nuove 16 categorie allineate OFF
    "legumes": 365,
    "uht-milk": 90,
    "cold-cuts": 14,
    "meat": 4,
    "fish": 2,
    "canned-fish": 730,
    "bread-bakery": 5,
    "flours": 180,
    "sauces-condiments": 365,
    "oils-vinegars": 540,
    "sweets-snacks": 180,
    "beverages-water": 365,
    "beverages-juices": 30,
    "coffee-tea": 365,
    "alcoholic-beverages": 1095,
    "cleaning-hygiene": 730,
    "animali": 365,
    "default": 30,
}

# Registry etichette IT allineato a ios CategoryRegistry (chiavi = DEFAULT_SHELF_LIFE senza "default")
CATEGORY_LABELS = {
    "yogurts": "Yogurt",
    "fresh-milk": "Latte fresco",
    "pasta": "Pasta",
    "canned-vegetables": "Verdure in scatola",
    "rice": "Riso",
    "cheeses": "Formaggi",
    "eggs": "Uova",
    "fresh-fruits": "Frutta fresca",
    "fresh-vegetables": "Verdura fresca",
    "frozen-foods": "Surgelati",
    "legumes": "Legumi",
    "uht-milk": "Latte UHT",
    "cold-cuts": "Salumi e affettati",
    "meat": "Carne",
    "fish": "Pesce fresco",
    "canned-fish": "Pesce in scatola",
    "bread-bakery": "Pane e prodotti da forno",
    "flours": "Farine",
    "sauces-condiments": "Salse e condimenti",
    "oils-vinegars": "Oli e aceti",
    "sweets-snacks": "Dolci e snack",
    "beverages-water": "Acqua",
    "beverages-juices": "Succhi e bevande",
    "coffee-tea": "Caffè e tè",
    "alcoholic-beverages": "Bevande alcoliche",
    "cleaning-hygiene": "Igiene e pulizia",
    "animali": "Animali",
}

# Luogo di conservazione predefinito per categoria (chiavi = CATEGORY_LABELS)
CATEGORY_STORAGE_DEFAULT: dict[str, str] = {
    # frigo
    "fresh-milk": "frigo",
    "yogurts": "frigo",
    "cheeses": "frigo",
    "cold-cuts": "frigo",
    "meat": "frigo",
    "fish": "frigo",
    "fresh-vegetables": "frigo",
    # freezer
    "frozen-foods": "freezer",
    # dispensa
    "fresh-fruits": "dispensa",
    "eggs": "dispensa",
    "uht-milk": "dispensa",
    "canned-vegetables": "dispensa",
    "canned-fish": "dispensa",
    "pasta": "dispensa",
    "rice": "dispensa",
    "legumes": "dispensa",
    "flours": "dispensa",
    "sauces-condiments": "dispensa",
    "oils-vinegars": "dispensa",
    "sweets-snacks": "dispensa",
    "bread-bakery": "dispensa",
    "beverages-water": "dispensa",
    "beverages-juices": "dispensa",
    "coffee-tea": "dispensa",
    "alcoholic-beverages": "dispensa",
    "cleaning-hygiene": "dispensa",
    "animali": "dispensa",
}

# Fallback per chiavi categoria sconosciute
DEFAULT_STORAGE = "dispensa"

# Etichette IT luoghi di conservazione
STORAGE_LOCATION_LABELS: dict[str, str] = {
    "frigo": "Frigo",
    "freezer": "Freezer",
    "dispensa": "Dispensa",
}

# Alias legacy -> canonico (normalizzazione categorie)
# es. OFF o dati legacy possono contenere "yogurt" singolare; canonical è "yogurts"
CATEGORY_ALIASES: dict[str, str] = {
    "yogurt": "yogurts",
    "yogurts": "yogurts",
    "cheese": "cheeses",
    "milk": "fresh-milk",
    "uht-milks": "uht-milk",
    "legume": "legumes",
    "cold-cut": "cold-cuts",
    "canned-fishs": "canned-fish",
    "bread": "bread-bakery",
    "flour": "flours",
    "sauce": "sauces-condiments",
    "oil": "oils-vinegars",
    "sweet": "sweets-snacks",
    "snack": "sweets-snacks",
    "water": "beverages-water",
    "juice": "beverages-juices",
    "coffee": "coffee-tea",
    "tea": "coffee-tea",
    "alcohol": "alcoholic-beverages",
    "cleaning": "cleaning-hygiene",
    "hygiene": "cleaning-hygiene",
}

# Mapping OFF tags -> categoria interna canonica (normalizzazione ampia OFF)
OFF_TO_INTERNAL: dict[str, str] = {
    # latticini / uova
    "yogurts": "yogurts",
    "yogurt": "yogurts",
    "fresh-milk": "fresh-milk",
    "milk": "fresh-milk",
    "milks": "fresh-milk",
    "pasteurized-milk": "fresh-milk",
    "uht-milk": "uht-milk",
    "uht-milks": "uht-milk",
    "cheeses": "cheeses",
    "cheese": "cheeses",
    "eggs": "eggs",
    # ortofrutta / legumi
    "fresh-fruits": "fresh-fruits",
    "fruits": "fresh-fruits",
    "fresh-vegetables": "fresh-vegetables",
    "vegetables": "fresh-vegetables",
    "legumes": "legumes",
    "pulses": "legumes",
    "lentils": "legumes",
    # dispensa secca
    "pasta": "pasta",
    "pastas": "pasta",
    "rice": "rice",
    "canned-vegetables": "canned-vegetables",
    "flours": "flours",
    "flour": "flours",
    "sauces-condiments": "sauces-condiments",
    "sauces": "sauces-condiments",
    "condiments": "sauces-condiments",
    "oils-vinegars": "oils-vinegars",
    "oils": "oils-vinegars",
    "vinegars": "oils-vinegars",
    "sweets-snacks": "sweets-snacks",
    "sweets": "sweets-snacks",
    "snacks": "sweets-snacks",
    "biscuits": "sweets-snacks",
    "chocolate": "sweets-snacks",
    # salumi / carne / pesce
    "cold-cuts": "cold-cuts",
    "charcuterie": "cold-cuts",
    "hams": "cold-cuts",
    "salamis": "cold-cuts",
    "meat": "meat",
    "meats": "meat",
    "fish": "fish",
    "fishes": "fish",
    "canned-fish": "canned-fish",
    "tuna": "canned-fish",
    "sardines": "canned-fish",
    # forno
    "bread-bakery": "bread-bakery",
    "breads": "bread-bakery",
    "bakery": "bread-bakery",
    "pastries": "bread-bakery",
    # surgelati
    "frozen-foods": "frozen-foods",
    "frozen-food": "frozen-foods",
    # bevande
    "beverages-water": "beverages-water",
    "waters": "beverages-water",
    "water": "beverages-water",
    "beverages-juices": "beverages-juices",
    "juices": "beverages-juices",
    "juice": "beverages-juices",
    "coffee-tea": "coffee-tea",
    "coffees": "coffee-tea",
    "teas": "coffee-tea",
    "coffee": "coffee-tea",
    "tea": "coffee-tea",
    "alcoholic-beverages": "alcoholic-beverages",
    "alcohol": "alcoholic-beverages",
    "wines": "alcoholic-beverages",
    "beers": "alcoholic-beverages",
    "spirits": "alcoholic-beverages",
    # igiene
    "cleaning-hygiene": "cleaning-hygiene",
    "cleaning": "cleaning-hygiene",
    "hygiene": "cleaning-hygiene",
    "detergents": "cleaning-hygiene",
    "cosmetics": "cleaning-hygiene",
    "cosmetic": "cleaning-hygiene",
    "shampoos": "cleaning-hygiene",
    "soaps": "cleaning-hygiene",
    "toothpastes": "cleaning-hygiene",
    # beauty / cura persona (openbeautyfacts) -> Igiene e Casa
    "makeup": "cleaning-hygiene",
    "make-up": "cleaning-hygiene",
    "makeups": "cleaning-hygiene",
    "skincare": "cleaning-hygiene",
    "skin-care": "cleaning-hygiene",
    "hair-care": "cleaning-hygiene",
    "haircare": "cleaning-hygiene",
    "personal-care": "cleaning-hygiene",
    # pet-food first-class (categoria "animali"): varianti OFF normalizzate
    # alla chiave di registry "animali" (comparto dedicato "Animali")
    "dog-food": "animali",
    "dog-foods": "animali",
    "cat-food": "animali",
    "cat-foods": "animali",
    "pet-food": "animali",
    "pet-foods": "animali",
    "petfood": "animali",
}

# Tag generici Open Products Facts: da soli valgono "nessuna categoria"
# (uso futuro T3: se solo-generici -> defer None, mai cleaning-hygiene).
# La regola substring "productsfacts" senza qualificatore vive in T3, non qui.
GENERIC_OPF: set[str] = {
    "product",
    "products",
    "open-products-facts",
    "openproductsfacts",
}

# Tag/gruppi solo-cibo-umano (uso futuro T3 per disambiguare vs pet-food).
HUMAN_FOOD_ONLY: set[str] = {
    "tuna",
    "sardines",
    "canned-fish",
    "fish",
    "meat",
    "fish-meat-eggs",
}

# pnns_groups_1 OFF -> categoria interna (mappa grossolana; chiavi = slug dei
# 9 valori possibili di groups_1; "composite-foods" escluso intenzionalmente
# perché troppo generico)
PNNS_TO_INTERNAL: dict[str, str] = {
    # "Fish, meat and eggs" -> mappato su carne (scelta grossolana: il gruppo
    # mescola proteine animali; il reparto interno più frequente è la carne)
    "fish-meat-eggs": "meat",
    "milk-and-dairy-products": "fresh-milk",
    "sugary-snacks": "sweets-snacks",
    "salty-snacks": "sweets-snacks",
    "fruits-and-vegetables": "fresh-vegetables",
    "cereals-and-potatoes": "pasta",
    "fat-and-sauces": "oils-vinegars",
    "beverages": "beverages-juices",
}


def normalize_category(key: str | None) -> str | None:
    """Normalizza chiave categoria a forma canonica (lower, alias)."""
    if key is None:
        return None
    k = key.strip().lower()
    if not k:
        return None
    # gestisce prefisso lingua tipo "en:yogurt" già splittato altrove, ma per sicurezza
    k = k.split(":")[-1].strip().lower()
    # prima OFF_TO_INTERNAL, poi CATEGORY_ALIASES
    k = OFF_TO_INTERNAL.get(k, k)
    return CATEGORY_ALIASES.get(k, k)


# Comparti supermercato — ordine di percorrenza corsie
SUPER_MARKET_COMPARTMENTS: list[str] = [
    "Ortofrutta",
    "Latticini e Uova",
    "Salumi e Formaggi",
    "Carne e Pesce",
    "Surgelati",
    "Dispensa Secca",
    "Bevande",
    "Cantina",
    "Forno e Panetteria",
    "Igiene e Casa",
    "Animali",
]

# Categoria interna -> comparto
COMPARTMENT_MAP: dict[str, str] = {
    "fresh-fruits": "Ortofrutta",
    "fresh-vegetables": "Ortofrutta",
    "yogurts": "Latticini e Uova",
    "fresh-milk": "Latticini e Uova",
    "uht-milk": "Latticini e Uova",
    "eggs": "Latticini e Uova",
    "cheeses": "Salumi e Formaggi",
    "cold-cuts": "Salumi e Formaggi",
    "meat": "Carne e Pesce",
    "fish": "Carne e Pesce",
    "canned-fish": "Dispensa Secca",
    "frozen-foods": "Surgelati",
    "pasta": "Dispensa Secca",
    "rice": "Dispensa Secca",
    "legumes": "Dispensa Secca",
    "canned-vegetables": "Dispensa Secca",
    "flours": "Dispensa Secca",
    "sauces-condiments": "Dispensa Secca",
    "oils-vinegars": "Dispensa Secca",
    "sweets-snacks": "Dispensa Secca",
    "beverages-water": "Bevande",
    "beverages-juices": "Bevande",
    "coffee-tea": "Bevande",
    "alcoholic-beverages": "Cantina",
    "bread-bakery": "Forno e Panetteria",
    "cleaning-hygiene": "Igiene e Casa",
    "animali": "Animali",
}

# DATABASE_URL configurabile via env var; default risolto come path assoluto
# rispetto al file (non CWD) per evitare file sparsi in directory diverse.
_DEFAULT_DB_PATH = Path(__file__).resolve().parent.parent / "inventory.db"
DATABASE_URL = os.getenv("DATABASE_URL", f"sqlite:///{_DEFAULT_DB_PATH}")

# --- Security header HTTP ---
# HSTS va inviato solo in produzione HTTPS: su http://localhost i browser lo
# ignorano, ma lo abilitiamo solo esplicitamente per evitare sorprese in dev.
SECURE_HSTS = os.getenv("SECURE_HSTS", "false").lower() in ("1", "true", "yes", "on")
SECURE_HSTS_MAX_AGE = int(os.getenv("SECURE_HSTS_MAX_AGE", "31536000"))

# Rate-limit contribute (in-memory per IP). Default prudenti, configurabili via env.
RATE_LIMIT_MAX = int(os.getenv("RATE_LIMIT_MAX", "10"))
RATE_LIMIT_WINDOW = float(os.getenv("RATE_LIMIT_WINDOW", "60"))
# API v3 universale (copre food + progetti gemelli via product_type).
_OFF_V3_DEFAULT = "https://world.openfoodfacts.org/api/v3/product"
_OFF_V3_ALLOWED_HOSTS = {
    "world.openfoodfacts.org",
    "world.openbeautyfacts.org",
    "world.openpetfoodfacts.org",
    "world.openproductsfacts.org",
}
_raw_off_v3_base_url = os.getenv("OFF_V3_BASE_URL", _OFF_V3_DEFAULT).rstrip("/")
_parsed_v3 = urlparse(_raw_off_v3_base_url)
_v3_host = (_parsed_v3.hostname or "").lower()
_v3_valid = _parsed_v3.scheme == "https" and _v3_host in _OFF_V3_ALLOWED_HOSTS
if not _v3_valid:
    logger.warning(
        "OFF_V3_BASE_URL non valido o insicuro (%s): fallback a default",
        _raw_off_v3_base_url,
    )
OFF_V3_BASE_URL = _raw_off_v3_base_url if _v3_valid else _OFF_V3_DEFAULT
OFF_PRODUCT_TYPE_DEFAULT = os.getenv("OFF_PRODUCT_TYPE_DEFAULT", "all")
# Fallback host per product_type esplicito (produzione + diagnostica):
# usato da services/off.py al fallimento del primo GET v3.
OFF_V3_HOSTS: dict[str, str] = {
    "food": "world.openfoodfacts.org",
    "beauty": "world.openbeautyfacts.org",
    "petfood": "world.openpetfoodfacts.org",
    "product": "world.openproductsfacts.org",
}
# Scrittura OFF (contribuzione metadati): default staging .net, prod .org solo via env.
_off_write_default = "https://world.openfoodfacts.net/cgi"
_off_write_requested = os.getenv("OFF_WRITE_ENABLED", "false").lower() in ("1", "true", "yes", "on")
_raw_off_write_base_url = os.getenv("OFF_WRITE_BASE_URL", _off_write_default).rstrip("/")
_parsed = urlparse(_raw_off_write_base_url)
_host = (_parsed.hostname or "").lower()
_host_ok = (
    _host in ("openfoodfacts.org", "openfoodfacts.net")
    or _host.endswith(".openfoodfacts.org")
    or _host.endswith(".openfoodfacts.net")
    or _host in ("openbeautyfacts.org", "openpetfoodfacts.org", "openproductsfacts.org")
    or _host.endswith(".openbeautyfacts.org")
    or _host.endswith(".openpetfoodfacts.org")
    or _host.endswith(".openproductsfacts.org")
)
_scheme_ok = _parsed.scheme == "https" or (
    _parsed.scheme == "http" and _host in ("localhost", "127.0.0.1")
)
_off_write_valid = _host_ok and _scheme_ok
if not _off_write_valid:
    logger.warning(
        "OFF_WRITE_BASE_URL non valido o insicuro (%s): fallback a staging default",
        _raw_off_write_base_url,
    )
OFF_WRITE_BASE_URL = _raw_off_write_base_url if _off_write_valid else _off_write_default
_off_write_insecure = not _off_write_valid
OFF_USER = os.getenv("OFF_USER", "")
OFF_PASS = os.getenv("OFF_PASS", "")
OFF_APP_NAME = os.getenv("OFF_APP_NAME", "Dispensa")
OFF_APP_VERSION = os.getenv("OFF_APP_VERSION", "0.1.0")
OFF_CONTACT_EMAIL = os.getenv("OFF_CONTACT_EMAIL", "")
# Basic auth dello staging OFF (world.openfoodfacts.net protetto da off:off).
# Separata dall'account applicativo OFF_USER/OFF_PASS (su staging usare un
# account creato sullo staging, non quello di prod). Overridabile via env.
OFF_STAGING_BASIC_USER = os.getenv("OFF_STAGING_BASIC_USER", "off")
OFF_STAGING_BASIC_PASS = os.getenv("OFF_STAGING_BASIC_PASS", "off")


def is_off_staging_base_url(url: str | None = None) -> bool:
    """True se l'host è lo staging OFF (*.openfoodfacts.net)."""
    raw = url if url is not None else OFF_WRITE_BASE_URL
    try:
        host = (urlparse(raw).hostname or "").lower()
    except (TypeError, ValueError):
        return False
    return host == "openfoodfacts.net" or host.endswith(".openfoodfacts.net")


def off_basic_auth(url: str | None = None) -> tuple[str, str] | None:
    """Credenziali Basic solo per staging OFF, altrimenti None."""
    if not is_off_staging_base_url(url):
        return None
    if not OFF_STAGING_BASIC_USER or not OFF_STAGING_BASIC_PASS:
        return None
    return (OFF_STAGING_BASIC_USER, OFF_STAGING_BASIC_PASS)


def off_user_agent() -> str:
    """User-Agent con nome/versione app e contatto opzionale."""
    base = f"{OFF_APP_NAME}/{OFF_APP_VERSION}"
    contact = OFF_CONTACT_EMAIL.strip() if OFF_CONTACT_EMAIL else ""
    return f"{base} ({contact})" if contact else base


if _off_write_requested and (not OFF_USER or not OFF_PASS):
    logger.warning("OFF_WRITE_ENABLED ma credenziali OFF_USER/OFF_PASS mancanti: scrittura disabilitata")
OFF_WRITE_ENABLED = _off_write_requested and bool(OFF_USER and OFF_PASS) and not _off_write_insecure
# CORS allowlist ristretta: solo localhost per sviluppo + domini da env var.
# Imposta CORS_ORIGINS come lista comma-separated, es:
#   CORS_ORIGINS="https://app.example.com,https://admin.example.com"
# Se non impostata, sono permessi solo gli origin di sviluppo.
_env_origins = [o.strip() for o in os.getenv("CORS_ORIGINS", "").split(",") if o.strip()]
CORS_ORIGINS = [
    "http://localhost:3000",
    "http://localhost:5173",
    "http://localhost:8000",
    "http://127.0.0.1:3000",
    "http://127.0.0.1:5173",
    "http://127.0.0.1:8000",
] + _env_origins
EXPIRING_SOON_DAYS = 3
ESTIMATED_NOTE = "⚠️ Scadenza stimata, potrebbe scadere prima"

FDC_API_KEY = os.getenv("FDC_API_KEY", "").strip()
