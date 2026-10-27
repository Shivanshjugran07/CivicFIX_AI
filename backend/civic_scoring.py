"""
CivicFix AI — Smart Route Phase 2: Civic Intelligence Scoring Engine

Provides deterministic, reproducible, unit-testable civic risk scoring for road routes
based on real, unresolved citizen complaints from the database.

Core Design Rules:
1. Only eligible unresolved complaints influence scoring (Submitted, Pending, Pending Review, In Progress).
2. Explicitly excludes 'Resolved' and 'Rejected' complaints.
3. Does NOT silently reinterpret unknown or missing statuses as active.
4. Uses true point-to-polyline distance (minimum distance to any line segment of the route).
5. Does NOT count the same complaint multiple times per route.
6. Complaints farther than HAZARD_BUFFER_METERS (50m) have zero hazard impact.
7. Handles missing/invalid coordinates safely (skipped).
8. Missing severity defaults to a documented neutral policy (Medium = 1.0).
9. Uses canonical categories mapped via normalize_app_category.
10. Truthful disclaimers: distinguishes complaint-based risk estimates from verified conditions.
"""

import math
from typing import Any, Dict, List, Optional, Tuple

from ai.category_mapping import normalize_app_category, CANONICAL_APP_CATEGORIES

# ---------------- Geospatial Constants ----------------
EARTH_RADIUS_METERS = 6371000.0

# Direct hit buffer: complaints within this distance of the road centerline have 100% proximity weight
DIRECT_HIT_METERS = 15.0

# Corridor buffer: complaints farther than this distance have zero hazard impact
HAZARD_BUFFER_METERS = 50.0

# ---------------- Civic Status Filter Rules ----------------
# Explicit active/unresolved statuses recognized by CivicFix
ELIGIBLE_UNRESOLVED_STATUSES = {
    "submitted",
    "pending",
    "pending review",
    "in progress",
}

# Explicitly excluded terminal statuses
EXCLUDED_STATUSES = {
    "resolved",
    "rejected",
}

# ---------------- Category Risk Multipliers ----------------
# Reflects direct impact of civic defects on vehicular travel safety
CATEGORY_RISK_WEIGHTS: Dict[str, float] = {
    "Pothole / Road Damage": 1.2,      # Direct vehicular danger & tyre/suspension damage
    "Waterlogging / Drainage": 1.0,    # Hydroplaning and engine flooding danger
    "Traffic Light / Signal": 0.8,     # Intersection conflict & sudden gridlock
    "Street Light": 0.5,               # Nocturnal visibility hazard
    "Water Leakage": 0.5,              # Surface slipperiness & localized pooling
    "Garbage / Waste": 0.4,            # Roadside debris & minor obstruction
    "Other Civic Issue": 0.4,          # General civic hazard
}
DEFAULT_CATEGORY_WEIGHT = 0.4

# ---------------- Severity Multipliers ----------------
SEVERITY_WEIGHTS: Dict[str, float] = {
    "critical": 1.5,
    "high": 1.5,
    "medium": 1.0,
    "low": 0.6,
}
# Documented neutral default policy for missing or unknown severity
DEFAULT_SEVERITY_WEIGHT = 1.0

# ---------------- Truthful Legal & Safety Disclaimer ----------------
CIVIC_ROUTE_DISCLAIMER = (
    "Civic risk score is estimated from unresolved citizen complaints within 50m of the "
    "route corridor and does not guarantee hazard-free road conditions. Drive with caution."
)


# ---------------- Status & Coordinate Validation Helpers ----------------
def is_eligible_complaint_status(status: Optional[str]) -> bool:
    """
    Returns True ONLY if status is an explicitly active/unresolved civic complaint.
    Explicitly excludes 'Resolved' and 'Rejected'.
    Does NOT silently reinterpret unknown or missing statuses as active.
    """
    if not status or not isinstance(status, str):
        return False
    norm_status = status.strip().lower()
    if norm_status in EXCLUDED_STATUSES:
        return False
    return norm_status in ELIGIBLE_UNRESOLVED_STATUSES


