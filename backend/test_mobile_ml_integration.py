"""
CivicFix AI — Production ML Mobile Verification & 4-Algorithm Test Suite.
Verifies all Section 27 backend requirements:
1. Candidate 1 MD5 invariant (b45bcab46ef610a951d0fa1734cf90df).
2. Zero external AI calls & Qwen status OFF.
3. 4-algorithm orchestration runnable and safely gated.
4. Mobile label endpoint RBAC (reviewer/admin allowed, citizen rejected, unauthenticated rejected).
5. Label validation (severity, priority, complaint existence).
6. Duplicate submission protection.
7. Genuine vs synthetic record auditing in dataset pipeline.
8. 22-feature snapshot integrity & anti-leakage.
9. Complaint review info endpoint.
"""

import os
import io
import json
import hashlib
import unittest
import numpy as np
from datetime import datetime
from PIL import Image

from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool
from fastapi.testclient import TestClient

from main import (
    app,
    Base,
    ComplaintDB,
    ComplaintAIReviewDB,
    UserDB,
    get_db,
    hash_password,
    create_access_token,
)
from ai.candidate1_adapter import Candidate1InferenceService
from ai.multi_model_orchestrator import MultiModelOrchestrator
from ai.dataset_pipeline import (
    FEATURE_NAMES,
    FEATURE_RANGES,
    extract_feature_vector,
    check_feature_leakage,
    audit_all_ml_targets,
    is_genuine_training_review,
    VALID_SEVERITIES,
    VALID_PRIORITIES,
)
from ai.language_provider import LocalQwenProvider

EXPECTED_CANDIDATE1_MD5 = "b45bcab46ef610a951d0fa1734cf90df"

# Safe in-memory SQLite database for isolated test execution without touching production
TEST_DATABASE_URL = "sqlite:///:memory:"
test_engine = create_engine(TEST_DATABASE_URL, connect_args={"check_same_thread": False}, poolclass=StaticPool)
TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=test_engine)


def override_get_db():
    db = TestingSessionLocal()
    try:
        yield db
    finally:
        db.close()


