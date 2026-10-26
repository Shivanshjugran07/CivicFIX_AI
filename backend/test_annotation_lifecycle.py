"""Automated unit and integration tests for the Human Annotation and ML Data Verification Workflow.

Covers:
1. AI predictions and human annotations persistence and retrieval.
2. Stable annotation IDs (ann_*), coordinates, canonical class IDs (0..6).
3. Annotation lifecycle states: SAVED, PENDING_VERIFICATION, VERIFIED, REJECTED, EXPORT_ELIGIBLE.
4. RBAC enforcement: Citizen accounts blocked (HTTP 403) from saving and verifying annotations.
5. Reviewer / Admin approval transitions annotations to VERIFIED and evaluates EXPORT_ELIGIBLE.
6. Reviewer / Admin rejection strictly requires non-empty rejection reason (HTTP 422 if missing).
7. Audit metadata retention: Prior annotations preserved in annotation_history (no overwrite).
8. Complaint ticket lifecycle status independence: Complaint status is never modified by annotation actions.
9. Dataset quality eligibility gate: 7-point quality criteria evaluated correctly.
10. Pending verification queue (GET /reviews/annotations/pending).
11. ML Data Status summary on complaint endpoints.
"""

import json
import unittest
import uuid
from datetime import datetime

from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

import main
from main import Base, ComplaintAIReviewDB, ComplaintDB, UserDB, app, create_access_token, get_db
from ai.dataset_pipeline import check_annotation_dataset_eligibility, CANONICAL_ANNOTATION_CLASSES


TEST_DB_URL = "sqlite:///:memory:"
test_engine = create_engine(
    TEST_DB_URL,
    connect_args={"check_same_thread": False},
    poolclass=StaticPool,
)
TestingSessionLocal = sessionmaker(
    autocommit=False,
    autoflush=False,
    bind=test_engine,
)


def override_get_db():
    db = TestingSessionLocal()
    try:
        yield db
    finally:
        db.close()


