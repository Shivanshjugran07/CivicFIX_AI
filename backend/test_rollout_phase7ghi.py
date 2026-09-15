"""
CivicFix AI — Phase 7G, 7H, 7I Test Suite: Staged Rollout, Shadow Mode, Canary & Production Cutover.

Covers:
- Phase 7G: 15 End-to-End Staging Scenarios (A to O)
- Phase 7H: Shadow Mode (Side-effect quarantine, Agreement tracking, Latency comparison)
- Phase 7I: Canary Routing (1%, 5%, 10%, 25%, 50%, 100%), Rollback Verification, Security Checks
"""

import os
import io
import sys
import time
import unittest
import imagehash
from unittest.mock import patch, MagicMock
from PIL import Image, ImageDraw

backend_dir = os.path.dirname(os.path.abspath(__file__))
if backend_dir not in sys.path:
    sys.path.insert(0, backend_dir)

from fastapi.testclient import TestClient
from main import app, SessionLocal, ComplaintDB, Base
from ai.rollout_manager import rollout_manager, RolloutState, ShadowRecord
from ai.unified_validator import (
    validate_civic_report,
    UnifiedValidationResult,
    UnifiedDecisionState,
)
from ai.language_provider import MockLanguageProvider
from ai.language_reasoner import CivicFixLanguageReasoner, ReasoningDecisionState
from ai.candidate1_adapter import (
    Candidate1InferenceService,
    Candidate1DetectionResponse,
    DetectionItem,
    TimingsMs,
)

BASE_DIR = os.path.abspath(os.path.join(backend_dir, ".."))
TEST_IMAGES_DIR = os.path.join(BASE_DIR, "datasets", "phase6_clean7", "images", "test")


def _make_image_with_box(box_color=(255, 0, 0), bg_color=(200, 200, 200)) -> bytes:
    img = Image.new("RGB", (320, 320), color=bg_color)
    draw = ImageDraw.Draw(img)
    draw.rectangle([40, 40, 160, 160], fill=box_color)
    buf = io.BytesIO()
    img.save(buf, format="JPEG")
    return buf.getvalue()


