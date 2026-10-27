import unittest
from unittest.mock import patch, MagicMock
from fastapi.testclient import TestClient
import requests

from main import app, _smart_route_cache, _smart_route_cache_lock, ComplaintDB, get_db, EMERGENCY_PLACES_DISCLAIMER
from civic_scoring import (
    is_eligible_complaint_status,
    is_valid_coordinate,
    point_to_segment_distance_meters,
    point_to_polyline_distance_meters,
    calculate_hazard_contribution,
    score_route_civic_hazards,
    evaluate_route_recommendations,
    extract_night_safety_insights,
    HAZARD_BUFFER_METERS,
    DIRECT_HIT_METERS,
    DEFAULT_SEVERITY_WEIGHT,
    CIVIC_ROUTE_DISCLAIMER,
    NIGHT_SAFETY_DISCLAIMER,
)


class TestSmartRouteBackend(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)
        with _smart_route_cache_lock:
            _smart_route_cache.clear()

    def test_01_valid_origin_destination_returns_200(self):
        """Test calculating a real route returns 200, GeoJSON LineString, distance, duration, steps and Phase 2 scoring."""
        mock_osrm_response = {
            "code": "Ok",
            "routes": [
                {
                    "distance": 3250.5,
                    "duration": 412.0,
                    "geometry": {
                        "type": "LineString",
                        "coordinates": [[78.0322, 30.3165], [78.0400, 30.3200], [78.0500, 30.3250]],
                    },
                    "legs": [
                        {
                            "steps": [
                                {
                                    "name": "Gandhi Road",
                                    "distance": 1200.0,
                                    "duration": 180.0,
                                    "maneuver": {"type": "depart", "modifier": None},
                                },
                                {
                                    "name": "Rajpur Road",
                                    "distance": 2050.5,
                                    "duration": 232.0,
                                    "maneuver": {"type": "turn", "modifier": "left"},
                                },
                            ]
                        }
                    ],
                }
            ],
            "waypoints": [
                {"name": "Gandhi Road", "location": [78.0322, 30.3165]},
                {"name": "Rajpur Road", "location": [78.0500, 30.3250]},
            ],
        }

        with patch("requests.get") as mock_get:
            mock_resp = MagicMock()
            mock_resp.status_code = 200
            mock_resp.json.return_value = mock_osrm_response
            mock_get.return_value = mock_resp

            payload = {
                "origin": [30.3165, 78.0322],
                "destination": [30.3250, 78.0500],
                "max_alternatives": 3,
            }
            res = self.client.post("/routes/smart-route", json=payload)
            self.assertEqual(res.status_code, 200)
            data = res.json()
            self.assertEqual(data["code"], "Ok")
            self.assertEqual(data["provider"], "OSRM (OpenStreetMap)")
            self.assertEqual(len(data["routes"]), 1)

            route0 = data["routes"][0]
            self.assertEqual(route0["id"], "route_0")
            self.assertEqual(route0["distance_meters"], 3250.5)
            self.assertEqual(route0["duration_seconds"], 412.0)
            self.assertEqual(route0["geometry"]["type"], "LineString")
            self.assertEqual(len(route0["geometry"]["coordinates"]), 3)
            # GeoJSON order check: [longitude, latitude]
            self.assertEqual(route0["geometry"]["coordinates"][0], [78.0322, 30.3165])
            self.assertEqual(route0["civic_score_status"], "scored")
            self.assertTrue(route0["is_civic_smart"])  # Single route fallback is designated civic-smart
            self.assertIn("civic_scoring", route0)
            self.assertIn("risk_score", route0["civic_scoring"])
            self.assertIn("recommendation_reason", route0)

            # Verify steps
            self.assertEqual(len(route0["steps"]), 2)
            self.assertEqual(route0["steps"][0]["name"], "Gandhi Road")
            self.assertEqual(route0["steps"][0]["instruction"], "Head out on Gandhi Road")
            self.assertEqual(route0["steps"][1]["instruction"], "Turn left onto Rajpur Road")

    def test_02_invalid_coordinates_returns_400(self):
        """Test invalid coordinates return 400 Bad Request."""
        # 1. Invalid latitude > 90
        res1 = self.client.post(
            "/routes/smart-route",
            json={"origin": [95.0, 78.0], "destination": [30.0, 78.0]},
        )
        self.assertEqual(res1.status_code, 400)
        self.assertIn("Invalid origin coordinates", res1.json()["detail"])

        # 2. Invalid longitude < -180
        res2 = self.client.post(
            "/routes/smart-route",
            json={"origin": [30.0, 78.0], "destination": [30.0, -190.0]},
        )
        self.assertEqual(res2.status_code, 400)
        self.assertIn("Invalid destination coordinates", res2.json()["detail"])

        # 3. Wrong coordinate array length
        res3 = self.client.post(
            "/routes/smart-route",
            json={"origin": [30.0], "destination": [30.0, 78.0]},
        )
        self.assertEqual(res3.status_code, 400)

    def test_03_osrm_timeout_returns_504(self):
        """Test upstream timeout raises 504 Gateway Timeout."""
        with patch("requests.get", side_effect=requests.Timeout("Connection timed out")):
            payload = {
                "origin": [30.3165, 78.0322],
                "destination": [30.3250, 78.0500],
            }
            res = self.client.post("/routes/smart-route", json=payload)
            self.assertEqual(res.status_code, 504)
            self.assertIn("timed out", res.json()["detail"].lower())

    def test_04_upstream_service_error_returns_502(self):
        """Test upstream 500 or network exception raises 502 Bad Gateway."""
        with patch("requests.get", side_effect=requests.ConnectionError("Failed to connect")):
            payload = {
                "origin": [30.3165, 78.0322],
                "destination": [30.3250, 78.0500],
            }
            res = self.client.post("/routes/smart-route", json=payload)
            self.assertEqual(res.status_code, 502)
            self.assertIn("unavailable", res.json()["detail"].lower())

    def test_05_no_route_returns_404(self):
        """Test OSRM NoRoute code returns 404 Not Found."""
        with patch("requests.get") as mock_get:
            mock_resp = MagicMock()
            mock_resp.status_code = 200
            mock_resp.json.return_value = {"code": "NoRoute", "message": "Impossible route"}
            mock_get.return_value = mock_resp

            payload = {
                "origin": [30.3165, 78.0322],
                "destination": [30.3250, 78.0500],
            }
            res = self.client.post("/routes/smart-route", json=payload)
            self.assertEqual(res.status_code, 404)
            self.assertIn("No drivable route found", res.json()["detail"])

    def test_06_alternatives_parsing_and_fastest_shortest_comparison(self):
        """Test comparing multiple routes properly tags the fastest and shortest routes."""
        mock_osrm_response = {
            "code": "Ok",
            "routes": [
                {
                    "distance": 4500.0,
                    "duration": 300.0,  # Fastest (300s vs 400s), but longer distance (4.5km vs 3.8km)
                    "geometry": {
                        "type": "LineString",
                        "coordinates": [[78.0, 30.0], [78.1, 30.1]],
                    },
                    "legs": [{"steps": []}],
                },
                {
                    "distance": 3800.0,
                    "duration": 400.0,  # Shortest distance (3.8km vs 4.5km), but slower (400s vs 300s)
                    "geometry": {
                        "type": "LineString",
                        "coordinates": [[78.0, 30.0], [78.05, 30.05], [78.1, 30.1]],
                    },
                    "legs": [{"steps": []}],
                },
            ],
            "waypoints": [],
        }

        with patch("requests.get") as mock_get:
            mock_resp = MagicMock()
            mock_resp.status_code = 200
            mock_resp.json.return_value = mock_osrm_response
            mock_get.return_value = mock_resp

            payload = {
                "origin": [30.0, 78.0],
                "destination": [30.1, 78.1],
                "max_alternatives": 2,
            }
            res = self.client.post("/routes/smart-route", json=payload)
            self.assertEqual(res.status_code, 200)
            data = res.json()
            routes = data["routes"]
            self.assertEqual(len(routes), 2)

            # Route 0 should be Fastest
            self.assertTrue(routes[0]["is_fastest"])
            self.assertFalse(routes[0]["is_shortest"])
            self.assertEqual(routes[0]["name"], "Fastest Route")

            # Route 1 should be Shortest
            self.assertFalse(routes[1]["is_fastest"])
            self.assertTrue(routes[1]["is_shortest"])
            self.assertEqual(routes[1]["name"], "Shortest Route")

    def test_07_in_memory_caching_behavior(self):
        """Test that repeated identical requests return cached route without calling OSRM again."""
        mock_osrm_response = {
            "code": "Ok",
            "routes": [
                {
                    "distance": 1000.0,
                    "duration": 120.0,
                    "geometry": {"type": "LineString", "coordinates": [[78.0, 30.0], [78.01, 30.01]]},
                    "legs": [],
                }
            ],
            "waypoints": [],
        }

        with patch("requests.get") as mock_get:
            mock_resp = MagicMock()
            mock_resp.status_code = 200
            mock_resp.json.return_value = mock_osrm_response
            mock_get.return_value = mock_resp

            payload = {
                "origin": [30.12345, 78.12345],
                "destination": [30.23456, 78.23456],
            }
            # First call -> not cached
            res1 = self.client.post("/routes/smart-route", json=payload)
            self.assertEqual(res1.status_code, 200)
            self.assertFalse(res1.json()["metadata"]["cached"])
            self.assertEqual(mock_get.call_count, 1)

            # Second call -> cached
            res2 = self.client.post("/routes/smart-route", json=payload)
            self.assertEqual(res2.status_code, 200)
            self.assertTrue(res2.json()["metadata"]["cached"])
            # OSRM was not called a second time
            self.assertEqual(mock_get.call_count, 1)

    def test_08_search_destinations_with_geoapify(self):
        """Test destination search returns formatted places and calculates proximity distance."""
        mock_geoapify = {
            "features": [
                {
                    "properties": {
                        "name": "Clock Tower",
                        "formatted": "Clock Tower, Chakrata Road, Dehradun",
                        "lat": 30.3243,
                        "lon": 78.0418,
                    }
                }
            ]
        }

        with patch("requests.get") as mock_get:
            mock_resp = MagicMock()
            mock_resp.status_code = 200
            mock_resp.json.return_value = mock_geoapify
            mock_get.return_value = mock_resp

            res = self.client.get(
                "/routes/search-destinations?q=Clock%20Tower&proximity_lat=30.3165&proximity_lon=78.0322"
            )
            self.assertEqual(res.status_code, 200)
            data = res.json()
            self.assertIn("results", data)
            self.assertGreaterEqual(len(data["results"]), 1)
            item = data["results"][0]
            self.assertEqual(item["title"], "Clock Tower")
            self.assertIsNotNone(item["distance_meters"])
            self.assertGreater(item["distance_meters"], 0)

    # ---------------- Phase 2 Civic Intelligence Unit Tests ----------------

    def test_09_status_filtering_excludes_resolved_and_rejected(self):
        """Test that Resolved and Rejected complaints are strictly excluded."""
        self.assertFalse(is_eligible_complaint_status("Resolved"))
        self.assertFalse(is_eligible_complaint_status("resolved"))
        self.assertFalse(is_eligible_complaint_status("Rejected"))
        self.assertFalse(is_eligible_complaint_status("rejected"))

    def test_10_status_filtering_includes_all_eligible_unresolved_statuses(self):
        """Test that Submitted, Pending, Pending Review, and In Progress are recognized as eligible."""
        self.assertTrue(is_eligible_complaint_status("Submitted"))
        self.assertTrue(is_eligible_complaint_status("submitted"))
        self.assertTrue(is_eligible_complaint_status("Pending"))
        self.assertTrue(is_eligible_complaint_status("pending"))
        self.assertTrue(is_eligible_complaint_status("Pending Review"))
        self.assertTrue(is_eligible_complaint_status("pending review"))
        self.assertTrue(is_eligible_complaint_status("In Progress"))
        self.assertTrue(is_eligible_complaint_status("in progress"))

    def test_11_unknown_statuses_handled_safely(self):
        """Test that unknown or missing statuses are not silently reinterpreted as active."""
        self.assertFalse(is_eligible_complaint_status(None))
        self.assertFalse(is_eligible_complaint_status(""))
        self.assertFalse(is_eligible_complaint_status("Unknown"))
        self.assertFalse(is_eligible_complaint_status("Archived"))
        self.assertFalse(is_eligible_complaint_status("Cancelled"))
        self.assertFalse(is_eligible_complaint_status(123))

    def test_12_missing_or_invalid_coordinates_handled_safely(self):
        """Test that invalid or out-of-range coordinates are rejected."""
        self.assertFalse(is_valid_coordinate(None, 78.0))
        self.assertFalse(is_valid_coordinate(30.0, None))
        self.assertFalse(is_valid_coordinate(95.0, 78.0))  # Lat > 90
        self.assertFalse(is_valid_coordinate(-95.0, 78.0))  # Lat < -90
        self.assertFalse(is_valid_coordinate(30.0, 190.0))  # Lon > 180
        self.assertFalse(is_valid_coordinate(30.0, -190.0))  # Lon < -180
        self.assertFalse(is_valid_coordinate(0.0, 0.0))  # Null island rejected
        self.assertFalse(is_valid_coordinate(float("nan"), 78.0))
        self.assertFalse(is_valid_coordinate(30.0, float("inf")))
        self.assertTrue(is_valid_coordinate(30.3165, 78.0322))

    def test_13_complaints_far_from_route_have_zero_hazard(self):
        """Test that complaints farther than HAZARD_BUFFER_METERS (50m) have 0 hazard contribution."""
        coords = [[78.0, 30.0], [78.01, 30.0]]  # East-West route along lat 30.0
        # Complaint located ~500m north (0.005 degrees lat ~ 555 meters)
        far_complaint = {
            "id": "far_1",
            "category": "Pothole / Road Damage",
            "severity": "High",
            "status": "In Progress",
            "latitude": 30.005,
            "longitude": 78.005,
        }
        res = score_route_civic_hazards(coords, [far_complaint])
        self.assertEqual(res["risk_score"], 0.0)
        self.assertEqual(res["risk_level"], "Low")
        self.assertEqual(res["nearby_complaints_count"], 0)
        self.assertEqual(len(res["nearby_complaint_ids"]), 0)

    def test_14_distance_to_polyline_calculation_accuracy(self):
        """Test accurate point-to-polyline distance measuring perpendicular to segment, not just endpoints."""
        # Route goes from (30.0, 78.0) to (30.0, 78.01)
        coords = [[78.0, 30.0], [78.01, 30.0]]
        # Point right on the midpoint of the segment
        dist_on = point_to_polyline_distance_meters(30.0, 78.005, coords)
        self.assertAlmostEqual(dist_on, 0.0, delta=0.5)

        # Point slightly offset perpendicularly (~10 meters north: 0.00009 deg lat ~ 10 m)
        dist_offset = point_to_polyline_distance_meters(30.00009, 78.005, coords)
        self.assertGreater(dist_offset, 5.0)
        self.assertLess(dist_offset, 15.0)

    def test_15_duplicate_complaint_counting_prevention(self):
        """Test that a complaint near multiple route segments is counted at most once per route."""
        # Winding polyline with 4 segments looping near the same point
        coords = [
            [78.000, 30.000],
            [78.001, 30.001],
            [78.002, 30.000],
            [78.001, 29.999],
            [78.000, 30.000],
        ]
        complaint = {
            "id": "single_pothole",
            "category": "Pothole / Road Damage",
            "severity": "High",
            "status": "Submitted",
            "latitude": 30.000,
            "longitude": 78.0005,
        }
        res = score_route_civic_hazards(coords, [complaint])
        # Must only count once
        self.assertEqual(res["nearby_complaints_count"], 1)
        self.assertEqual(len(res["nearby_complaint_ids"]), 1)
        self.assertEqual(res["category_breakdown"]["Pothole / Road Damage"], 1)

    def test_16_deterministic_risk_scoring(self):
        """Test that risk score is 100% deterministic, reproducible, and repeatable."""
        coords = [[78.0, 30.0], [78.01, 30.0]]
        complaints = [
            {
                "id": "c1",
                "category": "Pothole / Road Damage",
                "severity": "High",
                "status": "In Progress",
                "latitude": 30.00005,  # ~5m off route
                "longitude": 78.002,
                "road_damage_score": 80,
            },
            {
                "id": "c2",
                "category": "Waterlogging / Drainage",
                "severity": "Medium",
                "status": "Submitted",
                "latitude": 30.0001,  # ~11m off route
                "longitude": 78.007,
                "road_damage_score": 0,
            },
        ]
        res1 = score_route_civic_hazards(coords, complaints)
        res2 = score_route_civic_hazards(coords, complaints)

        self.assertEqual(res1["risk_score"], res2["risk_score"])
        self.assertEqual(res1["risk_level"], res2["risk_level"])
        self.assertEqual(res1["nearby_complaints_count"], res2["nearby_complaints_count"])
        self.assertGreater(res1["risk_score"], 0.0)

    def test_17_missing_severity_handling_neutral_default(self):
        """Test that missing/None/unknown severity uses the documented neutral default (1.0)."""
        h_none = calculate_hazard_contribution(
            category="Pothole / Road Damage",
            severity=None,
            road_damage_score=0,
            distance_meters=10.0,
        )
        h_medium = calculate_hazard_contribution(
            category="Pothole / Road Damage",
            severity="Medium",
            road_damage_score=0,
            distance_meters=10.0,
        )
        h_unknown = calculate_hazard_contribution(
            category="Pothole / Road Damage",
            severity="unspecified_str",
            road_damage_score=0,
            distance_meters=10.0,
        )
        self.assertEqual(h_none, h_medium)
        self.assertEqual(h_unknown, h_medium)

    def test_18_route_alternative_selection_recommends_cleaner_route(self):
        """Test route alternative selection recommends a cleaner alternative when the fastest route is hazardous."""
        # Route 0: Fastest (300s), but passes right through 3 potholes
        # Route 1: Alternative (360s, +1 min), but 0 potholes
        routes = [
            {
                "id": "route_0",
                "name": "Fastest Route",
                "distance_meters": 3000.0,
                "duration_seconds": 300.0,
                "geometry": {"type": "LineString", "coordinates": [[78.0, 30.0], [78.01, 30.0]]},
                "steps": [],
                "is_fastest": True,
                "is_shortest": False,
            },
            {
                "id": "route_1",
                "name": "Alternative Route 1",
                "distance_meters": 3200.0,
                "duration_seconds": 360.0,
                "geometry": {"type": "LineString", "coordinates": [[78.0, 30.0], [78.005, 30.02], [78.01, 30.0]]},
                "steps": [],
                "is_fastest": False,
                "is_shortest": False,
            },
        ]
        # Potholes placed directly on Route 0
        complaints = [
            {
                "id": "p1",
                "category": "Pothole / Road Damage",
                "severity": "High",
                "status": "In Progress",
                "latitude": 30.0,
                "longitude": 78.003,
            },
            {
                "id": "p2",
                "category": "Pothole / Road Damage",
                "severity": "High",
                "status": "In Progress",
                "latitude": 30.0,
                "longitude": 78.006,
            },
            {
                "id": "p3",
                "category": "Waterlogging / Drainage",
                "severity": "High",
                "status": "Submitted",
                "latitude": 30.0,
                "longitude": 78.008,
            },
        ]

        scored_routes, nearby, summary = evaluate_route_recommendations(routes, complaints)

        # Route 0 has high risk
        self.assertGreater(scored_routes[0]["civic_scoring"]["risk_score"], 30.0)
        self.assertFalse(scored_routes[0]["is_civic_smart"])

        # Route 1 has low risk (0 complaints) and is designated civic-smart!
        self.assertEqual(scored_routes[1]["civic_scoring"]["risk_score"], 0.0)
        self.assertTrue(scored_routes[1]["is_civic_smart"])
        self.assertIn("avoids", scored_routes[1]["recommendation_reason"].lower())
        self.assertEqual(summary["recommended_route_id"], "route_1")

    def test_19_single_route_fallback(self):
        """Test that single route returned from provider is marked civic-smart with single-route notice."""
        routes = [
            {
                "id": "route_0",
                "name": "Standard Route",
                "distance_meters": 2000.0,
                "duration_seconds": 250.0,
                "geometry": {"type": "LineString", "coordinates": [[78.0, 30.0], [78.01, 30.0]]},
                "steps": [],
                "is_fastest": True,
                "is_shortest": True,
            }
        ]
        scored_routes, nearby, summary = evaluate_route_recommendations(routes, [])
        self.assertTrue(scored_routes[0]["is_civic_smart"])
        self.assertTrue(summary["single_route_fallback"])
        self.assertIn("Single driving corridor", scored_routes[0]["recommendation_reason"])

    def test_20_empty_complaint_data(self):
        """Test scoring works reliably and returns 0 risk when complaint database is empty."""
        routes = [
            {
                "id": "route_0",
                "name": "Fastest Route",
                "distance_meters": 2000.0,
                "duration_seconds": 200.0,
                "geometry": {"type": "LineString", "coordinates": [[78.0, 30.0], [78.01, 30.0]]},
                "steps": [],
            },
            {
                "id": "route_1",
                "name": "Alternative Route",
                "distance_meters": 2500.0,
                "duration_seconds": 260.0,
                "geometry": {"type": "LineString", "coordinates": [[78.0, 30.0], [78.01, 30.0]]},
                "steps": [],
            },
        ]
        scored_routes, nearby, summary = evaluate_route_recommendations(routes, [])
        self.assertEqual(len(nearby), 0)
        self.assertEqual(scored_routes[0]["civic_scoring"]["risk_score"], 0.0)
        self.assertEqual(scored_routes[0]["civic_scoring"]["risk_level"], "Low")
        # With zero risk, fastest route is civic-smart
        self.assertTrue(scored_routes[0]["is_civic_smart"])

    def test_21_canonical_categories_and_other_civic_issue(self):
        """Test that all canonical civic categories and 'Other Civic Issue' are properly mapped."""
        test_cats = [
            ("pothole", "Pothole / Road Damage"),
            ("road cracks", "Pothole / Road Damage"),
            ("garbage", "Garbage / Waste"),
            ("streetlight", "Street Light"),
            ("water leak", "Water Leakage"),
            ("waterlogging", "Waterlogging / Drainage"),
            ("traffic signal", "Traffic Light / Signal"),
            ("other civic issue", "Other Civic Issue"),
        ]
        for raw_cat, expected_canonical in test_cats:
            complaint = {
                "id": f"c_{raw_cat}",
                "category": raw_cat,
                "severity": "Medium",
                "status": "In Progress",
                "latitude": 30.0,
                "longitude": 78.005,
            }
            res = score_route_civic_hazards([[78.0, 30.0], [78.01, 30.0]], [complaint])
            self.assertIn(expected_canonical, res["category_breakdown"])

    def test_22_api_integration_with_complaint_scoring(self):
        """Full API test: POST /routes/smart-route evaluates complaints from database session."""
        mock_osrm_response = {
            "code": "Ok",
            "routes": [
                {
                    "distance": 3000.0,
                    "duration": 300.0,
                    "geometry": {
                        "type": "LineString",
                        "coordinates": [[78.0, 30.0], [78.01, 30.0]],
                    },
                    "legs": [],
                }
            ],
            "waypoints": [],
        }

        # Mock DB session to return 1 active pothole and 1 resolved complaint
        mock_active_complaint = ComplaintDB(
            id="ACTIVE_POTHOLE_1",
            category="Pothole / Road Damage",
            severity="High",
            status="In Progress",
            location="Main Road",
            latitude=30.00005,
            longitude=78.005,
            road_damage_score=75,
        )

        mock_db = MagicMock()
        mock_db.query.return_value.filter.return_value.all.return_value = [mock_active_complaint]

        app.dependency_overrides[get_db] = lambda: mock_db
        try:
            with patch("requests.get") as mock_get:
                mock_resp = MagicMock()
                mock_resp.status_code = 200
                mock_resp.json.return_value = mock_osrm_response
                mock_get.return_value = mock_resp

                payload = {
                    "origin": [30.0, 78.0],
                    "destination": [30.0, 78.01],
                }
                res = self.client.post("/routes/smart-route", json=payload)
                self.assertEqual(res.status_code, 200)
                data = res.json()

                self.assertIn("nearby_complaints", data)
                self.assertEqual(len(data["nearby_complaints"]), 1)
                self.assertEqual(data["nearby_complaints"][0]["id"], "ACTIVE_POTHOLE_1")

                route = data["routes"][0]
                self.assertEqual(route["civic_score_status"], "scored")
                self.assertGreater(route["civic_scoring"]["risk_score"], 0.0)
                self.assertEqual(route["civic_scoring"]["nearby_complaints_count"], 1)
                self.assertEqual(
                    route["civic_scoring"]["category_breakdown"]["Pothole / Road Damage"], 1
                )
        finally:
            app.dependency_overrides.pop(get_db, None)

    # ---------------- Phase 3: Emergency Mode & Night Safety Tests ----------------

    def test_23_nearby_emergency_places_hospitals(self):
        """Test GET /routes/nearby-emergency-places returns hospitals with distance, address and 112 helpline."""
        mock_geoapify_response = {
            "type": "FeatureCollection",
            "features": [
                {
                    "type": "Feature",
                    "properties": {
                        "name": "Doon Government Hospital",
                        "formatted": "Court Road, Dehradun, Uttarakhand 248001",
                        "lat": 30.3210,
                        "lon": 78.0380,
                        "distance": 850.0,
                        "contact": {"phone": "+91-135-2659000"},
                    },
                    "geometry": {"type": "Point", "coordinates": [78.0380, 30.3210]},
                },
                {
                    "type": "Feature",
                    "properties": {
                        "name": "Max Super Speciality Hospital",
                        "formatted": "Mussoorie Diversion Road, Dehradun",
                        "lat": 30.3650,
                        "lon": 78.0750,
                        "distance": 5400.0,
                    },
                    "geometry": {"type": "Point", "coordinates": [78.0750, 30.3650]},
                },
            ],
        }

        with patch("requests.get") as mock_get:
            mock_resp = MagicMock()
            mock_resp.status_code = 200
            mock_resp.json.return_value = mock_geoapify_response
            mock_get.return_value = mock_resp

            res = self.client.get(
                "/routes/nearby-emergency-places?lat=30.3165&lon=78.0322&place_type=hospital"
            )
            self.assertEqual(res.status_code, 200)
            data = res.json()
            self.assertEqual(data["code"], "Ok")
            self.assertEqual(data["place_type"], "hospital")
            self.assertEqual(data["emergency_helpline"], "112")
            self.assertIn("CivicFix does not verify live bed", data["disclaimer"])
            self.assertEqual(len(data["results"]), 2)

            # Hospital 1: includes phone number because it was provided by trustworthy source
            h1 = data["results"][0]
            self.assertEqual(h1["name"], "Doon Government Hospital")
            self.assertEqual(h1["phone"], "+91-135-2659000")
            self.assertEqual(h1["distance_meters"], 850.0)

            # Hospital 2: phone is null when not provided (never fabricated)
            h2 = data["results"][1]
            self.assertEqual(h2["name"], "Max Super Speciality Hospital")
            self.assertIsNone(h2["phone"])
            self.assertEqual(h2["distance_meters"], 5400.0)

    def test_24_nearby_emergency_places_police(self):
        """Test GET /routes/nearby-emergency-places returns police stations."""
        mock_geoapify_response = {
            "type": "FeatureCollection",
            "features": [
                {
                    "type": "Feature",
                    "properties": {
                        "name": "Kotwali Police Station",
                        "formatted": "Paltan Bazaar, Dehradun",
                        "lat": 30.3205,
                        "lon": 78.0350,
                        "distance": 620.0,
                    },
                }
            ],
        }

        with patch("requests.get") as mock_get:
            mock_resp = MagicMock()
            mock_resp.status_code = 200
            mock_resp.json.return_value = mock_geoapify_response
            mock_get.return_value = mock_resp

            res = self.client.get(
                "/routes/nearby-emergency-places?lat=30.3165&lon=78.0322&place_type=police"
            )
            self.assertEqual(res.status_code, 200)
            data = res.json()
            self.assertEqual(data["place_type"], "police")
            self.assertEqual(len(data["results"]), 1)
            self.assertEqual(data["results"][0]["name"], "Kotwali Police Station")

    def test_25_nearby_emergency_places_invalid_coords_and_type(self):
        """Test invalid coordinates or unsupported place_type return 400 Bad Request."""
        # 1. Invalid lat > 90
        res1 = self.client.get("/routes/nearby-emergency-places?lat=95.0&lon=78.0&place_type=hospital")
        self.assertEqual(res1.status_code, 400)
        self.assertIn("Invalid coordinates", res1.json()["detail"])

        # 2. Invalid place type
        res2 = self.client.get("/routes/nearby-emergency-places?lat=30.0&lon=78.0&place_type=cinema")
        self.assertEqual(res2.status_code, 400)
        self.assertIn("Invalid place_type", res2.json()["detail"])

    def test_26_nearby_emergency_places_empty_and_fallback(self):
        """Test empty provider results returns empty list with 112 helpline and truthful disclaimer without crashing."""
        with patch("requests.get") as mock_get:
            mock_resp = MagicMock()
            mock_resp.status_code = 200
            mock_resp.json.return_value = {"type": "FeatureCollection", "features": []}
            mock_get.return_value = mock_resp

            res = self.client.get(
                "/routes/nearby-emergency-places?lat=30.3165&lon=78.0322&place_type=hospital"
            )
            self.assertEqual(res.status_code, 200)
            data = res.json()
            self.assertEqual(data["results"], [])
            self.assertEqual(data["emergency_helpline"], "112")
            self.assertIn("CivicFix does not verify live bed", data["disclaimer"])

    def test_27_night_safety_insights_extraction(self):
        """Test extract_night_safety_insights correctly aggregates Street Light complaints along routes."""
        scored_routes = [
            {
                "id": "route_0",
                "name": "Fastest Route",
                "duration_seconds": 300.0,
                "civic_scoring": {
                    "category_breakdown": {
                        "Street Light": 3,
                        "Pothole / Road Damage": 1,
                    }
                },
            },
            {
                "id": "route_1",
                "name": "Alternative Route",
                "duration_seconds": 360.0,
                "civic_scoring": {
                    "category_breakdown": {
                        "Street Light": 0,
                        "Pothole / Road Damage": 0,
                    }
                },
            },
        ]

        insights = extract_night_safety_insights(scored_routes)
        self.assertEqual(insights["total_streetlight_complaints_corridor"], 3)
        self.assertEqual(len(insights["routes"]), 2)
        self.assertEqual(insights["routes"][0]["streetlight_defects_count"], 3)
        self.assertTrue(insights["routes"][0]["has_reported_dark_spots"])
        self.assertEqual(insights["routes"][1]["streetlight_defects_count"], 0)
        self.assertFalse(insights["routes"][1]["has_reported_dark_spots"])
        self.assertIn("not represent verified photometric", insights["disclaimer"])

    def test_28_smart_route_metadata_includes_night_safety(self):
        """Test that POST /routes/smart-route response metadata includes night_safety insights."""
        mock_osrm_response = {
            "code": "Ok",
            "routes": [
                {
                    "distance": 2000.0,
                    "duration": 250.0,
                    "geometry": {
                        "type": "LineString",
                        "coordinates": [[78.0, 30.0], [78.01, 30.0]],
                    },
                    "legs": [],
                }
            ],
            "waypoints": [],
        }

        with patch("requests.get") as mock_get:
            mock_resp = MagicMock()
            mock_resp.status_code = 200
            mock_resp.json.return_value = mock_osrm_response
            mock_get.return_value = mock_resp

            payload = {"origin": [30.0, 78.0], "destination": [30.0, 78.01]}
            res = self.client.post("/routes/smart-route", json=payload)
            self.assertEqual(res.status_code, 200)
            data = res.json()
            self.assertIn("night_safety", data["metadata"])
            self.assertIn("total_streetlight_complaints_corridor", data["metadata"]["night_safety"])


if __name__ == "__main__":
    unittest.main()