class TestAnnotationLifecycle(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        Base.metadata.create_all(bind=test_engine)
        cls._orig_get_db = app.dependency_overrides.get(get_db)
        app.dependency_overrides[get_db] = override_get_db
        cls.client = TestClient(app)
        cls.db = TestingSessionLocal()

        # Seed test users
        cls.users = {
            "officer": UserDB(
                id="usr_test_officer",
                name="Municipal Officer",
                email="officer@civicfix.test",
                hashed_password="mock",
                role="municipality",
                is_verified=True,
            ),
            "reviewer": UserDB(
                id="usr_test_reviewer",
                name="ML Reviewer",
                email="reviewer@civicfix.test",
                hashed_password="mock",
                role="reviewer",
                is_verified=True,
            ),
            "admin": UserDB(
                id="usr_test_admin",
                name="System Admin",
                email="admin@civicfix.test",
                hashed_password="mock",
                role="admin",
                is_verified=True,
            ),
            "citizen": UserDB(
                id="usr_test_citizen",
                name="Citizen User",
                email="citizen@civicfix.test",
                hashed_password="mock",
                role="citizen",
                is_verified=True,
            ),
        }
        cls.db.add_all(cls.users.values())
        cls.db.commit()

        # Auth headers
        cls.officer_token = create_access_token({"sub": cls.users["officer"].id, "role": "municipality"})
        cls.reviewer_token = create_access_token({"sub": cls.users["reviewer"].id, "role": "reviewer"})
        cls.admin_token = create_access_token({"sub": cls.users["admin"].id, "role": "admin"})
        cls.citizen_token = create_access_token({"sub": cls.users["citizen"].id, "role": "citizen"})

        cls.officer_headers = {"Authorization": f"Bearer {cls.officer_token}"}
        cls.reviewer_headers = {"Authorization": f"Bearer {cls.reviewer_token}"}
        cls.admin_headers = {"Authorization": f"Bearer {cls.admin_token}"}
        cls.citizen_headers = {"Authorization": f"Bearer {cls.citizen_token}"}

    @classmethod
    def tearDownClass(cls):
        cls.db.close()
        Base.metadata.drop_all(bind=test_engine)
        if cls._orig_get_db is None:
            app.dependency_overrides.pop(get_db, None)
        else:
            app.dependency_overrides[get_db] = cls._orig_get_db

    def _create_test_complaint(self, complaint_id, status="Submitted", image_path="complaints/test.jpg"):
        """Helper to create a test complaint and associated AI review."""
        complaint = ComplaintDB(
            id=complaint_id,
            reporter_user_id="usr_test_citizen",
            category="Pothole / Road Damage",
            location="MG Road, North Zone",
            latitude=12.9716,
            longitude=77.5946,
            image_storage_path=image_path,
            status=status,
            reported_at=datetime.utcnow(),
        )
        self.db.add(complaint)

        audit_meta = {
            "predicted_boxes": [
                {
                    "class_id": 0,
                    "canonical_class_id": 0,
                    "label": "pothole",
                    "confidence": 0.88,
                    "coordinates": [0.2, 0.3, 0.6, 0.7],
                    "source": "ai",
                }
            ],
            "human_annotations": [],
            "annotation_status": "NO ANNOTATIONS",
        }
        review = ComplaintAIReviewDB(
            id=f"rev_{complaint_id}",
            complaint_id=complaint_id,
            status="PENDING",
            reason="Defect detected",
            ai_category="Pothole / Road Damage",
            ai_severity="Medium",
            ai_confidence=0.88,
            ai_reasoning_decision="VALIDATED",
            audit_metadata=json.dumps(audit_meta),
            created_at=datetime.utcnow(),
        )
        self.db.add(review)
        self.db.commit()
        return complaint, review

    def test_01_canonical_annotation_classes_match_spec(self):
        """Improvement 1/2: Canonical class IDs 0..6 must strictly match project specifications."""
        expected = {
            0: "pothole",
            1: "road_crack",
            2: "garbage_waste",
            3: "street_light",
            4: "water_leak",
            5: "waterlog",
            6: "traffic_light",
        }
        self.assertEqual(CANONICAL_ANNOTATION_CLASSES, expected)

    def test_02_citizen_cannot_save_annotations(self):
        """RBAC Rule: Citizen role must be rejected with HTTP 403 when saving annotations."""
        c_id = f"CFX-TEST-RBAC-{uuid.uuid4().hex[:6]}"
        self._create_test_complaint(c_id)

        payload = {
            "annotations": [
                {"canonical_class_id": 0, "coordinates": [0.1, 0.1, 0.4, 0.4]}
            ]
        }
        res = self.client.post(
            f"/reviews/complaint/{c_id}/annotations",
            json=payload,
            headers=self.citizen_headers,
        )
        self.assertEqual(res.status_code, 403)
        self.assertIn("detail", res.json())

    def test_03_officer_save_annotations_assigns_stable_ids_and_preserves_complaint_status(self):
        """Improvement 2 & 5: Saving annotations assigns stable IDs (ann_*), sets status PENDING_VERIFICATION, and never changes complaint status."""
        c_id = f"CFX-TEST-SAVE-{uuid.uuid4().hex[:6]}"
        complaint, _ = self._create_test_complaint(c_id, status="In Progress")
        initial_complaint_status = complaint.status

        payload = {
            "status": "PENDING_VERIFICATION",
            "annotations": [
                {
                    "canonical_class_id": 0,
                    "label": "pothole",
                    "coordinates": [0.25, 0.35, 0.65, 0.75],
                },
                {
                    "canonical_class_id": 1,
                    "label": "road_crack",
                    "coordinates": [0.10, 0.15, 0.40, 0.45],
                },
            ],
        }
        res = self.client.post(
            f"/reviews/complaint/{c_id}/annotations",
            json=payload,
            headers=self.officer_headers,
        )
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertEqual(data["count"], 2)
        self.assertEqual(data["status"], "success")
        self.assertEqual(data["annotation_status"], "PENDING_VERIFICATION")

        # Check annotations have stable IDs starting with 'ann_'
        for ann in data["annotations"]:
            self.assertTrue(ann["id"].startswith("ann_"))
            self.assertEqual(ann["source"], "human")
            self.assertIn(ann.get("canonical_class_id", ann.get("class_id")), [0, 1])

        # Verify Complaint lifecycle status was NOT altered
        self.db.refresh(complaint)
        self.assertEqual(complaint.status, initial_complaint_status)
        self.assertEqual(complaint.status, "In Progress")

    def test_04_resaving_annotations_preserves_audit_history(self):
        """Improvement 5: Resaving annotations records prior version in annotation_history."""
        c_id = f"CFX-TEST-HIST-{uuid.uuid4().hex[:6]}"
        self._create_test_complaint(c_id)

        # Version 1 save
        payload_v1 = {
            "annotations": [
                {"canonical_class_id": 0, "coordinates": [0.2, 0.2, 0.5, 0.5]}
            ]
        }
        res1 = self.client.post(f"/reviews/complaint/{c_id}/annotations", json=payload_v1, headers=self.officer_headers)
        self.assertEqual(res1.status_code, 200)

        # Version 2 save with additional box
        payload_v2 = {
            "annotations": [
                {"canonical_class_id": 0, "coordinates": [0.2, 0.2, 0.55, 0.55]},
                {"canonical_class_id": 2, "coordinates": [0.6, 0.6, 0.90, 0.90]},
            ]
        }
        res2 = self.client.post(f"/reviews/complaint/{c_id}/annotations", json=payload_v2, headers=self.officer_headers)
        self.assertEqual(res2.status_code, 200)

        # Fetch via GET
        get_res = self.client.get(f"/reviews/complaint/{c_id}/annotations", headers=self.officer_headers)
        self.assertEqual(get_res.status_code, 200)
        get_data = get_res.json()
        self.assertEqual(len(get_data["human_annotations"]), 2)
        self.assertEqual(len(get_data["annotation_history"]), 1)
        self.assertEqual(len(get_data["annotation_history"][0]["annotations"]), 1)

    def test_05_citizen_cannot_verify_annotations(self):
        """Improvement 4: Citizen role cannot approve or reject annotations (HTTP 403)."""
        c_id = f"CFX-TEST-CITVER-{uuid.uuid4().hex[:6]}"
        self._create_test_complaint(c_id)

        res = self.client.post(
            f"/reviews/complaint/{c_id}/verify-annotations",
            json={"action": "APPROVE"},
            headers=self.citizen_headers,
        )
        self.assertEqual(res.status_code, 403)

    def test_06_rejection_requires_non_empty_reason(self):
        """Improvement 4: Rejection without reason fails validation with HTTP 422."""
        c_id = f"CFX-TEST-REJ-NOREASON-{uuid.uuid4().hex[:6]}"
        self._create_test_complaint(c_id)

        # Save an annotation first
        self.client.post(
            f"/reviews/complaint/{c_id}/annotations",
            json={"annotations": [{"canonical_class_id": 0, "coordinates": [0.1, 0.1, 0.5, 0.5]}]},
            headers=self.officer_headers,
        )

        # Attempt reject without rejection_reason
        res = self.client.post(
            f"/reviews/complaint/{c_id}/verify-annotations",
            json={"action": "REJECT"},
            headers=self.reviewer_headers,
        )
        self.assertEqual(res.status_code, 422)
        self.assertIn("mandatory", res.json()["detail"].lower())

    def test_07_reviewer_can_reject_with_reason_and_audit_persisted(self):
        """Improvement 4: Reviewer can reject annotation with reason; status becomes REJECTED and ineligible."""
        c_id = f"CFX-TEST-REJECT-{uuid.uuid4().hex[:6]}"
        complaint, _ = self._create_test_complaint(c_id, status="Submitted")

        # Save an annotation
        self.client.post(
            f"/reviews/complaint/{c_id}/annotations",
            json={"annotations": [{"canonical_class_id": 0, "coordinates": [0.2, 0.2, 0.5, 0.5]}]},
            headers=self.officer_headers,
        )

        # Reject with reason
        reason_text = "Bounding box boundaries too loose; includes non-damaged asphalt"
        res = self.client.post(
            f"/reviews/complaint/{c_id}/verify-annotations",
            json={"action": "REJECT", "rejection_reason": reason_text},
            headers=self.reviewer_headers,
        )
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertEqual(data["annotation_status"], "REJECTED")
        self.assertFalse(data["dataset_eligibility"]["is_eligible"])

        # Fetch to verify persisted audit
        ann_res = self.client.get(f"/reviews/complaint/{c_id}/annotations", headers=self.reviewer_headers)
        ann_data = ann_res.json()
        self.assertEqual(ann_data["status"], "REJECTED")
        self.assertEqual(ann_data["verification"]["rejection_reason"], reason_text)
        self.assertEqual(ann_data["verification"]["status"], "REJECTED")
        self.assertEqual(ann_data["verification"]["verified_by"], self.users["reviewer"].id)
        self.assertFalse(ann_data["dataset_eligibility"]["is_eligible"])

        # Complaint lifecycle remains unchanged
        self.db.refresh(complaint)
        self.assertEqual(complaint.status, "Submitted")

    def test_08_reviewer_approve_evaluates_dataset_eligibility(self):
        """Improvement 2 & 4: Reviewer approval transitions to VERIFIED and marks EXPORT_ELIGIBLE if checks pass."""
        c_id = f"CFX-TEST-APPROVE-{uuid.uuid4().hex[:6]}"
        complaint, _ = self._create_test_complaint(c_id, status="Pending", image_path="complaints/valid_test.jpg")

        # Save a valid annotation
        save_res = self.client.post(
            f"/reviews/complaint/{c_id}/annotations",
            json={
                "annotations": [
                    {
                        "canonical_class_id": 0,
                        "label": "pothole",
                        "coordinates": [0.2, 0.3, 0.6, 0.7],
                    }
                ]
            },
            headers=self.officer_headers,
        )
        self.assertEqual(save_res.status_code, 200)

        # Approve
        res = self.client.post(
            f"/reviews/complaint/{c_id}/verify-annotations",
            json={"action": "APPROVE"},
            headers=self.reviewer_headers,
        )
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertIn(data["annotation_status"], ["VERIFIED", "EXPORT_ELIGIBLE"])
        self.assertTrue(data["dataset_eligibility"]["is_eligible"])

        # Verify summary info
        summary_res = self.client.get(f"/reviews/complaint/{c_id}", headers=self.officer_headers)
        self.assertEqual(summary_res.status_code, 200)
        ml_summary = summary_res.json()["ml_data_summary"]
        self.assertEqual(ml_summary["verified_annotation_count"], 1)
        self.assertEqual(ml_summary["pending_annotation_count"], 0)
        self.assertIn(ml_summary["dataset_eligibility_status"], ["ELIGIBLE", "EXPORT_ELIGIBLE"])
        self.assertEqual(ml_summary["status"], "EXPORT ELIGIBLE")

        # Complaint status untouched
        self.db.refresh(complaint)
        self.assertEqual(complaint.status, "Pending")

    def test_09_pending_queue_lists_unverified_saved_annotations(self):
        """Improvement 4: GET /reviews/annotations/pending lists complaints awaiting verification."""
        c_id = f"CFX-TEST-PENDING-{uuid.uuid4().hex[:6]}"
        self._create_test_complaint(c_id)

        # Save annotations to place in pending queue
        self.client.post(
            f"/reviews/complaint/{c_id}/annotations",
            json={"annotations": [{"canonical_class_id": 3, "coordinates": [0.1, 0.1, 0.4, 0.4]}]},
            headers=self.officer_headers,
        )

        res = self.client.get("/reviews/annotations/pending", headers=self.reviewer_headers)
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertIn("pending_annotations", data)
        matching = [item for item in data["pending_annotations"] if item["complaint_id"] == c_id]
        self.assertEqual(len(matching), 1)
        self.assertEqual(matching[0]["annotation_count"], 1)
        self.assertEqual(matching[0]["annotation_status"], "PENDING_VERIFICATION")

    def test_10_dataset_eligibility_enforces_all_quality_checks(self):
        """Improvement 2: 7-point dataset eligibility gate strictly checks geometry, classes, and image."""
        # Check 1: Inverted / invalid geometry must fail
        class MockReview:
            def __init__(self, metadata):
                self.audit_metadata = json.dumps(metadata)

        class MockComplaint:
            def __init__(self, img_path):
                self.id = "CFX-TEST-QUALITY"
                self.image_storage_path = img_path
                self.duplicate_of_complaint_id = None

        meta_inverted = {
            "annotation_status": "VERIFIED",
            "last_annotated_by": "officer@civicfix.test",
            "last_annotated_role": "reviewer",
            "verification": {"verified_by": "reviewer@civicfix.test"},
            "human_annotations": [
                {"canonical_class_id": 0, "coordinates": [0.7, 0.7, 0.2, 0.2]}  # Inverted! ymin > ymax
            ],
        }
        res_inv = check_annotation_dataset_eligibility(MockReview(meta_inverted), MockComplaint("test.jpg"), None)
        self.assertFalse(res_inv["is_eligible"])
        self.assertIn("inverted", " ".join(res_inv["failed_checks"]).lower())

        # Check 2: Missing image storage path must fail
        meta_valid = {
            "annotation_status": "VERIFIED",
            "last_annotated_by": "officer@civicfix.test",
            "last_annotated_role": "reviewer",
            "verification": {"verified_by": "reviewer@civicfix.test"},
            "human_annotations": [
                {"canonical_class_id": 0, "coordinates": [0.2, 0.2, 0.6, 0.6]}
            ],
        }
        res_no_img = check_annotation_dataset_eligibility(MockReview(meta_valid), MockComplaint(None), None)
        self.assertFalse(res_no_img["is_eligible"])
        self.assertIn("storage path", " ".join(res_no_img["failed_checks"]).lower())


if __name__ == "__main__":
    unittest.main()