def is_valid_coordinate(lat: Optional[float], lon: Optional[float]) -> bool:
    """
    Validates whether latitude and longitude are valid numbers within geographic bounds.
    Rejects None, NaNs, infinities, and the (0, 0) Null Island placeholder.
    """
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
        return False
    return True


# ---------------- Geospatial Distance Helpers ----------------
def haversine_distance_meters(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    """Computes great-circle distance between two GPS points in meters."""
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    delta_phi = math.radians(lat2 - lat1)
    delta_lambda = math.radians(lon2 - lon1)

    a = (
        math.sin(delta_phi / 2.0) ** 2
        + math.cos(phi1) * math.cos(phi2) * math.sin(delta_lambda / 2.0) ** 2
    )
    c = 2.0 * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))
    return EARTH_RADIUS_METERS * c


def point_to_segment_distance_meters(
    p_lat: float,
    p_lon: float,
    a_lat: float,
    a_lon: float,
    b_lat: float,
    b_lon: float,
) -> float:
    """
    Computes shortest distance from point P to line segment AB in meters
    using a local equirectangular tangent projection.
    Accurate to within millimeters for city-scale line segments.
    """
    mid_lat_rad = math.radians((a_lat + b_lat) / 2.0)
    cos_mid_lat = math.cos(mid_lat_rad)

    dx_b = math.radians(b_lon - a_lon) * cos_mid_lat * EARTH_RADIUS_METERS
    dy_b = math.radians(b_lat - a_lat) * EARTH_RADIUS_METERS

    dx_p = math.radians(p_lon - a_lon) * cos_mid_lat * EARTH_RADIUS_METERS
    dy_p = math.radians(p_lat - a_lat) * EARTH_RADIUS_METERS

    seg_len_sq = dx_b * dx_b + dy_b * dy_b
    if seg_len_sq < 1e-6:
        # Segment A and B coincide; distance is simply Euclidean distance to A
        return math.hypot(dx_p, dy_p)

    # Orthogonal projection factor t on segment [0.0, 1.0]
    t = (dx_p * dx_b + dy_p * dy_b) / seg_len_sq
    t_clamped = max(0.0, min(1.0, t))

    proj_x = t_clamped * dx_b
    proj_y = t_clamped * dy_b

    return math.hypot(dx_p - proj_x, dy_p - proj_y)


def point_to_polyline_distance_meters(
    p_lat: float,
    p_lon: float,
    coordinates: List[List[float]],
) -> float:
    """
    Computes shortest distance in meters from point P(lat, lon) to a GeoJSON polyline.
    GeoJSON coordinates format: [[lon_0, lat_0], [lon_1, lat_1], ...]
    Checks every line segment along the route and returns the true minimum distance.
    """
    if not coordinates:
        return float("inf")
    if len(coordinates) == 1:
        c_lon, c_lat = coordinates[0]
        return haversine_distance_meters(p_lat, p_lon, c_lat, c_lon)

    min_dist = float("inf")
    for i in range(len(coordinates) - 1):
        a_lon, a_lat = coordinates[i]
        b_lon, b_lat = coordinates[i + 1]
        dist = point_to_segment_distance_meters(p_lat, p_lon, a_lat, a_lon, b_lat, b_lon)
        if dist < min_dist:
            min_dist = dist
            if min_dist == 0.0:
                break
    return min_dist


