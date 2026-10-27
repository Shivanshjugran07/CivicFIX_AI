"""
CivicFix AI — Smart Route Phase 5: City Assist & Essential Places Service

Provides provider-backed discovery for:
1. Essential Stops: Fuel, EV charging, Pharmacies, ATMs, Public toilets, Parking.
2. Hungry Mode: Restaurants, cafes, and eateries.
3. Walk & Explore: Parks, tourist attractions, and public places.

Design Rules:
1. Truthful data only: Never invent ratings, opening hours, prices, phone numbers, or availability.
2. Provider-backed: Queries Geoapify Places API v2 with automatic fallback to OpenStreetMap Nominatim.
3. Resilient in-memory cache: Thread-safe 10-minute cache to respect rate limits.
4. Input validation: Validates latitude [-90, 90] and longitude [-180, 180], rejecting Null Island.
5. Standard library urllib / requests isolation: Provides mock hooks for isolated unit testing.
6. Structured POI discovery: Falls back to structured OSM amenity/leisure/tourism tags so actual POIs are found.
"""

import logging
import math
import os
import threading
import time
from typing import Any, Callable, Dict, List, Optional, Tuple
import requests

logger = logging.getLogger("civicfix.city_places")

# ---------------- Configuration ----------------
GEOAPIFY_PLACES_URL = "https://api.geoapify.com/v2/places"
NOMINATIM_SEARCH_URL = "https://nominatim.openstreetmap.org/search"
GEOAPIFY_TIMEOUT_SECONDS = int(os.getenv("GEOAPIFY_TIMEOUT_SECONDS", "6"))
CITY_PLACES_CACHE_TTL_SECONDS = int(os.getenv("CITY_PLACES_CACHE_TTL_SECONDS", "600"))  # 10 minutes

# Canonical category mapping with structured OSM tags
CITY_PLACE_CATEGORIES: Dict[str, Dict[str, Any]] = {
    "fuel": {
        "label": "Petrol Station",
        "geoapify": "service.vehicle.fuel",
        "osm": "fuel",
        "osm_tag": ("amenity", "fuel"),
        "default_name": "Petrol Station",
    },
    "ev_charging": {
        "label": "EV Charging Station",
        "geoapify": "service.vehicle.charging_station",
        "osm": "charging_station",
        "osm_tag": ("amenity", "charging_station"),
        "default_name": "EV Charging Station",
    },
    "pharmacy": {
        "label": "Pharmacy",
        "geoapify": "healthcare.pharmacy",
        "osm": "pharmacy",
        "osm_tag": ("amenity", "pharmacy"),
        "default_name": "Pharmacy",
    },
    "atm": {
        "label": "ATM & Banking",
        "geoapify": "service.financial.atm,service.financial.bank",
        "osm": "atm",
        "osm_tag": ("amenity", "atm"),
        "default_name": "ATM",
    },
    "toilet": {
        "label": "Public Toilet",
        "geoapify": "amenity.toilet",
        "osm": "toilets",
        "osm_tag": ("amenity", "toilets"),
        "default_name": "Public Restroom",
    },
    "parking": {
        "label": "Parking Facility",
        "geoapify": "parking.cars,parking",
        "osm": "parking",
        "osm_tag": ("amenity", "parking"),
        "default_name": "Parking Area",
    },
    "restaurant": {
        "label": "Restaurant",
        "geoapify": "catering.restaurant,catering.fast_food",
        "osm": "restaurant",
        "osm_tag": ("amenity", "restaurant"),
        "default_name": "Restaurant",
    },
    "cafe": {
        "label": "Cafe",
        "geoapify": "catering.cafe",
        "osm": "cafe",
        "osm_tag": ("amenity", "cafe"),
        "default_name": "Cafe",
    },
    "park": {
        "label": "Park & Garden",
        "geoapify": "leisure.park",
        "osm": "park",
        "osm_tag": ("leisure", "park"),
        "default_name": "Public Park",
    },
    "attraction": {
        "label": "Tourist Attraction",
        "geoapify": "tourism.sights,tourism.attraction",
        "osm": "attraction",
        "osm_tag": ("tourism", "attraction"),
        "default_name": "Attraction",
    },
}

CITY_PLACES_DISCLAIMER = (
    "Place locations, services, opening hours, and contact details are provided for "
    "navigation assistance from public mapping providers. CivicFix does not guarantee live "
    "availability, pricing, or operating hours."
)

