"""
CivicFix AI — Phase 1 Safe Validation & Human Review Test Suite.
Verifies all 14 required regression and integration specifications:
1. High-confidence matching category follows normal flow (MATCH).
2. Confirmed category mismatch remains blocked (MISMATCH).
3. Empty image remains blocked.
4. Corrupted image remains blocked.
5. Zero detections on a valid image returns NEEDS_REVIEW.
6. Low-confidence detection returns NEEDS_REVIEW when appropriate.
7. Ambiguous submission creates one complaint and one review ticket with status Pending.
8. Duplicate submission does not create duplicate review tickets.
9. Location/road proximity protection still works.
10. Duplicate-image protection still works.
11. Review tickets appear in the authorized review queue.
12. Citizen cannot resolve a review ticket (RBAC enforced).
13. Failed persistence does not produce a false success response.
14. Existing validation and report-flow schemas remain backward-compatible.
"""

import os
import io
import json
import time
import unittest
from unittest.mock import patch, MagicMock
from datetime import datetime
from PIL import Image

from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool
from fastapi.testclient import TestClient

import main
from main import (
    app,
    Base,
    ComplaintDB,
    ComplaintAIReviewDB,
    UserDB,
    get_db,
    validate_category_local,
    CategoryValidationResponse,
    hash_password,
    create_access_token,
)
from ai.validation_service import (
    ValidationDecisionState,
    CivicValidationResult,
    DetectionDetail,
)
from ai.review_service import ReviewStatus

TEST_DATABASE_URL = "sqlite:///:memory:"
test_engine = create_engine(
    TEST_DATABASE_URL,
    connect_args={"check_same_thread": False},
    poolclass=StaticPool,
)
TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=test_engine)


def override_get_db():
    db = TestingSessionLocal()
    try:
        yield db
    finally:
        db.close()