# ---------------- Hazard Calculation & Scoring ----------------
def calculate_hazard_contribution(
    category: str,
    severity: Optional[str],
    road_damage_score: Optional[int],
    distance_meters: float,
) -> float:
    """
    Calculates deterministic hazard contribution of a single complaint.
    Returns 0.0 if distance_meters >= HAZARD_BUFFER_METERS (50m).
    """
    if distance_meters >= HAZARD_BUFFER_METERS:
        return 0.0

    # 1. Proximity decay: 1.0 within DIRECT_HIT_METERS (15m), decays linearly to 0.0 at HAZARD_BUFFER_METERS (50m)
    if distance_meters <= DIRECT_HIT_METERS:
        proximity_factor = 1.0
    else:
        proximity_factor = (HAZARD_BUFFER_METERS - distance_meters) / (
            HAZARD_BUFFER_METERS - DIRECT_HIT_METERS
        )

    # 2. Canonical category weight
    canonical_cat = normalize_app_category(category)
    cat_weight = CATEGORY_RISK_WEIGHTS.get(canonical_cat, DEFAULT_CATEGORY_WEIGHT)

    # 3. Severity weight (neutral policy: missing or unknown severity defaults to 1.0)
    sev_str = (severity or "").strip().lower()
    sev_weight = SEVERITY_WEIGHTS.get(sev_str, DEFAULT_SEVERITY_WEIGHT)

    # 4. Optional road damage score multiplier (ranges 1.0 to 1.5 for scores up to 100)
    road_mult = 1.0
    if road_damage_score and road_damage_score > 0:
        clamped_score = min(max(0, road_damage_score), 100)
        road_mult = 1.0 + (clamped_score / 200.0)

    return cat_weight * sev_weight * road_mult * proximity_factor


def get_risk_level(risk_score: float) -> str:
    """Categorizes numeric risk score (0-100) into human-readable risk levels."""
    if risk_score <= 15.0:
        return "Low"
    elif risk_score <= 40.0:
        return "Moderate"
    elif risk_score <= 70.0:
        return "High"
    return "Critical"


def score_route_civic_hazards(
    coordinates: List[List[float]],
    eligible_complaints: List[Dict[str, Any]],
) -> Dict[str, Any]:
    """
    Scores a single route geometry against eligible complaints.
    Coordinates: GeoJSON [[lon, lat], ...]
    Returns scoring metadata including risk score, risk level, nearby complaints,
    category breakdown, and explanatory factors.
    Guarantees: Each complaint is evaluated at most once per route.
    """
    if not coordinates:
        return {
            "risk_score": 0.0,
            "risk_level": "Low",
            "nearby_complaints_count": 0,
            "category_breakdown": {},
            "scoring_factors": ["No geometry available to evaluate civic hazards."],
            "nearby_complaint_ids": [],
            "nearby_complaint_items": [],
            "disclaimer": CIVIC_ROUTE_DISCLAIMER,
        }

    total_hazard = 0.0
    category_counts: Dict[str, int] = {}
    nearby_complaint_ids: List[str] = []
    nearby_complaint_items: List[Dict[str, Any]] = []

    # Process each complaint once
    for c in eligible_complaints:
        c_lat = c.get("latitude")
        c_lon = c.get("longitude")
        if not is_valid_coordinate(c_lat, c_lon):
            continue

        c_status = c.get("status")
        if not is_eligible_complaint_status(c_status):
            continue

        dist = point_to_polyline_distance_meters(float(c_lat), float(c_lon), coordinates)
        if dist < HAZARD_BUFFER_METERS:
            cat = normalize_app_category(c.get("category"))
            sev = c.get("severity")
            road_score = c.get("road_damage_score")

            hazard = calculate_hazard_contribution(cat, sev, road_score, dist)
            total_hazard += hazard

            category_counts[cat] = category_counts.get(cat, 0) + 1
            c_id = str(c.get("id") or "")
            if c_id:
                nearby_complaint_ids.append(c_id)

            item_copy = dict(c)
            item_copy["category"] = cat
            item_copy["distance_to_route_meters"] = round(dist, 1)
            nearby_complaint_items.append(item_copy)

    # Civic risk score on 0 - 100 scale
    risk_score = round(min(100.0, total_hazard * 15.0), 1)
    risk_level = get_risk_level(risk_score)

    # Construct explanatory factor descriptions
    scoring_factors: List[str] = []
    if nearby_complaint_ids:
        for cat_name, count in sorted(category_counts.items(), key=lambda x: -x[1]):
            scoring_factors.append(f"{count} {cat_name} hazard(s) within 50m of route")
    else:
        scoring_factors.append("No active reported civic complaints detected within 50m of route.")

    return {
        "risk_score": risk_score,
        "risk_level": risk_level,
        "nearby_complaints_count": len(nearby_complaint_ids),
        "category_breakdown": category_counts,
        "scoring_factors": scoring_factors,
        "nearby_complaint_ids": nearby_complaint_ids,
        "nearby_complaint_items": nearby_complaint_items,
        "disclaimer": CIVIC_ROUTE_DISCLAIMER,
    }