# In-memory thread-safe cache: (round(lat, 3), round(lon, 3), category, query_str) -> (timestamp, payload)
_city_places_cache: Dict[Tuple[float, float, str, str], Tuple[float, List[Dict[str, Any]]]] = {}
_city_places_cache_lock = threading.Lock()

# Mock override hook for testing
_city_places_provider_override: Optional[
    Callable[[float, float, str, int, Optional[str]], Optional[List[Dict[str, Any]]]]
] = None


def set_city_places_provider_override(
    fn: Optional[
        Callable[[float, float, str, int, Optional[str]], Optional[List[Dict[str, Any]]]]
    ]
) -> None:
    """Sets a mock provider override function for testing without network requests."""
    global _city_places_provider_override
    _city_places_provider_override = fn


def clear_city_places_cache() -> None:
    """Clears the in-memory places cache."""
    with _city_places_cache_lock:
        _city_places_cache.clear()


def is_valid_place_coordinate(lat: Optional[float], lon: Optional[float]) -> bool:
    """Validates geographic latitude and longitude bounds."""
    if lat is None or lon is None:
        return False
    try:
        lat_f = float(lat)
        lon_f = float(lon)
    except (ValueError, TypeError):
        return False
    if math.isnan(lat_f) or math.isnan(lon_f) or math.isinf(lat_f) or math.isinf(lon_f):
        return False
    if not (-90.0 <= lat_f <= 90.0 and -180.0 <= lon_f <= 180.0):
        return False
    if abs(lat_f) < 1e-6 and abs(lon_f) < 1e-6:
        # Null Island rejection
        return False
    return True


def haversine_distance_meters(
    lat1: float, lon1: float, lat2: float, lon2: float
) -> float:
    """Calculates great-circle distance between two GPS coordinates in meters."""
    r = 6371000.0
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    delta_phi = math.radians(lat2 - lat1)
    delta_lambda = math.radians(lon2 - lon1)

    a = (
        math.sin(delta_phi / 2.0) ** 2
        + math.cos(phi1) * math.cos(phi2) * math.sin(delta_lambda / 2.0) ** 2
    )
    c = 2.0 * math.atan2(math.sqrt(a), math.sqrt(1.0 - a))
    return r * c


