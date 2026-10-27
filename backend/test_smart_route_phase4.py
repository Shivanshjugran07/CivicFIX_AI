"""
CivicFix AI — Phase 4 Backend Test Suite
Tests for Weather & Waterlogging Intelligence:
- Valid weather responses and Open-Meteo parsing
- Weather provider timeouts, network errors, and fallback
- Missing / invalid coordinates validation
- Forecast timestamps and units
- Unresolved waterlogging complaint inclusion
- Resolved / Rejected / Unknown complaint exclusion
- Distance-to-route calculation and duplicate suppression
- Empty complaint data handling
- Route comparison with and without waterlogging complaints
- Weather unavailable while navigation remains functional
- Weather caching and TTL behavior
- Distinct flood sensor disclaimers
"""

import unittest
from unittest.mock import patch, MagicMock
from fastapi.testclient import TestClient

from main import (
    app,
    ComplaintDB,
    get_db,
    _smart_route_cache,
    _smart_route_cache_lock,
)
from weather_service import (
    fetch_weather_forecast,
    is_valid_weather_coordinate,
    interpret_weather_code,
    clear_weather_cache,
    set_weather_provider_override,
    _weather_cache,
    _weather_cache_lock,
)
from civic_scoring import (
    is_waterlogging_complaint,
    determine_waterlogging_risk_level,
    extract_route_waterlogging_intelligence,
    extract_corridor_waterlogging_insights,
    WATERLOGGING_CATEGORY,
    WATERLOGGING_DISCLAIMER,
    is_eligible_complaint_status,
)


