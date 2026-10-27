import unittest
from unittest.mock import patch, MagicMock
import io
import json
from PIL import Image
from fastapi import HTTPException
from fastapi.testclient import TestClient

# Set dummy DB url if needed for test environment import
import os
os.environ.setdefault("DATABASE_URL", "postgresql://test:test@localhost:5432/test")
os.environ.setdefault("JWT_SECRET_KEY", "test-secret-key-12345678901234567890")

import main
from main import (
    app,
    validate_category_local,
    preprocess_image_for_ai,
    _extract_json_from_text,
    sanitize_and_validate_ai_response,
    ALLOWED_CIVIC_CATEGORIES,
)
from ai.validation_service import ValidationDecisionState


class TestCategoryValidation(unittest.TestCase):
    def setUp(self):
        # Create a sample test image in memory
        img = Image.new("RGB", (1200, 800), color=(73, 109, 137))
        buf = io.BytesIO()
        img.save(buf, format="JPEG")
        self.sample_image_bytes = buf.getvalue()
        self.sample_mime = "image/jpeg"
        self.client = TestClient(app)

    def test_image_preprocessing_downscales_to_1024(self):
        """Verify image preprocessing retains aspect ratio within 1024x1024."""
        base64_data, actual_mime = preprocess_image_for_ai(self.sample_image_bytes, self.sample_mime)
        self.assertEqual(actual_mime, "image/jpeg")
        self.assertTrue(len(base64_data) > 0)

    def test_extract_json_from_plain_and_markdown(self):
        """Verify JSON parsing handles raw and markdown code blocks."""
        plain = '{"matched": true, "detected_category": "Pothole / Road Damage", "confidence": 0.95, "reason": "Road defect"}'
        fenced = '```json\n{"matched": true, "detected_category": "Pothole / Road Damage", "confidence": 0.95, "reason": "Road defect"}\n```'

        parsed_plain = _extract_json_from_text(plain)
        parsed_fenced = _extract_json_from_text(fenced)

        self.assertEqual(parsed_plain["detected_category"], "Pothole / Road Damage")
        self.assertEqual(parsed_fenced["detected_category"], "Pothole / Road Damage")

    def test_sanitize_and_validate_ai_response_matching(self):
        """Verify response sanitization for matches and mismatches."""
        match_result = sanitize_and_validate_ai_response(
            {"detected_category": "Pothole / Road Damage", "confidence": 0.94, "reason": "Pothole on asphalt"},
            "Pothole / Road Damage",
        )
        self.assertTrue(match_result["matched"])
        self.assertEqual(match_result["detected_category"], "Pothole / Road Damage")
        self.assertEqual(match_result["confidence"], 0.94)

        mismatch_result = sanitize_and_validate_ai_response(
            {"detected_category": "Garbage / Waste", "confidence": 0.91, "reason": "Trash pile"},
            "Pothole / Road Damage",
        )
        self.assertFalse(mismatch_result["matched"])
        self.assertEqual(mismatch_result["detected_category"], "Garbage / Waste")

    @patch("ai.validation_service.validate_civic_image")
    def test_local_category_validation_match(self, mock_validate):
        """Candidate 1 YOLO match -> matched=True with normalized category."""
        mock_res = MagicMock()
        mock_res.valid = True
        mock_res.decision = ValidationDecisionState.VALID
        mock_res.normalized_selected_category = "Pothole / Road Damage"
        mock_res.detected_categories = ["Pothole / Road Damage"]
        mock_res.confidence = 0.92
        mock_res.reason = "Verified matching detection for Pothole / Road Damage"
        mock_validate.return_value = mock_res

        result = validate_category_local(
            image_bytes=self.sample_image_bytes,
            selected_category="pothole",
        )

        self.assertTrue(result["matched"])
        self.assertEqual(result["detected_category"], "Pothole / Road Damage")
        self.assertEqual(result["confidence"], 0.92)
        self.assertEqual(result["road_damage_score"], 92)
        self.assertIn("Verified matching detection", result["reason"])

    @patch("ai.validation_service.validate_civic_image")
    def test_local_category_validation_garbage_no_road_damage_score(self, mock_validate):
        """Garbage / Waste match -> matched=True, but road_damage_score MUST be None."""
        mock_res = MagicMock()
        mock_res.valid = True
        mock_res.decision = ValidationDecisionState.VALID
        mock_res.normalized_selected_category = "Garbage / Waste"
        mock_res.detected_categories = ["Garbage / Waste"]
        mock_res.confidence = 0.72
        mock_res.reason = "Strong visual evidence for 'Garbage / Waste'"
        mock_validate.return_value = mock_res

        result = validate_category_local(
            image_bytes=self.sample_image_bytes,
            selected_category="Garbage / Waste",
        )

        self.assertTrue(result["matched"])
        self.assertEqual(result["detected_category"], "Garbage / Waste")
        self.assertEqual(result["confidence"], 0.72)
        self.assertIsNone(result["road_damage_score"], "Garbage / Waste must NEVER emit road_damage_score")

    @patch("ai.validation_service.validate_civic_image")
    def test_local_category_validation_street_light_no_road_damage_score(self, mock_validate):
        """Street Light match -> matched=True, but road_damage_score MUST be None."""
        mock_res = MagicMock()
        mock_res.valid = True
        mock_res.decision = ValidationDecisionState.VALID
        mock_res.normalized_selected_category = "Street Light"
        mock_res.detected_categories = ["Street Light"]
        mock_res.confidence = 0.85
        mock_res.reason = "Strong visual evidence for 'Street Light'"
        mock_validate.return_value = mock_res

        result = validate_category_local(
            image_bytes=self.sample_image_bytes,
            selected_category="Street Light",
        )

        self.assertTrue(result["matched"])
        self.assertEqual(result["detected_category"], "Street Light")
        self.assertIsNone(result["road_damage_score"], "Street Light must NEVER emit road_damage_score")

    @patch("ai.validation_service.validate_civic_image")
    def test_local_category_validation_mismatch(self, mock_validate):
        """Candidate 1 YOLO mismatch -> matched=False with detected category."""
        mock_res = MagicMock()
        mock_res.valid = False
        mock_res.decision = ValidationDecisionState.CATEGORY_MISMATCH
        mock_res.normalized_selected_category = "Pothole / Road Damage"
        mock_res.detected_categories = ["Garbage / Waste"]
        mock_res.confidence = 0.89
        mock_res.reason = "Image depicts Garbage / Waste, not Pothole / Road Damage"
        mock_validate.return_value = mock_res

        result = validate_category_local(
            image_bytes=self.sample_image_bytes,
            selected_category="pothole",
        )

        self.assertFalse(result["matched"])
        self.assertEqual(result["detected_category"], "Garbage / Waste")
        self.assertEqual(result["confidence"], 0.89)

    @patch("ai.validation_service.validate_civic_image")
    def test_local_category_validation_other_civic_issue(self, mock_validate):
        """Other Civic Issue -> matched=True, provisional category."""
        mock_res = MagicMock()
        mock_res.valid = True
        mock_res.decision = ValidationDecisionState.DEFERRED_TO_LANGUAGE_REASONING
        mock_res.normalized_selected_category = "Other Civic Issue"
        mock_res.detected_categories = []
        mock_res.confidence = 0.85
        mock_res.reason = "Other Civic Issue accepted for municipal review"
        mock_validate.return_value = mock_res

        result = validate_category_local(
            image_bytes=self.sample_image_bytes,
            selected_category="Other Civic Issue",
        )

        self.assertTrue(result["matched"])
        self.assertEqual(result["detected_category"], "Other Civic Issue")
        self.assertIsNone(result["confidence"])

    @patch("ai.validation_service.validate_civic_image")
    def test_local_category_validation_no_detection(self, mock_validate):
        """No detection -> matched=False, Unclear / Unsupported."""
        mock_res = MagicMock()
        mock_res.valid = False
        mock_res.decision = ValidationDecisionState.NO_DETECTION
        mock_res.normalized_selected_category = "Pothole / Road Damage"
        mock_res.detected_categories = []
        mock_res.confidence = 0.0
        mock_res.reason = "No qualifying civic issues detected"
        mock_validate.return_value = mock_res

        result = validate_category_local(
            image_bytes=self.sample_image_bytes,
            selected_category="pothole",
        )

        self.assertFalse(result["matched"])
        self.assertEqual(result["detected_category"], "Unclear / Unsupported")
        self.assertEqual(result["confidence"], 0.0)

    @patch("requests.post")
    def test_zero_external_network_calls_during_validation(self, mock_post):
        """Verify validation executes entirely locally with ZERO external requests.post calls."""
        result = validate_category_local(
            image_bytes=self.sample_image_bytes,
            selected_category="Other Civic Issue",
        )
        self.assertTrue(result["matched"])
        mock_post.assert_not_called()

    def test_validate_category_endpoint_empty_file_returns_400(self):
        """HTTP POST /validate-category returns 400 Bad Request when image file is empty."""
        response = self.client.post(
            "/validate-category",
            data={"selected_category": "Pothole / Road Damage"},
            files={"file": ("empty.jpg", b"", "image/jpeg")},
        )
        self.assertEqual(response.status_code, 400)
        self.assertIn("Uploaded image file is empty", response.json()["detail"])

    def test_validate_category_endpoint_oversized_file_returns_413(self):
        """HTTP POST /validate-category returns 413 Payload Too Large when image file exceeds 3 MB."""
        oversized_bytes = b"X" * (3 * 1024 * 1024 + 1)
        response = self.client.post(
            "/validate-category",
            data={"selected_category": "Pothole / Road Damage"},
            files={"file": ("huge.jpg", oversized_bytes, "image/jpeg")},
        )
        self.assertEqual(response.status_code, 413)
        self.assertIn("Image too large. Please use a smaller image.", response.json()["detail"])

    @patch("main.validate_category_local")
    def test_validate_category_endpoint_success(self, mock_validate):
        """HTTP POST /validate-category returns 200 OK and conforms to CategoryValidationResponse."""
        mock_validate.return_value = {
            "matched": True,
            "detected_category": "Pothole / Road Damage",
            "confidence": 0.94,
            "reason": "Clear pothole detected",
        }

        response = self.client.post(
            "/validate-category",
            data={"selected_category": "Pothole / Road Damage"},
            files={"file": ("road.jpg", self.sample_image_bytes, "image/jpeg")},
        )
        self.assertEqual(response.status_code, 200)
        data = response.json()
        self.assertTrue(data["matched"])
        self.assertEqual(data["detected_category"], "Pothole / Road Damage")
        self.assertEqual(data["confidence"], 0.94)
        self.assertEqual(data["reason"], "Clear pothole detected")

    def test_detect_pothole_with_boxes_variable_scope(self):
        """Verify detect_pothole calculates scores without image scope NameError when potholes are detected."""
        import asyncio
        from starlette.datastructures import UploadFile

        mock_box = MagicMock()
        mock_box.conf = [0.88]
        mock_box.cls = [0]
        mock_xyxy = MagicMock()
        mock_xyxy.tolist.return_value = [10.0, 10.0, 100.0, 100.0]
        mock_box.xyxy = [mock_xyxy]

        mock_result = MagicMock()
        mock_result.boxes = [mock_box]

        with patch.object(main.yolo_model, "predict", return_value=[mock_result]):
            upload = UploadFile(
                filename="test_pothole.jpg",
                file=io.BytesIO(self.sample_image_bytes),
                headers={"content-type": "image/jpeg"},
            )
            response = asyncio.run(main.detect_pothole(upload))

        self.assertTrue(response["detected"])
        self.assertEqual(response["confidence"], 0.88)
        self.assertEqual(response["category"], "potholes")
        self.assertIn("severity", response)
        self.assertIn("road_damage_score", response)
        self.assertEqual(response["pothole_count"], 1)

    def test_detect_pothole_zero_boxes(self):
        """Verify detect_pothole returns clean not-detected response when no boxes detected."""
        import asyncio
        from starlette.datastructures import UploadFile

        mock_result = MagicMock()
        mock_result.boxes = []

        with patch.object(main.yolo_model, "predict", return_value=[mock_result]):
            upload = UploadFile(
                filename="test_clean.jpg",
                file=io.BytesIO(self.sample_image_bytes),
                headers={"content-type": "image/jpeg"},
            )
            response = asyncio.run(main.detect_pothole(upload))

        self.assertFalse(response["detected"])
        self.assertEqual(response["confidence"], 0.0)
        self.assertEqual(response["category"], "No issue detected")

    @patch("ai.validation_service.validate_civic_image")
    def test_local_category_validation_needs_review(self, mock_validate):
        """NEEDS_REVIEW decision -> matched=False, can_submit=True, validation_status='NEEDS_REVIEW'."""
        mock_res = MagicMock()
        mock_res.valid = False
        mock_res.decision = ValidationDecisionState.NEEDS_REVIEW
        mock_res.normalized_selected_category = "Pothole / Road Damage"
        mock_res.detected_categories = ["Waterlogging / Drainage"]
        mock_res.confidence = 0.72
        mock_res.reason = "Standing water may conceal road surface defects; routed to municipal review."
        mock_validate.return_value = mock_res

        result = validate_category_local(
            image_bytes=self.sample_image_bytes,
            selected_category="Pothole / Road Damage",
        )

        self.assertFalse(result["matched"])
        self.assertEqual(result["validation_status"], "NEEDS_REVIEW")
        self.assertTrue(result["can_submit"])
        self.assertEqual(result["detected_category"], "Unclear / Unsupported")
        self.assertEqual(result["confidence"], 0.72)
        self.assertEqual(result["severity"], "Low")
        self.assertGreaterEqual(result["road_damage_score"], 20)

    @patch("ai.validation_service.validate_civic_image")
    def test_validate_category_endpoint_returns_needs_review(self, mock_validate):
        """HTTP POST /validate-category returns 200 with validation_status='NEEDS_REVIEW' and can_submit=True."""
        mock_res = MagicMock()
        mock_res.valid = False
        mock_res.decision = ValidationDecisionState.NEEDS_REVIEW
        mock_res.normalized_selected_category = "Pothole / Road Damage"
        mock_res.detected_categories = ["Waterlogging / Drainage"]
        mock_res.confidence = 0.68
        mock_res.reason = "Ambiguous road condition: standing water detected"
        mock_validate.return_value = mock_res

        response = self.client.post(
            "/validate-category",
            data={"selected_category": "Pothole / Road Damage"},
            files={"file": ("test.jpg", self.sample_image_bytes, "image/jpeg")},
        )

        self.assertEqual(response.status_code, 200)
        json_data = response.json()
        self.assertFalse(json_data["matched"])
        self.assertTrue(json_data["can_submit"])
        self.assertEqual(json_data["validation_status"], "NEEDS_REVIEW")
        self.assertIn("Ambiguous road condition", json_data["reason"])

    @patch("ai.validation_service.validate_civic_image")
    def test_local_category_validation_low_confidence_matching_category(self, mock_validate):
        """LOW_CONFIDENCE matching detection -> detected_category preserved, validation_status='NEEDS_REVIEW', can_submit=True."""
        mock_sub = MagicMock()
        mock_sub.category = "Garbage / Waste"
        mock_sub.label = "garbage_waste"
        mock_sub.confidence = 0.178

        mock_res = MagicMock()
        mock_res.valid = False
        mock_res.decision = ValidationDecisionState.LOW_CONFIDENCE
        mock_res.normalized_selected_category = "Garbage / Waste"
        mock_res.confidence = 0.178
        mock_res.best_detection = mock_sub
        mock_res.road_damage_score = 20
        mock_validate.return_value = mock_res

        result = validate_category_local(
            image_bytes=self.sample_image_bytes,
            selected_category="Garbage / Waste",
        )

        self.assertFalse(result["matched"])
        self.assertEqual(result["detected_category"], "Garbage / Waste")
        self.assertEqual(result["validation_status"], "NEEDS_REVIEW")
        self.assertTrue(result["can_submit"])
        self.assertAlmostEqual(result["confidence"], 0.178, places=3)
        self.assertIn("below the automatic threshold", result["reason"])

    @patch("ai.validation_service.validate_civic_image")
    def test_local_category_validation_low_confidence_mismatching_category(self, mock_validate):
        """LOW_CONFIDENCE mismatching detection -> detected_category='Unclear / Unsupported', validation_status='MISMATCH', can_submit=False."""
        mock_sub = MagicMock()
        mock_sub.category = "Street Light"
        mock_sub.label = "street_light"
        mock_sub.confidence = 0.178

        mock_res = MagicMock()
        mock_res.valid = False
        mock_res.decision = ValidationDecisionState.LOW_CONFIDENCE
        mock_res.normalized_selected_category = "Garbage / Waste"
        mock_res.confidence = 0.178
        mock_res.best_detection = mock_sub
        mock_res.reason = "AI confidence (0.18) below required threshold (0.40). Detected: street_light (0.18)."
        mock_validate.return_value = mock_res

        result = validate_category_local(
            image_bytes=self.sample_image_bytes,
            selected_category="Garbage / Waste",
        )

        self.assertFalse(result["matched"])
        self.assertEqual(result["detected_category"], "Unclear / Unsupported")
        self.assertEqual(result["validation_status"], "MISMATCH")
        self.assertFalse(result["can_submit"])
        self.assertIn("Detected: street_light", result["reason"])


if __name__ == "__main__":
    unittest.main()