def fetch_nearby_city_places(
    lat: float,
    lon: float,
    category: str,
    radius_meters: int = 5000,
    limit: int = 10,
    query: Optional[str] = None,
    force_refresh: bool = False,
) -> Dict[str, Any]:
    """
    Fetches real places matching the specified category from Geoapify Places API v2,
    with automatic fallback to OpenStreetMap Nominatim.
    """
    if not is_valid_place_coordinate(lat, lon):
        return {
            "code": "InvalidCoordinates",
            "category": category,
            "results": [],
            "disclaimer": CITY_PLACES_DISCLAIMER,
        }

    norm_cat = (category or "").strip().lower()
    if norm_cat not in CITY_PLACE_CATEGORIES:
        return {
            "code": "InvalidCategory",
            "category": category,
            "results": [],
            "disclaimer": CITY_PLACES_DISCLAIMER,
        }

    clamped_radius = max(500, min(radius_meters, 25000))
    clamped_limit = max(1, min(limit, 20))
    clean_query = (query or "").strip().lower()

    cache_key = (
        round(float(lat), 3),
        round(float(lon), 3),
        norm_cat,
        clean_query,
    )
    now = time.time()

    # 1. Check in-memory cache
    if not force_refresh:
        with _city_places_cache_lock:
            if cache_key in _city_places_cache:
                ts, cached_places = _city_places_cache[cache_key]
                if now - ts < CITY_PLACES_CACHE_TTL_SECONDS:
                    return {
                        "code": "Ok",
                        "category": norm_cat,
                        "results": cached_places,
                        "disclaimer": CITY_PLACES_DISCLAIMER,
                    }

    # 2. Check test override hook
    if _city_places_provider_override is not None:
        mock_places = _city_places_provider_override(lat, lon, norm_cat, clamped_limit, clean_query)
        if mock_places is not None:
            with _city_places_cache_lock:
                _city_places_cache[cache_key] = (now, mock_places)
            return {
                "code": "Ok",
                "category": norm_cat,
                "results": mock_places,
                "disclaimer": CITY_PLACES_DISCLAIMER,
            }

    cat_meta = CITY_PLACE_CATEGORIES[norm_cat]
    api_key = os.getenv("GEOAPIFY_API_KEY")
    places: List[Dict[str, Any]] = []

    # 3. Query Geoapify Places API v2 if API key is configured
    if api_key:
        geoapify_category = cat_meta["geoapify"]
        params: Dict[str, Any] = {
            "categories": geoapify_category,
            "filter": f"circle:{lon},{lat},{clamped_radius}",
            "bias": f"proximity:{lon},{lat}",
            "limit": clamped_limit,
            "apiKey": api_key,
        }
        if clean_query:
            params["name"] = clean_query

        try:
            resp = requests.get(
                GEOAPIFY_PLACES_URL,
                params=params,
                timeout=GEOAPIFY_TIMEOUT_SECONDS,
                headers={"User-Agent": "CivicFix/1.0 (civic-city-places)"},
            )
            if resp.status_code == 200:
                data = resp.json()
                for feat in data.get("features", []):
                    props = feat.get("properties", {})
                    p_name = props.get("name") or props.get("address_line1")
                    if not p_name:
                        p_name = cat_meta["default_name"]

                    p_lat = props.get("lat")
                    p_lon = props.get("lon")
                    if p_lat is None or p_lon is None:
                        geom = feat.get("geometry", {})
                        c_coords = geom.get("coordinates")
                        if c_coords and len(c_coords) >= 2:
                            p_lon, p_lat = c_coords[0], c_coords[1]

                    if p_lat is None or p_lon is None:
                        continue

                    try:
                        p_lat_f = float(p_lat)
                        p_lon_f = float(p_lon)
                    except (ValueError, TypeError):
                        continue

                    if not is_valid_place_coordinate(p_lat_f, p_lon_f):
                        continue

                    p_dist = props.get("distance")
                    if p_dist is None:
                        p_dist = haversine_distance_meters(lat, lon, p_lat_f, p_lon_f)
                    p_dist_f = round(float(p_dist), 1)

                    p_address = props.get("formatted") or f"{props.get('address_line1', '')}, {props.get('city', '')}".strip(", ")
                    if not p_address:
                        p_address = f"Near {round(p_lat_f, 4)}, {round(p_lon_f, 4)}"

                    # Truthful contact and service information: never invent
                    contact_dict = props.get("contact") or {}
                    p_phone = contact_dict.get("phone") or props.get("phone") or None
                    if p_phone:
                        p_phone = str(p_phone).strip() or None

                    p_website = contact_dict.get("website") or props.get("website") or None
                    if p_website:
                        p_website = str(p_website).strip() or None

                    p_hours = props.get("opening_hours") or None
                    if p_hours:
                        p_hours = str(p_hours).strip() or None

                    place_id = props.get("place_id") or f"{norm_cat}_{round(p_lat_f, 5)}_{round(p_lon_f, 5)}"

                    places.append({
                        "id": str(place_id),
                        "name": str(p_name).strip(),
                        "category": norm_cat,
                        "category_label": cat_meta["label"],
                        "address": str(p_address).strip(),
                        "latitude": p_lat_f,
                        "longitude": p_lon_f,
                        "distance_meters": p_dist_f,
                        "phone": p_phone,
                        "website": p_website,
                        "opening_hours": p_hours,
                        "source": "Geoapify Places",
                    })

                # If 0 results within clamped_radius, expand Geoapify radius to 10000m
                if not places and clamped_radius < 10000:
                    params["filter"] = f"circle:{lon},{lat},10000"
                    resp_exp = requests.get(
                        GEOAPIFY_PLACES_URL,
                        params=params,
                        timeout=GEOAPIFY_TIMEOUT_SECONDS,
                        headers={"User-Agent": "CivicFix/1.0 (civic-city-places)"},
                    )
                    if resp_exp.status_code == 200:
                        exp_data = resp_exp.json()
                        for feat in exp_data.get("features", []):
                            props = feat.get("properties", {})
                            p_name = props.get("name") or props.get("address_line1") or cat_meta["default_name"]
                            p_lat = props.get("lat")
                            p_lon = props.get("lon")
                            if p_lat is None or p_lon is None:
                                continue
                            try:
                                p_lat_f = float(p_lat)
                                p_lon_f = float(p_lon)
                            except (ValueError, TypeError):
                                continue
                            if not is_valid_place_coordinate(p_lat_f, p_lon_f):
                                continue
                            p_dist_f = round(haversine_distance_meters(lat, lon, p_lat_f, p_lon_f), 1)
                            p_address = props.get("formatted") or f"{props.get('address_line1', '')}, {props.get('city', '')}".strip(", ") or f"Near {round(p_lat_f, 4)}, {round(p_lon_f, 4)}"
                            contact_dict = props.get("contact") or {}
                            places.append({
                                "id": str(props.get("place_id") or f"{norm_cat}_{round(p_lat_f, 5)}_{round(p_lon_f, 5)}"),
                                "name": str(p_name).strip(),
                                "category": norm_cat,
                                "category_label": cat_meta["label"],
                                "address": str(p_address).strip(),
                                "latitude": p_lat_f,
                                "longitude": p_lon_f,
                                "distance_meters": p_dist_f,
                                "phone": str(contact_dict.get("phone") or props.get("phone") or "").strip() or None,
                                "website": str(contact_dict.get("website") or props.get("website") or "").strip() or None,
                                "opening_hours": str(props.get("opening_hours") or "").strip() or None,
                                "source": "Geoapify Places",
                            })
        except Exception as exc:
            logger.warning("Geoapify Places query failed for %s: %s", norm_cat, exc)

    # 4. Fallback to OpenStreetMap Nominatim if Geoapify returned 0 places
    if not places:
        try:
            tag_key, tag_val = cat_meta.get("osm_tag", ("amenity", norm_cat))
            deg_offset = clamped_radius / 111000.0
            viewbox = f"{lon - deg_offset},{lat + deg_offset},{lon + deg_offset},{lat - deg_offset}"
            osm_headers = {"User-Agent": "CivicFix/1.0 (civic-city-places)"}

            # If user entered a specific text query (e.g. 'coffee' or 'pizza'), search with q=
            if clean_query:
                osm_params: Dict[str, Any] = {
                    "q": clean_query,
                    "format": "json",
                    "limit": clamped_limit,
                    "viewbox": viewbox,
                    "bounded": 1,
                }
            else:
                # Use structured OSM tag query (e.g. amenity=restaurant) for accurate POI discovery
                osm_params = {
                    tag_key: tag_val,
                    "format": "json",
                    "limit": clamped_limit,
                    "viewbox": viewbox,
                    "bounded": 1,
                }

            resp = requests.get(
                NOMINATIM_SEARCH_URL,
                params=osm_params,
                headers=osm_headers,
                timeout=8,
            )

            osm_data = resp.json() if resp.status_code == 200 else []

            # If 0 results within clamped_radius, expand search area to 12km
            if not osm_data and clamped_radius < 12000:
                exp_deg = 12000 / 111000.0
                exp_viewbox = f"{lon - exp_deg},{lat + exp_deg},{lon + exp_deg},{lat - exp_deg}"
                osm_params["viewbox"] = exp_viewbox
                osm_params["bounded"] = 0  # Use viewbox as proximity bias
                resp2 = requests.get(
                    NOMINATIM_SEARCH_URL,
                    params=osm_params,
                    headers=osm_headers,
                    timeout=8,
                )
                if resp2.status_code == 200 and isinstance(resp2.json(), list):
                    osm_data = resp2.json()

            if isinstance(osm_data, list):
                for item in osm_data:
                    if not isinstance(item, dict):
                        continue
                    item_lat = float(item.get("lat", 0.0))
                    item_lon = float(item.get("lon", 0.0))
                    if not is_valid_place_coordinate(item_lat, item_lon):
                        continue

                    display_name = item.get("display_name", "")
                    name = display_name.split(",")[0].strip() or cat_meta["default_name"]
                    dist = round(haversine_distance_meters(lat, lon, item_lat, item_lon), 1)

                    places.append({
                        "id": f"osm_{item.get('osm_id', round(item_lat, 5))}",
                        "name": name,
                        "category": norm_cat,
                        "category_label": cat_meta["label"],
                        "address": display_name.strip(),
                        "latitude": item_lat,
                        "longitude": item_lon,
                        "distance_meters": dist,
                        "phone": None,
                        "website": None,
                        "opening_hours": None,
                        "source": "OpenStreetMap Nominatim",
                    })
        except Exception as exc:
            logger.warning("Nominatim fallback places search exception: %s", exc)

    # Sort results by distance ascending
    places.sort(key=lambda p: p["distance_meters"])
    clamped_places = places[:clamped_limit]

    # Cache successful results
    with _city_places_cache_lock:
        if len(_city_places_cache) > 500:
            _city_places_cache.clear()
        _city_places_cache[cache_key] = (now, clamped_places)

    return {
        "code": "Ok",
        "category": norm_cat,
        "results": clamped_places,
        "disclaimer": CITY_PLACES_DISCLAIMER,
    }
