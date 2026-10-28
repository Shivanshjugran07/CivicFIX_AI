import unittest
import time
import threading
from fastapi.testclient import TestClient
from fastapi import HTTPException
from main import (
    app,
    get_cached_department_map,
    get_cached_officer_map,
    invalidate_static_metadata_cache,
    get_idempotent_response,
    set_idempotent_response,
    compute_complaint_payload_fingerprint,
    _IDEMPOTENCY_CACHE,
    SessionLocal,
    yolo_model,
)

class Phase2BackendOptimizationsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.client = TestClient(app)

    def test_01_health_endpoint_response_and_contract(self):
        """GET /health must respond with 200 and expected status contract."""
        resp = self.client.get("/health")
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertEqual(data.get("status"), "ok")
        self.assertEqual(data.get("database"), "connected")

    def test_02_stats_endpoint_group_by_contract(self):
        """GET /stats must return expected integer counts via database GROUP BY."""
        resp = self.client.get("/stats")
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertIn("total", data)
        self.assertIn("in_progress", data)
        self.assertIn("resolved", data)
        self.assertIn("pending", data)
        self.assertIsInstance(data["total"], int)
        self.assertIsInstance(data["in_progress"], int)
        self.assertIsInstance(data["resolved"], int)
        self.assertIsInstance(data["pending"], int)
        self.assertGreaterEqual(data["total"], 0)
        self.assertGreaterEqual(data["in_progress"], 0)
        self.assertGreaterEqual(data["resolved"], 0)
        self.assertGreaterEqual(data["pending"], 0)

    def test_03_static_metadata_caching_and_invalidation(self):
        """Static department/officer lookups are cached with TTL and invalidated on changes."""
        db = SessionLocal()
        try:
            invalidate_static_metadata_cache()
            dept_map1 = get_cached_department_map(db)
            off_map1 = get_cached_officer_map(db)
            self.assertIsInstance(dept_map1, dict)
            self.assertIsInstance(off_map1, dict)

            t0 = time.perf_counter()
            dept_map2 = get_cached_department_map(db)
            off_map2 = get_cached_officer_map(db)
            t_elapsed_ms = (time.perf_counter() - t0) * 1000
            self.assertLess(t_elapsed_ms, 5.0, "Cached lookup should take less than 5ms")
            self.assertEqual(dept_map1, dept_map2)
            self.assertEqual(off_map1, off_map2)

            invalidate_static_metadata_cache()
        finally:
            db.close()

    def test_04_idempotency_cache_operations(self):
        """Idempotency cache stores, re-serves, and respects TTL expiration."""
        test_key = "user_test_999:idem_key_abc_123"
        test_payload = {"duplicate": False, "message": "Complaint created.", "complaint": {"id": "CFX-TEST-001"}}

        self.assertIsNone(get_idempotent_response(test_key))
        set_idempotent_response(test_key, test_payload, ttl_seconds=60.0)

        cached = get_idempotent_response(test_key)
        self.assertIsNotNone(cached)
        self.assertEqual(cached["complaint"]["id"], "CFX-TEST-001")

        set_idempotent_response("expired_key", test_payload, ttl_seconds=-1.0)
        self.assertIsNone(get_idempotent_response("expired_key"))

    def test_05_lazy_yolo_model_preserves_classes_and_weights(self):
        """Lazy YOLO model loads only when accessed and provides class mappings."""
        self.assertIsNotNone(yolo_model)
        names = yolo_model.names
        self.assertIsInstance(names, dict)
        self.assertGreater(len(names), 0)

    def test_06_idempotency_same_user_same_key_same_payload(self):
        """Same user + same idempotency key + same payload returns original response without duplicates."""
        user_id = "usr_idem_001"
        token = "token_same_payload_xyz"
        key = f"{user_id}:{token}"
        fp = compute_complaint_payload_fingerprint(
            category="pothole",
            latitude=12.9716,
            longitude=77.5946,
            image_bytes=b"sample_image_bytes_1",
            severity="High",
            location="MG Road",
        )
        original_response = {
            "duplicate": False,
            "message": "Complaint created.",
            "complaint": {"id": "CFX-IDEM-001", "category": "pothole"},
        }

        # Store idempotent entry
        set_idempotent_response(key, original_response, fingerprint=fp, ttl_seconds=300.0)

        # Retry with identical payload
        cached = get_idempotent_response(key, incoming_fingerprint=fp)
        self.assertIsNotNone(cached)
        self.assertEqual(cached["complaint"]["id"], "CFX-IDEM-001")
        self.assertEqual(cached["duplicate"], False)

    def test_07_idempotency_same_user_same_key_different_payload_raises_409(self):
        """Same user + same idempotency key + different payload raises HTTP 409 Conflict."""
        user_id = "usr_idem_002"
        token = "token_conflict_abc"
        key = f"{user_id}:{token}"

        fp_pothole = compute_complaint_payload_fingerprint(
            category="pothole",
            latitude=12.9716,
            longitude=77.5946,
            image_bytes=b"pothole_photo_bytes",
            severity="High",
            location="MG Road",
        )
        fp_garbage = compute_complaint_payload_fingerprint(
            category="garbage",
            latitude=13.0827,
            longitude=80.2707,
            image_bytes=b"garbage_photo_bytes",
            severity="Low",
            location="Central Ave",
        )

        resp_pothole = {
            "duplicate": False,
            "message": "Complaint created.",
            "complaint": {"id": "CFX-IDEM-POTHOLE"},
        }
        set_idempotent_response(key, resp_pothole, fingerprint=fp_pothole, ttl_seconds=300.0)

        # Mismatched payload should trigger HTTP 409 Conflict
        with self.assertRaises(HTTPException) as ctx:
            get_idempotent_response(key, incoming_fingerprint=fp_garbage)
        self.assertEqual(ctx.exception.status_code, 409)
        self.assertIn("conflicting request payload", ctx.exception.detail)

    def test_08_idempotency_different_users_isolated(self):
        """Different users cannot access each other's idempotency results."""
        token = "shared_token_value_777"
        user_a_key = f"usr_a:{token}"
        user_b_key = f"usr_b:{token}"

        fp = compute_complaint_payload_fingerprint(
            category="street_light",
            latitude=12.9000,
            longitude=77.6000,
            image_bytes=b"dark_street",
        )
        resp_a = {
            "duplicate": False,
            "complaint": {"id": "CFX-USER-A-001"},
        }
        set_idempotent_response(user_a_key, resp_a, fingerprint=fp, ttl_seconds=300.0)

        # User B queries with same token -> gets None
        cached_b = get_idempotent_response(user_b_key, incoming_fingerprint=fp)
        self.assertIsNone(cached_b)

    def test_09_idempotency_concurrent_requests_thread_safe(self):
        """Concurrent identical requests are thread-safe and return identical response."""
        key = "user_concurrent:token_888"
        fp = compute_complaint_payload_fingerprint("pothole", 12.5, 77.5, b"img")
        expected_resp = {"duplicate": False, "complaint": {"id": "CFX-CONCURRENT"}}
        set_idempotent_response(key, expected_resp, fingerprint=fp, ttl_seconds=300.0)

        results = []
        errors = []

        def worker():
            try:
                res = get_idempotent_response(key, incoming_fingerprint=fp)
                results.append(res)
            except Exception as e:
                errors.append(e)

        threads = [threading.Thread(target=worker) for _ in range(10)]
        for t in threads:
            t.start()
        for t in threads:
            t.join()

        self.assertEqual(len(errors), 0)
        self.assertEqual(len(results), 10)
        for r in results:
            self.assertEqual(r["complaint"]["id"], "CFX-CONCURRENT")

if __name__ == "__main__":
    unittest.main()
