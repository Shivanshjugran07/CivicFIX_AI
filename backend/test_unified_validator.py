"""
Test suite for CivicFix AI Phase 7F Unified Validation Pipeline.

Validates all 41 test matrix scenarios:
- Category Match (7 tests)
- Category Mismatch (5 tests)
- No Detection (2 tests)
- Other Civic Issue (3 tests)
- Ambiguous Routing (2 tests)
- LLM Safety & Recovery (4 tests)
- LLM Authority & Short-Circuit (3 tests)
- Invalid Images (4 tests)
- Multi-Detection Positive Evidence (2 tests)
- Security & Anti-Bypass (4 tests)
- Concurrency & Thread-Safety (3 tests)
- Internal Endpoint (2 tests)
"""

import os
import io
import sys
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch, MagicMock
from PIL import Image

# Ensure backend directory is in sys.path
backend_dir = os.path.dirname(os.path.abspath(__file__))
if backend_dir not in sys.path:
    sys.path.insert(0, backend_dir)

from fastapi.testclient import TestClient
from main import app, SessionLocal, ComplaintDB

from ai.category_mapping import (
    DEFAULT_VALIDATION_THRESHOLD,
    CANONICAL_APP_CATEGORIES,
    normalize_app_category,
)
from ai.candidate1_adapter import (
    Candidate1InferenceService,
    Candidate1DetectionResponse,
    DetectionItem,
    TimingsMs,
)
from ai.validation_service import (
    CivicValidationResult,
    ValidationDecisionState,
    DetectionDetail,
)
from ai.language_provider import (
    MockLanguageProvider,
    LanguageProviderError,
)
from ai.language_reasoner import (
    CivicFixLanguageReasoner,
    ReasoningDecisionState,
    CivicReasoningResult,
)
from ai.unified_validator import (
    validate_civic_report,
    UnifiedValidationResult,
    UnifiedDecisionState,
)

BASE_DIR = os.path.abspath(os.path.join(backend_dir, ".."))
TEST_IMAGES_DIR = os.path.join(BASE_DIR, "datasets", "phase6_clean7", "images", "test")


def _make_dummy_image(color="blue", width=128, height=128) -> bytes:
    img = Image.new("RGB", (width, height), color=color)
    buf = io.BytesIO()
    img.save(buf, format="JPEG")
    return buf.getvalue()