class TestSmartRoutePhase4Backend(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)
        clear_weather_cache()
        set_weather_provider_override(None)
        with _smart_route_cache_lock:
            _smart_route_cache.clear()

    def tearDown(self):
        clear_weather_cache()
        set_weather_provider_override(None)

    # 1. Coordinate Validation Tests
    def test_01_coordinate_validation_valid(self):
        """Test valid coordinates pass validation."""
        self.assertTrue(is_valid_weather_coordinate(30.3165, 78.0322))
        self.assertTrue(is_valid_weather_coordinate(-33.8688, 151.2093))
        self.assertTrue(is_valid_weather_coordinate(0.1, 0.1))

    def test_02_coordinate_validation_invalid_and_null_island(self):
        """Test invalid coordinates and Null Island are rejected."""
        self.assertFalse(is_valid_weather_coordinate(95.0, 78.0))   # Lat > 90
        self.assertFalse(is_valid_weather_coordinate(-95.0, 78.0))  # Lat < -90
        self.assertFalse(is_valid_weather_coordinate(30.0, 190.0))  # Lon > 180
        self.assertFalse(is_valid_weather_coordinate(30.0, -190.0)) # Lon < -180
        self.assertFalse(is_valid_weather_coordinate(0.0, 0.0))     # Null Island
        self.assertFalse(is_valid_weather_coordinate(None, 78.0))    # None
        self.assertFalse(is_valid_weather_coordinate("invalid", 78.0)) # Non-numeric

    # 2. Weather WMO Code Mapping
    def test_03_wmo_weather_code_mapping(self):
        """Test WMO weather codes map to truthful conditions and icons."""
        clear_cond, clear_icon = interpret_weather_code(0)
        self.assertIn("Clear", clear_cond)
        self.assertEqual(clear_icon, "clear")

        rain_cond, rain_icon = interpret_weather_code(63)
        self.assertIn("Rain", rain_cond)
        self.assertEqual(rain_icon, "rain_moderate")

        tstorm_cond, tstorm_icon = interpret_weather_code(95)
        self.assertIn("Thunderstorm", tstorm_cond)
        self.assertEqual(tstorm_icon, "thunderstorm")

    # 3. Weather Fetching with Valid Mocked Provider
    def test_04_fetch_weather_valid_response(self):
        """Test fetch_weather_forecast returns properly structured current & hourly data."""
        mock_payload = {
            "current": {
                "time": "2026-10-27T14:00",
                "temperature_2m": 24.5,
                "relative_humidity_2m": 78,
                "precipitation": 3.2,
                "weather_code": 61,
                "wind_speed_10m": 12.4,
            },
            "hourly": {
                "time": [
                    "2026-10-27T14:00",
                    "2026-10-27T15:00",
                    "2026-10-27T16:00",
                    "2026-10-27T17:00",
                    "2026-10-27T18:00",
                    "2026-10-27T19:00",
                ],
                "temperature_2m": [24.5, 24.0, 23.2, 22.8, 22.0, 21.5],
                "precipitation_probability": [40, 60, 80, 50, 20, 10],
                "precipitation": [0.5, 1.2, 2.8, 0.8, 0.1, 0.0],
                "weather_code": [61, 63, 65, 61, 3, 2],
            },
        }

        set_weather_provider_override(lambda lat, lon: mock_payload)

        result = fetch_weather_forecast(30.3165, 78.0322)
        self.assertTrue(result["is_available"])
        self.assertFalse(result["is_stale"])
        self.assertEqual(result["current"]["temperature_c"], 24.5)
        self.assertEqual(result["current"]["precipitation_mm"], 3.2)
        self.assertIn("Rain", result["current"]["condition"])
        self.assertEqual(result["summary"]["max_rain_probability_pct"], 80)
        self.assertGreater(len(result["forecast_hourly"]), 0)
        self.assertEqual(result["units"]["temperature"], "°C")
        self.assertEqual(result["units"]["precipitation"], "mm")

    # 4. Weather Provider Timeout / Network Error Graceful Handling
    def test_05_fetch_weather_timeout_and_error_handling(self):
        """Test upstream errors gracefully yield is_available=False without raising exceptions."""
        def failing_provider(lat, lon):
            raise TimeoutError("Upstream Open-Meteo connection timed out")

        set_weather_provider_override(failing_provider)

        result = fetch_weather_forecast(30.3165, 78.0322)
        self.assertFalse(result["is_available"])
        self.assertIsNone(result["current"])
        self.assertIn("timed out", result["message"].lower())

    # 5. Weather In-Memory Caching & TTL Behavior
    def test_06_weather_caching_and_stale_fallback(self):
        """Test weather is served from cache within TTL and returns stale cache on subsequent error."""
        call_count = [0]
        def tracking_provider(lat, lon):
            call_count[0] += 1
            if call_count[0] == 1:
                return {
                    "current": {
                        "time": "2026-10-27T12:00",
                        "temperature_2m": 26.0,
                        "relative_humidity_2m": 60,
                        "precipitation": 0.0,
                        "weather_code": 0,
                        "wind_speed_10m": 8.0,
                    },
                    "hourly": {"time": [], "temperature_2m": [], "precipitation_probability": [], "precipitation": [], "weather_code": []},
                }
            raise RuntimeError("Upstream network down")

        set_weather_provider_override(tracking_provider)

        # First call: fetched and cached
        res1 = fetch_weather_forecast(30.3165, 78.0322)
        self.assertTrue(res1["is_available"])
        self.assertFalse(res1["is_stale"])
        self.assertEqual(call_count[0], 1)

        # Second call: served from memory cache without hitting provider
        res2 = fetch_weather_forecast(30.3165, 78.0322)
        self.assertTrue(res2["is_available"])
        self.assertEqual(call_count[0], 1)

        # Force cache expiration and trigger error -> falls back to stale cache
        with _weather_cache_lock:
            for k in list(_weather_cache.keys()):
                ts, payload = _weather_cache[k]
                _weather_cache[k] = (ts - 1000, payload)

        res3 = fetch_weather_forecast(30.3165, 78.0322)
        self.assertTrue(res3["is_available"])
        self.assertTrue(res3["is_stale"])
        self.assertIn("cached", res3["message"].lower())

    # 6. GET /routes/weather API Endpoint
    def test_07_get_routes_weather_api_endpoint(self):
        """Test GET /routes/weather validates query params and returns weather data."""
        mock_payload = {
            "current": {
                "time": "2026-10-27T10:00",
                "temperature_2m": 22.0,
                "relative_humidity_2m": 65,
                "precipitation": 0.0,
                "weather_code": 1,
                "wind_speed_10m": 10.0,
            },
            "hourly": {"time": [], "temperature_2m": [], "precipitation_probability": [], "precipitation": [], "weather_code": []},
        }
        set_weather_provider_override(lambda lat, lon: mock_payload)

        # Valid coordinates
        res = self.client.get("/routes/weather?lat=30.3165&lon=78.0322")
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertTrue(data["is_available"])
        self.assertEqual(data["current"]["temperature_c"], 22.0)

        # Invalid coordinates (400)
        res_bad = self.client.get("/routes/weather?lat=120.0&lon=78.0322")
        self.assertEqual(res_bad.status_code, 400)

    # 7. Waterlogging Complaint Detection & Normalization
    def test_08_waterlogging_complaint_detection(self):
        """Test canonical and variant categories are detected as waterlogging."""
        base_valid = {"status": "In Progress", "latitude": 30.3166, "longitude": 78.0323}

        self.assertTrue(is_waterlogging_complaint({**base_valid, "category": "Waterlogging / Drainage"}))
        self.assertTrue(is_waterlogging_complaint({**base_valid, "category": "waterlogging"}))
        self.assertTrue(is_waterlogging_complaint({**base_valid, "category": "Street Drainage Problem"}))
        self.assertFalse(is_waterlogging_complaint({**base_valid, "category": "Pothole / Road Damage"}))
        self.assertFalse(is_waterlogging_complaint({**base_valid, "category": "Street Light"}))
        self.assertFalse(is_waterlogging_complaint({**base_valid, "category": "Garbage Dump"}))
        # Rejects if status is missing or resolved
        self.assertFalse(is_waterlogging_complaint({"category": "Waterlogging / Drainage"}))
        self.assertFalse(is_waterlogging_complaint({**base_valid, "category": "Waterlogging / Drainage", "status": "Resolved"}))

    # 8. Unresolved Inclusion vs Resolved / Rejected / Unknown Exclusion
    def test_09_waterlogging_status_eligibility(self):
        """Test that only unresolved statuses are eligible and others are excluded."""
        self.assertTrue(is_eligible_complaint_status("Pending"))
        self.assertTrue(is_eligible_complaint_status("In Progress"))
        self.assertTrue(is_eligible_complaint_status("Submitted"))
        self.assertTrue(is_eligible_complaint_status("Pending Review"))

        # Strictly excluded
        self.assertFalse(is_eligible_complaint_status("Resolved"))
        self.assertFalse(is_eligible_complaint_status("Closed"))
        self.assertFalse(is_eligible_complaint_status("Rejected"))
        self.assertFalse(is_eligible_complaint_status("Dismissed"))
        self.assertFalse(is_eligible_complaint_status(None))
        self.assertFalse(is_eligible_complaint_status("Unknown"))
        self.assertFalse(is_eligible_complaint_status("Investigating"))
        self.assertFalse(is_eligible_complaint_status(""))

    # 9. Waterlogging Risk Level Determination
    def test_10_determine_waterlogging_risk_level(self):
        """Test truthful risk level thresholds based strictly on actual complaint reports."""
        self.assertEqual(determine_waterlogging_risk_level([]), "None")

        # 1 Low complaint
        low_complaints = [{"severity": "Low", "distance_to_route_meters": 40.0}]
        self.assertEqual(determine_waterlogging_risk_level(low_complaints), "Low")

        # 1 High complaint within 35m -> Moderate
        mod_complaints = [{"severity": "High", "distance_to_route_meters": 28.0}]
        self.assertEqual(determine_waterlogging_risk_level(mod_complaints), "Moderate")

        # 3+ complaints -> High
        high_complaints = [
            {"severity": "Low", "distance_to_route_meters": 20.0},
            {"severity": "Medium", "distance_to_route_meters": 30.0},
            {"severity": "High", "distance_to_route_meters": 40.0},
        ]
        self.assertEqual(determine_waterlogging_risk_level(high_complaints), "High")

    # 10. Route Waterlogging Intelligence Extraction & Duplicate Suppression
    def test_11_route_waterlogging_intelligence_and_deduplication(self):
        """Test route intelligence associates nearby complaints without duplicates."""
        route_coords = [[78.0322, 30.3165], [78.0400, 30.3200]]

        complaints = [
            # Waterlogging complaint near route
            {
                "id": "WL-1",
                "category": "Waterlogging / Drainage",
                "status": "In Progress",
                "severity": "High",
                "latitude": 30.3166,
                "longitude": 78.0323,
                "road_damage_score": 75,
            },
            # Duplicate complaint with same ID
            {
                "id": "WL-1",
                "category": "Waterlogging / Drainage",
                "status": "In Progress",
                "severity": "High",
                "latitude": 30.3166,
                "longitude": 78.0323,
                "road_damage_score": 75,
            },
            # Resolved waterlogging complaint (must be excluded)
            {
                "id": "WL-2",
                "category": "Waterlogging / Drainage",
                "status": "Resolved",
                "severity": "Critical",
                "latitude": 30.3167,
                "longitude": 78.0324,
            },
            # Non-waterlogging complaint (pothole)
            {
                "id": "POT-1",
                "category": "Pothole / Road Damage",
                "status": "In Progress",
                "severity": "Medium",
                "latitude": 30.3166,
                "longitude": 78.0323,
            },
        ]

        intel = extract_route_waterlogging_intelligence(route_coords, complaints)
        self.assertEqual(intel["waterlogging_complaints_count"], 1)  # Only 1 unique unresolved waterlogging
        self.assertEqual(intel["waterlogging_risk_level"], "Moderate")  # High severity near route
        self.assertEqual(len(intel["nearby_waterlogging_items"]), 1)
        self.assertEqual(intel["nearby_waterlogging_items"][0]["id"], "WL-1")
        self.assertIn("citizen-submitted complaint reports", intel["disclaimer"])

    # 11. Empty Complaints Handling
    def test_12_empty_complaints_handling(self):
        """Test route waterlogging intelligence handles empty complaints gracefully."""
        route_coords = [[78.0322, 30.3165], [78.0400, 30.3200]]
        intel = extract_route_waterlogging_intelligence(route_coords, [])
        self.assertEqual(intel["waterlogging_complaints_count"], 0)
        self.assertEqual(intel["waterlogging_risk_level"], "None")
        self.assertIn("No unresolved waterlogging complaints", intel["waterlogging_assessment"])

    # 12. Smart Route Calculation with Weather & Waterlogging Integration
    def test_13_smart_route_weather_and_waterlogging_integration(self):
        """Test POST /routes/smart-route contains route waterlogging intelligence and corridor insights."""
        mock_osrm = {
            "code": "Ok",
            "routes": [
                {
                    "distance": 1800.0,
                    "duration": 220.0,
                    "geometry": {
                        "type": "LineString",
                        "coordinates": [[78.0322, 30.3165], [78.0400, 30.3200]],
                    },
                    "legs": [],
                }
            ],
            "waypoints": [],
        }

        mock_weather = {
            "current": {
                "time": "2026-10-27T16:00",
                "temperature_2m": 21.0,
                "relative_humidity_2m": 85,
                "precipitation": 4.5,
                "weather_code": 63,
                "wind_speed_10m": 15.0,
            },
            "hourly": {"time": [], "temperature_2m": [], "precipitation_probability": [75], "precipitation": [4.5], "weather_code": [63]},
        }
        set_weather_provider_override(lambda lat, lon: mock_weather)

        with patch("requests.get") as mock_get:
            mock_resp = MagicMock()
            mock_resp.status_code = 200
            mock_resp.json.return_value = mock_osrm
            mock_get.return_value = mock_resp

            payload = {
                "origin": [30.3165, 78.0322],
                "destination": [30.3200, 78.0400],
            }
            res = self.client.post("/routes/smart-route", json=payload)
            self.assertEqual(res.status_code, 200)
            data = res.json()

            # Verify route-level waterlogging intelligence
            route_0 = data["routes"][0]
            self.assertIn("waterlogging_intelligence", route_0)
            self.assertIn("waterlogging_complaints_count", route_0["waterlogging_intelligence"])
            self.assertIn("waterlogging_risk_level", route_0["waterlogging_intelligence"])

            # Verify response metadata
            self.assertIn("weather", data["metadata"])
            self.assertTrue(data["metadata"]["weather"]["is_available"])
            self.assertEqual(data["metadata"]["weather"]["current"]["temperature_c"], 21.0)
            self.assertIn("waterlogging", data["metadata"])
            self.assertIn("total_waterlogging_complaints_corridor", data["metadata"]["waterlogging"])

    # 13. Weather Service Failure Does Not Break Navigation
    def test_14_smart_route_navigation_works_when_weather_fails(self):
        """Test POST /routes/smart-route succeeds even if the weather service throws an error."""
        mock_osrm = {
            "code": "Ok",
            "routes": [
                {
                    "distance": 1500.0,
                    "duration": 200.0,
                    "geometry": {
                        "type": "LineString",
                        "coordinates": [[78.0322, 30.3165], [78.0400, 30.3200]],
                    },
                    "legs": [],
                }
            ],
            "waypoints": [],
        }

        def failing_weather(lat, lon):
            raise ConnectionError("DNS resolution failed for Open-Meteo")

        set_weather_provider_override(failing_weather)

        with patch("requests.get") as mock_get:
            mock_resp = MagicMock()
            mock_resp.status_code = 200
            mock_resp.json.return_value = mock_osrm
            mock_get.return_value = mock_resp

            payload = {
                "origin": [30.3165, 78.0322],
                "destination": [30.3200, 78.0400],
            }
            res = self.client.post("/routes/smart-route", json=payload)
            self.assertEqual(res.status_code, 200)
            data = res.json()

            # Route calculation succeeded despite weather failure
            self.assertEqual(len(data["routes"]), 1)
            # Weather metadata reports is_available=False
            self.assertFalse(data["metadata"]["weather"]["is_available"])

    # 15. Weather Rate-Limit 429 Backoff and Caching
    def test_15_weather_rate_limit_429_backoff(self):
        """Tests that HTTP 429 sets rate limit backoff and returns structured rate_limited status."""
        from urllib.error import HTTPError
        from io import BytesIO

        clear_weather_cache()
        set_weather_provider_override(None)

        with patch("urllib.request.urlopen") as mock_urlopen:
            mock_headers = {"Retry-After": "45"}
            err = HTTPError(
                "https://api.open-meteo.com/v1/forecast",
                429,
                "Too Many Requests",
                mock_headers,
                BytesIO(b"{}"),
            )
            mock_urlopen.side_effect = err

            res1 = fetch_weather_forecast(30.3165, 78.0322)
            self.assertFalse(res1["is_available"])
            self.assertEqual(res1["status"], "rate_limited")
            self.assertIn("paused", res1["message"].lower())

            # Second call within backoff window should NOT call urlopen again
            mock_urlopen.reset_mock()
            res2 = fetch_weather_forecast(30.3165, 78.0322)
            self.assertFalse(res2["is_available"])
            self.assertEqual(res2["status"], "rate_limited")
            mock_urlopen.assert_not_called()

        clear_weather_cache()


if __name__ == "__main__":
    unittest.main()
