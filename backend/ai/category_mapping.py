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
    "pothole": "Pothole / Road Damage",
    "potholes": "Pothole / Road Damage",
    "road_damage": "Pothole / Road Damage",
    "road damage": "Pothole / Road Damage",
    "road_crack": "Pothole / Road Damage",
    "pothole / road damage": "Pothole / Road Damage",
    "garbage": "Garbage / Waste",
    "waste": "Garbage / Waste",
    "trash": "Garbage / Waste",
    "garbage / waste": "Garbage / Waste",
    "street_light": "Street Light",
    "streetlight": "Street Light",
    "street light": "Street Light",
    "lamp": "Street Light",
    "water_leak": "Water Leakage",
    "water_leakage": "Water Leakage",
    "water leak": "Water Leakage",
    "water leakage": "Water Leakage",
    "waterlog": "Waterlogging / Drainage",
    "waterlogging": "Waterlogging / Drainage",
    "drainage": "Waterlogging / Drainage",
    "waterlogging / drainage": "Waterlogging / Drainage",
    "traffic_light": "Traffic Light / Signal",
    "traffic_signal": "Traffic Light / Signal",
    "traffic light": "Traffic Light / Signal",
    "traffic signal": "Traffic Light / Signal",
    "traffic light / signal": "Traffic Light / Signal",
    "other": "Other Civic Issue",
    "other_civic_hazard": "Other Civic Issue",
    "other civic issue": "Other Civic Issue",
}


def normalize_app_category(category_input: Optional[str]) -> str:
    """
    Normalizes any client-provided category string or identifier into the
    authoritative canonical CivicFix category string.
    """
    if not category_input:
        return "Other Civic Issue"

    cleaned = category_input.strip().lower()

    # Exact alias match
    if cleaned in CATEGORY_ALIAS_MAP:
        return CATEGORY_ALIAS_MAP[cleaned]

    # Partial substring heuristics
    if "pothole" in cleaned or "crack" in cleaned or "road" in cleaned:
        return "Pothole / Road Damage"
    if "garbage" in cleaned or "waste" in cleaned or "trash" in cleaned:
        return "Garbage / Waste"
    if "street" in cleaned and "light" in cleaned:
        return "Street Light"
    if "leak" in cleaned or "pipe" in cleaned:
        return "Water Leakage"
    if "waterlog" in cleaned or "flood" in cleaned or "drain" in cleaned:
        return "Waterlogging / Drainage"
    if "traffic" in cleaned or "signal" in cleaned:
        return "Traffic Light / Signal"

    return "Other Civic Issue"