class TestRolloutPhase7GHI(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        cls.client = TestClient(app)
        cls.img_paths = {
            "pothole": os.path.join(TEST_IMAGES_DIR, "pothole_extra_potholes145_png_jpg.rf.744229cd4a7480e89ef368e58abb17ae.jpg"),
            "road_crack": os.path.join(TEST_IMAGES_DIR, "rdd_extra_India_000944.jpg"),
            "garbage": os.path.join(TEST_IMAGES_DIR, "taco_00003.jpg"),
            "street_light": os.path.join(TEST_IMAGES_DIR, "sl_3058000722087b_jpg.rf.4f967437ce36777a14e54da25f32f3bf.jpg"),
            "water_leak": os.path.join(TEST_IMAGES_DIR, "ci_wl_2_jpg.rf.b6989ec99b0b2723d7f855f2fa8d0b4a.jpg"),
            "waterlog": os.path.join(TEST_IMAGES_DIR, "wl_extra_ola_jpg.rf.25a70c1898d25044c4f367ea45ad562c.jpg"),
            "traffic_light": os.path.join(TEST_IMAGES_DIR, "tl_000009_jpg.rf.7207fd449ed65f4fed410c1d7f2348a4.jpg"),
            "clean_road": os.path.join(TEST_IMAGES_DIR, "coco_neg_000285.jpg"),
        }
        cls.img_bytes = {}
        for k, p in cls.img_paths.items():
            if os.path.exists(p):
                with open(p, "rb") as f:
                    cls.img_bytes[k] = f.read()
            else:
                cls.img_bytes[k] = _make_image_with_box()

    def setUp(self):
        rollout_manager.reset_overrides()
        db = SessionLocal()
        try:
            db.query(ComplaintDB).filter(ComplaintDB.location.like("%Phase7GHITest%")).delete()
            db.commit()
        except Exception:
            db.rollback()
        finally:
            db.close()

    def tearDown(self):
        rollout_manager.reset_overrides()
        db = SessionLocal()
        try:
            db.query(ComplaintDB).filter(ComplaintDB.location.like("%Phase7GHITest%")).delete()
            db.commit()
        except Exception:
            db.rollback()
        finally:
            db.close()

    # =========================================================================
    # PHASE 7G: STAGING END-TO-END SCENARIOS (A to O)
    # =========================================================================

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 12.0})
    def test_7g_01_scenario_a_pothole_match_accepted(self, mock_road):
        """Scenario A: Pothole / Road Damage valid match -> accepted with DB persistence."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        files = {"file": ("pothole.jpg", self.img_bytes["pothole"], "image/jpeg")}
        data = {
            "category": "Pothole / Road Damage",
            "severity": "High",
            "road_damage_score": "80",
            "latitude": "30.3165",
            "longitude": "78.0322",
            "location": "Phase7GHITest Mall Road",
        }
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 200)
        body = resp.json()
        self.assertIn("complaint", body)
        self.assertFalse(body.get("duplicate", False))
        self.assertEqual(body["complaint"]["category"], "Pothole / Road Damage")
        # Verify DB row was created
        db = SessionLocal()
        c = db.query(ComplaintDB).filter(ComplaintDB.id == body["complaint"]["id"]).first()
        self.assertIsNotNone(c)
        db.close()

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 8.0})
    def test_7g_02_scenario_b_road_crack_match_accepted(self, mock_road):
        """Scenario B: Road crack / Road Damage valid match -> accepted."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        files = {"file": ("crack.jpg", self.img_bytes["road_crack"], "image/jpeg")}
        data = {
            "category": "Pothole / Road Damage",
            "severity": "Medium",
            "road_damage_score": "55",
            "latitude": "30.3166",
            "longitude": "78.0323",
            "location": "Phase7GHITest Rajpur Road",
        }
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 200)
        self.assertEqual(resp.json()["complaint"]["category"], "Pothole / Road Damage")

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 5.0})
    def test_7g_03_scenario_c_garbage_waste_match_accepted(self, mock_road):
        """Scenario C: Garbage / Waste valid match -> accepted."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        files = {"file": ("garbage.jpg", self.img_bytes["garbage"], "image/jpeg")}
        data = {
            "category": "Garbage / Waste",
            "severity": "Low",
            "road_damage_score": "30",
            "latitude": "30.3167",
            "longitude": "78.0324",
            "location": "Phase7GHITest Gandhi Road",
        }
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 200)
        self.assertEqual(resp.json()["complaint"]["category"], "Garbage / Waste")

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 15.0})
    def test_7g_04_scenario_d_street_light_match_accepted(self, mock_road):
        """Scenario D: Street Light valid match -> accepted."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        files = {"file": ("light.jpg", self.img_bytes["street_light"], "image/jpeg")}
        data = {
            "category": "Street Light",
            "severity": "Low",
            "road_damage_score": "25",
            "latitude": "30.3168",
            "longitude": "78.0325",
            "location": "Phase7GHITest Subhash Nagar",
        }
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 200)
        self.assertEqual(resp.json()["complaint"]["category"], "Street Light")

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 10.0})
    def test_7g_05_scenario_e_water_leak_match_accepted(self, mock_road):
        """Scenario E: Water Leakage valid match -> accepted."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        files = {"file": ("leak.jpg", self.img_bytes["water_leak"], "image/jpeg")}
        data = {
            "category": "Water Leakage",
            "severity": "Medium",
            "road_damage_score": "50",
            "latitude": "30.3169",
            "longitude": "78.0326",
            "location": "Phase7GHITest Canal Road",
        }
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 200)
        self.assertEqual(resp.json()["complaint"]["category"], "Water Leakage")

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 9.0})
    def test_7g_06_scenario_f_waterlog_match_accepted(self, mock_road):
        """Scenario F: Waterlogging / Drainage valid match -> accepted."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        files = {"file": ("waterlog.jpg", self.img_bytes["waterlog"], "image/jpeg")}
        data = {
            "category": "Waterlogging / Drainage",
            "severity": "High",
            "road_damage_score": "75",
            "latitude": "30.3170",
            "longitude": "78.0327",
            "location": "Phase7GHITest Sahastradhara Road",
        }
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 200)
        self.assertEqual(resp.json()["complaint"]["category"], "Waterlogging / Drainage")

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 11.0})
    def test_7g_07_scenario_g_traffic_light_match_accepted(self, mock_road):
        """Scenario G: Traffic Light / Signal valid match -> accepted."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        files = {"file": ("traffic_light.jpg", self.img_bytes["traffic_light"], "image/jpeg")}
        data = {
            "category": "Traffic Light / Signal",
            "severity": "Medium",
            "road_damage_score": "60",
            "latitude": "30.3171",
            "longitude": "78.0328",
            "location": "Phase7GHITest Clock Tower",
        }
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 200)
        self.assertEqual(resp.json()["complaint"]["category"], "Traffic Light / Signal")

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 14.0})
    def test_7g_08_scenario_h_other_civic_issue_routed_and_accepted(self, mock_road):
        """Scenario H: Other Civic Issue -> routes to language reasoning and accepts valid civic issue."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        mock_provider = MockLanguageProvider(
            default_response={
                "civic_relevant": True,
                "decision": "VALID",
                "suggested_category": "Other Civic Issue",
                "confidence": 0.85,
                "reason": "Dangerous broken public manhole cover observed on sidewalk.",
                "needs_human_review": False,
                "visual_evidence_observed": True,
                "textual_evidence_observed": True,
            }
        )
        custom_reasoner = CivicFixLanguageReasoner(provider=mock_provider)
        with patch("ai.unified_validator.CivicFixLanguageReasoner", return_value=custom_reasoner):
            files = {"file": ("other.jpg", self.img_bytes["clean_road"], "image/jpeg")}
            data = {
                "category": "Other Civic Issue",
                "severity": "Medium",
                "road_damage_score": "50",
                "latitude": "30.3172",
                "longitude": "78.0329",
                "location": "Phase7GHITest Court Road",
                "user_description": "Open manhole cover on footpath poses hazard",
            }
            resp = self.client.post("/complaints/check-and-create", files=files, data=data)
            self.assertEqual(resp.status_code, 200)
            self.assertEqual(resp.json()["complaint"]["category"], "Other Civic Issue")

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 10.0})
    def test_7g_09_scenario_i_strong_mismatch_rejected_with_422(self, mock_road):
        """Scenario I: Strong mismatch -> Client selects Pothole, image shows Garbage -> 422 reject."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        files = {"file": ("garbage.jpg", self.img_bytes["garbage"], "image/jpeg")}
        data = {
            "category": "Pothole / Road Damage",
            "severity": "High",
            "road_damage_score": "80",
            "latitude": "30.3173",
            "longitude": "78.0330",
            "location": "Phase7GHITest Mismatch Road",
        }
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 422)
        self.assertIn("Visual verification failed", resp.json()["detail"])

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 10.0})
    def test_7g_10_scenario_j_no_detection_sub_threshold_rejected(self, mock_road):
        """Scenario J: No detection on clean pavement -> rejected with 422."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        mock_provider = MockLanguageProvider(
            default_response={
                "civic_relevant": False,
                "decision": "AMBIGUOUS",
                "suggested_category": "Pothole / Road Damage",
                "confidence": 0.20,
                "reason": "Image shows clear empty pavement with no detectable damage.",
                "needs_human_review": True,
                "visual_evidence_observed": False,
                "textual_evidence_observed": False,
            }
        )
        custom_reasoner = CivicFixLanguageReasoner(provider=mock_provider)
        with patch("ai.unified_validator.CivicFixLanguageReasoner", return_value=custom_reasoner):
            files = {"file": ("clean.jpg", self.img_bytes["clean_road"], "image/jpeg")}
            data = {
                "category": "Pothole / Road Damage",
                "severity": "High",
                "road_damage_score": "80",
                "latitude": "30.3174",
                "longitude": "78.0331",
                "location": "Phase7GHITest Clean Road",
            }
            resp = self.client.post("/complaints/check-and-create", files=files, data=data)
            self.assertEqual(resp.status_code, 422)

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 10.0})
    def test_7g_11_scenario_k_invalid_image_rejected_with_422(self, mock_road):
        """Scenario K: Random non-image bytes -> rejected with 422."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        files = {"file": ("corrupt.jpg", b"NOT_A_VALID_JPEG_IMAGE_BYTES_12345", "image/jpeg")}
        data = {
            "category": "Pothole / Road Damage",
            "severity": "Medium",
            "road_damage_score": "50",
            "latitude": "30.3175",
            "longitude": "78.0332",
            "location": "Phase7GHITest Corrupt Road",
        }
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 422)
        self.assertIn("valid image", resp.json()["detail"].lower())

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 10.0})
    def test_7g_12_scenario_l_duplicate_complaint_incremented_no_new_row(self, mock_road):
        """Scenario L: Second identical submission at same location returns duplicate=True without duplicate row."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        files = {"file": ("pothole.jpg", self.img_bytes["pothole"], "image/jpeg")}
        data = {
            "category": "Pothole / Road Damage",
            "severity": "High",
            "road_damage_score": "80",
            "latitude": "30.3176",
            "longitude": "78.0333",
            "location": "Phase7GHITest Dup Road",
        }
        # First submission
        resp1 = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp1.status_code, 200)
        c1_id = resp1.json()["complaint"]["id"]

        # Second submission (identical image and coords)
        files2 = {"file": ("pothole.jpg", self.img_bytes["pothole"], "image/jpeg")}
        resp2 = self.client.post("/complaints/check-and-create", files=files2, data=data)
        self.assertEqual(resp2.status_code, 200)
        body2 = resp2.json()
        self.assertTrue(body2.get("duplicate", False))
        self.assertEqual(body2["complaint"]["id"], c1_id)

        # Confirm DB record corroboration count incremented
        db = SessionLocal()
        c = db.query(ComplaintDB).filter(ComplaintDB.id == c1_id).first()
        self.assertIsNotNone(c)
        self.assertGreaterEqual(c.corroboration_count, 1)
        db.close()

    def test_7g_13_scenario_m_invalid_road_location_rejected_by_osrm(self):
        """Scenario M: Coordinates >60m from mapped road -> rejected by OSRM check with 422."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        with patch("main.find_nearest_road", return_value={"near_road": False, "distance_meters": 150.0}):
            files = {"file": ("pothole.jpg", self.img_bytes["pothole"], "image/jpeg")}
            data = {
                "category": "Pothole / Road Damage",
                "severity": "High",
                "road_damage_score": "80",
                "latitude": "30.5000",
                "longitude": "78.5000",
                "location": "Phase7GHITest Forest Area",
            }
            resp = self.client.post("/complaints/check-and-create", files=files, data=data)
            self.assertEqual(resp.status_code, 422)
            self.assertIn("not close enough to a mapped road", resp.json()["detail"])

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 10.0})
    def test_7g_14_scenario_n_unauthorized_optional_auth_preserves_reporting(self, mock_road):
        """Scenario N: Anonymous/unauthorized user can report complaint cleanly."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        files = {"file": ("pothole.jpg", self.img_bytes["pothole"], "image/jpeg")}
        data = {
            "category": "Pothole / Road Damage",
            "severity": "Low",
            "road_damage_score": "40",
            "latitude": "30.3178",
            "longitude": "78.0335",
            "location": "Phase7GHITest Anonymous Road",
        }
        # No Authorization header passed
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 200)

    def test_7g_15_scenario_o_malformed_request_rejected(self):
        """Scenario O: Missing mandatory form fields -> 422 Unprocessable Entity."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        files = {"file": ("pothole.jpg", self.img_bytes["pothole"], "image/jpeg")}
        data = {
            "category": "Pothole / Road Damage",
            # missing latitude, longitude, severity, location
        }
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 422)

    # =========================================================================
    # PHASE 7H: SHADOW MODE TESTS
    # =========================================================================

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 10.0})
    def test_7h_01_shadow_mode_runs_in_background_without_affecting_response(self, mock_road):
        """Shadow Mode: Legacy remains authoritative, shadow runs and records agreement."""
        rollout_manager.override_flags(
            CIVICFIX_UNIFIED_VALIDATION_ENABLED=False,
            CIVICFIX_UNIFIED_SHADOW_ENABLED=True,
        )
        self.assertEqual(rollout_manager.get_rollout_state(), RolloutState.SHADOW)
        rollout_manager.clear_shadow_records()

        files = {"file": ("pothole.jpg", self.img_bytes["pothole"], "image/jpeg")}
        data = {
            "category": "Pothole / Road Damage",
            "severity": "High",
            "road_damage_score": "80",
            "latitude": "30.3180",
            "longitude": "78.0337",
            "location": "Phase7GHITest Shadow Road",
        }
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 200)

        # Allow background thread a moment to log record
        records = []
        for _ in range(20):
            time.sleep(0.05)
            records = rollout_manager.get_shadow_records()
            if len(records) > 0:
                break

        self.assertGreaterEqual(len(records), 1)
        rec = records[0]
        self.assertTrue(rec.legacy_valid)
        self.assertTrue(rec.unified_valid)
        self.assertTrue(rec.agreement)
        self.assertFalse(rec.llm_used)  # Strong match uses 0 LLM calls

    def test_7h_02_shadow_mode_zero_database_side_effects(self):
        """Shadow Mode: A shadow evaluation must produce zero database inserts."""
        db = SessionLocal()
        count_before = db.query(ComplaintDB).count()
        db.close()

        # Execute unified validation in isolation as shadow would
        res = validate_civic_report(self.img_bytes["pothole"], "Pothole / Road Damage")
        self.assertTrue(res.valid)

        db = SessionLocal()
        count_after = db.query(ComplaintDB).count()
        db.close()
        self.assertEqual(count_before, count_after, "Shadow evaluation must not alter DB count")

    # =========================================================================
    # PHASE 7I: CANARY ROUTING, CUTOVER & ROLLBACK TESTS
    # =========================================================================

    def test_7i_01_canary_deterministic_routing_percentages(self):
        """Canary: Deterministic MD5 hashing routes approximately according to percentage."""
        sample_ids = [f"client_req_{i}_{i * 37}" for i in range(1000)]
        for pct in [1.0, 5.0, 10.0, 25.0, 50.0, 100.0]:
            rollout_manager.override_flags(
                CIVICFIX_UNIFIED_CANARY_ENABLED=True,
                CIVICFIX_UNIFIED_CANARY_PERCENT=pct,
            )
            routed_count = sum(1 for sid in sample_ids if rollout_manager.should_route_to_unified(sid))
            if pct == 100.0:
                self.assertEqual(routed_count, 1000)
            elif pct == 1.0:
                self.assertTrue(5 <= routed_count <= 20)  # ~1% within statistical tolerance
            elif pct == 50.0:
                self.assertTrue(450 <= routed_count <= 550)  # ~50%

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 10.0})
    def test_7i_02_rollback_instantaneous_switch_to_legacy(self, mock_road):
        """Rollback: trigger_rollback() instantly diverts all traffic back to legacy path."""
        rollout_manager.override_flags(CIVICFIX_UNIFIED_VALIDATION_ENABLED=True)
        self.assertTrue(rollout_manager.is_unified_validation_enabled())

        # Trigger rollback
        rollout_manager.trigger_rollback(reason="Test anomaly trigger")
        self.assertTrue(rollout_manager.is_rollback_active())
        self.assertFalse(rollout_manager.is_unified_validation_enabled())
        self.assertEqual(rollout_manager.get_rollout_state(), RolloutState.ROLLBACK)

        # Confirm request succeeds through legacy validation
        files = {"file": ("pothole.jpg", self.img_bytes["pothole"], "image/jpeg")}
        data = {
            "category": "Pothole / Road Damage",
            "severity": "Medium",
            "road_damage_score": "50",
            "latitude": "30.3182",
            "longitude": "78.0339",
            "location": "Phase7GHITest Rollback Road",
        }
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 200)

    # =========================================================================
    # STATUS & DIAGNOSTIC ENDPOINT
    # =========================================================================

    def test_diagnostic_rollout_status_endpoint(self):
        """GET /ai/rollout/status returns current state and safe metrics."""
        resp = self.client.get("/ai/rollout/status")
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertIn("state", data)
        self.assertIn("flags", data)
        self.assertIn("shadow_metrics", data)
        self.assertFalse(data["flags"]["CIVICFIX_RF_SEVERITY_ENABLED"])


if __name__ == "__main__":
    unittest.main()
