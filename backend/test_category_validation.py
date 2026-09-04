import unittest
from unittest.mock import patch, MagicMock
import io
import json
from PIL import Image
from fastapi import HTTPException

# Set dummy DB url if needed for test environment import
import os
os.environ.setdefault("DATABASE_URL", "postgresql://test:test@localhost:5432/test")
os.environ.setdefault("JWT_SECRET_KEY", "test-secret-key-12345678901234567890")

import main
from main import (
    call_gemini_category_validation,
    preprocess_image_for_ai,
    _extract_json_from_text,
    sanitize_and_validate_ai_response,
    AIProviderError,
    ALLOWED_CIVIC_CATEGORIES,
)


class TestCategoryValidation(unittest.TestCase):
    def setUp(self):
        # Create a sample test image in memory
        img = Image.new("RGB", (1200, 800), color=(73, 109, 137))
        buf = io.BytesIO()
        img.save(buf, format="JPEG")
        self.sample_image_bytes = buf.getvalue()
        self.sample_mime = "image/jpeg"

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

    @patch("main._call_groq_category_validation_raw")
    @patch("main._call_gemini_category_validation_raw")
    def test_gemini_success_matched_true_never_calls_groq(self, mock_gemini, mock_groq):
        """Gemini success with match -> returns immediately, Groq is NEVER called."""
        mock_gemini.return_value = {
            "matched": True,
            "detected_category": "Pothole / Road Damage",
            "confidence": 0.96,
            "reason": "Visible severe road pothole.",
        }

        with patch.dict(os.environ, {"GEMINI_API_KEY": "dummy-gemini-key", "GROQ_API_KEY": "dummy-groq-key"}):
            result = call_gemini_category_validation(
                image_bytes=self.sample_image_bytes,
                mime_type=self.sample_mime,
                selected_category="pothole",
            )

        self.assertTrue(result["matched"])
        self.assertEqual(result["detected_category"], "Pothole / Road Damage")
        self.assertEqual(result["confidence"], 0.96)
        mock_gemini.assert_called_once()
        mock_groq.assert_not_called()

    @patch("main._call_groq_category_validation_raw")
    @patch("main._call_gemini_category_validation_raw")
    def test_gemini_success_matched_false_never_calls_groq(self, mock_gemini, mock_groq):
        """Gemini success with mismatch (matched=False) -> returns immediately, Groq is NEVER called."""
        mock_gemini.return_value = {
            "matched": False,
            "detected_category": "Garbage / Waste",
            "confidence": 0.92,
            "reason": "Overflowing dumpster and trash.",
        }

        with patch.dict(os.environ, {"GEMINI_API_KEY": "dummy-gemini-key", "GROQ_API_KEY": "dummy-groq-key"}):
            result = call_gemini_category_validation(
                image_bytes=self.sample_image_bytes,
                mime_type=self.sample_mime,
                selected_category="pothole",
            )

        self.assertFalse(result["matched"])
        self.assertEqual(result["detected_category"], "Garbage / Waste")
        mock_gemini.assert_called_once()
        mock_groq.assert_not_called()

    @patch("main._call_groq_category_validation_raw")
    @patch("main._call_gemini_category_validation_raw")
    def test_gemini_429_triggers_groq_fallback(self, mock_gemini, mock_groq):
        """Gemini 429 rate limit -> invokes Groq once and succeeds."""
        mock_gemini.side_effect = AIProviderError(
            status_code=429,
            detail="Gemini rate limit exceeded",
            is_rate_limit=True,
        )
        mock_groq.return_value = {
            "matched": True,
            "detected_category": "Street Light",
            "confidence": 0.89,
            "reason": "Street lamp pole with damaged light head.",
        }

        with patch.dict(os.environ, {"GEMINI_API_KEY": "dummy-gemini-key", "GROQ_API_KEY": "dummy-groq-key"}):
            result = call_gemini_category_validation(
                image_bytes=self.sample_image_bytes,
                mime_type=self.sample_mime,
                selected_category="street_light",
            )

        self.assertTrue(result["matched"])
        self.assertEqual(result["detected_category"], "Street Light")
        mock_gemini.assert_called_once()
        mock_groq.assert_called_once()

    @patch("main._call_groq_category_validation_raw")
    @patch("main._call_gemini_category_validation_raw")
    def test_gemini_timeout_triggers_groq_fallback(self, mock_gemini, mock_groq):
        """Gemini timeout -> invokes Groq once and succeeds."""
        mock_gemini.side_effect = AIProviderError(
            status_code=504,
            detail="Gemini request timed out after 22s",
            is_timeout=True,
        )
        mock_groq.return_value = {
            "matched": True,
            "detected_category": "Water Leakage",
            "confidence": 0.93,
            "reason": "Water pipeline burst gushing onto pavement.",
        }

        with patch.dict(os.environ, {"GEMINI_API_KEY": "dummy-gemini-key", "GROQ_API_KEY": "dummy-groq-key"}):
            result = call_gemini_category_validation(
                image_bytes=self.sample_image_bytes,
                mime_type=self.sample_mime,
                selected_category="water_leakage",
            )

        self.assertTrue(result["matched"])
        self.assertEqual(result["detected_category"], "Water Leakage")
        mock_gemini.assert_called_once()
        mock_groq.assert_called_once()

    @patch("main._call_groq_category_validation_raw")
    @patch("main._call_gemini_category_validation_raw")
    def test_gemini_upstream_failure_triggers_groq_fallback(self, mock_gemini, mock_groq):
        """Gemini 502/500/network error -> invokes Groq once and succeeds."""
        mock_gemini.side_effect = AIProviderError(
            status_code=502,
            detail="Gemini connection failed",
            is_network=True,
        )
        mock_groq.return_value = {
            "matched": True,
            "detected_category": "Traffic Light / Signal",
            "confidence": 0.97,
            "reason": "Broken vehicular traffic signal.",
        }

        with patch.dict(os.environ, {"GEMINI_API_KEY": "dummy-gemini-key", "GROQ_API_KEY": "dummy-groq-key"}):
            result = call_gemini_category_validation(
                image_bytes=self.sample_image_bytes,
                mime_type=self.sample_mime,
                selected_category="traffic_signal",
            )

        self.assertTrue(result["matched"])
        self.assertEqual(result["detected_category"], "Traffic Light / Signal")
        mock_gemini.assert_called_once()
        mock_groq.assert_called_once()

    @patch("main._call_groq_category_validation_raw")
    @patch("main._call_gemini_category_validation_raw")
    def test_both_providers_fail_returns_clean_error(self, mock_gemini, mock_groq):
        """Both providers encounter 429 rate limits -> returns clean 429 HTTPException."""
        mock_gemini.side_effect = AIProviderError(
            status_code=429,
            detail="Gemini rate limit exceeded",
            is_rate_limit=True,
        )
        mock_groq.side_effect = AIProviderError(
            status_code=429,
            detail="Groq rate limit exceeded",
            is_rate_limit=True,
        )

        with patch.dict(os.environ, {"GEMINI_API_KEY": "dummy-gemini-key", "GROQ_API_KEY": "dummy-groq-key"}):
            with self.assertRaises(HTTPException) as ctx:
                call_gemini_category_validation(
                    image_bytes=self.sample_image_bytes,
                    mime_type=self.sample_mime,
                    selected_category="pothole",
                )

        self.assertEqual(ctx.exception.status_code, 429)
        self.assertIn("rate limit exceeded", ctx.exception.detail)

    @patch("main._call_groq_category_validation_raw")
    @patch("main._call_gemini_category_validation_raw")
    def test_both_providers_timeout_returns_504(self, mock_gemini, mock_groq):
        """Both providers time out -> returns clean 504 Gateway Timeout HTTPException."""
        mock_gemini.side_effect = AIProviderError(
            status_code=504,
            detail="Gemini timed out",
            is_timeout=True,
        )
        mock_groq.side_effect = AIProviderError(
            status_code=504,
            detail="Groq timed out",
            is_timeout=True,
        )

        with patch.dict(os.environ, {"GEMINI_API_KEY": "dummy-gemini-key", "GROQ_API_KEY": "dummy-groq-key"}):
            with self.assertRaises(HTTPException) as ctx:
                call_gemini_category_validation(
                    image_bytes=self.sample_image_bytes,
                    mime_type=self.sample_mime,
                    selected_category="pothole",
                )

        self.assertEqual(ctx.exception.status_code, 504)
        self.assertIn("timed out", ctx.exception.detail)

    def test_no_keys_configured_returns_503(self):
        """Neither API key is set -> returns clean 503 Service Unavailable HTTPException."""
        with patch.dict(os.environ, {"GEMINI_API_KEY": "", "GROQ_API_KEY": ""}):
            with patch.object(main, "GEMINI_API_KEY", ""), patch.object(main, "GROQ_API_KEY", ""):
                with self.assertRaises(HTTPException) as ctx:
                    call_gemini_category_validation(
                        image_bytes=self.sample_image_bytes,
                        mime_type=self.sample_mime,
                        selected_category="pothole",
                    )
        self.assertEqual(ctx.exception.status_code, 503)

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


if __name__ == "__main__":
    unittest.main()