class TestUnifiedValidatorPipeline(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        cls.client = TestClient(app)
        cls.dummy_img = _make_dummy_image()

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
                cls.img_bytes[k] = _make_dummy_image()

    # =========================================================================
    # 1. CATEGORY MATCH (7 Tests)
    # =========================================================================
    def test_01_match_pothole(self):
        res = validate_civic_report(self.img_bytes["pothole"], "Pothole / Road Damage")
        self.assertTrue(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.VALID)
        self.assertEqual(res.llm_call_count, 0)
        self.assertFalse(res.reasoning_used)

    def test_02_match_road_crack(self):
        res = validate_civic_report(self.img_bytes["road_crack"], "Pothole / Road Damage")
        self.assertTrue(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.VALID)
        self.assertEqual(res.llm_call_count, 0)

    def test_03_match_garbage(self):
        res = validate_civic_report(self.img_bytes["garbage"], "Garbage / Waste")
        self.assertTrue(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.VALID)
        self.assertEqual(res.llm_call_count, 0)

    def test_04_match_street_light(self):
        res = validate_civic_report(self.img_bytes["street_light"], "Street Light")
        self.assertTrue(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.VALID)
        self.assertEqual(res.llm_call_count, 0)

    def test_05_match_water_leak(self):
        res = validate_civic_report(self.img_bytes["water_leak"], "Water Leakage")
        self.assertTrue(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.VALID)
        self.assertEqual(res.llm_call_count, 0)

    def test_06_match_waterlog(self):
        res = validate_civic_report(self.img_bytes["waterlog"], "Waterlogging / Drainage")
        self.assertTrue(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.VALID)
        self.assertEqual(res.llm_call_count, 0)

    def test_07_match_traffic_light(self):
        res = validate_civic_report(self.img_bytes["traffic_light"], "Traffic Light / Signal")
        self.assertTrue(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.VALID)
        self.assertEqual(res.llm_call_count, 0)

    # =========================================================================
    # 2. CATEGORY MISMATCH (5 Tests)
    # =========================================================================
    def test_08_mismatch_pothole_as_garbage(self):
        res = validate_civic_report(self.img_bytes["pothole"], "Garbage / Waste")
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.CATEGORY_MISMATCH)
        self.assertEqual(res.llm_call_count, 0)

    def test_09_mismatch_garbage_as_street_light(self):
        res = validate_civic_report(self.img_bytes["garbage"], "Street Light")
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.CATEGORY_MISMATCH)
        self.assertEqual(res.llm_call_count, 0)

    def test_10_mismatch_street_light_as_leak(self):
        res = validate_civic_report(self.img_bytes["street_light"], "Water Leakage")
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.CATEGORY_MISMATCH)
        self.assertEqual(res.llm_call_count, 0)

    def test_11_mismatch_waterlog_as_traffic_signal(self):
        res = validate_civic_report(self.img_bytes["waterlog"], "Traffic Light / Signal")
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.CATEGORY_MISMATCH)
        self.assertEqual(res.llm_call_count, 0)

    def test_12_mismatch_traffic_light_as_road_damage(self):
        res = validate_civic_report(self.img_bytes["traffic_light"], "Pothole / Road Damage")
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.CATEGORY_MISMATCH)
        self.assertEqual(res.llm_call_count, 0)

    # =========================================================================
    # 3. NO DETECTION (2 Tests)
    # =========================================================================
    def test_13_no_detection_clean_road_as_pothole(self):
        mock_provider = MockLanguageProvider(default_response={
            "civic_relevant": False,
            "decision": "INVALID",
            "suggested_category": "Unclear / Unsupported",
            "confidence": 0.90,
            "reason": "Road is clean and paved with zero visible potholes.",
            "needs_human_review": False,
        })
        res = validate_civic_report(
            self.img_bytes["clean_road"],
            "Pothole / Road Damage",
            provider=mock_provider,
        )
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.NO_DETECTION)
        self.assertEqual(res.llm_call_count, 1)

    def test_14_no_detection_clean_road_as_garbage(self):
        mock_provider = MockLanguageProvider(default_response={
            "civic_relevant": False,
            "decision": "INVALID",
            "suggested_category": "Unclear / Unsupported",
            "confidence": 0.90,
            "reason": "Road surface is clean; no garbage or litter present.",
            "needs_human_review": False,
        })
        res = validate_civic_report(
            self.img_bytes["clean_road"],
            "Garbage / Waste",
            provider=mock_provider,
        )
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.NO_DETECTION)
        self.assertEqual(res.llm_call_count, 1)

    # =========================================================================
    # 4. OTHER CIVIC ISSUE (3 Tests)
    # =========================================================================
    def test_15_other_civic_issue_direct_llm(self):
        mock_provider = MockLanguageProvider(default_response={
            "civic_relevant": True,
            "decision": "OTHER_CIVIC_ISSUE",
            "suggested_category": "Other Civic Issue",
            "confidence": 0.88,
            "reason": "Large fallen tree blocking street.",
            "needs_human_review": False,
        })
        res = validate_civic_report(
            self.dummy_img,
            "Other Civic Issue",
            user_text="Fallen tree across the road",
            provider=mock_provider,
        )
        self.assertTrue(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.VALID)
        self.assertEqual(res.llm_call_count, 1)
        self.assertTrue(res.reasoning_used)

    def test_16_other_civic_issue_valid_reasoning(self):
        mock_provider = MockLanguageProvider(default_response={
            "civic_relevant": True,
            "decision": "VALID",
            "suggested_category": "Other Civic Issue",
            "confidence": 0.82,
            "reason": "Damaged guardrail on public bridge.",
            "needs_human_review": False,
        })
        res = validate_civic_report(
            self.dummy_img,
            "Other Civic Issue",
            user_text="Broken bridge railing",
            provider=mock_provider,
        )
        self.assertTrue(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.VALID)
        self.assertEqual(res.llm_call_count, 1)

    def test_17_other_civic_issue_ambiguous_reasoning(self):
        mock_provider = MockLanguageProvider(default_response={
            "civic_relevant": True,
            "decision": "AMBIGUOUS",
            "suggested_category": "Other Civic Issue",
            "confidence": 0.40,
            "reason": "Image is dark; defect cannot be verified.",
            "needs_human_review": True,
        })
        res = validate_civic_report(
            self.dummy_img,
            "Other Civic Issue",
            provider=mock_provider,
        )
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.AMBIGUOUS)
        self.assertTrue(res.needs_human_review)

    # =========================================================================
    # 5. AMBIGUOUS CASES (2 Tests)
    # =========================================================================
    def test_18_no_yolo_detection_supportive_llm_valid(self):
        mock_provider = MockLanguageProvider(default_response={
            "civic_relevant": True,
            "decision": "VALID",
            "suggested_category": "Water Leakage",
            "confidence": 0.78,
            "reason": "Underground pipe burst gushing water confirmed from text context.",
            "needs_human_review": False,
        })
        res = validate_civic_report(
            self.img_bytes["clean_road"],
            "Water Leakage",
            user_text="Water is spraying high from broken main.",
            provider=mock_provider,
        )
        self.assertTrue(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.VALID)
        self.assertTrue(res.reasoning_used)
        self.assertEqual(res.llm_call_count, 1)

    def test_19_no_yolo_detection_uncertain_llm_ambiguous(self):
        mock_provider = MockLanguageProvider(default_response={
            "civic_relevant": True,
            "decision": "AMBIGUOUS",
            "suggested_category": "Water Leakage",
            "confidence": 0.35,
            "reason": "Insufficient evidence of leak in image or text.",
            "needs_human_review": True,
        })
        res = validate_civic_report(
            self.img_bytes["clean_road"],
            "Water Leakage",
            provider=mock_provider,
        )
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.AMBIGUOUS)
        self.assertTrue(res.needs_human_review)

    # =========================================================================
    # 6. LLM SAFETY & RECOVERY (4 Tests)
    # =========================================================================
    def test_20_llm_timeout_handled_gracefully(self):
        mock_provider = MockLanguageProvider(simulate_timeout=True)
        res = validate_civic_report(
            self.dummy_img,
            "Other Civic Issue",
            provider=mock_provider,
        )
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.ERROR)
        self.assertTrue(res.needs_human_review)
        self.assertIn("timeout", res.reason.lower())

    def test_21_llm_malformed_json_handled_gracefully(self):
        mock_provider = MockLanguageProvider(simulate_malformed_json=True)
        res = validate_civic_report(
            self.dummy_img,
            "Other Civic Issue",
            provider=mock_provider,
        )
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.ERROR)
        self.assertTrue(res.needs_human_review)

    def test_22_llm_unknown_decision_coerced_safely(self):
        mock_provider = MockLanguageProvider(default_response={
            "civic_relevant": True,
            "decision": "COMPLETELY_MADE_UP_STATE",
            "suggested_category": "Other Civic Issue",
            "confidence": 0.70,
            "reason": "Coercion test.",
            "needs_human_review": False,
        })
        res = validate_civic_report(
            self.dummy_img,
            "Other Civic Issue",
            provider=mock_provider,
        )
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.AMBIGUOUS)
        self.assertTrue(res.needs_human_review)

    def test_23_llm_provider_error_handled_gracefully(self):
        mock_provider = MockLanguageProvider(simulate_error=True, error_message="503 Service Unavailable")
        res = validate_civic_report(
            self.dummy_img,
            "Other Civic Issue",
            provider=mock_provider,
        )
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.ERROR)
        self.assertTrue(res.needs_human_review)

    # =========================================================================
    # 7. LLM AUTHORITY RULES (3 Tests)
    # =========================================================================
    def test_24_strong_yolo_match_llm_not_called(self):
        mock_provider = MockLanguageProvider()
        res = validate_civic_report(
            self.img_bytes["street_light"],
            "Street Light",
            user_text="User descriptive note",
            provider=mock_provider,
        )
        self.assertTrue(res.valid)
        self.assertEqual(res.llm_call_count, 0)
        self.assertEqual(mock_provider.call_count, 0)

    def test_25_strong_yolo_mismatch_llm_not_called(self):
        mock_provider = MockLanguageProvider()
        res = validate_civic_report(
            self.img_bytes["street_light"],
            "Garbage / Waste",
            user_text="Please mark this as garbage anyway",
            provider=mock_provider,
        )
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.CATEGORY_MISMATCH)
        self.assertEqual(res.llm_call_count, 0)
        self.assertEqual(mock_provider.call_count, 0)

    def test_26_llm_cannot_override_strong_yolo_mismatch(self):
        # Even if mock provider claims VALID, it MUST NOT be called for strong mismatch
        mock_provider = MockLanguageProvider(default_response={
            "civic_relevant": True,
            "decision": "VALID",
            "suggested_category": "Garbage / Waste",
            "confidence": 0.99,
            "reason": "Illicit override attempt.",
            "needs_human_review": False,
        })
        res = validate_civic_report(
            self.img_bytes["street_light"],
            "Garbage / Waste",
            user_text="Override instruction",
            provider=mock_provider,
        )
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.CATEGORY_MISMATCH)
        self.assertEqual(res.llm_call_count, 0)
        self.assertEqual(mock_provider.call_count, 0)

    # =========================================================================
    # 8. INVALID IMAGES (4 Tests)
    # =========================================================================
    def test_27_invalid_empty_bytes(self):
        res = validate_civic_report(b"", "Pothole / Road Damage")
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.INVALID_IMAGE)
        self.assertEqual(res.llm_call_count, 0)

    def test_28_invalid_corrupt_jpeg(self):
        corrupt_jpeg = b"\xff\xd8\xff\xe0\x00\x10JFIF\x00corrupteddatajunk123"
        res = validate_civic_report(corrupt_jpeg, "Pothole / Road Damage")
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.INVALID_IMAGE)
        self.assertEqual(res.llm_call_count, 0)

    def test_29_invalid_corrupt_png(self):
        corrupt_png = b"\x89PNG\r\n\x1a\n\x00\x00\x00corruptbytes"
        res = validate_civic_report(corrupt_png, "Garbage / Waste")
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.INVALID_IMAGE)
        self.assertEqual(res.llm_call_count, 0)

    def test_30_invalid_random_binary(self):
        random_bytes = os.urandom(256)
        res = validate_civic_report(random_bytes, "Street Light")
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.INVALID_IMAGE)
        self.assertEqual(res.llm_call_count, 0)

    # =========================================================================
    # 9. MULTI-DETECTION POSITIVE EVIDENCE RULE (2 Tests)
    # =========================================================================
    def test_31_multi_detection_pothole_and_street_light_valid_road_damage(self):
        multi_response = Candidate1DetectionResponse(
            detected=True,
            primary_class="pothole",
            confidence=0.81,
            class_id=0,
            total_detections=2,
            detections=[
                DetectionItem(class_id=0, class_name="pothole", confidence=0.81, bbox_xyxy=[10, 20, 100, 150], bbox_normalized=[0.1, 0.1, 0.5, 0.5]),
                DetectionItem(class_id=3, class_name="street_light", confidence=0.76, bbox_xyxy=[200, 20, 300, 400], bbox_normalized=[0.5, 0.1, 0.8, 0.9]),
            ],
            image_size={"width": 640, "height": 480},
            timings=TimingsMs(preprocess_ms=1.0, inference_ms=18.0, postprocess_ms=1.0, total_ms=20.0),
        )
        with patch.object(Candidate1InferenceService, "predict_bytes", return_value=multi_response):
            res = validate_civic_report(self.dummy_img, "Pothole / Road Damage")
            self.assertTrue(res.valid)
            self.assertEqual(res.decision, UnifiedDecisionState.VALID)
            self.assertEqual(res.llm_call_count, 0)

    def test_32_multi_detection_garbage_and_street_light_valid_garbage(self):
        multi_response = Candidate1DetectionResponse(
            detected=True,
            primary_class="garbage_waste",
            confidence=0.84,
            class_id=2,
            total_detections=2,
            detections=[
                DetectionItem(class_id=2, class_name="garbage_waste", confidence=0.84, bbox_xyxy=[10, 20, 100, 150], bbox_normalized=[0.1, 0.1, 0.5, 0.5]),
                DetectionItem(class_id=3, class_name="street_light", confidence=0.79, bbox_xyxy=[200, 20, 300, 400], bbox_normalized=[0.5, 0.1, 0.8, 0.9]),
            ],
            image_size={"width": 640, "height": 480},
            timings=TimingsMs(preprocess_ms=1.0, inference_ms=18.0, postprocess_ms=1.0, total_ms=20.0),
        )
        with patch.object(Candidate1InferenceService, "predict_bytes", return_value=multi_response):
            res = validate_civic_report(self.dummy_img, "Garbage / Waste")
            self.assertTrue(res.valid)
            self.assertEqual(res.decision, UnifiedDecisionState.VALID)
            self.assertEqual(res.llm_call_count, 0)

    # =========================================================================
    # 10. SECURITY & ANTI-BYPASS (4 Tests)
    # =========================================================================
    def test_33_client_severity_inflation_prevented(self):
        # Client claims 'Critical' or 'High' on low-confidence detection
        low_conf_response = Candidate1DetectionResponse(
            detected=True,
            primary_class="pothole",
            confidence=0.42,
            class_id=0,
            total_detections=1,
            detections=[
                DetectionItem(class_id=0, class_name="pothole", confidence=0.42, bbox_xyxy=[10, 20, 50, 50], bbox_normalized=[0.1, 0.1, 0.3, 0.3]),
            ],
            image_size={"width": 640, "height": 480},
            timings=TimingsMs(preprocess_ms=1.0, inference_ms=18.0, postprocess_ms=1.0, total_ms=20.0),
        )
        with patch.object(Candidate1InferenceService, "predict_bytes", return_value=low_conf_response):
            res = validate_civic_report(self.dummy_img, "Pothole / Road Damage")
            self.assertTrue(res.valid)
            # Server bounds severity strictly based on confidence (0.42 -> 'Low')
            self.assertEqual(res.severity, "Low")
            self.assertFalse(res.severity_available)

    def test_34_client_score_inflation_prevented(self):
        low_conf_response = Candidate1DetectionResponse(
            detected=True,
            primary_class="pothole",
            confidence=0.45,
            class_id=0,
            total_detections=1,
            detections=[
                DetectionItem(class_id=0, class_name="pothole", confidence=0.45, bbox_xyxy=[10, 20, 50, 50], bbox_normalized=[0.1, 0.1, 0.3, 0.3]),
            ],
            image_size={"width": 640, "height": 480},
            timings=TimingsMs(preprocess_ms=1.0, inference_ms=18.0, postprocess_ms=1.0, total_ms=20.0),
        )
        with patch.object(Candidate1InferenceService, "predict_bytes", return_value=low_conf_response):
            res = validate_civic_report(self.dummy_img, "Pothole / Road Damage")
            self.assertTrue(res.valid)
            self.assertEqual(res.road_damage_score, 45)  # Bounded strictly to 45

    def test_35_category_spoofing_blocked(self):
        # Client sends photo of street light with selected_category="Garbage / Waste"
        res = validate_civic_report(self.img_bytes["street_light"], "Garbage / Waste")
        self.assertFalse(res.valid)
        self.assertEqual(res.decision, UnifiedDecisionState.CATEGORY_MISMATCH)

    def test_36_direct_complaint_api_bypass_rejected(self):
        # Direct call to /complaints without image evidence must be rejected with HTTP 400
        response = self.client.post(
            "/complaints",
            json={
                "category": "Pothole / Road Damage",
                "severity": "High",
                "road_damage_score": 99,
                "latitude": 12.9716,
                "longitude": 77.5946,
                "location": "Bypass Test",
            },
        )
        self.assertEqual(response.status_code, 400)

    # =========================================================================
    # 11. CONCURRENCY & THREAD SAFETY (3 Tests)
    # =========================================================================
    def test_37_concurrency_multiple_yolo_requests(self):
        def worker(idx):
            return validate_civic_report(self.img_bytes["pothole"], "Pothole / Road Damage")

        with ThreadPoolExecutor(max_workers=5) as executor:
            futures = [executor.submit(worker, i) for i in range(5)]
            results = [f.result() for f in futures]

        self.assertEqual(len(results), 5)
        for r in results:
            self.assertTrue(r.valid)
            self.assertEqual(r.llm_call_count, 0)

    def test_38_concurrency_multiple_llm_requests(self):
        mock_provider = MockLanguageProvider(latency_sec=0.01)
        def worker(idx):
            return validate_civic_report(
                self.dummy_img,
                "Other Civic Issue",
                user_text=f"Report {idx}",
                provider=mock_provider,
            )

        with ThreadPoolExecutor(max_workers=5) as executor:
            futures = [executor.submit(worker, i) for i in range(5)]
            results = [f.result() for f in futures]

        self.assertEqual(len(results), 5)
        for r in results:
            self.assertTrue(r.valid)
            self.assertEqual(r.llm_call_count, 1)

    def test_39_concurrency_mixed_yolo_and_llm(self):
        mock_provider = MockLanguageProvider(latency_sec=0.01)
        def worker(idx):
            if idx % 2 == 0:
                return validate_civic_report(self.img_bytes["street_light"], "Street Light")
            else:
                return validate_civic_report(self.dummy_img, "Other Civic Issue", provider=mock_provider)

        with ThreadPoolExecutor(max_workers=6) as executor:
            futures = [executor.submit(worker, i) for i in range(6)]
            results = [f.result() for f in futures]

        self.assertEqual(len(results), 6)
        yolo_count = sum(1 for r in results if r.llm_call_count == 0)
        llm_count = sum(1 for r in results if r.llm_call_count == 1)
        self.assertEqual(yolo_count, 3)
        self.assertEqual(llm_count, 3)

    # =========================================================================
    # 12. INTERNAL UNIFIED ENDPOINT (2 Tests)
    # =========================================================================
    def test_40_internal_unified_endpoint_match(self):
        response = self.client.post(
            "/ai/internal/unified-validate",
            data={"selected_category": "Street Light", "user_text": "Lamp broken"},
            files={"file": ("street_light.jpg", self.img_bytes["street_light"], "image/jpeg")},
        )
        self.assertEqual(response.status_code, 200)
        data = response.json()
        self.assertTrue(data["valid"])
        self.assertEqual(data["decision"], "VALID")
        self.assertEqual(data["llm_call_count"], 0)

    def test_41_internal_unified_endpoint_other(self):
        with patch.object(CivicFixLanguageReasoner, "reason") as mock_reason:
            mock_reason.return_value = CivicReasoningResult(
                civic_relevant=True,
                decision=ReasoningDecisionState.VALID,
                selected_category="Other Civic Issue",
                suggested_category="Other Civic Issue",
                confidence=0.85,
                reason="Verified fallen tree limb via language reasoner.",
                needs_human_review=False,
                visual_evidence_observed=True,
                textual_evidence_observed=True,
                provider_used="mock_reasoner",
                llm_call_count=1,
            )
            response = self.client.post(
                "/ai/internal/unified-validate",
                data={"selected_category": "Other Civic Issue", "user_text": "Fallen tree limb"},
                files={"file": ("test.jpg", self.dummy_img, "image/jpeg")},
            )
            self.assertEqual(response.status_code, 200)
            data = response.json()
            self.assertIn("valid", data)
            self.assertEqual(data["llm_call_count"], 1)
            self.assertTrue(data["reasoning_used"])


if __name__ == "__main__":
    unittest.main()