class TestPhase1SafeValidation(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        app.dependency_overrides[get_db] = override_get_db
        Base.metadata.create_all(bind=test_engine)

    @classmethod
    def tearDownClass(cls):
        Base.metadata.drop_all(bind=test_engine)
        app.dependency_overrides.pop(get_db, None)

    def setUp(self):
        # Create fresh DB session
        self.db = TestingSessionLocal()
        # Clean tables between tests
        self.db.query(ComplaintAIReviewDB).delete()
        self.db.query(ComplaintDB).delete()
        self.db.query(UserDB).delete()
        self.db.commit()

        # Create valid test image
        img = Image.new("RGB", (640, 640), color=(100, 150, 200))
        buf = io.BytesIO()
        img.save(buf, format="JPEG")
        self.sample_image_bytes = buf.getvalue()

        # Seed users: admin, reviewer, citizen
        self.admin_user = UserDB(
            id="usr-admin-1",
            email="admin@city.gov",
            name="Admin User",
            hashed_password=hash_password("adminpass123"),
            role="admin",
            is_verified=True,
        )
        self.reviewer_user = UserDB(
            id="usr-reviewer-1",
            email="reviewer@city.gov",
            name="Reviewer User",
            hashed_password=hash_password("reviewerpass123"),
            role="reviewer",
            is_verified=True,
        )
        self.citizen_user = UserDB(
            id="usr-citizen-1",
            email="citizen@example.com",
            name="Citizen User",
            hashed_password=hash_password("citizenpass123"),
            role="citizen",
            is_verified=True,
        )
        self.db.add_all([self.admin_user, self.reviewer_user, self.citizen_user])
        self.db.commit()

        self.admin_token = create_access_token({"sub": self.admin_user.id, "role": "admin"})
        self.reviewer_token = create_access_token({"sub": self.reviewer_user.id, "role": "reviewer"})
        self.citizen_token = create_access_token({"sub": self.citizen_user.id, "role": "citizen"})

        self.client = TestClient(app)

    def tearDown(self):
        self.db.close()

    # -------------------------------------------------------------------------
    # 1. High-confidence matching category follows normal flow (MATCH)
    # -------------------------------------------------------------------------
    @patch("ai.validation_service.validate_civic_image")
    def test_01_high_confidence_match_follows_normal_flow(self, mock_validate):
        mock_validate.return_value = CivicValidationResult(
            valid=True,
            decision=ValidationDecisionState.VALID,
            selected_category="Garbage / Waste",
            normalized_selected_category="Garbage / Waste",
            detected_categories=["Garbage / Waste"],
            best_detection=DetectionDetail(
                class_id=2,
                class_name="garbage_waste",
                category="Garbage / Waste",
                confidence=0.88,
                bbox_xyxy=[10.0, 10.0, 100.0, 100.0],
                bbox_normalized=[0.01, 0.01, 0.1, 0.1],
            ),
            all_detections=[],
            confidence=0.88,
            reason="Strong visual evidence for Garbage / Waste",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={"yolo_inference_ms": 5.0, "decision_logic_ms": 1.0, "total_validation_ms": 6.0},
        )

        res = validate_category_local(self.sample_image_bytes, "Garbage / Waste")
        self.assertTrue(res["matched"])
        self.assertTrue(res["can_submit"])
        self.assertEqual(res["validation_status"], "MATCH")
        self.assertEqual(res["detected_category"], "Garbage / Waste")
        self.assertEqual(res["confidence"], 0.88)

    # -------------------------------------------------------------------------
    # 2. Confirmed category mismatch remains blocked (MISMATCH)
    # -------------------------------------------------------------------------
    @patch("ai.validation_service.validate_civic_image")
    def test_02_confirmed_mismatch_remains_blocked(self, mock_validate):
        mock_validate.return_value = CivicValidationResult(
            valid=False,
            decision=ValidationDecisionState.CATEGORY_MISMATCH,
            selected_category="Pothole / Road Damage",
            normalized_selected_category="Pothole / Road Damage",
            detected_categories=["Street Light"],
            best_detection=DetectionDetail(
                class_id=3,
                class_name="street_light",
                category="Street Light",
                confidence=0.91,
                bbox_xyxy=[10.0, 10.0, 100.0, 100.0],
                bbox_normalized=[0.01, 0.01, 0.1, 0.1],
            ),
            all_detections=[],
            confidence=0.91,
            reason="Category mismatch: Selected Pothole / Road Damage, but image indicates Street Light",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={"yolo_inference_ms": 5.0, "decision_logic_ms": 1.0, "total_validation_ms": 6.0},
        )

        res = validate_category_local(self.sample_image_bytes, "Pothole / Road Damage")
        self.assertFalse(res["matched"])
        self.assertFalse(res["can_submit"])
        self.assertEqual(res["validation_status"], "MISMATCH")
        self.assertEqual(res["detected_category"], "Street Light")

        # Also verify check-and-create blocks it with HTTP 422
        with patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 5.0, "road_name": "Main St"}):
            resp = self.client.post(
                "/complaints/check-and-create",
                data={
                    "category": "Pothole / Road Damage",
                    "severity": "High",
                    "road_damage_score": 80,
                    "latitude": 28.7041,
                    "longitude": 77.1025,
                    "location": "Main St",
                },
                files={"file": ("test.jpg", self.sample_image_bytes, "image/jpeg")},
            )
            self.assertEqual(resp.status_code, 422)
            self.assertIn("Visual verification failed", resp.json()["detail"])

    # -------------------------------------------------------------------------
    # 3. Empty image remains blocked
    # -------------------------------------------------------------------------
    def test_03_empty_image_remains_blocked(self):
        resp = self.client.post(
            "/validate-category",
            data={"selected_category": "Garbage / Waste"},
            files={"file": ("empty.jpg", b"", "image/jpeg")},
        )
        self.assertEqual(resp.status_code, 400)
        self.assertIn("Uploaded image file is empty", resp.json()["detail"])

    # -------------------------------------------------------------------------
    # 4. Corrupted image remains blocked
    # -------------------------------------------------------------------------
    def test_04_corrupted_image_remains_blocked(self):
        corrupt_bytes = b"NOT_A_VALID_IMAGE_HEADER_CORRUPTED"
        with patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 5.0, "road_name": "Main St"}):
            resp = self.client.post(
                "/complaints/check-and-create",
                data={
                    "category": "Garbage / Waste",
                    "severity": "Medium",
                    "road_damage_score": 50,
                    "latitude": 28.7041,
                    "longitude": 77.1025,
                    "location": "Main St",
                },
                files={"file": ("corrupt.jpg", corrupt_bytes, "image/jpeg")},
            )
            self.assertEqual(resp.status_code, 422)
            self.assertIn("must be a valid image", resp.json()["detail"])

    # -------------------------------------------------------------------------
    # 5. Zero detections on a valid image returns NEEDS_REVIEW and allows submission
    # -------------------------------------------------------------------------
    @patch("ai.validation_service.validate_civic_image")
    def test_05_zero_detections_returns_needs_review(self, mock_validate):
        mock_validate.return_value = CivicValidationResult(
            valid=False,
            decision=ValidationDecisionState.NO_DETECTION,
            selected_category="Garbage / Waste",
            normalized_selected_category="Garbage / Waste",
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=0.0,
            reason="No civic defects or relevant infrastructure objects detected in the uploaded image.",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={"yolo_inference_ms": 5.0, "decision_logic_ms": 1.0, "total_validation_ms": 6.0},
        )

        res = validate_category_local(self.sample_image_bytes, "Garbage / Waste")
        self.assertFalse(res["matched"])
        self.assertTrue(res["can_submit"])
        self.assertEqual(res["validation_status"], "NEEDS_REVIEW")
        self.assertEqual(res["detected_category"], "Unclear / Unsupported")
        self.assertEqual(res["confidence"], 0.0)

    # -------------------------------------------------------------------------
    # 6. Low-confidence detection returns NEEDS_REVIEW
    # -------------------------------------------------------------------------
    @patch("ai.validation_service.validate_civic_image")
    def test_06_low_confidence_detection_returns_needs_review(self, mock_validate):
        mock_validate.return_value = CivicValidationResult(
            valid=False,
            decision=ValidationDecisionState.LOW_CONFIDENCE,
            selected_category="Garbage / Waste",
            normalized_selected_category="Garbage / Waste",
            detected_categories=[],
            best_detection=DetectionDetail(
                class_id=2,
                class_name="garbage_waste",
                category="Garbage / Waste",
                confidence=0.28,
                bbox_xyxy=[10.0, 10.0, 50.0, 50.0],
                bbox_normalized=[0.01, 0.01, 0.05, 0.05],
            ),
            all_detections=[],
            confidence=0.28,
            reason="Objects detected but highest confidence (0.28) is below validation threshold (0.40).",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={"yolo_inference_ms": 5.0, "decision_logic_ms": 1.0, "total_validation_ms": 6.0},
        )

        res = validate_category_local(self.sample_image_bytes, "Garbage / Waste")
        self.assertFalse(res["matched"])
        self.assertTrue(res["can_submit"])
        self.assertEqual(res["validation_status"], "NEEDS_REVIEW")
        self.assertEqual(res["confidence"], 0.28)

    # -------------------------------------------------------------------------
    # 6b. Subthreshold detection matching category prioritizes user category
    # -------------------------------------------------------------------------
    @patch("ai.validation_service.validate_civic_image")
    def test_06b_subthreshold_matching_category_with_multiple_classes(self, mock_validate):
        mock_validate.return_value = CivicValidationResult(
            valid=False,
            decision=ValidationDecisionState.LOW_CONFIDENCE,
            selected_category="Pothole / Road Damage",
            normalized_selected_category="Pothole / Road Damage",
            detected_categories=[],
            best_detection=DetectionDetail(
                class_id=0,
                class_name="pothole",
                category="Pothole / Road Damage",
                confidence=0.25,
                bbox_xyxy=[10.0, 10.0, 50.0, 50.0],
                bbox_normalized=[0.01, 0.01, 0.05, 0.05],
            ),
            all_detections=[],
            confidence=0.25,
            reason="Objects detected (garbage_waste, pothole) but confidence (0.25) is below validation threshold (0.40).",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={"yolo_inference_ms": 5.0, "decision_logic_ms": 1.0, "total_validation_ms": 6.0},
        )

        res = validate_category_local(self.sample_image_bytes, "Pothole / Road Damage")
        self.assertFalse(res["matched"])
        self.assertTrue(res["can_submit"])
        self.assertEqual(res["validation_status"], "NEEDS_REVIEW")
        self.assertEqual(res["detected_category"], "Pothole / Road Damage")
        self.assertEqual(res["confidence"], 0.25)

    # -------------------------------------------------------------------------
    # 6c. Subthreshold waterlog for pothole returns NEEDS_REVIEW
    # -------------------------------------------------------------------------
    @patch("ai.validation_service.validate_civic_image")
    def test_06c_subthreshold_waterlog_for_pothole_returns_needs_review(self, mock_validate):
        mock_validate.return_value = CivicValidationResult(
            valid=False,
            decision=ValidationDecisionState.NEEDS_REVIEW,
            selected_category="Pothole / Road Damage",
            normalized_selected_category="Pothole / Road Damage",
            detected_categories=["Waterlogging / Drainage"],
            best_detection=DetectionDetail(
                class_id=5,
                class_name="waterlog",
                category="Waterlogging / Drainage",
                confidence=0.30,
                bbox_xyxy=[10.0, 10.0, 50.0, 50.0],
                bbox_normalized=[0.01, 0.01, 0.05, 0.05],
            ),
            all_detections=[],
            confidence=0.30,
            reason="Ambiguous road condition: Selected 'Pothole / Road Damage', but image visual evidence indicates 'waterlog' (0.30). Standing water may conceal road surface defects; routed to municipal review.",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={"yolo_inference_ms": 5.0, "decision_logic_ms": 1.0, "total_validation_ms": 6.0},
        )

        res = validate_category_local(self.sample_image_bytes, "Pothole / Road Damage")
        self.assertFalse(res["matched"])
        self.assertTrue(res["can_submit"])
        self.assertEqual(res["validation_status"], "NEEDS_REVIEW")
        self.assertEqual(res["confidence"], 0.30)
        self.assertIn("Ambiguous road condition", res["reason"])

    # -------------------------------------------------------------------------
    # 7. Ambiguous submission creates one complaint and one review ticket with Pending status
    # -------------------------------------------------------------------------
    @patch("ai.validation_service.validate_civic_image")
    def test_07_ambiguous_submission_creates_pending_complaint_and_review_ticket(self, mock_validate):
        mock_validate.return_value = CivicValidationResult(
            valid=False,
            decision=ValidationDecisionState.NO_DETECTION,
            selected_category="Garbage / Waste",
            normalized_selected_category="Garbage / Waste",
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=0.0,
            reason="No civic defects or relevant infrastructure objects detected.",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={"yolo_inference_ms": 5.0, "decision_logic_ms": 1.0, "total_validation_ms": 6.0},
        )

        with patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 5.0, "road_name": "Park St"}):
            resp = self.client.post(
                "/complaints/check-and-create",
                data={
                    "category": "Garbage / Waste",
                    "severity": "Medium",
                    "road_damage_score": 60,
                    "latitude": 28.7041,
                    "longitude": 77.1025,
                    "location": "Park St",
                    "user_description": "Roadside trash pile near corner",
                },
                files={"file": ("garbage.jpg", self.sample_image_bytes, "image/jpeg")},
                headers={"Authorization": f"Bearer {self.citizen_token}"},
            )
            self.assertEqual(resp.status_code, 200)
            data = resp.json()
            self.assertFalse(data["duplicate"])
            complaint_data = data["complaint"]
            self.assertEqual(complaint_data["status"], "Pending")
            self.assertEqual(complaint_data["severity"], "Low")
            self.assertEqual(complaint_data["road_damage_score"], 20)
            complaint_id = complaint_data["id"]

            # Verify in DB: exactly 1 complaint and 1 review ticket
            complaint = self.db.query(ComplaintDB).filter(ComplaintDB.id == complaint_id).first()
            self.assertIsNotNone(complaint)
            self.assertEqual(complaint.status, "Pending")
            self.assertEqual(complaint.severity, "Low")

            reviews = self.db.query(ComplaintAIReviewDB).filter(ComplaintAIReviewDB.complaint_id == complaint_id).all()
            self.assertEqual(len(reviews), 1)
            review = reviews[0]
            self.assertEqual(review.status, "PENDING")
            self.assertEqual(review.reason, "AMBIGUOUS_VISION")
            self.assertEqual(review.ai_confidence, 0.0)

    # -------------------------------------------------------------------------
    # 8 & 10. Duplicate submission does not create duplicate review tickets & duplicate-image check works
    # -------------------------------------------------------------------------
    @patch("ai.validation_service.validate_civic_image")
    def test_08_duplicate_submission_does_not_create_duplicate_review_tickets(self, mock_validate):
        mock_validate.return_value = CivicValidationResult(
            valid=False,
            decision=ValidationDecisionState.NO_DETECTION,
            selected_category="Garbage / Waste",
            normalized_selected_category="Garbage / Waste",
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=0.0,
            reason="No qualifying detections",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={"yolo_inference_ms": 5.0, "decision_logic_ms": 1.0, "total_validation_ms": 6.0},
        )

        with patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 5.0, "road_name": "Park St"}):
            # First submission
            resp1 = self.client.post(
                "/complaints/check-and-create",
                data={
                    "category": "Garbage / Waste",
                    "severity": "Low",
                    "road_damage_score": 20,
                    "latitude": 28.7041,
                    "longitude": 77.1025,
                    "location": "Park St",
                },
                files={"file": ("g1.jpg", self.sample_image_bytes, "image/jpeg")},
            )
            self.assertEqual(resp1.status_code, 200)
            self.assertFalse(resp1.json()["duplicate"])
            complaint_id_1 = resp1.json()["complaint"]["id"]

            initial_complaint_count = self.db.query(ComplaintDB).count()
            initial_review_count = self.db.query(ComplaintAIReviewDB).count()
            self.assertEqual(initial_complaint_count, 1)
            self.assertEqual(initial_review_count, 1)

            # Second submission: exact same image and location
            resp2 = self.client.post(
                "/complaints/check-and-create",
                data={
                    "category": "Garbage / Waste",
                    "severity": "Low",
                    "road_damage_score": 20,
                    "latitude": 28.7041,
                    "longitude": 77.1025,
                    "location": "Park St",
                },
                files={"file": ("g2.jpg", self.sample_image_bytes, "image/jpeg")},
            )
            self.assertEqual(resp2.status_code, 200)
            self.assertTrue(resp2.json()["duplicate"])
            self.assertEqual(resp2.json()["complaint"]["id"], complaint_id_1)

            # Total counts must remain unchanged
            self.assertEqual(self.db.query(ComplaintDB).count(), initial_complaint_count)
            self.assertEqual(self.db.query(ComplaintAIReviewDB).count(), initial_review_count)

    # -------------------------------------------------------------------------
    # 9. Location/road proximity protection still works
    # -------------------------------------------------------------------------
    def test_09_off_road_location_is_rejected_early(self):
        with patch("main.find_nearest_road", return_value={"near_road": False, "distance_meters": 120.0, "road_name": None}):
            resp = self.client.post(
                "/complaints/check-and-create",
                data={
                    "category": "Garbage / Waste",
                    "severity": "Low",
                    "road_damage_score": 20,
                    "latitude": 28.7041,
                    "longitude": 77.1025,
                    "location": "Remote Field",
                },
                files={"file": ("field.jpg", self.sample_image_bytes, "image/jpeg")},
            )
            self.assertEqual(resp.status_code, 422)
            self.assertIn("not close enough to a mapped road", resp.json()["detail"])

    # -------------------------------------------------------------------------
    # 11. Review tickets appear in the authorized review queue
    # -------------------------------------------------------------------------
    @patch("ai.validation_service.validate_civic_image")
    def test_11_review_ticket_appears_in_authorized_queue(self, mock_validate):
        mock_validate.return_value = CivicValidationResult(
            valid=False,
            decision=ValidationDecisionState.NO_DETECTION,
            selected_category="Water Leakage",
            normalized_selected_category="Water Leakage",
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=0.0,
            reason="Ambiguous water leak",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={"yolo_inference_ms": 5.0, "decision_logic_ms": 1.0, "total_validation_ms": 6.0},
        )

        with patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 5.0, "road_name": "Main St"}):
            resp = self.client.post(
                "/complaints/check-and-create",
                data={
                    "category": "Water Leakage",
                    "severity": "Low",
                    "road_damage_score": 20,
                    "latitude": 28.7041,
                    "longitude": 77.1025,
                    "location": "Main St",
                },
                files={"file": ("leak.jpg", self.sample_image_bytes, "image/jpeg")},
            )
            complaint_id = resp.json()["complaint"]["id"]

        # Reviewer fetches queue
        queue_resp = self.client.get(
            "/reviews?status=PENDING",
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(queue_resp.status_code, 200)
        items = queue_resp.json()["reviews"]
        complaint_ids = [item["complaint_id"] for item in items]
        self.assertIn(complaint_id, complaint_ids)

    # -------------------------------------------------------------------------
    # 12. Citizen cannot resolve a review ticket (RBAC)
    # -------------------------------------------------------------------------
    def test_12_citizen_cannot_claim_or_resolve_review_ticket(self):
        # Create a ticket in DB
        c = ComplaintDB(
            id="CFX-2026-TEST01",
            category="Garbage / Waste",
            severity="Low",
            status="Pending",
            location="Test Street",
            latitude=28.7,
            longitude=77.1,
            road_damage_score=20,
            reported_at=datetime.utcnow(),
        )
        self.db.add(c)
        r = ComplaintAIReviewDB(
            id="REV-2026-TEST01",
            complaint_id=c.id,
            status="PENDING",
            reason="AMBIGUOUS_VISION",
            ai_category="Garbage / Waste",
            ai_severity="Low",
            ai_confidence=0.0,
            created_at=datetime.utcnow(),
        )
        self.db.add(r)
        self.db.commit()

        # Citizen attempts to claim ticket -> 403 Forbidden
        claim_resp = self.client.post(
            f"/reviews/{r.id}/claim",
            headers={"Authorization": f"Bearer {self.citizen_token}"},
        )
        self.assertEqual(claim_resp.status_code, 403)

        # Citizen attempts to resolve ticket -> 403 Forbidden
        resolve_resp = self.client.post(
            f"/reviews/{r.id}/resolve",
            json={
                "is_valid": True,
                "final_category": "Garbage / Waste",
                "final_severity": "Medium",
            },
            headers={"Authorization": f"Bearer {self.citizen_token}"},
        )
        self.assertEqual(resolve_resp.status_code, 403)

    # -------------------------------------------------------------------------
    # 13. Failed persistence does not produce a false success response
    # -------------------------------------------------------------------------
    @patch("ai.validation_service.validate_civic_image")
    @patch("ai.review_service.create_review_candidate")
    def test_13_failed_persistence_rolls_back_and_returns_500(self, mock_create_review, mock_validate):
        mock_validate.return_value = CivicValidationResult(
            valid=False,
            decision=ValidationDecisionState.NO_DETECTION,
            selected_category="Garbage / Waste",
            normalized_selected_category="Garbage / Waste",
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=0.0,
            reason="Ambiguous",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={"yolo_inference_ms": 5.0, "decision_logic_ms": 1.0, "total_validation_ms": 6.0},
        )
        # Simulate review creation failure (e.g. database error)
        mock_create_review.side_effect = RuntimeError("Database deadlock / connection lost")

        with patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 5.0, "road_name": "Main St"}):
            resp = self.client.post(
                "/complaints/check-and-create",
                data={
                    "category": "Garbage / Waste",
                    "severity": "Low",
                    "road_damage_score": 20,
                    "latitude": 28.7041,
                    "longitude": 77.1025,
                    "location": "Main St",
                },
                files={"file": ("fail.jpg", self.sample_image_bytes, "image/jpeg")},
            )
            self.assertEqual(resp.status_code, 500)
            self.assertIn("Failed to submit complaint cleanly", resp.json()["detail"])

            # Verify complete rollback: no complaint was persisted
            self.assertEqual(self.db.query(ComplaintDB).count(), 0)

    # -------------------------------------------------------------------------
    # 14. Existing validation response schema backwards-compatibility
    # -------------------------------------------------------------------------
    def test_14_category_validation_response_schema_compatibility(self):
        # Deserializing older format without new fields succeeds with defaults
        old_payload = {
            "matched": True,
            "detected_category": "Pothole / Road Damage",
            "confidence": 0.95,
            "reason": "Clear pothole",
        }
        res = CategoryValidationResponse(**old_payload)
        self.assertTrue(res.matched)
        self.assertTrue(res.can_submit)
        self.assertEqual(res.validation_status, "MATCH")


if __name__ == "__main__":
    unittest.main()