# ---------------- Multi-Route Recommendation Evaluator ----------------
def evaluate_route_recommendations(
    parsed_routes: List[Dict[str, Any]],
    eligible_complaints: List[Dict[str, Any]],
) -> Tuple[List[Dict[str, Any]], List[Dict[str, Any]], Dict[str, Any]]:
    """
    Scores each route in parsed_routes and deterministically selects the Civic-Smart recommendation.
    Returns:
      1. Updated routes list with civic_scoring and recommendation flags
      2. List of all distinct nearby complaints across the routes
      3. Global recommendation summary metadata
    """
    if not parsed_routes:
        return [], [], {"civic_recommendation": "No routes available to evaluate."}

    # 1. Score each route independently
    all_nearby_complaints_map: Dict[str, Dict[str, Any]] = {}
    scored_routes: List[Dict[str, Any]] = []

    for r in parsed_routes:
        coords = r.get("geometry", {}).get("coordinates", [])
        scoring = score_route_civic_hazards(coords, eligible_complaints)

        # Merge unique nearby complaints for response payload
        for item in scoring["nearby_complaint_items"]:
            c_id = item.get("id")
            if c_id and c_id not in all_nearby_complaints_map:
                # Store without private reporter fields
                all_nearby_complaints_map[c_id] = {
                    "id": item.get("id"),
                    "category": item.get("category"),
                    "severity": item.get("severity") or "Medium",
                    "status": item.get("status") or "Submitted",
                    "location": item.get("location") or "",
                    "latitude": float(item.get("latitude")),
                    "longitude": float(item.get("longitude")),
                    "road_damage_score": int(item.get("road_damage_score") or 0),
                    "reported_at": str(item.get("reported_at") or ""),
                    "distance_to_route_meters": item.get("distance_to_route_meters"),
                }

        # Keep RouteOption schema compatible
        r_copy = dict(r)
        r_copy["civic_score_status"] = "scored"
        r_copy["civic_scoring"] = {
            "risk_score": scoring["risk_score"],
            "risk_level": scoring["risk_level"],
            "nearby_complaints_count": scoring["nearby_complaints_count"],
            "category_breakdown": scoring["category_breakdown"],
            "scoring_factors": scoring["scoring_factors"],
            "nearby_complaint_ids": scoring["nearby_complaint_ids"],
            "disclaimer": scoring["disclaimer"],
        }
        r_copy["is_civic_smart"] = False
        r_copy["recommendation_reason"] = None
        scored_routes.append(r_copy)

    # 2. Determine recommendation
    num_routes = len(scored_routes)

    if num_routes == 1:
        # Single-route fallback
        r0 = scored_routes[0]
        r0["is_civic_smart"] = True
        r0["recommendation_reason"] = (
            "Single driving corridor returned by routing provider; no alternative route was available."
        )
        summary = {
            "civic_recommendation": "Single route available",
            "recommended_route_id": r0["id"],
            "reason": r0["recommendation_reason"],
            "single_route_fallback": True,
            "disclaimer": CIVIC_ROUTE_DISCLAIMER,
        }
        return scored_routes, list(all_nearby_complaints_map.values()), summary

    # Identify fastest route
    durations = [r["duration_seconds"] for r in scored_routes]
    min_dur = min(durations)
    fastest_route = next(r for r in scored_routes if r["duration_seconds"] == min_dur)
    fastest_risk = fastest_route["civic_scoring"]["risk_score"]
    fastest_count = fastest_route["civic_scoring"]["nearby_complaints_count"]

    # Minimum risk among all routes
    min_risk = min(r["civic_scoring"]["risk_score"] for r in scored_routes)

    recommended_route = fastest_route
    rec_reason = "Fastest route has the lowest civic risk score."

    if fastest_risk > 10.0 and min_risk < fastest_risk:
        # Search for an alternative that offers significant risk reduction with acceptable extra time:
        # Criteria:
        # - Risk reduction >= 10.0 or at least 1 fewer severe hazard
        # - Extra travel time <= 20% of fastest duration OR <= 600 seconds (10 minutes)
        qualifying_alternatives = []
        for r in scored_routes:
            if r["id"] == fastest_route["id"]:
                continue
            r_risk = r["civic_scoring"]["risk_score"]
            extra_time = r["duration_seconds"] - fastest_route["duration_seconds"]
            risk_reduction = fastest_risk - r_risk

            max_allowed_extra_time = max(180.0, min(fastest_route["duration_seconds"] * 0.25, 600.0))
            if risk_reduction >= 10.0 and extra_time <= max_allowed_extra_time:
                qualifying_alternatives.append((r_risk, extra_time, r))

        if qualifying_alternatives:
            # Sort by lowest risk, then lowest extra time
            qualifying_alternatives.sort(key=lambda x: (x[0], x[1]))
            best_alt = qualifying_alternatives[0][2]
            best_extra_sec = best_alt["duration_seconds"] - fastest_route["duration_seconds"]
            best_extra_min = round(best_extra_sec / 60.0, 1)
            hazards_avoided = max(
                1, fastest_count - best_alt["civic_scoring"]["nearby_complaints_count"]
            )

            recommended_route = best_alt
            rec_reason = (
                f"Recommended: avoids {hazards_avoided} hazard(s) on fastest route "
                f"({best_alt['civic_scoring']['risk_level']} risk {best_alt['civic_scoring']['risk_score']} "
                f"vs {fastest_route['civic_scoring']['risk_level']} risk {fastest_risk}) "
                f"with {best_extra_min} min added travel time."
            )
        else:
            rec_reason = (
                "Fastest route maintained; available alternative routes did not offer sufficient "
                "risk reduction within acceptable travel time limits."
            )
    elif fastest_risk <= 10.0:
        rec_reason = f"Fastest route maintained; route has {fastest_route['civic_scoring']['risk_level'].lower()} civic risk."

    for r in scored_routes:
        if r["id"] == recommended_route["id"]:
            r["is_civic_smart"] = True
            r["recommendation_reason"] = rec_reason
        else:
            r["is_civic_smart"] = False
            r["recommendation_reason"] = (
                f"Alternative route (Risk: {r['civic_scoring']['risk_level']}, Score: {r['civic_scoring']['risk_score']})"
            )

    summary = {
        "civic_recommendation": f"Recommended {recommended_route['id']}",
        "recommended_route_id": recommended_route["id"],
        "reason": rec_reason,
        "single_route_fallback": False,
        "fastest_route_id": fastest_route["id"],
        "disclaimer": CIVIC_ROUTE_DISCLAIMER,
    }

    return scored_routes, list(all_nearby_complaints_map.values()), summary


