import sys
import os
import io
import unittest
from unittest.mock import patch, MagicMock
from PIL import Image

backend_dir = os.path.dirname(os.path.abspath(__file__))
if backend_dir not in sys.path:
    sys.path.insert(0, backend_dir)

# Ensure test DB environment
os.environ.setdefault("DATABASE_URL", "postgresql://test:test@localhost:5432/test")
os.environ.setdefault("JWT_SECRET_KEY", "test-secret-key-12345678901234567890")

from fastapi.testclient import TestClient
from main import app, get_db, Base, engine, ComplaintDB
from ai.validation_service import (
    validate_civic_image,
    ValidationDecisionState,
    CivicValidationResult,
    DetectionDetail,
)
from ai.candidate1_adapter import (
    Candidate1InferenceService,
    Candidate1DetectionResponse,
    DetectionItem,
    TimingsMs,
)

BASE_DIR = os.path.abspath(os.path.join(backend_dir, ".."))
TEST_IMAGES_DIR = os.path.join(BASE_DIR, "datasets", "phase6_clean7", "images", "test")


class TestValidationDecisionLayer(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.client = TestClient(app)
        cls.service = Candidate1InferenceService.get_instance()

        # Representative test images
        cls.img_paths = {
            "pothole": os.path.join(TEST_IMAGES_DIR, "pothole_extra_potholes145_png_jpg.rf.744229cd4a7480e89ef368e58abb17ae.jpg"),
            "road_crack": os.path.join(TEST_IMAGES_DIR, "rdd_extra_India_000944.jpg"),
            "garbage": os.path.join(TEST_IMAGES_DIR, "taco_00003.jpg"),
            "street_light": os.path.join(TEST_IMAGES_DIR, "sl_3058000722087b_jpg.rf.4f967437ce36777a14e54da25f32f3bf.jpg"),
            "water_leak": os.path.join(TEST_IMAGES_DIR, "ci_wl_22_jpeg.rf.3d61019001c7ae0aeb7cfa33c5ae94bd.jpg"),
            "waterlog": os.path.join(TEST_IMAGES_DIR, "wl_extra_ola_jpg.rf.25a70c1898d25044c4f367ea45ad562c.jpg"),
            "traffic_light": os.path.join(TEST_IMAGES_DIR, "tl_000009_jpg.rf.7207fd449ed65f4fed410c1d7f2348a4.jpg"),
            "clean_road": os.path.join(TEST_IMAGES_DIR, "coco_neg_000285.jpg"),
        }

        cls.img_bytes = {}
        for k, p in cls.img_paths.items():
            if os.path.exists(p):
                with open(p, "rb") as f:
                    cls.img_bytes[k] = f.read()

    def setUp(self):
        from main import SessionLocal, ComplaintDB
        db = SessionLocal()
        try:
            db.query(ComplaintDB).filter(ComplaintDB.location.like("%Phase7CTest%")).delete()
            db.commit()
        except Exception:
            db.rollback()
        finally:
            db.close()

    def tearDown(self):
        from main import SessionLocal, ComplaintDB
        db = SessionLocal()
        try:
            db.query(ComplaintDB).filter(ComplaintDB.location.like("%Phase7CTest%")).delete()
            db.commit()
        except Exception:
            db.rollback()
        finally:
            db.close()


    # ==============================================================
    # CATEGORY MATCH TESTS (1 - 7)
    # ==============================================================

    def test_01_match_pothole_to_pothole_road_damage(self):
        """1. pothole -> Pothole / Road Damage = VALID"""
        ib = self.img_bytes["pothole"]
        res = validate_civic_image(ib, "Pothole / Road Damage")
        self.assertEqual(res.decision, ValidationDecisionState.VALID)
        self.assertTrue(res.valid)
        self.assertEqual(res.normalized_selected_category, "Pothole / Road Damage")
        self.assertIn("Pothole / Road Damage", res.detected_categories)

    def test_02_match_road_crack_to_pothole_road_damage(self):
        """2. road_crack -> Pothole / Road Damage = VALID (Road damage special case)"""
        # Create a mock detection response for road_crack (class_id 1)
        mock_response = Candidate1DetectionResponse(
            detected=True,
            primary_class="road_crack",
            confidence=0.78,
            class_id=1,
            total_detections=1,
            detections=[
                DetectionItem(
                    class_id=1,
                    class_name="road_crack",
                    confidence=0.78,
                    bbox_xyxy=[10.0, 10.0, 200.0, 200.0],
                    bbox_normalized=[0.05, 0.05, 0.5, 0.5],
                )
            ],
            image_size={"width": 400, "height": 400},
            timings=TimingsMs(preprocess_ms=2.0, inference_ms=20.0, postprocess_ms=0.5, total_ms=22.5),
        )
        with patch.object(self.service, "predict_bytes", return_value=mock_response):
            res = validate_civic_image(b"fake_bytes", "Pothole / Road Damage")
            self.assertEqual(res.decision, ValidationDecisionState.VALID)
            self.assertTrue(res.valid)
            self.assertEqual(res.best_detection.class_name, "road_crack")

    def test_03_match_garbage_to_garbage_waste(self):
        """3. garbage -> Garbage / Waste = VALID"""
        ib = self.img_bytes["garbage"]
        res = validate_civic_image(ib, "Garbage / Waste")
        self.assertEqual(res.decision, ValidationDecisionState.VALID)
        self.assertTrue(res.valid)
        self.assertIn("Garbage / Waste", res.detected_categories)

    def test_04_match_street_light_to_street_light(self):
        """4. street_light -> Street Light = VALID"""
        ib = self.img_bytes["street_light"]
        res = validate_civic_image(ib, "Street Light")
        self.assertEqual(res.decision, ValidationDecisionState.VALID)
        self.assertTrue(res.valid)
        self.assertIn("Street Light", res.detected_categories)

    def test_05_match_water_leak_to_water_leakage(self):
        """5. water_leak -> Water Leakage = VALID"""
        mock_response = Candidate1DetectionResponse(
            detected=True,
            primary_class="water_leak",
            confidence=0.82,
            class_id=4,
            total_detections=1,
            detections=[
                DetectionItem(
                    class_id=4,
                    class_name="water_leak",
                    confidence=0.82,
                    bbox_xyxy=[50.0, 50.0, 150.0, 150.0],
                    bbox_normalized=[0.1, 0.1, 0.3, 0.3],
                )
            ],
            image_size={"width": 500, "height": 500},
            timings=TimingsMs(preprocess_ms=2.0, inference_ms=20.0, postprocess_ms=0.5, total_ms=22.5),
        )
        with patch.object(self.service, "predict_bytes", return_value=mock_response):
            res = validate_civic_image(b"fake_bytes", "Water Leakage")
            self.assertEqual(res.decision, ValidationDecisionState.VALID)
            self.assertTrue(res.valid)
            self.assertEqual(res.best_detection.class_name, "water_leak")

    def test_06_match_waterlog_to_waterlogging_drainage(self):
        """6. waterlog -> Waterlogging / Drainage = VALID"""
        ib = self.img_bytes["waterlog"]
        res = validate_civic_image(ib, "Waterlogging / Drainage")
        self.assertEqual(res.decision, ValidationDecisionState.VALID)
        self.assertTrue(res.valid)
        self.assertIn("Waterlogging / Drainage", res.detected_categories)

    def test_07_match_traffic_light_to_traffic_light_signal(self):
        """7. traffic_light -> Traffic Light / Signal = VALID"""
        ib = self.img_bytes["traffic_light"]
        res = validate_civic_image(ib, "Traffic Light / Signal")
        self.assertEqual(res.decision, ValidationDecisionState.VALID)
        self.assertTrue(res.valid)
        self.assertIn("Traffic Light / Signal", res.detected_categories)

    # ==============================================================
    # CATEGORY MISMATCH TESTS (8 - 12)
    # ==============================================================

    def test_08_mismatch_pothole_selected_as_garbage(self):
        """8. pothole image -> Garbage = CATEGORY_MISMATCH"""
        ib = self.img_bytes["pothole"]
        res = validate_civic_image(ib, "Garbage / Waste")
        self.assertEqual(res.decision, ValidationDecisionState.CATEGORY_MISMATCH)
        self.assertFalse(res.valid)
        self.assertIn("Pothole / Road Damage", res.detected_categories)

    def test_09_mismatch_garbage_selected_as_street_light(self):
        """9. garbage image -> Street Light = CATEGORY_MISMATCH"""
        ib = self.img_bytes["garbage"]
        res = validate_civic_image(ib, "Street Light")
        self.assertEqual(res.decision, ValidationDecisionState.CATEGORY_MISMATCH)
        self.assertFalse(res.valid)
        self.assertIn("Garbage / Waste", res.detected_categories)

    def test_10_mismatch_street_light_selected_as_water_leak(self):
        """10. street light image -> Water Leakage = CATEGORY_MISMATCH"""
        ib = self.img_bytes["street_light"]
        res = validate_civic_image(ib, "Water Leakage")
        self.assertEqual(res.decision, ValidationDecisionState.CATEGORY_MISMATCH)
        self.assertFalse(res.valid)
        self.assertIn("Street Light", res.detected_categories)

    def test_11_mismatch_waterlog_selected_as_traffic_light(self):
        """11. waterlog image -> Traffic Light / Signal = CATEGORY_MISMATCH"""
        ib = self.img_bytes["waterlog"]
        res = validate_civic_image(ib, "Traffic Light / Signal")
        self.assertEqual(res.decision, ValidationDecisionState.CATEGORY_MISMATCH)
        self.assertFalse(res.valid)
        self.assertIn("Waterlogging / Drainage", res.detected_categories)

    def test_12_mismatch_traffic_light_selected_as_pothole(self):
        """12. traffic light image -> Pothole / Road Damage = CATEGORY_MISMATCH"""
        ib = self.img_bytes["traffic_light"]
        res = validate_civic_image(ib, "Pothole / Road Damage")
        self.assertEqual(res.decision, ValidationDecisionState.CATEGORY_MISMATCH)
        self.assertFalse(res.valid)
        self.assertIn("Traffic Light / Signal", res.detected_categories)

    # ==============================================================
    # NO DETECTION TESTS (13 - 14)
    # ==============================================================

    def test_13_no_detection_clean_road_selected_as_pothole(self):
        """13. clean road -> Pothole = NO_DETECTION or LOW_CONFIDENCE"""
        ib = self.img_bytes["clean_road"]
        res = validate_civic_image(ib, "Pothole / Road Damage", confidence_threshold=0.40)
        self.assertIn(res.decision, [ValidationDecisionState.NO_DETECTION, ValidationDecisionState.LOW_CONFIDENCE])
        self.assertFalse(res.valid)

    def test_14_no_detection_clean_road_selected_as_garbage(self):
        """14. clean road -> Garbage = NO_DETECTION or LOW_CONFIDENCE"""
        ib = self.img_bytes["clean_road"]
        res = validate_civic_image(ib, "Garbage / Waste", confidence_threshold=0.40)
        self.assertIn(res.decision, [ValidationDecisionState.NO_DETECTION, ValidationDecisionState.LOW_CONFIDENCE])
        self.assertFalse(res.valid)

    # ==============================================================
    # LOW CONFIDENCE TEST (15)
    # ==============================================================

    def test_15_low_confidence_below_threshold(self):
        """15. detection < 0.40 -> LOW_CONFIDENCE (not positive evidence)"""
        mock_response = Candidate1DetectionResponse(
            detected=True,
            primary_class="pothole",
            confidence=0.32,  # Sub-threshold
            class_id=0,
            total_detections=1,
            detections=[
                DetectionItem(
                    class_id=0,
                    class_name="pothole",
                    confidence=0.32,
                    bbox_xyxy=[10.0, 10.0, 50.0, 50.0],
                    bbox_normalized=[0.02, 0.02, 0.1, 0.1],
                )
            ],
            image_size={"width": 500, "height": 500},
            timings=TimingsMs(preprocess_ms=2.0, inference_ms=20.0, postprocess_ms=0.5, total_ms=22.5),
        )
        with patch.object(self.service, "predict_bytes", return_value=mock_response):
            res = validate_civic_image(b"fake_bytes", "Pothole / Road Damage", confidence_threshold=0.40)
            self.assertEqual(res.decision, ValidationDecisionState.LOW_CONFIDENCE)
            self.assertFalse(res.valid)
            self.assertEqual(res.confidence, 0.32)

    # ==============================================================
    # MULTI-DETECTION TESTS (16 - 17)
    # ==============================================================

    def test_16_multi_detection_pothole_and_street_light_selected_pothole(self):
        """16. pothole + street_light, selected pothole = VALID"""
        mock_response = Candidate1DetectionResponse(
            detected=True,
            primary_class="pothole",
            confidence=0.81,
            class_id=0,
            total_detections=2,
            detections=[
                DetectionItem(
                    class_id=0,
                    class_name="pothole",
                    confidence=0.81,
                    bbox_xyxy=[50.0, 50.0, 150.0, 150.0],
                    bbox_normalized=[0.1, 0.1, 0.3, 0.3],
                ),
                DetectionItem(
                    class_id=3,
                    class_name="street_light",
                    confidence=0.76,
                    bbox_xyxy=[300.0, 50.0, 400.0, 350.0],
                    bbox_normalized=[0.6, 0.1, 0.8, 0.7],
                ),
            ],
            image_size={"width": 500, "height": 500},
            timings=TimingsMs(preprocess_ms=2.0, inference_ms=20.0, postprocess_ms=0.5, total_ms=22.5),
        )
        with patch.object(self.service, "predict_bytes", return_value=mock_response):
            res = validate_civic_image(b"fake_bytes", "Pothole / Road Damage")
            self.assertEqual(res.decision, ValidationDecisionState.VALID)
            self.assertTrue(res.valid)
            self.assertEqual(res.best_detection.class_name, "pothole")
            self.assertEqual(len(res.detected_categories), 2)
            self.assertIn("Street Light", res.detected_categories)
            self.assertIn("Pothole / Road Damage", res.detected_categories)

    def test_17_multi_detection_garbage_and_street_light_selected_garbage(self):
        """17. garbage + street_light, selected garbage = VALID"""
        mock_response = Candidate1DetectionResponse(
            detected=True,
            primary_class="garbage_waste",
            confidence=0.79,
            class_id=2,
            total_detections=2,
            detections=[
                DetectionItem(
                    class_id=2,
                    class_name="garbage_waste",
                    confidence=0.79,
                    bbox_xyxy=[50.0, 250.0, 250.0, 450.0],
                    bbox_normalized=[0.1, 0.5, 0.5, 0.9],
                ),
                DetectionItem(
                    class_id=3,
                    class_name="street_light",
                    confidence=0.88,
                    bbox_xyxy=[300.0, 50.0, 400.0, 350.0],
                    bbox_normalized=[0.6, 0.1, 0.8, 0.7],
                ),
            ],
            image_size={"width": 500, "height": 500},
            timings=TimingsMs(preprocess_ms=2.0, inference_ms=20.0, postprocess_ms=0.5, total_ms=22.5),
        )
        with patch.object(self.service, "predict_bytes", return_value=mock_response):
            res = validate_civic_image(b"fake_bytes", "Garbage / Waste")
            self.assertEqual(res.decision, ValidationDecisionState.VALID)
            self.assertTrue(res.valid)
            self.assertEqual(res.best_detection.class_name, "garbage_waste")

    # ==============================================================
    # OTHER CIVIC ISSUE TEST (18)
    # ==============================================================

    def test_18_other_civic_issue_deferred_to_language_reasoning(self):
        """18. Other Civic Issue -> DEFERRED_TO_LANGUAGE_REASONING (no LLM call)"""
        res = validate_civic_image(self.img_bytes["clean_road"], "Other Civic Issue")
        self.assertEqual(res.decision, ValidationDecisionState.DEFERRED_TO_LANGUAGE_REASONING)
        self.assertTrue(res.valid)

    # ==============================================================
    # INVALID IMAGE TESTS (19 - 22)
    # ==============================================================

    def test_19_invalid_empty_bytes(self):
        """19. empty bytes -> INVALID_IMAGE"""
        res = validate_civic_image(b"", "Pothole / Road Damage")
        self.assertEqual(res.decision, ValidationDecisionState.INVALID_IMAGE)
        self.assertFalse(res.valid)

    def test_20_invalid_corrupt_jpeg(self):
        """20. corrupt JPEG -> INVALID_IMAGE"""
        res = validate_civic_image(b"\xFF\xD8\xFF\xE0\x00\x10JFIF\x00truncated", "Pothole / Road Damage")
        self.assertEqual(res.decision, ValidationDecisionState.INVALID_IMAGE)
        self.assertFalse(res.valid)

    def test_21_invalid_corrupt_png(self):
        """21. corrupt PNG -> INVALID_IMAGE"""
        res = validate_civic_image(b"\x89PNG\r\n\x1a\n\x00\x00corrupt", "Pothole / Road Damage")
        self.assertEqual(res.decision, ValidationDecisionState.INVALID_IMAGE)
        self.assertFalse(res.valid)

    def test_22_invalid_random_bytes(self):
        """22. random bytes -> INVALID_IMAGE"""
        res = validate_civic_image(os.urandom(512), "Pothole / Road Damage")
        self.assertEqual(res.decision, ValidationDecisionState.INVALID_IMAGE)
        self.assertFalse(res.valid)

    # ==============================================================
    # BYPASS & SECURITY ENFORCEMENT TESTS (23 - 26)
    # ==============================================================

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 10.0})
    def test_23_security_bypass_client_claims_pothole_with_garbage_image_rejected(self, mock_road):
        """23. Client claims category='pothole' but image shows garbage -> rejected with 422"""
        files = {"file": ("test.jpg", self.img_bytes["garbage"], "image/jpeg")}
        data = {
            "category": "Pothole / Road Damage",
            "severity": "High",
            "road_damage_score": "85",
            "latitude": "30.2899",
            "longitude": "78.1067",
            "location": "Main Street, Dehradun",
        }
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 422)
        self.assertIn("Visual verification failed", resp.json()["detail"])
        self.assertIn("Garbage / Waste", resp.json()["detail"])

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 10.0})
    def test_24_security_client_arbitrary_high_severity_overridden_or_bounded(self, mock_road):
        """24. Client claims arbitrary High severity on minor detection -> server overrides"""
        mock_response = Candidate1DetectionResponse(
            detected=True,
            primary_class="pothole",
            confidence=0.45,  # Low/Medium detection
            class_id=0,
            total_detections=1,
            detections=[
                DetectionItem(
                    class_id=0,
                    class_name="pothole",
                    confidence=0.45,
                    bbox_xyxy=[10.0, 10.0, 50.0, 50.0],
                    bbox_normalized=[0.02, 0.02, 0.1, 0.1],
                )
            ],
            image_size={"width": 500, "height": 500},
            timings=TimingsMs(preprocess_ms=2.0, inference_ms=20.0, postprocess_ms=0.5, total_ms=22.5),
        )
        with patch.object(self.service, "predict_bytes", return_value=mock_response):
            files = {"file": ("test.jpg", self.img_bytes["pothole"], "image/jpeg")}
            data = {
                "category": "Pothole / Road Damage",
                "severity": "High",  # Client claim
                "road_damage_score": "95",  # Client claim
                "latitude": "30.2899",
                "longitude": "78.1067",
                "location": "Phase7CTest_24 Location",
            }
            resp = self.client.post("/complaints/check-and-create", files=files, data=data)
            self.assertEqual(resp.status_code, 200)
            result = resp.json()["complaint"]
            # Server calculated score: round(0.45 * 100) = 45 -> score <= 50 means Low severity
            self.assertEqual(result["severity"], "Low")
            self.assertLessEqual(result["road_damage_score"], 45)

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 10.0})
    def test_25_security_client_arbitrary_score_100_bounded_by_server(self, mock_road):
        """25. Client sends arbitrary road_damage_score=100 -> server bounds to visual evidence"""
        mock_response = Candidate1DetectionResponse(
            detected=True,
            primary_class="pothole",
            confidence=0.55,  # Confidence 0.55 -> score ~55
            class_id=0,
            total_detections=1,
            detections=[
                DetectionItem(
                    class_id=0,
                    class_name="pothole",
                    confidence=0.55,
                    bbox_xyxy=[10.0, 10.0, 80.0, 80.0],
                    bbox_normalized=[0.02, 0.02, 0.15, 0.15],
                )
            ],
            image_size={"width": 500, "height": 500},
            timings=TimingsMs(preprocess_ms=2.0, inference_ms=20.0, postprocess_ms=0.5, total_ms=22.5),
        )
        with patch.object(self.service, "predict_bytes", return_value=mock_response):
            files = {"file": ("test.jpg", self.img_bytes["pothole"], "image/jpeg")}
            data = {
                "category": "Pothole / Road Damage",
                "severity": "High",
                "road_damage_score": "100",  # Claimed 100
                "latitude": "30.4500",
                "longitude": "78.3000",
                "location": "Phase7CTest_25 Location",
            }
            resp = self.client.post("/complaints/check-and-create", files=files, data=data)
            self.assertEqual(resp.status_code, 200)
            self.assertFalse(resp.json()["duplicate"])
            result = resp.json()["complaint"]
            self.assertEqual(result["road_damage_score"], 55)
            self.assertNotEqual(result["road_damage_score"], 100)


    def test_26_security_direct_complaint_creation_without_image_validation_rejected(self):
        """26. Client attempts direct complaint creation without image validation on /complaints -> HTTP 400 rejected"""
        resp = self.client.post(
            "/complaints",
            json={
                "category": "Pothole / Road Damage",
                "latitude": 30.2899,
                "longitude": 78.1067,
                "location": "Main Street, Dehradun",
            },
        )
        self.assertEqual(resp.status_code, 400)
        self.assertIn("disabled", resp.json()["detail"].lower())

    # ==============================================================
    # INTERNAL VALIDATION ENDPOINT TEST (27 - 28)
    # ==============================================================

    def test_27_internal_endpoint_validate_candidate1_success(self):
        """27. POST /ai/internal/candidate1/validate with matching image returns VALID"""
        files = {"file": ("pothole.jpg", self.img_bytes["pothole"], "image/jpeg")}
        data = {"selected_category": "Pothole / Road Damage"}
        resp = self.client.post("/ai/internal/candidate1/validate", files=files, data=data)
        self.assertEqual(resp.status_code, 200)
        json_data = resp.json()
        self.assertEqual(json_data["decision"], "VALID")
        self.assertTrue(json_data["valid"])
        self.assertIn("timings", json_data)
        self.assertIn("total_validation_ms", json_data["timings"])

    def test_28_internal_endpoint_validate_candidate1_mismatch(self):
        """28. POST /ai/internal/candidate1/validate with mismatch returns CATEGORY_MISMATCH"""
        files = {"file": ("garbage.jpg", self.img_bytes["garbage"], "image/jpeg")}
        data = {"selected_category": "Street Light"}
        resp = self.client.post("/ai/internal/candidate1/validate", files=files, data=data)
        self.assertEqual(resp.status_code, 200)
        json_data = resp.json()
        self.assertEqual(json_data["decision"], "CATEGORY_MISMATCH")
        self.assertFalse(json_data["valid"])

    # ==============================================================
    # AMBIGUOUS CO-OCCURRENCE TESTS (29 - 32)
    # ==============================================================

    def test_29_pothole_selected_with_waterlog_returns_needs_review(self):
        """29. Selected Pothole / Road Damage + waterlog detection -> NEEDS_REVIEW (not rejected)"""
        mock_response = Candidate1DetectionResponse(
            detected=True,
            primary_class="waterlog",
            confidence=0.76,
            class_id=5,
            total_detections=1,
            detections=[
                DetectionItem(
                    class_id=5,
                    class_name="waterlog",
                    confidence=0.76,
                    bbox_xyxy=[10.0, 10.0, 250.0, 250.0],
                    bbox_normalized=[0.05, 0.05, 0.6, 0.6],
                )
            ],
            image_size={"width": 400, "height": 400},
            timings=TimingsMs(preprocess_ms=2.0, inference_ms=20.0, postprocess_ms=0.5, total_ms=22.5),
        )
        with patch.object(self.service, "predict_bytes", return_value=mock_response):
            res = validate_civic_image(b"fake_bytes", "Pothole / Road Damage")
            self.assertEqual(res.decision, ValidationDecisionState.NEEDS_REVIEW)
            self.assertFalse(res.valid)
            self.assertEqual(res.confidence, 0.76)
            self.assertIn("Standing water may conceal road surface defects", res.reason)
            self.assertIn("Waterlogging / Drainage", res.detected_categories)

    def test_30_internal_endpoint_pothole_with_waterlog_returns_needs_review(self):
        """30. POST /ai/internal/candidate1/validate with Pothole selection on waterlog image -> NEEDS_REVIEW"""
        ib = self.img_bytes["waterlog"]
        files = {"file": ("waterlog.jpg", ib, "image/jpeg")}
        data = {"selected_category": "Pothole / Road Damage"}
        resp = self.client.post("/ai/internal/candidate1/validate", files=files, data=data)
        self.assertEqual(resp.status_code, 200)
        json_data = resp.json()
        self.assertEqual(json_data["decision"], "NEEDS_REVIEW")
        self.assertFalse(json_data["valid"])
        self.assertIn("routed to municipal review", json_data["reason"])

    def test_31_pothole_selected_with_garbage_and_waterlog_returns_mismatch(self):
        """31. Selected Pothole + garbage_waste alongside waterlog -> CATEGORY_MISMATCH (not ambiguous)"""
        mock_response = Candidate1DetectionResponse(
            detected=True,
            primary_class="garbage_waste",
            confidence=0.85,
            class_id=2,
            total_detections=2,
            detections=[
                DetectionItem(
                    class_id=2,
                    class_name="garbage_waste",
                    confidence=0.85,
                    bbox_xyxy=[10.0, 10.0, 100.0, 100.0],
                    bbox_normalized=[0.02, 0.02, 0.2, 0.2],
                ),
                DetectionItem(
                    class_id=5,
                    class_name="waterlog",
                    confidence=0.70,
                    bbox_xyxy=[150.0, 150.0, 300.0, 300.0],
                    bbox_normalized=[0.3, 0.3, 0.6, 0.6],
                ),
            ],
            image_size={"width": 500, "height": 500},
            timings=TimingsMs(preprocess_ms=2.0, inference_ms=20.0, postprocess_ms=0.5, total_ms=22.5),
        )
        with patch.object(self.service, "predict_bytes", return_value=mock_response):
            res = validate_civic_image(b"fake_bytes", "Pothole / Road Damage")
            self.assertEqual(res.decision, ValidationDecisionState.CATEGORY_MISMATCH)
            self.assertFalse(res.valid)

    def test_32_waterlog_selected_with_waterlog_remains_valid(self):
        """32. Selected Waterlogging / Drainage with waterlog image -> VALID match preserved"""
        ib = self.img_bytes["waterlog"]
        res = validate_civic_image(ib, "Waterlogging / Drainage")
        self.assertEqual(res.decision, ValidationDecisionState.VALID)
        self.assertTrue(res.valid)


if __name__ == "__main__":
    unittest.main()
