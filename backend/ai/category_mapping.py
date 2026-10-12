import os
from typing import Dict, List, Optional

# Default validation confidence threshold for Phase 7C (configurable via env)
DEFAULT_VALIDATION_THRESHOLD = float(
    os.getenv("CIVICFIX_VALIDATION_CONFIDENCE_THRESHOLD", "0.40")
)

# YOLO Candidate 1 class IDs (0..6) mapped to CivicFix Application Categories
YOLO_CLASS_ID_TO_APP_CATEGORY: Dict[int, str] = {
    0: "Pothole / Road Damage",      # pothole
    1: "Pothole / Road Damage",      # road_crack
    2: "Garbage / Waste",            # garbage_waste
    3: "Street Light",               # street_light
    4: "Water Leakage",              # water_leak
    5: "Waterlogging / Drainage",    # waterlog
    6: "Traffic Light / Signal",     # traffic_light
}

# YOLO Candidate 1 class names mapped to CivicFix Application Categories
YOLO_CLASS_NAME_TO_APP_CATEGORY: Dict[str, str] = {
    "pothole": "Pothole / Road Damage",
    "road_crack": "Pothole / Road Damage",
    "garbage_waste": "Garbage / Waste",
    "street_light": "Street Light",
    "water_leak": "Water Leakage",
    "waterlog": "Waterlogging / Drainage",
    "traffic_light": "Traffic Light / Signal",
}

# All canonical CivicFix Application Categories
CANONICAL_APP_CATEGORIES: List[str] = [
    "Pothole / Road Damage",
    "Garbage / Waste",
    "Street Light",
    "Water Leakage",
    "Waterlogging / Drainage",
    "Traffic Light / Signal",
    "Other Civic Issue",
]

# Aliases mapping for user/client inputs to canonical category strings
CATEGORY_ALIAS_MAP: Dict[str, str] = {
    # Pothole / Road Damage
    "pothole": "Pothole / Road Damage",
    "potholes": "Pothole / Road Damage",
    "road_damage": "Pothole / Road Damage",
    "road damage": "Pothole / Road Damage",
    "road-damage": "Pothole / Road Damage",
    "road_crack": "Pothole / Road Damage",
    "road crack": "Pothole / Road Damage",
    "road-crack": "Pothole / Road Damage",
    "crack": "Pothole / Road Damage",
    "cracks": "Pothole / Road Damage",
    "road_cracks": "Pothole / Road Damage",
    "road cracks": "Pothole / Road Damage",
    "road-cracks": "Pothole / Road Damage",
    "pothole / road damage": "Pothole / Road Damage",
    "pothole/road damage": "Pothole / Road Damage",
    "pothole / road_damage": "Pothole / Road Damage",
    # Garbage / Waste
    "garbage": "Garbage / Waste",
    "waste": "Garbage / Waste",
    "trash": "Garbage / Waste",
    "garbage / waste": "Garbage / Waste",
    "garbage/waste": "Garbage / Waste",
    "garbage_waste": "Garbage / Waste",
    "garbage-waste": "Garbage / Waste",
    "garbage / waste dump": "Garbage / Waste",
    "garbage/waste dump": "Garbage / Waste",
    "garbage waste dump": "Garbage / Waste",
    "waste dump": "Garbage / Waste",
    # Street Light
    "street_light": "Street Light",
    "streetlight": "Street Light",
    "street light": "Street Light",
    "street-light": "Street Light",
    "lamp": "Street Light",
    "street lamp": "Street Light",
    "street_lamp": "Street Light",
    "streetlight outage / dark spot": "Street Light",
    "streetlight outage/dark spot": "Street Light",
    "streetlight outage": "Street Light",
    "street light outage": "Street Light",
    "dark spot": "Street Light",
    # Water Leakage
    "water_leak": "Water Leakage",
    "water_leakage": "Water Leakage",
    "water leak": "Water Leakage",
    "water leakage": "Water Leakage",
    "water-leak": "Water Leakage",
    "water-leakage": "Water Leakage",
    "pipe_leak": "Water Leakage",
    "pipe leak": "Water Leakage",
    "water supply / leakage": "Water Leakage",
    "water supply/leakage": "Water Leakage",
    "water supply leakage": "Water Leakage",
    "water supply": "Water Leakage",
    # Waterlogging / Drainage
    "waterlog": "Waterlogging / Drainage",
    "waterlogging": "Waterlogging / Drainage",
    "water_logging": "Waterlogging / Drainage",
    "drainage": "Waterlogging / Drainage",
    "waterlogging / drainage": "Waterlogging / Drainage",
    "waterlogging/drainage": "Waterlogging / Drainage",
    "waterlogging_drainage": "Waterlogging / Drainage",
    "drainage / sewage overflow": "Waterlogging / Drainage",
    "drainage/sewage overflow": "Waterlogging / Drainage",
    "drainage sewage overflow": "Waterlogging / Drainage",
    "drainage / sewage": "Waterlogging / Drainage",
    "sewage overflow": "Waterlogging / Drainage",
    # Traffic Light / Signal
    "traffic_light": "Traffic Light / Signal",
    "traffic_signal": "Traffic Light / Signal",
    "traffic light": "Traffic Light / Signal",
    "traffic signal": "Traffic Light / Signal",
    "traffic-light": "Traffic Light / Signal",
    "traffic-signal": "Traffic Light / Signal",
    "traffic light / signal": "Traffic Light / Signal",
    "traffic light/signal": "Traffic Light / Signal",
    "traffic_light_signal": "Traffic Light / Signal",
    "traffic light malfunction": "Traffic Light / Signal",
    "traffic light malfunction / outage": "Traffic Light / Signal",
    "traffic light outage": "Traffic Light / Signal",
    "traffic signal malfunction": "Traffic Light / Signal",
    "traffic light issue": "Traffic Light / Signal",
    "traffic light broken": "Traffic Light / Signal",
    "traffic signal broken": "Traffic Light / Signal",
    "traffic signal outage": "Traffic Light / Signal",
    # Other Civic Issue & 8th Category (Construction / Public Works / Open Manhole)
    "other": "Other Civic Issue",
    "other_civic_hazard": "Other Civic Issue",
    "other civic issue": "Other Civic Issue",
    "other_civic_issue": "Other Civic Issue",
    "other-civic-issue": "Other Civic Issue",
    "construction": "Other Civic Issue",
    "construction / public works": "Other Civic Issue",
    "construction/public works": "Other Civic Issue",
    "construction_public_works": "Other Civic Issue",
    "construction-public-works": "Other Civic Issue",
    "public works": "Other Civic Issue",
    "public_works": "Other Civic Issue",
    "open manhole": "Other Civic Issue",
    "open_manhole": "Other Civic Issue",
    "manhole": "Other Civic Issue",
    "excavation": "Other Civic Issue",
    "road excavation": "Other Civic Issue",
}