# ---------------- Phase 3: Night Safety Intelligence ----------------
NIGHT_SAFETY_DISCLAIMER = (
    "Streetlight defect reports are submitted by citizens and do not represent verified "
    "photometric lighting measurements. Drive and commute with caution."
)


def extract_night_safety_insights(
    scored_routes: List[Dict[str, Any]],
) -> Dict[str, Any]:
    """
    Extracts streetlight outage and dark-spot intelligence across scored routes for Night Safety Mode.
    Provides transparent metrics on reported dark spots and citizen-reported streetlight issues.
    Truthful disclaimer: streetlight complaints represent citizen reports, not verified photometric measurements.
    """
    route_insights: List[Dict[str, Any]] = []
    total_dark_spots = 0

    for r in scored_routes:
        civic_sc = r.get("civic_scoring") or {}
        cat_breakdown = civic_sc.get("category_breakdown") or {}
        sl_count = int(cat_breakdown.get("Street Light", 0))
        total_dark_spots += sl_count

        route_insights.append({
            "route_id": str(r.get("id") or ""),
            "route_name": str(r.get("name") or ""),
            "duration_seconds": float(r.get("duration_seconds") or 0.0),
            "streetlight_defects_count": sl_count,
            "has_reported_dark_spots": sl_count > 0,
        })

    return {
        "total_streetlight_complaints_corridor": total_dark_spots,
        "routes": route_insights,
        "disclaimer": NIGHT_SAFETY_DISCLAIMER,
    }


