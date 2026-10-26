"""
CivicFix AI — Image Persistence and Evidence Integrity Regression Test Suite
Phase 1: Backend Isolation & Contract Verification

Safety Architecture:
- Uses an isolated in-memory SQLite database via StaticPool.
- NEVER modifies or touches the live Supabase PostgreSQL database.
- Strictly tests local persistence, storage failure atomicity, private proxying,
  and null/missing object diagnostics.
"""

import os
import sys
import unittest
import io
import shutil
from unittest.mock import patch
from PIL import Image
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

# Ensure backend root is on sys.path
backend_dir = os.path.dirname(os.path.abspath(__file__))
if backend_dir not in sys.path:
    sys.path.insert(0, backend_dir)

import main
from main import (
    app,
    Base,
    get_db,
    ComplaintDB,
    store_complaint_image,
    fetch_supabase_storage_object,
    to_response,
    COMPLAINT_IMAGES_DIR,
)
from routers.review_router import _build_image_url


class TestImagePersistencePipeline(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # 1. Setup isolated in-memory SQLite database
        cls.test_engine = create_engine(
            "sqlite:///:memory:",
            connect_args={"check_same_thread": False},
            poolclass=StaticPool,
        )
        cls.TestingSessionLocal = sessionmaker(
            autocommit=False, autoflush=False, bind=cls.test_engine
        )
        Base.metadata.create_all(bind=cls.test_engine)

        def override_get_db():
            db = cls.TestingSessionLocal()
            try:
                yield db
            finally:
                db.close()

        app.dependency_overrides[get_db] = override_get_db
        cls.client = TestClient(app)

        # 2. Generate a valid small JPEG test image payload
        img_buffer = io.BytesIO()
        test_img = Image.new("RGB", (100, 100), color=(73, 109, 137))
        test_img.save(img_buffer, format="JPEG")
        cls.sample_jpeg_bytes = img_buffer.getvalue()

        # Temporary test files to clean up
        cls.created_test_paths = []

    @classmethod
    def tearDownClass(cls):
        app.dependency_overrides.clear()
        for p in cls.created_test_paths:
            if os.path.isfile(p):
                try:
                    os.remove(p)
                except Exception:
                    pass

    def setUp(self):
        # Isolate from live Supabase Storage by default so automated tests never hit production storage
        self._orig_supabase_url = main.SUPABASE_URL
        self._orig_supabase_key = main.SUPABASE_SERVICE_ROLE_KEY
        self._orig_supabase_bucket = main.SUPABASE_STORAGE_BUCKET
        self._orig_app_env = main.APP_ENV
        main.SUPABASE_URL = ""
        main.SUPABASE_SERVICE_ROLE_KEY = ""
        main.SUPABASE_STORAGE_BUCKET = "complaint-images"
        main.APP_ENV = "development"

        # Clear SQLite tables between tests
        db = self.TestingSessionLocal()
        db.query(ComplaintDB).delete()
        db.commit()
        db.close()

    def tearDown(self):
        main.SUPABASE_URL = self._orig_supabase_url
        main.SUPABASE_SERVICE_ROLE_KEY = self._orig_supabase_key
        main.SUPABASE_STORAGE_BUCKET = self._orig_supabase_bucket
        main.APP_ENV = self._orig_app_env

    def test_01_store_complaint_image_success_local(self):
        """Verifies store_complaint_image persists bytes to disk and returns relative path."""
        rel_path = store_complaint_image(self.sample_jpeg_bytes, "test_citizen_upload.jpg", "image/jpeg")
        self.assertIsNotNone(rel_path)
        self.assertTrue(rel_path.startswith("complaints/"))
        
        # Verify physical file existence
        sub_path = rel_path.replace("complaints/", "", 1)
        full_disk_path = os.path.join(COMPLAINT_IMAGES_DIR, sub_path)
        self.assertTrue(os.path.isfile(full_disk_path))
        self.created_test_paths.append(full_disk_path)

        with open(full_disk_path, "rb") as f:
            written_bytes = f.read()
        self.assertEqual(written_bytes, self.sample_jpeg_bytes)

    def test_02_store_complaint_image_empty_bytes_rejected(self):
        """Verifies store_complaint_image rejects empty bytes."""
        with self.assertRaises(ValueError):
            store_complaint_image(b"", "empty.jpg", "image/jpeg")

    def test_03_store_complaint_image_failure_aborts_without_returning_path(self):
        """Verifies that if storage fails, RuntimeError is raised and NO path is returned."""
        with patch("builtins.open", side_effect=IOError("Simulated disk write permission error")):
            with patch("requests.post", side_effect=Exception("Remote unavailable")):
                with self.assertRaises(RuntimeError) as ctx:
                    store_complaint_image(self.sample_jpeg_bytes, "fail.jpg", "image/jpeg")
                self.assertIn("Failed to persist citizen visual evidence", str(ctx.exception))

    def test_04_check_and_create_complaint_atomicity_on_storage_failure(self):
        """Verifies complaint creation aborts with HTTP 500 and rolls back DB if image persistence fails."""
        db = self.TestingSessionLocal()
        initial_count = db.query(ComplaintDB).count()
        db.close()

        # Mock visual validation to pass cleanly, isolating the image persistence step
        mock_val = unittest.mock.MagicMock()
        mock_val.valid = True
        mock_val.normalized_selected_category = "Pothole / Road Damage"
        mock_val.severity = "Medium"
        mock_val.road_damage_score = 50
        mock_val.needs_human_review = False
        mock_val.decision.value = "VALIDATED"
        mock_val.best_detection = unittest.mock.MagicMock()
        mock_val.best_detection.confidence = 0.85
        mock_val.detections = []
        mock_val.category_matches = True

        # Mock storage failure during submission
        with patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 5.0, "road_name": "Test Road"}):
            with patch("ai.unified_validator.validate_civic_report", return_value=mock_val):
                with patch("ai.validation_service.validate_civic_image", return_value=mock_val):
                    with patch("main.store_complaint_image", side_effect=RuntimeError("Simulated disk full")):
                        response = self.client.post(
                            "/complaints/check-and-create",
                            data={
                                "category": "Pothole",
                                "severity": "Medium",
                                "road_damage_score": "50",
                                "latitude": "30.292581",
                                "longitude": "78.106545",
                                "location": "Test Road",
                            },
                            files={"file": ("test.jpg", self.sample_jpeg_bytes, "image/jpeg")},
                        )

        self.assertEqual(response.status_code, 500)
        self.assertIn("Image persistence failure", response.json()["detail"])

        # Verify database transaction rolled back: no complaint row created
        db = self.TestingSessionLocal()
        final_count = db.query(ComplaintDB).count()
        db.close()
        self.assertEqual(initial_count, final_count)

    def test_05_get_complaint_image_verified_local_file(self):
        """Verifies GET /complaints/{id}/image serves existing authentic local image."""
        rel_path = store_complaint_image(self.sample_jpeg_bytes, "verified_evidence.jpg", "image/jpeg")
        sub_path = rel_path.replace("complaints/", "", 1)
        self.created_test_paths.append(os.path.join(COMPLAINT_IMAGES_DIR, sub_path))

        db = self.TestingSessionLocal()
        complaint = ComplaintDB(
            id="CFX-TEST-VALID-01",
            category="Pothole",
            severity="Low",
            status="Submitted",
            location="Test Road",
            latitude=30.29,
            longitude=78.10,
            road_damage_score=20,
            image_storage_path=rel_path,
        )
        db.add(complaint)
        db.commit()
        db.close()

        response = self.client.get("/complaints/CFX-TEST-VALID-01/image")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.headers["content-type"], "image/jpeg")
        self.assertEqual(response.content, self.sample_jpeg_bytes)

    def test_06_get_complaint_image_null_reference(self):
        """Verifies GET /complaints/{id}/image returns HTTP 404 for historical null image references."""
        db = self.TestingSessionLocal()
        complaint = ComplaintDB(
            id="CFX-TEST-NULL-02",
            category="Waterlogging / Drainage",
            severity="Low",
            status="Submitted",
            location="Test Road",
            latitude=30.29,
            longitude=78.10,
            road_damage_score=20,
            image_storage_path=None,
        )
        db.add(complaint)
        db.commit()
        db.close()

        response = self.client.get("/complaints/CFX-TEST-NULL-02/image")
        self.assertEqual(response.status_code, 404)
        self.assertIn("image_storage_path is null", response.json()["detail"])
        # Ensure no redirect occurred
        self.assertEqual(len(response.history), 0)

    def test_07_get_complaint_image_missing_disk_file(self):
        """Verifies GET /complaints/{id}/image returns HTTP 404 without redirecting to broken Supabase URL."""
        db = self.TestingSessionLocal()
        complaint = ComplaintDB(
            id="CFX-TEST-MISSING-03",
            category="Street Light",
            severity="Low",
            status="Pending",
            location="Test Road",
            latitude=30.29,
            longitude=78.10,
            road_damage_score=20,
            image_storage_path="complaints/nonexistent/sample.jpg",
        )
        db.add(complaint)
        db.commit()
        db.close()

        response = self.client.get("/complaints/CFX-TEST-MISSING-03/image")
        self.assertEqual(response.status_code, 404)
        self.assertIn("not found on server storage", response.json()["detail"])
        # Crucial: Must NOT redirect to broken Supabase Storage public URL
        self.assertEqual(len(response.history), 0)

    def test_08_private_supabase_storage_proxy(self):
        """Verifies backend proxies authentic private Supabase Storage bytes when configured."""
        db = self.TestingSessionLocal()
        complaint = ComplaintDB(
            id="CFX-TEST-REMOTE-04",
            category="Water Leakage",
            severity="Medium",
            status="Submitted",
            location="Test Road",
            latitude=30.29,
            longitude=78.10,
            road_damage_score=40,
            image_storage_path="complaints/remote/leak.jpg",
        )
        db.add(complaint)
        db.commit()
        db.close()

        mock_remote_bytes = b"AUTHENTIC_REMOTE_EVIDENCE_BYTES"
        with patch("main.fetch_supabase_storage_object", return_value=(mock_remote_bytes, "image/jpeg")):
            response = self.client.get("/complaints/CFX-TEST-REMOTE-04/image")
            self.assertEqual(response.status_code, 200)
            self.assertEqual(response.content, mock_remote_bytes)
            self.assertEqual(response.headers["content-type"], "image/jpeg")

    def test_09_to_response_and_build_image_url_eliminate_broken_public_urls(self):
        """Verifies API contracts return authenticated backend endpoint and never broken Supabase URLs."""
        db = self.TestingSessionLocal()
        c_null = ComplaintDB(
            id="CFX-NULL",
            category="Pothole",
            severity="Low",
            status="Submitted",
            location="Road",
            latitude=30.0,
            longitude=78.0,
            image_storage_path=None,
        )
        c_valid = ComplaintDB(
            id="CFX-VALID",
            category="Pothole",
            severity="Low",
            status="Submitted",
            location="Road",
            latitude=30.0,
            longitude=78.0,
            image_storage_path="complaints/2026/10/12/valid.jpg",
        )
        db.add_all([c_null, c_valid])
        db.commit()

        # to_response check
        resp_null = to_response(c_null, db)
        resp_valid = to_response(c_valid, db)
        self.assertIsNone(resp_null["image_url"])
        self.assertEqual(resp_valid["image_url"], "/complaints/CFX-VALID/image")
        self.assertNotIn("storage/v1/object/public", str(resp_valid["image_url"]))

        # review_router._build_image_url check
        url_null = _build_image_url(c_null.image_storage_path, c_null.id)
        url_valid = _build_image_url(c_valid.image_storage_path, c_valid.id)
        self.assertIsNone(url_null)
        self.assertEqual(url_valid, "/complaints/CFX-VALID/image")
        self.assertNotIn("storage/v1/object/public", str(url_valid))
        db.close()

    def test_10_supabase_upload_failure_aborts_when_configured(self):
        """Verifies that when Supabase Storage is configured, a remote upload failure raises RuntimeError and never silently falls back to local disk."""
        main.SUPABASE_URL = "https://mock.supabase.co"
        main.SUPABASE_SERVICE_ROLE_KEY = "sb_secret_mock_key_only"
        main.SUPABASE_STORAGE_BUCKET = "complaint-images"

        mock_resp = unittest.mock.MagicMock()
        mock_resp.ok = False
        mock_resp.status_code = 400
        mock_resp.text = '{"statusCode":"404","error":"Bucket not found","message":"Bucket not found"}'
        mock_resp.raise_for_status.side_effect = main.requests.HTTPError("400 Client Error: Bucket not found")

        with patch("main.requests.post", return_value=mock_resp):
            with self.assertRaises(RuntimeError) as ctx:
                store_complaint_image(self.sample_jpeg_bytes, "remote_fail.jpg", "image/jpeg")
            self.assertIn("Failed to persist citizen visual evidence to Supabase Storage", str(ctx.exception))
            self.assertIn("Bucket not found", str(ctx.exception))

    def test_11_production_env_requires_supabase_configuration(self):
        """Verifies that in production (APP_ENV != development), missing Supabase credentials fail closed instead of writing only to ephemeral disk."""
        main.APP_ENV = "production"
        main.SUPABASE_URL = ""
        main.SUPABASE_SERVICE_ROLE_KEY = ""

        with self.assertRaises(RuntimeError) as ctx:
            store_complaint_image(self.sample_jpeg_bytes, "prod_unconfigured.jpg", "image/jpeg")
        self.assertIn("required in production", str(ctx.exception))

    def test_12_fetch_supabase_storage_distinguishes_404_from_503(self):
        """Verifies missing remote object returns 404 while temporary network/storage failures return 503."""
        main.SUPABASE_URL = "https://mock.supabase.co"
        main.SUPABASE_SERVICE_ROLE_KEY = "sb_secret_mock_key_only"
        main.SUPABASE_STORAGE_BUCKET = "complaint-images"

        db = self.TestingSessionLocal()
        complaint = ComplaintDB(
            id="CFX-TEST-ERR-05",
            category="Pothole",
            severity="Medium",
            status="Submitted",
            location="Test Road",
            latitude=30.29,
            longitude=78.10,
            road_damage_score=40,
            image_storage_path="complaints/2026/10/13/missing_or_timeout.jpg",
        )
        db.add(complaint)
        db.commit()
        db.close()

        # Case A: Supabase returns HTTP 400 with NoSuchKey / statusCode 404 -> endpoint returns HTTP 404
        mock_404_resp = unittest.mock.MagicMock()
        mock_404_resp.status_code = 400
        mock_404_resp.content = b'{"statusCode":"404","error":"not_found","message":"Object not found","code":"NoSuchKey"}'
        mock_404_resp.text = '{"statusCode":"404","error":"not_found","message":"Object not found","code":"NoSuchKey"}'
        with patch("main.requests.get", return_value=mock_404_resp):
            resp_404 = self.client.get("/complaints/CFX-TEST-ERR-05/image")
            self.assertEqual(resp_404.status_code, 404)
            self.assertIn("not found on server storage", resp_404.json()["detail"])

        # Case B: Network timeout talking to Supabase -> endpoint returns HTTP 503 (not false 404)
        with patch("main.requests.get", side_effect=main.requests.Timeout("Connection timed out")):
            resp_503 = self.client.get("/complaints/CFX-TEST-ERR-05/image")
            self.assertEqual(resp_503.status_code, 503)
            self.assertIn("Temporary storage service error", resp_503.json()["detail"])


if __name__ == "__main__":
    unittest.main()