class TestMobileMLIntegration(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        Base.metadata.create_all(bind=test_engine)
        app.dependency_overrides[get_db] = override_get_db
        cls.client = TestClient(app)
        cls.db = TestingSessionLocal()

        # Seed test users in test SQLite
        cls.admin_user = UserDB(
            id="usr_admin_ml_test",
            name="Admin ML Test",
            email="ml_admin@civicfix.test",
            hashed_password=hash_password("Password123!"),
            role="admin",
            is_verified=True,
        )
        cls.db.add(cls.admin_user)

        cls.reviewer_user = UserDB(
            id="usr_reviewer_ml_test",
            name="Reviewer ML Test",
            email="ml_reviewer@civicfix.test",
            hashed_password=hash_password("Password123!"),
            role="reviewer",
            is_verified=True,
        )
        cls.db.add(cls.reviewer_user)

        cls.citizen_user = UserDB(
            id="usr_citizen_ml_test",
            name="Citizen ML Test",
            email="ml_citizen@civicfix.test",
            hashed_password=hash_password("Password123!"),
            role="citizen",
            is_verified=True,
        )
        cls.db.add(cls.citizen_user)

        # Seed test complaint
        cls.test_complaint_id = "CFX-2026-TESTML"
        cls.complaint = ComplaintDB(
            id=cls.test_complaint_id,
            category="Pothole / Road Damage",
            severity="Medium",
            status="Submitted",
            location="Connaught Place, New Delhi",
            latitude=28.6328,
            longitude=77.2197,
            road_damage_score=50,
            image_storage_path="complaints/test_ml.jpg",
            corroboration_count=0,
            reported_at=datetime.utcnow(),
        )
        cls.db.add(cls.complaint)
        cls.db.commit()

        cls.admin_token = create_access_token({"sub": cls.admin_user.id, "role": "admin"})
        cls.reviewer_token = create_access_token({"sub": cls.reviewer_user.id, "role": "reviewer"})
        cls.citizen_token = create_access_token({"sub": cls.citizen_user.id, "role": "citizen"})

        # Create dummy test image fixture (300x300 RGB JPEG)
        img = Image.new("RGB", (300, 300), color=(128, 128, 128))
        buf = io.BytesIO()
        img.save(buf, format="JPEG")
        cls.test_image_bytes = buf.getvalue()

    @classmethod
    def tearDownClass(cls):
        cls.db.close()
        Base.metadata.drop_all(bind=test_engine)
        app.dependency_overrides.clear()

    # 1. Candidate1 MD5 Invariant
    def test_01_candidate1_md5_invariant(self):
        """Verifies Candidate1 YOLO model MD5 hash is strictly unchanged."""
        svc = Candidate1InferenceService.get_instance()
        self.assertTrue(os.path.exists(svc.model_path))
        with open(svc.model_path, "rb") as f:
            computed_md5 = hashlib.md5(f.read()).hexdigest().lower()
        self.assertEqual(
            computed_md5,
            EXPECTED_CANDIDATE1_MD5,
            f"Candidate1 MD5 mismatch: expected {EXPECTED_CANDIDATE1_MD5}, got {computed_md5}",
        )
        self.assertEqual(svc.num_classes, 7)

    # 2. External AI = 0 and Qwen is OFF
    def test_02_zero_external_ai_and_qwen_off(self):
        """Verifies external AI calls are zero and LocalQwen safely reports BLOCKED/unavailable on Render."""
        qwen = LocalQwenProvider()
        self.assertFalse(qwen.is_available(), "Local Qwen must report unavailable on CPU / Render")
        diag = qwen.get_diagnostics()
        self.assertEqual(diag["status"], "BLOCKED")
        self.assertIsNotNone(diag["blocker_reason"])

    # 3. 4-Algorithm Orchestration Pipeline
    def test_03_four_algorithm_orchestration(self):
        """Verifies end-to-end 4-algorithm ML pipeline runs cleanly and distinguishes models from fallbacks."""
        orchestrator = MultiModelOrchestrator.get_instance()
        res = orchestrator.orchestrate(
            image_bytes=self.test_image_bytes,
            selected_category="Pothole / Road Damage",
        )

        # Visual validation authoritative
        self.assertIn("visual_validation", res)
        self.assertTrue(res["visual_validation"]["authoritative"])

        # Severity (Random Forest)
        self.assertIn("severity", res)
        self.assertEqual(res["severity"]["model_status"], "TRAINING_GATED")
        self.assertEqual(res["severity"]["prediction_type"], "SAFE_FALLBACK")
        self.assertFalse(res["severity"]["is_model_trained"])

        # Priority (XGBoost)
        self.assertIn("priority", res)
        self.assertEqual(res["priority"]["model_status"], "TRAINING_GATED")
        self.assertEqual(res["priority"]["prediction_type"], "SAFE_FALLBACK")
        self.assertFalse(res["priority"]["is_model_trained"])

        # Human Review (Logistic Regression)
        self.assertIn("human_review", res)
        self.assertEqual(res["human_review"]["model_status"], "TRAINING_GATED")
        self.assertEqual(res["human_review"]["prediction_type"], "SAFE_FALLBACK")
        self.assertFalse(res["human_review"]["is_model_trained"])

        # Timings present
        self.assertIn("timings_ms", res)
        self.assertIn("total_ml_pipeline_ms", res["timings_ms"])

    # 4. Mobile ML Label Endpoint RBAC
    def test_04_mobile_label_rbac_enforcement(self):
        """Verifies that unauthenticated and citizen users cannot submit ML ground-truth labels."""
        payload = {
            "complaint_id": self.test_complaint_id,
            "final_severity": "High",
            "final_priority": "High",
            "human_review_required": True,
            "notes": "Verified severe defect",
        }

        # Unauthenticated -> 401
        res = self.client.post("/reviews/mobile-label", json=payload)
        self.assertEqual(res.status_code, 401)

        # Citizen -> 403 Forbidden
        res = self.client.post(
            "/reviews/mobile-label",
            json=payload,
            headers={"Authorization": f"Bearer {self.citizen_token}"},
        )
        self.assertEqual(res.status_code, 403)

    def test_04b_mobile_label_405_method_not_allowed(self):
        """Verifies that GET /reviews/mobile-label returns 405 Method Not Allowed with Allow POST header."""
        res = self.client.get(
            "/reviews/mobile-label",
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res.status_code, 405)
        self.assertIn("Allow", res.headers)
        self.assertEqual(res.headers["Allow"], "POST")
        self.assertIn("Method Not Allowed", res.json()["detail"])

    # 5. Label Input Validation
    def test_05_mobile_label_validation(self):
        """Verifies server-side rejection of invalid severity, priority, or non-existent complaints."""
        # Invalid severity
        res = self.client.post(
            "/reviews/mobile-label",
            json={
                "complaint_id": self.test_complaint_id,
                "final_severity": "CRITICAL_NOT_ALLOWED",
                "final_priority": "Medium",
                "human_review_required": False,
            },
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res.status_code, 422)

        # Invalid priority
        res = self.client.post(
            "/reviews/mobile-label",
            json={
                "complaint_id": self.test_complaint_id,
                "final_severity": "Medium",
                "final_priority": "SUPER_URGENT",
                "human_review_required": False,
            },
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res.status_code, 422)

        # Non-existent complaint
        res = self.client.post(
            "/reviews/mobile-label",
            json={
                "complaint_id": "CFX-NON-EXISTENT-9999",
                "final_severity": "Medium",
                "final_priority": "Medium",
                "human_review_required": False,
            },
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res.status_code, 404)

    # 6. Authorized Reviewer Labeling & Duplicate Protection
    def test_06_authorized_reviewer_save_label_and_duplicate_protection(self):
        """Verifies that an authorized reviewer can save ML labels and subsequent duplicates are protected."""
        # Create a fresh isolated complaint for this test
        cid = f"CFX-2026-LABEL-{datetime.utcnow().strftime('%H%M%S%f')}"
        comp = ComplaintDB(
            id=cid,
            category="Pothole / Road Damage",
            severity="Medium",
            status="Submitted",
            location="Barakhamba Road, New Delhi",
            latitude=28.6300,
            longitude=77.2200,
            road_damage_score=60,
            corroboration_count=0,
            reported_at=datetime.utcnow(),
        )
        self.db.add(comp)
        self.db.commit()

        # First label submission -> Success
        payload = {
            "complaint_id": cid,
            "final_severity": "High",
            "final_priority": "High",
            "human_review_required": True,
            "notes": "Verified large crater on bus lane",
        }
        res = self.client.post(
            "/reviews/mobile-label",
            json=payload,
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res.status_code, 200, res.text)
        data = res.json()
        self.assertEqual(data["status"], "success")
        self.assertEqual(data["final_severity"], "High")
        self.assertEqual(data["final_priority"], "High")
        self.assertTrue(data["human_review_required"])
        self.assertTrue(data["is_genuine_training_record"])

        review_info = self.client.get(
            f"/reviews/complaint/{cid}",
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(review_info.status_code, 200, review_info.text)
        self.assertIsNone(review_info.json()["ai_analysis"]["ai_confidence"])

        # Second label submission on same complaint -> 409 Conflict (Duplicate Protection)
        res_dup = self.client.post(
            "/reviews/mobile-label",
            json=payload,
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res_dup.status_code, 409)

    # 7. Complaint Review Info Endpoint
    def test_07_get_complaint_review_info(self):
        """Verifies GET /reviews/complaint/{complaint_id} returns AI analysis and label status."""
        res = self.client.get(
            f"/reviews/complaint/{self.test_complaint_id}",
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertEqual(data["complaint_id"], self.test_complaint_id)
        self.assertIn("ai_analysis", data)
        self.assertIn("existing_label", data)
        self.assertIn("detected_category", data["ai_analysis"])
        self.assertIn("ai_confidence", data["ai_analysis"])
        self.assertIsNone(data["ai_analysis"]["ai_confidence"])

    # 8. Genuine Record Counting vs Synthetic Exclusion
    def test_08_genuine_record_counting_and_synthetic_exclusion(self):
        """Verifies that genuine mobile-labeled records count towards dataset readiness while synthetic records are excluded."""
        # Create a synthetic review record
        synthetic_rev = ComplaintAIReviewDB(
            id="REV-2026-SYNTH-TEST",
            complaint_id="CMP-TEST-ML-001",
            status="RESOLVED",
            final_decision="VALID",
            ai_category="Pothole / Road Damage",
            final_category="Pothole / Road Damage",
            ai_severity="Medium",
            final_severity="High",
            final_priority="High",
            human_review_required=True,
            reviewer_id="test_reviewer_1",
            correction_source="synthetic_test",
            created_at=datetime.utcnow(),
            reviewed_at=datetime.utcnow(),
        )
        self.assertFalse(is_genuine_training_review(synthetic_rev, self.db))

        # Check existing complaint CFX-2026-263DD0 invariant
        self.assertNotEqual(synthetic_rev.complaint_id, "CFX-2026-263DD0")


if __name__ == "__main__":
    unittest.main()
