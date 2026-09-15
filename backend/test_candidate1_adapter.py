import unittest
import io
import os
from PIL import Image
from fastapi.testclient import TestClient

import sys
import os
backend_dir = os.path.dirname(os.path.abspath(__file__))
if backend_dir not in sys.path:
    sys.path.insert(0, backend_dir)

from main import app

from ai.candidate1_adapter import (
    Candidate1InferenceService,
    MalformedImageError,
    Candidate1DetectionResponse,
)


class TestCandidate1Adapter(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.client = TestClient(app)
        cls.service = Candidate1InferenceService.get_instance()

        # Create a sample synthetic test image (300x300 RGB)
        img = Image.new("RGB", (300, 300), color=(100, 150, 200))
        buf = io.BytesIO()
        img.save(buf, format="JPEG")
        cls.valid_image_bytes = buf.getvalue()

    def test_singleton_and_model_info(self):
        """Verify Candidate1InferenceService provides correct 7-class metadata."""
        info = self.service.get_info()
        self.assertEqual(info.num_classes, 7)
        self.assertEqual(info.md5, "b45bcab46ef610a951d0fa1734cf90df")
        self.assertIn("pothole", info.class_names.values())
        self.assertIn("road_crack", info.class_names.values())
        self.assertIn("garbage_waste", info.class_names.values())
        self.assertIn("street_light", info.class_names.values())
        self.assertIn("water_leak", info.class_names.values())
        self.assertIn("waterlog", info.class_names.values())
        self.assertIn("traffic_light", info.class_names.values())
        self.assertEqual(info.num_parameters, 3012213)

    def test_predict_bytes_valid_image(self):
        """Verify inference returns properly structured response with timings."""
        res = self.service.predict_bytes(self.valid_image_bytes, conf_threshold=0.25)
        self.assertIsInstance(res, Candidate1DetectionResponse)
        self.assertEqual(res.model_version, "phase6b_candidate1")
        self.assertEqual(res.image_size["width"], 300)
        self.assertEqual(res.image_size["height"], 300)
        self.assertGreaterEqual(res.timings.preprocess_ms, 0.0)
        self.assertGreaterEqual(res.timings.inference_ms, 0.0)
        self.assertGreaterEqual(res.timings.postprocess_ms, 0.0)
        self.assertGreaterEqual(res.timings.total_ms, 0.0)

    def test_predict_bytes_empty_raises_malformed_error(self):
        """Verify 0-byte input raises MalformedImageError."""
        with self.assertRaises(MalformedImageError):
            self.service.predict_bytes(b"")

    def test_predict_bytes_corrupt_raises_malformed_error(self):
        """Verify corrupted bytes raise MalformedImageError."""
        with self.assertRaises(MalformedImageError):
            self.service.predict_bytes(b"\xFF\xD8\xFF\xE0\x00\x10JFIF\x00corrupt_truncated_bytes")

    def test_endpoint_get_info(self):
        """Verify GET /ai/internal/candidate1/info returns 200 and schema."""
        response = self.client.get("/ai/internal/candidate1/info")
        self.assertEqual(response.status_code, 200)
        data = response.json()
        self.assertEqual(data["num_classes"], 7)
        self.assertEqual(data["md5"], "b45bcab46ef610a951d0fa1734cf90df")

    def test_endpoint_detect_success(self):
        """Verify POST /ai/internal/candidate1/detect returns 200 with timings and detections."""
        files = {"file": ("test.jpg", self.valid_image_bytes, "image/jpeg")}
        response = self.client.post("/ai/internal/candidate1/detect", files=files)
        self.assertEqual(response.status_code, 200)
        data = response.json()
        self.assertIn("detected", data)
        self.assertIn("primary_class", data)
        self.assertIn("timings", data)
        self.assertIn("total_ms", data["timings"])
        self.assertIn("inference_ms", data["timings"])

    def test_endpoint_detect_empty_file_returns_400(self):
        """Verify POST /ai/internal/candidate1/detect with 0 bytes returns 400."""
        files = {"file": ("empty.jpg", b"", "image/jpeg")}
        response = self.client.post("/ai/internal/candidate1/detect", files=files)
        self.assertEqual(response.status_code, 400)
        self.assertIn("empty", response.json()["detail"].lower())

    def test_endpoint_detect_corrupted_file_returns_400(self):
        """Verify POST /ai/internal/candidate1/detect with corrupted bytes returns 400."""
        files = {"file": ("corrupt.jpg", b"not_an_image_random_noise_data", "image/jpeg")}
        response = self.client.post("/ai/internal/candidate1/detect", files=files)
        self.assertEqual(response.status_code, 400)
        self.assertIn("malformed", response.json()["detail"].lower())


if __name__ == "__main__":
    unittest.main()