def normalize_app_category(category_input: Optional[str]) -> str:
    """
    Normalizes any client-provided category string or identifier into the
    authoritative canonical CivicFix category string.
    """
    if not category_input:
        return "Other Civic Issue"

    raw = category_input.strip()
    if raw in CANONICAL_APP_CATEGORIES:
        return raw

    cleaned = raw.lower()
    if not cleaned:
        return "Other Civic Issue"

    # Exact alias match
    if cleaned in CATEGORY_ALIAS_MAP:
        return CATEGORY_ALIAS_MAP[cleaned]

    # Normalized punctuation match (replace hyphens/underscores/slashes with spaces)
    spaced = cleaned.replace("-", " ").replace("_", " ").replace("/", " ")
    spaced = " ".join(spaced.split())
    if spaced in CATEGORY_ALIAS_MAP:
        return CATEGORY_ALIAS_MAP[spaced]

    # Partial substring heuristics (avoid greedy matching of generic words like 'road')
    if "pothole" in cleaned or "crack" in cleaned or "road damage" in cleaned or "road defect" in cleaned:
        return "Pothole / Road Damage"
    if "garbage" in cleaned or "waste" in cleaned or "trash" in cleaned or "litter" in cleaned:
        return "Garbage / Waste"
    if ("street" in cleaned and "light" in cleaned) or "lamp" in cleaned:
        return "Street Light"
    if "leak" in cleaned or "pipe burst" in cleaned or "burst pipe" in cleaned:
        return "Water Leakage"
    if "waterlog" in cleaned or "flood" in cleaned or "drain" in cleaned:
        return "Waterlogging / Drainage"
    if "traffic" in cleaned or "signal" in cleaned:
        return "Traffic Light / Signal"

    return "Other Civic Issue"


def is_recognized_category(category_input: Optional[str]) -> bool:
    """
    Determines whether a category input is an exact canonical category
    or an authoritative recognized alias.
    """
    if not category_input:
        return False
    raw = category_input.strip()
    if raw in CANONICAL_APP_CATEGORIES:
        return True
    cleaned = raw.lower()
    if cleaned in CATEGORY_ALIAS_MAP:
        return True
    spaced = " ".join(cleaned.replace("-", " ").replace("_", " ").replace("/", " ").split())
    if spaced in CATEGORY_ALIAS_MAP:
        return True
    return False