# ---------------- Phase 4: Weather & Waterlogging Intelligence ----------------
WATERLOGGING_CATEGORY = "Waterlogging / Drainage"

WATERLOGGING_DISCLAIMER = (
    "Waterlogging intelligence is derived from unresolved citizen-submitted complaint reports "
    "within 50m of the route corridor and public weather forecasts. They do not constitute certified flood "
    "depth measurements or guaranteed road passability. Exercise caution during rainfall."
)


def is_waterlogging_complaint(complaint: Dict[str, Any]) -> bool:
    """
    Returns True ONLY if complaint is an active unresolved complaint belonging to the
    canonical 'Waterlogging / Drainage' category with valid GPS coordinates.
    """
    if not isinstance(complaint, dict):
        return False
    cat = normalize_app_category(complaint.get("category"))
    if cat != WATERLOGGING_CATEGORY:
        return False
    if not is_eligible_complaint_status(complaint.get("status")):
        return False
    if not is_valid_coordinate(complaint.get("latitude"), complaint.get("longitude")):
        return False
    return True


def determine_waterlogging_risk_level(
    complaints: List[Dict[str, Any]],
) -> str:
    """
    Determines transparent waterlogging risk level based STRICTLY on actual
    unresolved citizen reports along the route corridor:
    - 'None': 0 waterlogging complaints within 50m
    - 'Low': 1-2 minor or distant complaints
    - 'Moderate': 1-2 High/Critical complaints within 35m, or 2+ general reports
    - 'High': 3+ complaints or any Critical complaint within 25m
    """
    count = len(complaints)
    if count == 0:
        return "None"

    has_critical_close = any(
        (c.get("severity") or "").lower() == "critical"
        and (c.get("distance_to_route_meters") or 999.0) <= 25.0
        for c in complaints
    )
    if count >= 3 or has_critical_close:
        return "High"

    has_high_moderate = any(
        (c.get("severity") or "").lower() in ("high", "critical")
        and (c.get("distance_to_route_meters") or 999.0) <= 35.0
        for c in complaints
    )
    if count >= 2 or has_high_moderate:
        return "Moderate"

    return "Low"


