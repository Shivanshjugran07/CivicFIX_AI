"""
CivicFix AI — Phase C Isolated Benchmark Review Backend Test Suite.

Rigorously verifies:
1. Authentication and role-based access control (RBAC).
2. Safe case retrieval and pagination.
3. Path traversal guards on image serving.
4. All seven approved human review actions.
5. Strict validation of malformed bounding boxes and invalid payloads.
6. Thread-safe concurrent append-only JSONL logging.
7. Verification that ZERO database engine / Supabase calls occur.
8. Verification that model checkpoints and benchmark datasets remain 100% frozen.
"""

import os
import sys
import json
import time
import uuid
import hashlib
import unittest
import threading
import tempfile
import shutil
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from unittest.mock import patch, MagicMock

# Ensure backend directory is in sys.path
backend_dir = os.path.dirname(os.path.abspath(__file__))
if backend_dir not in sys.path:
    sys.path.insert(0, backend_dir)

from fastapi.testclient import TestClient
from jose import jwt

import main
from main import app
from routers.benchmark_review_router import (
    JWT_SECRET_KEY,
    JWT_ALGORITHM,
    PROPOSALS_DIR,
    MANIFEST_PATH,
    AUDIT_LOG_PATH,
    BenchmarkDecisionAction,
)


def create_mock_jwt(user_id: str = "rev_test_123", role: str = "municipality") -> str:
    payload = {
        "sub": user_id,
        "role": role,
        "exp": int(time.time()) + 3600,
    }
    return jwt.encode(payload, JWT_SECRET_KEY, algorithm=JWT_ALGORITHM)


