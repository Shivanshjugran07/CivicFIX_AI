"""
CivicFix AI — Phase 5 Backend Test Suite
Tests for City Assist & Essential Places:
- Coordinate validation for city places
- All 10 supported categories (Essential Stops, Hungry Mode, Walk & Explore)
- Invalid category and invalid coordinates rejection
- Truthful place field parsing (no invented ratings, prices, or hours)
- In-memory thread-safe cache & force refresh
- Nearby city places endpoint GET /routes/nearby-city-places
- Hungry Mode search query filtering
- Multi-stop journey routing with intermediate waypoints
- Waypoint limit enforcement (max 10)
- Invalid waypoint coordinates rejection
- Walking travel mode (OSRM foot profile)
- Invalid travel mode rejection
- Preservation of Phase 1-4 response structure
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
from city_places_service import (
    fetch_nearby_city_places,
    is_valid_place_coordinate,
    clear_city_places_cache,
    set_city_places_provider_override,
    CITY_PLACE_CATEGORIES,
    CITY_PLACES_DISCLAIMER,
)


class TestSmartRoutePhase5Backend(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)
        clear_city_places_cache()
        set_city_places_provider_override(None)
        with _smart_route_cache_lock:
            _smart_route_cache.clear()

    def tearDown(self):
        clear_city_places_cache()
        set_city_places_provider_override(None)

    def test_01_coordinate_validation(self):
        """Validates geographic latitude and longitude bounds and Null Island rejection."""
        self.assertTrue(is_valid_place_coordinate(30.3165, 78.0322))
        self.assertTrue(is_valid_place_coordinate(-33.8688, 151.2093))
        self.assertFalse(is_valid_place_coordinate(91.0, 78.0))
        self.assertFalse(is_valid_place_coordinate(-90.5, 78.0))
        self.assertFalse(is_valid_place_coordinate(30.0, 181.0))
        self.assertFalse(is_valid_place_coordinate(30.0, -181.0))
        self.assertFalse(is_valid_place_coordinate(0.0, 0.0))  # Null Island
        self.assertFalse(is_valid_place_coordinate(None, 78.0))
        self.assertFalse(is_valid_place_coordinate(float("nan"), 78.0))
        self.assertFalse(is_valid_place_coordinate(float("inf"), 78.0))

    def test_02_all_supported_categories(self):
        """Verifies all 10 canonical categories are defined with labels and default names."""
        expected_categories = [
            "fuel", "ev_charging", "pharmacy", "atm", "toilet", "parking",
            "restaurant", "cafe", "park", "attraction"
        ]
        for cat in expected_categories:
            self.assertIn(cat, CITY_PLACE_CATEGORIES)
            meta = CITY_PLACE_CATEGORIES[cat]
            self.assertTrue(len(meta["label"]) > 0)
            self.assertTrue(len(meta["geoapify"]) > 0)
            self.assertTrue(len(meta["osm"]) > 0)
            self.assertTrue(len(meta["default_name"]) > 0)

    def test_03_places_service_provider_override_and_truthful_fields(self):
        """Tests that provider override returns expected truthful fields without hallucinated ratings or prices."""
        sample_places = [
            {
                "id": "fuel_1",
                "name": "Indian Oil Petrol Pump",
                "category": "fuel",
                "category_label": "Petrol Station",
                "address": "Rajpur Road, Dehradun",
                "latitude": 30.3200,
                "longitude": 78.0400,
                "distance_meters": 450.0,
                "phone": "+91 135 2740001",
                "website": None,
                "opening_hours": "06:00 - 23:00",
                "source": "Geoapify Places",
            }
        ]
        set_city_places_provider_override(lambda lat, lon, cat, limit, q: sample_places)

        res = fetch_nearby_city_places(30.3165, 78.0322, "fuel")
        self.assertEqual(res["code"], "Ok")
        self.assertEqual(res["category"], "fuel")
        self.assertEqual(len(res["results"]), 1)
        p = res["results"][0]
        self.assertEqual(p["name"], "Indian Oil Petrol Pump")
        self.assertEqual(p["phone"], "+91 135 2740001")
        self.assertIsNone(p["website"])
        # Ensure ratings/price are NOT fabricated in place response
        self.assertNotIn("rating", p)
        self.assertNotIn("price", p)
        self.assertEqual(res["disclaimer"], CITY_PLACES_DISCLAIMER)

    def test_04_places_service_cache_and_clear(self):
        """Verifies in-memory caching returns cached results and clear purges them."""
        call_count = 0

        def mock_provider(lat, lon, cat, limit, q):
            nonlocal call_count
            call_count += 1
            return [{
                "id": f"atm_{call_count}",
                "name": f"SBI ATM #{call_count}",
                "category": "atm",
                "category_label": "ATM & Banking",
                "address": "Paltan Bazar",
                "latitude": 30.3170,
                "longitude": 78.0330,
                "distance_meters": 120.0,
                "phone": None,
                "website": None,
                "opening_hours": "24/7",
                "source": "Geoapify Places",
            }]

        set_city_places_provider_override(mock_provider)

        # First call fetches from provider
        res1 = fetch_nearby_city_places(30.3165, 78.0322, "atm")
        self.assertEqual(call_count, 1)
        self.assertEqual(res1["results"][0]["name"], "SBI ATM #1")

        # Second call hits cache
        res2 = fetch_nearby_city_places(30.3165, 78.0322, "atm")
        self.assertEqual(call_count, 1)
        self.assertEqual(res2["results"][0]["name"], "SBI ATM #1")

        # Clear cache triggers fresh call
        clear_city_places_cache()
        res3 = fetch_nearby_city_places(30.3165, 78.0322, "atm")
        self.assertEqual(call_count, 2)
        self.assertEqual(res3["results"][0]["name"], "SBI ATM #2")

    def test_05_endpoint_get_nearby_city_places_success(self):
        """Tests GET /routes/nearby-city-places returns 200 with valid structure."""
        set_city_places_provider_override(lambda lat, lon, cat, limit, q: [{
            "id": "pharm_1",
            "name": "Apollo Pharmacy",
            "category": "pharmacy",
            "category_label": "Pharmacy",
            "address": "Chakrata Road",
            "latitude": 30.3210,
            "longitude": 78.0350,
            "distance_meters": 350.0,
            "phone": "+91 135 2555555",
            "website": None,
            "opening_hours": "24 Hours",
            "source": "Geoapify Places",
        }])

        resp = self.client.get(
            "/routes/nearby-city-places",
            params={"lat": 30.3165, "lon": 78.0322, "category": "pharmacy", "radius_meters": 3000}
        )
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertEqual(data["code"], "Ok")
        self.assertEqual(data["category"], "pharmacy")
        self.assertEqual(len(data["results"]), 1)
        self.assertEqual(data["results"][0]["name"], "Apollo Pharmacy")
        self.assertIn("disclaimer", data)

    def test_06_endpoint_invalid_category(self):
        """Tests that invalid category returns 400 Bad Request."""
        resp = self.client.get(
            "/routes/nearby-city-places",
            params={"lat": 30.3165, "lon": 78.0322, "category": "space_station"}
        )
        self.assertEqual(resp.status_code, 400)
        self.assertIn("Invalid category", resp.json()["detail"])

    def test_07_endpoint_invalid_coordinates(self):
        """Tests that invalid coordinates return 400 Bad Request."""
        resp = self.client.get(
            "/routes/nearby-city-places",
            params={"lat": 95.0, "lon": 78.0322, "category": "fuel"}
        )
        self.assertEqual(resp.status_code, 400)
        self.assertIn("Invalid coordinates", resp.json()["detail"])

    def test_08_hungry_mode_search_query_filter(self):
        """Tests Hungry Mode with query text filtering."""
        captured_query = None

        def mock_search(lat, lon, cat, limit, q):
            nonlocal captured_query
            captured_query = q
            return [{
                "id": "cafe_1",
                "name": "Cafe Dehradun Coffee Co",
                "category": "cafe",
                "category_label": "Cafe",
                "address": "Ashley Hall",
                "latitude": 30.3250,
                "longitude": 78.0390,
                "distance_meters": 600.0,
                "phone": None,
                "website": None,
                "opening_hours": "08:00 - 22:00",
                "source": "Geoapify Places",
            }]

        set_city_places_provider_override(mock_search)

        resp = self.client.get(
            "/routes/nearby-city-places",
            params={"lat": 30.3165, "lon": 78.0322, "category": "cafe", "query": "coffee"}
        )
        self.assertEqual(resp.status_code, 200)
        self.assertEqual(captured_query, "coffee")
        data = resp.json()
        self.assertEqual(data["results"][0]["name"], "Cafe Dehradun Coffee Co")

    @patch("requests.get")
    def test_09_smart_route_with_intermediate_waypoints(self, mock_get):
        """Tests Along My Route multi-stop route calculation with intermediate waypoints."""
        # Mock OSRM multi-leg response (Origin -> WP1 -> Destination = 2 legs)
        mock_response = MagicMock()
        mock_response.status_code = 200
        mock_response.json.return_value = {
            "code": "Ok",
            "routes": [
                {
                    "distance": 4500.0,
                    "duration": 720.0,
                    "geometry": {
                        "coordinates": [
                            [78.0322, 30.3165],
                            [78.0350, 30.3180],
                            [78.0437, 30.3256],
                        ]
                    },
                    "legs": [
                        {
                            "distance": 1500.0,
                            "duration": 240.0,
                            "steps": [
                                {
                                    "name": "Subhash Road",
                                    "distance": 1500.0,
                                    "duration": 240.0,
                                    "maneuver": {"type": "depart", "modifier": None},
                                }
                            ],
                        },
                        {
                            "distance": 3000.0,
                            "duration": 480.0,
                            "steps": [
                                {
                                    "name": "Rajpur Road",
                                    "distance": 3000.0,
                                    "duration": 480.0,
                                    "maneuver": {"type": "turn", "modifier": "right"},
                                }
                            ],
                        },
                    ],
                }
            ],
            "waypoints": [
                {"location": [78.0322, 30.3165], "name": "Start"},
                {"location": [78.0350, 30.3180], "name": "Stop 1"},
                {"location": [78.0437, 30.3256], "name": "End"},
            ],
        }
        mock_get.return_value = mock_response

        payload = {
            "origin": [30.3165, 78.0322],
            "destination": [30.3256, 78.0437],
            "waypoints": [[30.3180, 78.0350]],
            "mode": "driving",
        }
        resp = self.client.post("/routes/smart-route", json=payload)
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertEqual(data["code"], "Ok")
        self.assertEqual(len(data["routes"]), 1)
        route = data["routes"][0]
        self.assertEqual(route["name"], "Multi-Stop Route (1 stop)")
        self.assertEqual(route["distance_meters"], 4500.0)
        self.assertEqual(route["duration_seconds"], 720.0)
        # Verify steps from both legs are aggregated
        self.assertEqual(len(route["steps"]), 2)
        self.assertEqual(route["steps"][0]["name"], "Subhash Road")
        self.assertEqual(route["steps"][1]["name"], "Rajpur Road")
        # Metadata checks
        meta = data["metadata"]
        self.assertEqual(meta["travel_mode"], "driving")
        self.assertEqual(meta["waypoints_count"], 1)
        self.assertEqual(meta["waypoints"], [[30.3180, 78.0350]])

        # Verify OSRM URL passed to requests.get contains waypoint coordinates
        call_url = mock_get.call_args[0][0]
        self.assertIn("78.0322,30.3165;78.035,30.318;78.0437,30.3256", call_url)

    def test_10_smart_route_waypoint_limit_exceeded(self):
        """Tests that exceeding 10 intermediate waypoints returns 400 Bad Request."""
        too_many_waypoints = [[30.3165 + i * 0.001, 78.0322 + i * 0.001] for i in range(11)]
        payload = {
            "origin": [30.3165, 78.0322],
            "destination": [30.3256, 78.0437],
            "waypoints": too_many_waypoints,
        }
        resp = self.client.post("/routes/smart-route", json=payload)
        self.assertEqual(resp.status_code, 400)
        self.assertIn("maximum of 10 intermediate waypoints", resp.json()["detail"])

    def test_11_smart_route_invalid_waypoint_coordinates(self):
        """Tests that invalid waypoint coordinates return 400 Bad Request."""
        payload = {
            "origin": [30.3165, 78.0322],
            "destination": [30.3256, 78.0437],
            "waypoints": [[120.0, 78.0322]],  # Latitude > 90
        }
        resp = self.client.post("/routes/smart-route", json=payload)
        self.assertEqual(resp.status_code, 400)
        self.assertIn("Invalid waypoint 1 coordinates", resp.json()["detail"])

    @patch("requests.get")
    def test_12_smart_route_walking_mode(self, mock_get):
        """Tests pedestrian routing uses OSRM foot profile."""
        mock_response = MagicMock()
        mock_response.status_code = 200
        mock_response.json.return_value = {
            "code": "Ok",
            "routes": [
                {
                    "distance": 800.0,
                    "duration": 640.0,
                    "geometry": {"coordinates": [[78.0322, 30.3165], [78.0350, 30.3180]]},
                    "legs": [
                        {
                            "distance": 800.0,
                            "duration": 640.0,
                            "steps": [
                                {
                                    "name": "Pedestrian Path",
                                    "distance": 800.0,
                                    "duration": 640.0,
                                    "maneuver": {"type": "depart", "modifier": None},
                                }
                            ],
                        }
                    ],
                }
            ],
            "waypoints": [],
        }
        mock_get.return_value = mock_response

        payload = {
            "origin": [30.3165, 78.0322],
            "destination": [30.3180, 78.0350],
            "mode": "walking",
        }
        resp = self.client.post("/routes/smart-route", json=payload)
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertEqual(data["routes"][0]["name"], "Walking Route")
        self.assertEqual(data["metadata"]["travel_mode"], "walking")
        self.assertEqual(data["metadata"]["traffic_mode"], "pedestrian_network")

        # Verify /route/v1/foot/ profile was queried
        call_url = mock_get.call_args[0][0]
        self.assertIn("/route/v1/foot/", call_url)

    def test_13_smart_route_invalid_travel_mode(self):
        """Tests that invalid travel mode returns 400 Bad Request."""
        payload = {
            "origin": [30.3165, 78.0322],
            "destination": [30.3256, 78.0437],
            "mode": "hoverboard",
        }
        resp = self.client.post("/routes/smart-route", json=payload)
        self.assertEqual(resp.status_code, 400)
        self.assertIn("Invalid travel mode", resp.json()["detail"])

    @patch("requests.get")
    def test_14_preservation_of_phase1_to_4_structure(self, mock_get):
        """Tests that standard driving route maintains all Phase 1-4 fields intact."""
        mock_response = MagicMock()
        mock_response.status_code = 200
        mock_response.json.return_value = {
            "code": "Ok",
            "routes": [
                {
                    "distance": 2000.0,
                    "duration": 300.0,
                    "geometry": {"coordinates": [[78.0322, 30.3165], [78.0350, 30.3180]]},
                    "legs": [
                        {
                            "distance": 2000.0,
                            "duration": 300.0,
                            "steps": [],
                        }
                    ],
                }
            ],
            "waypoints": [],
        }
        mock_get.return_value = mock_response

        payload = {
            "origin": [30.3165, 78.0322],
            "destination": [30.3180, 78.0350],
        }
        resp = self.client.post("/routes/smart-route", json=payload)
        self.assertEqual(resp.status_code, 200)
        data = resp.json()

        # Phase 1 & 2
        self.assertIn("routes", data)
        self.assertIn("nearby_complaints", data)
        route = data["routes"][0]
        self.assertIn("civic_scoring", route)
        self.assertIn("waterlogging_intelligence", route)

        # Phase 3
        meta = data["metadata"]
        self.assertIn("night_safety", meta)

        # Phase 4
        self.assertIn("weather", meta)
        self.assertIn("waterlogging", meta)

        # Phase 5
        self.assertEqual(meta["travel_mode"], "driving")
        self.assertEqual(meta["waypoints_count"], 0)

    # 15. Nominatim Structured Search Fallback
    def test_15_nominatim_fallback_structured_search(self):
        """Verifies Nominatim fallback queries structured OSM tags (amenity=restaurant)."""
        clear_city_places_cache()
        set_city_places_provider_override(None)

        with patch("requests.get") as mock_get:
            mock_resp = MagicMock()
            mock_resp.status_code = 200
            mock_resp.json.return_value = [
                {
                    "osm_id": 998877,
                    "display_name": "Dehradun Dhaba, Rajpur Road, Dehradun",
                    "lat": "30.3200",
                    "lon": "78.0350",
                }
            ]
            mock_get.return_value = mock_resp

            with patch.dict("os.environ", {"GEOAPIFY_API_KEY": ""}):
                res = fetch_nearby_city_places(30.3165, 78.0322, "restaurant")
                self.assertEqual(res["code"], "Ok")
                self.assertEqual(len(res["results"]), 1)
                place = res["results"][0]
                self.assertEqual(place["name"], "Dehradun Dhaba")
                self.assertEqual(place["source"], "OpenStreetMap Nominatim")

                # Verify structured param was sent to Nominatim
                call_args = mock_get.call_args
                self.assertIn("params", call_args.kwargs)
                self.assertEqual(call_args.kwargs["params"].get("amenity"), "restaurant")

        clear_city_places_cache()


if __name__ == "__main__":
    unittest.main()