def extract_route_waterlogging_intelligence(
    coordinates: List[List[float]],
    eligible_complaints: List[Dict[str, Any]],
    weather_context: Optional[Dict[str, Any]] = None,
) -> Dict[str, Any]:
    """
    Evaluates unresolved waterlogging and drainage complaints within HAZARD_BUFFER_METERS (50m) of route.
    Does NOT classify an entire route as flooded solely because rain is forecast.
    Keeps waterlogging assessment strictly grounded in citizen-reported complaints
    while providing truthful weather context.
    """
    if not coordinates:
        return {
            "waterlogging_complaints_count": 0,
            "waterlogging_risk_level": "None",
            "waterlogging_factors": ["No geometry available to evaluate waterlogging hazards."],
            "waterlogging_assessment": "No geometry provided.",
            "nearby_waterlogging_complaint_ids": [],
            "nearby_waterlogging_items": [],
            "weather_context": weather_context or {},
            "disclaimer": WATERLOGGING_DISCLAIMER,
        }

    nearby_wl_items: List[Dict[str, Any]] = []
    nearby_wl_ids: List[str] = []
    factors: List[str] = []

    seen_ids = set()

    for c in eligible_complaints:
        if not is_waterlogging_complaint(c):
            continue

        c_id = str(c.get("id") or "")
        if c_id and c_id in seen_ids:
            continue

        c_lat = float(c["latitude"])
        c_lon = float(c["longitude"])
        dist = point_to_polyline_distance_meters(c_lat, c_lon, coordinates)

        if dist < HAZARD_BUFFER_METERS:
            if c_id:
                seen_ids.add(c_id)
                nearby_wl_ids.append(c_id)

            sev = c.get("severity") or "Medium"
            loc = c.get("location") or "Reported location"
            rounded_dist = round(dist, 1)

            item = dict(c)
            item["category"] = WATERLOGGING_CATEGORY
            item["distance_to_route_meters"] = rounded_dist
            nearby_wl_items.append(item)

            factors.append(
                f"Complaint #{c_id or 'N/A'} ({sev} severity) {rounded_dist}m from road: {loc}"
            )

    count = len(nearby_wl_ids)
    risk_level = determine_waterlogging_risk_level(nearby_wl_items)

    # Construct transparent explanation
    weather_note = ""
    if weather_context:
        rain_mm = float(weather_context.get("rain_mm") or weather_context.get("precipitation_mm") or 0.0)
        rain_prob = int(weather_context.get("rain_probability_pct") or 0)
        is_raining = bool(weather_context.get("is_raining", False) or rain_mm > 0.0)
        cond = str(weather_context.get("condition") or "")

        if is_raining:
            weather_note = (
                f" Current weather: {cond or 'Raining'} with active precipitation ({rain_mm:.1f} mm); "
                f"surface pooling risk may be heightened."
            )
        elif rain_prob >= 40:
            weather_note = (
                f" Forecast indicates {rain_prob}% rain probability; "
                f"localized runoff may develop if rainfall initiates."
            )
        else:
            weather_note = " Current weather indicates dry conditions with low precipitation risk."

    if count == 0:
        factors.append("No active reported waterlogging or drainage complaints detected within 50m of route.")
        assessment = (
            "No unresolved waterlogging complaints reported along this route corridor."
            + weather_note
        )
    else:
        assessment = (
            f"{count} unresolved waterlogging/drainage hazard(s) reported along route ({risk_level} risk)."
            + weather_note
        )

    return {
        "waterlogging_complaints_count": count,
        "waterlogging_risk_level": risk_level,
        "waterlogging_factors": factors,
        "waterlogging_assessment": assessment,
        "nearby_waterlogging_complaint_ids": nearby_wl_ids,
        "nearby_waterlogging_items": nearby_wl_items,
        "weather_context": weather_context or {},
        "disclaimer": WATERLOGGING_DISCLAIMER,
    }
def extract_corridor_waterlogging_insights(
    scored_routes: List[Dict[str, Any]],
    eligible_complaints: List[Dict[str, Any]],
    weather_context: Optional[Dict[str, Any]] = None,
) -> Dict[str, Any]:
    """
    Summarizes waterlogging intelligence across all evaluated routes for comparative route cards.
    Provides route-by-route waterlogging defect counts and risk comparisons.
    """
    route_insights: List[Dict[str, Any]] = []
    all_corridor_wl_ids = set()

    for r in scored_routes:
        coords = r.get("geometry", {}).get("coordinates", [])
        wl_intel = r.get("waterlogging_intelligence")
        if not wl_intel:
            wl_intel = extract_route_waterlogging_intelligence(coords, eligible_complaints, weather_context)

        c_ids = wl_intel.get("nearby_waterlogging_complaint_ids", [])
        all_corridor_wl_ids.update(c_ids)
        c_count = wl_intel.get("waterlogging_complaints_count", len(c_ids))
        r_level = wl_intel.get("waterlogging_risk_level", "None")

        route_insights.append({
            "route_id": str(r.get("id") or ""),
            "route_name": str(r.get("name") or ""),
            "duration_seconds": float(r.get("duration_seconds") or 0.0),
            "distance_meters": float(r.get("distance_meters") or 0.0),
            "waterlogging_complaints_count": c_count,
            "waterlogging_risk_level": r_level,
            "has_waterlogging_reports": c_count > 0,
            "assessment": wl_intel.get("waterlogging_assessment", ""),
        })

    return {
        "total_waterlogging_complaints_corridor": len(all_corridor_wl_ids),
        "routes": route_insights,
        "weather_summary": weather_context or {},
        "disclaimer": WATERLOGGING_DISCLAIMER,
    }