class TestBenchmarkReviewBackend(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.client = TestClient(app)
        cls.reviewer_token = create_mock_jwt("rev_mun_001", "municipality")
        cls.admin_token = create_mock_jwt("adm_001", "admin")
        cls.citizen_token = create_mock_jwt("cit_001", "citizen")

        # Strictly isolate test audit logging to protect real audit_changelog.jsonl
        cls.temp_dir = tempfile.mkdtemp(prefix="civicfix_test_audit_")
        cls.temp_audit_log = Path(cls.temp_dir) / "audit_changelog.jsonl"

        from routers import benchmark_review_router
        cls.patch_audit = patch.object(benchmark_review_router, "AUDIT_LOG_PATH", cls.temp_audit_log)
        cls.patch_proposals = patch.object(benchmark_review_router, "PROPOSALS_DIR", Path(cls.temp_dir))
        cls.patch_audit.start()
        cls.patch_proposals.start()

    @classmethod
    def tearDownClass(cls):
        cls.patch_audit.stop()
        cls.patch_proposals.stop()
        shutil.rmtree(cls.temp_dir, ignore_errors=True)

    def test_01_authentication_and_rbac(self):
        """Verify strict server-side RBAC on benchmark review endpoints."""
        # 1. No token -> 401
        res = self.client.get("/benchmark-review/cases")
        self.assertEqual(res.status_code, 401)
        self.assertIn("Authentication credentials required", res.json()["detail"])

        # 2. Invalid / corrupt token -> 401
        res = self.client.get(
            "/benchmark-review/cases",
            headers={"Authorization": "Bearer invalid.garbage.token"},
        )
        self.assertEqual(res.status_code, 401)

        # 3. Citizen token -> 403 Forbidden
        res = self.client.get(
            "/benchmark-review/cases",
            headers={"Authorization": f"Bearer {self.citizen_token}"},
        )
        self.assertEqual(res.status_code, 403)
        self.assertIn("Access denied", res.json()["detail"])

        # 4. Reviewer / Municipality token -> 200 OK
        res = self.client.get(
            "/benchmark-review/cases",
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res.status_code, 200)

        # 5. Admin token -> 200 OK
        res = self.client.get(
            "/benchmark-review/cases",
            headers={"Authorization": f"Bearer {self.admin_token}"},
        )
        self.assertEqual(res.status_code, 200)

    def test_02_case_retrieval_and_filtering(self):
        """Verify reading the 83-case manifest, pagination, and query filters."""
        headers = {"Authorization": f"Bearer {self.reviewer_token}"}

        # 1. Full list default
        res = self.client.get("/benchmark-review/cases", headers=headers)
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertEqual(data["total"], 83)
        self.assertEqual(len(data["cases"]), 50)  # default limit=50

        # 2. Pagination
        res_page2 = self.client.get("/benchmark-review/cases?limit=50&offset=50", headers=headers)
        self.assertEqual(res_page2.status_code, 200)
        data_p2 = res_page2.json()
        self.assertEqual(data_p2["total"], 83)
        self.assertEqual(len(data_p2["cases"]), 33)

        # 3. Filter by priority
        res_p1 = self.client.get("/benchmark-review/cases?priority=1", headers=headers)
        self.assertEqual(res_p1.status_code, 200)
        data_p1 = res_p1.json()
        self.assertTrue(all(c["priority"] == 1 for c in data_p1["cases"]))
        self.assertEqual(data_p1["total"], 43)

        res_p2 = self.client.get("/benchmark-review/cases?priority=2", headers=headers)
        self.assertEqual(res_p2.status_code, 200)
        self.assertEqual(res_p2.json()["total"], 6)

        res_p3 = self.client.get("/benchmark-review/cases?priority=3", headers=headers)
        self.assertEqual(res_p3.status_code, 200)
        self.assertEqual(res_p3.json()["total"], 34)

        # 4. Filter by category
        res_pot = self.client.get("/benchmark-review/cases?category=pothole", headers=headers)
        self.assertEqual(res_pot.status_code, 200)
        self.assertGreater(res_pot.json()["total"], 0)

    def test_03_image_serving_and_traversal_guards(self):
        """Verify serving test images and rejecting path traversal or invalid cases."""
        headers = {"Authorization": f"Bearer {self.reviewer_token}"}

        # 1. Valid case_001 image
        res = self.client.get("/benchmark-review/cases/case_001/image", headers=headers)
        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.headers["content-type"], "image/jpeg")
        self.assertGreater(len(res.content), 1000)

        # 2. Invalid case ID -> 404
        res_inv = self.client.get("/benchmark-review/cases/case_999/image", headers=headers)
        self.assertEqual(res_inv.status_code, 404)

        # 3. Path traversal protection test
        from routers import benchmark_review_router
        with patch.object(
            benchmark_review_router,
            "get_manifest_data",
            return_value=(
                {},
                {"case_traversal": {"image_path": str(Path(backend_dir) / "main.py")}},
            ),
        ):
            res_sec = self.client.get("/benchmark-review/cases/case_traversal/image", headers=headers)
            self.assertEqual(res_sec.status_code, 403)
            self.assertIn("Access denied", res_sec.json()["detail"])

    def test_04_submit_all_seven_actions(self):
        """Verify all seven decision actions can be submitted and recorded."""
        headers = {"Authorization": f"Bearer {self.reviewer_token}"}
        actions = [
            ("case_001", BenchmarkDecisionAction.CONFIRM, {}),
            ("case_002", BenchmarkDecisionAction.ADD_ANNOTATION, {
                "corrected_class_id": 0,
                "proposed_bboxes": [[0.3663, 0.4586, 0.4660, 0.5020]],
                "notes": "Verified genuine unannotated pothole.",
            }),
            ("case_044", BenchmarkDecisionAction.CORRECT_CATEGORY, {
                "corrected_class_id": 4,
                "notes": "Corrected category from garbage to water leak.",
            }),
            ("case_045", BenchmarkDecisionAction.CORRECT_BOX, {
                "proposed_bboxes": [[0.51, 0.59, 0.76, 0.72]],
                "notes": "Adjusted bounds to cover full depression.",
            }),
            ("case_046", BenchmarkDecisionAction.CONFIRM_DUAL_DEFECT, {
                "notes": "Both alligator cracking and pothole crater exist.",
            }),
            ("case_003", BenchmarkDecisionAction.REJECT_PREDICTION, {
                "notes": "Benign expansion joint line; false alarm.",
            }),
            ("case_004", BenchmarkDecisionAction.UNCERTAIN, {
                "notes": "Insufficient resolution; requires on-site survey.",
            }),
        ]

        for case_id, action, extra in actions:
            payload = {
                "case_id": case_id,
                "action": action.value,
                **extra,
            }
            res = self.client.post("/benchmark-review/submit", json=payload, headers=headers)
            self.assertEqual(res.status_code, 200, f"Action {action} failed: {res.text}")
            data = res.json()
            self.assertEqual(data["status"], "success")
            self.assertEqual(data["audit_record"]["case_id"], case_id)
            self.assertEqual(data["audit_record"]["action"], action.value)

    def test_05_malformed_submissions_rejected(self):
        """Verify strict validation and rejection of malformed payloads."""
        headers = {"Authorization": f"Bearer {self.reviewer_token}"}

        # 1. Non-existent case ID -> 404
        res = self.client.post(
            "/benchmark-review/submit",
            json={"case_id": "case_non_existent", "action": "CONFIRM"},
            headers=headers,
        )
        self.assertEqual(res.status_code, 404)

        # 2. Invalid action name -> 422
        res = self.client.post(
            "/benchmark-review/submit",
            json={"case_id": "case_001", "action": "INVALID_ACTION"},
            headers=headers,
        )
        self.assertEqual(res.status_code, 422)

        # 3. Invalid bounding box coordinate (> 1.0) -> 422
        res = self.client.post(
            "/benchmark-review/submit",
            json={
                "case_id": "case_001",
                "action": "ADD_ANNOTATION",
                "proposed_bboxes": [[0.1, 0.1, 1.5, 0.9]],
            },
            headers=headers,
        )
        self.assertEqual(res.status_code, 422)

        # 4. Inverted box coordinate (x1 >= x2) -> 422
        res = self.client.post(
            "/benchmark-review/submit",
            json={
                "case_id": "case_001",
                "action": "ADD_ANNOTATION",
                "proposed_bboxes": [[0.8, 0.1, 0.2, 0.9]],
            },
            headers=headers,
        )
        self.assertEqual(res.status_code, 422)

        # 5. Invalid corrected_class_id (> 6) -> 422
        res = self.client.post(
            "/benchmark-review/submit",
            json={
                "case_id": "case_001",
                "action": "CORRECT_CATEGORY",
                "corrected_class_id": 99,
            },
            headers=headers,
        )
        self.assertEqual(res.status_code, 422)

    def test_06_concurrent_submissions(self):
        """Verify thread-safe concurrent append operations to audit_changelog.jsonl."""
        headers = {"Authorization": f"Bearer {self.reviewer_token}"}
        n_threads = 10

        def submit_case(idx):
            payload = {
                "case_id": "case_001",
                "action": "UNCERTAIN",
                "notes": f"Concurrent test submission #{idx}",
            }
            return self.client.post("/benchmark-review/submit", json=payload, headers=headers)

        with ThreadPoolExecutor(max_workers=5) as executor:
            futures = [executor.submit(submit_case, i) for i in range(n_threads)]
            results = [f.result() for f in futures]

        for res in results:
            self.assertEqual(res.status_code, 200)

        # Verify JSONL lines can all be parsed cleanly from isolated test audit log
        with open(self.temp_audit_log, "r", encoding="utf-8") as f:
            lines = [json.loads(line) for line in f if line.strip()]
        self.assertGreaterEqual(len(lines), n_threads)

    def test_07_zero_database_calls(self):
        """Prove that benchmark review endpoints make ZERO database calls."""
        headers = {"Authorization": f"Bearer {self.reviewer_token}"}

        # Mock the engine execute/connect to fail closed if called
        with patch.object(main.engine, "connect", side_effect=RuntimeError("DATABASE CALLED!")):
            with patch.object(main.SessionLocal, "__call__", side_effect=RuntimeError("SESSION CREATED!")):
                # 1. Listing cases -> must not touch DB
                res1 = self.client.get("/benchmark-review/cases", headers=headers)
                self.assertEqual(res1.status_code, 200)

                # 2. Fetching image -> must not touch DB
                res2 = self.client.get("/benchmark-review/cases/case_001/image", headers=headers)
                self.assertEqual(res2.status_code, 200)

                # 3. Submitting review decision -> must not touch DB
                res3 = self.client.post(
                    "/benchmark-review/submit",
                    json={"case_id": "case_001", "action": "CONFIRM", "notes": "Zero DB verification"},
                    headers=headers,
                )
                self.assertEqual(res3.status_code, 200)

    def test_08_benchmark_files_and_models_untouched(self):
        """Verify that model checkpoints and original benchmark files remain 100% frozen."""
        project_root = Path(backend_dir).resolve().parent
        expected_hashes = {
            "Candidate 1": (str(Path(backend_dir) / "civicfix_phase6_yolov8n_candidate1_best.pt"), "b45bcab46ef610a951d0fa1734cf90df"),
            "Baseline": (str(Path(backend_dir) / "best.pt"), "6453b5c04fbadbb6938fd78b99a8f1b9"),
            "Candidate 2": (str(project_root / "civicfix_candidate2_yolov8n_best.pt"), "4140745c26a67ebd9dcf4f607c4a13f3"),
        }
        for name, (path, exp_md5) in expected_hashes.items():
            h = hashlib.md5()
            with open(path, "rb") as f:
                while chunk := f.read(65536):
                    h.update(chunk)
            actual_md5 = h.hexdigest()
            self.assertEqual(actual_md5.lower(), exp_md5.lower(), f"{name} hash mismatch!")

        # Verify benchmark image count remains exactly 447
        test_dir = project_root / "datasets" / "phase6_clean7" / "images" / "test"
        self.assertEqual(len(list(test_dir.glob("*.jpg"))), 447)

    def test_09_manifest_schema_and_integrity(self):
        """Verify the integrity, unique case IDs, and schema fields of the 83-case manifest."""
        from routers.benchmark_review_router import get_manifest_data
        manifest, index = get_manifest_data()
        cases = manifest.get("cases", [])
        self.assertEqual(len(cases), 83)
        self.assertEqual(len(index), 83)
        case_ids = [c["case_id"] for c in cases]
        self.assertEqual(len(set(case_ids)), 83)
        for c in cases:
            self.assertTrue(c["case_id"].startswith("case_"))
            self.assertIn("priority", c)
            self.assertIn("image_filename", c)
            self.assertIn("recommended_action", c)
            self.assertIn(c["priority"], (1, 2, 3))

    def test_10_empty_queue_and_action_filters(self):
        """Verify empty queue handling and action filters."""
        headers = {"Authorization": f"Bearer {self.reviewer_token}"}
        # Action filter
        res_act = self.client.get("/benchmark-review/cases?action=ADD_ANNOTATION", headers=headers)
        self.assertEqual(res_act.status_code, 200)
        self.assertEqual(res_act.json()["total"], 31)
        self.assertTrue(all(c["recommended_action"] == "ADD_ANNOTATION" for c in res_act.json()["cases"]))

        # Non-matching filter returns empty queue safely
        res_empty = self.client.get("/benchmark-review/cases?category=non_existent_category", headers=headers)
        self.assertEqual(res_empty.status_code, 200)
        self.assertEqual(res_empty.json()["total"], 0)
        self.assertEqual(len(res_empty.json()["cases"]), 0)

    def test_11_expired_token_handling(self):
        """Verify rejection of expired tokens with HTTP 401."""
        expired_payload = {
            "sub": "rev_expired_01",
            "role": "reviewer",
            "exp": int(time.time()) - 3600,
        }
        expired_token = jwt.encode(expired_payload, JWT_SECRET_KEY, algorithm=JWT_ALGORITHM)
        res = self.client.get(
            "/benchmark-review/cases",
            headers={"Authorization": f"Bearer {expired_token}"},
        )
        self.assertEqual(res.status_code, 401)
        self.assertIn("Could not validate credentials", res.json()["detail"])


if __name__ == "__main__":
    unittest.main()

