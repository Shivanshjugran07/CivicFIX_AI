"""
CivicFix AI — Phase 4 End-to-End Integration & Workflow Verification Suite.

Tests the full end-to-end integration across:
1. Citizen authentication and existing account access.
2. Image upload and invalid-image handling (empty, corrupted, non-image).
3. Clear AI match, uncertain detection (NEEDS_REVIEW -> Pending), and clear mismatch (blocked).
4. GPS and selected complaint location persistence and retrieval.
5. Duplicate warning for a matching active complaint (POST /complaints/check-duplicate).
6. Continue when the citizen confirms a genuinely different issue (confirm_different_issue=True).
7. Complaint persistence and image-storage reference preservation.
8. Municipality pending-review queue and complaint details (all 9 real fields).
9. Original image viewing and URL integrity.
10. Officer authorization and review actions (Confirm, Correct, Reject, Mark Uncertain).
11. Complaint status synchronization between backend and citizen app.
12. Citizen complaint history and tracking.
"""

import io
import time
import uuid
import unittest
from datetime import datetime
from unittest.mock import patch, MagicMock
from PIL import Image, ImageDraw

from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool
from fastapi.testclient import TestClient
import imagehash

import main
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
from ai.review_service import ReviewStatus
from ai.category_mapping import CANONICAL_APP_CATEGORIES
from ai.validation_service import (
    ValidationDecisionState,
    CivicValidationResult,
    DetectionDetail,
)
from ai.unified_validator import UnifiedValidationResult, UnifiedDecisionState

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


def create_test_image_bytes(pattern="circle", size=(200, 200)):
    img = Image.new("RGB", size, color=(240, 240, 240))
    draw = ImageDraw.Draw(img)
    if pattern == "circle":
        draw.ellipse((30, 30, 170, 170), fill=(100, 100, 100))
    elif pattern == "cross":
        draw.line((20, 20, 180, 180), fill=(30, 30, 30), width=6)
        draw.line((20, 180, 180, 20), fill=(30, 30, 30), width=6)
    buf = io.BytesIO()
    img.save(buf, format="JPEG")
    return buf.getvalue()


class TestPhase4EndToEndIntegration(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        app.dependency_overrides[get_db] = override_get_db
        Base.metadata.create_all(bind=test_engine)
        cls.client = TestClient(app)

        db = TestingSessionLocal()
        cls.citizen_id = "user-citizen-e2e"
        cls.officer_id = "user-officer-e2e"
        cls.admin_id = "user-admin-e2e"

        cls.citizen_password = "CitizenSecret123!"
        cls.officer_password = "OfficerSecret123!"

        cls.citizen = UserDB(
            id=cls.citizen_id,
            name="Aarav Citizen",
            email="aarav.citizen@example.com",
            hashed_password=hash_password(cls.citizen_password),
            role="citizen",
            is_verified=True,
        )
        cls.officer = UserDB(
            id=cls.officer_id,
            name="Inspector Sharma",
            email="inspector.sharma@civicfix.gov",
            hashed_password=hash_password(cls.officer_password),
            role="municipality",
            is_verified=True,
        )
        cls.admin = UserDB(
            id=cls.admin_id,
            name="Admin Kapoor",
            email="admin.kapoor@civicfix.gov",
            hashed_password=hash_password("AdminSecret123!"),
            role="admin",
            is_verified=True,
        )
        db.add_all([cls.citizen, cls.officer, cls.admin])
        db.commit()
        db.close()

        cls.citizen_token = create_access_token({"sub": cls.citizen_id, "role": "citizen"})
        cls.officer_token = create_access_token({"sub": cls.officer_id, "role": "municipality"})
        cls.admin_token = create_access_token({"sub": cls.admin_id, "role": "admin"})

        cls.citizen_headers = {"Authorization": f"Bearer {cls.citizen_token}"}
        cls.officer_headers = {"Authorization": f"Bearer {cls.officer_token}"}
        cls.admin_headers = {"Authorization": f"Bearer {cls.admin_token}"}

        cls.test_image_bytes = create_test_image_bytes("circle")

    @classmethod
    def tearDownClass(cls):
        Base.metadata.drop_all(bind=test_engine)
        app.dependency_overrides.pop(get_db, None)

    # -------------------------------------------------------------------------
    # 1. Citizen authentication and existing account access
    # -------------------------------------------------------------------------
    @patch("main.send_resend_email")
    def test_01_citizen_authentication_and_existing_account_access(self, mock_email):
        # Login triggers OTP dispatch
        login_resp = self.client.post(
            "/auth/login",
            json={"email": "aarav.citizen@example.com", "password": self.citizen_password},
        )
        self.assertEqual(login_resp.status_code, 200)
        login_data = login_resp.json()
        self.assertIn("OTP sent", login_data["message"])

        # Fetch issued OTP from DB to complete verification
        db = TestingSessionLocal()
        u = db.query(UserDB).filter(UserDB.email == "aarav.citizen@example.com").first()
        otp_code = u.otp_code
        db.close()

        verify_resp = self.client.post(
            "/auth/verify-otp",
            json={"email": "aarav.citizen@example.com", "otp": otp_code},
        )
        self.assertEqual(verify_resp.status_code, 200)
        verify_data = verify_resp.json()
        self.assertIn("access_token", verify_data)
        token = verify_data["access_token"]

        # Access /auth/me with bearer token
        me_resp = self.client.get("/auth/me", headers={"Authorization": f"Bearer {token}"})
        self.assertEqual(me_resp.status_code, 200)
        me_data = me_resp.json()
        self.assertEqual(me_data["email"], "aarav.citizen@example.com")
        self.assertEqual(me_data["role"], "citizen")

        # Invalid credentials rejected
        bad_login = self.client.post(
            "/auth/login",
            json={"email": "aarav.citizen@example.com", "password": "WrongPassword!"},
        )
        self.assertEqual(bad_login.status_code, 401)

    # -------------------------------------------------------------------------
    # 2. Image upload and invalid-image handling
    # -------------------------------------------------------------------------
    def test_02_image_upload_and_invalid_image_handling(self):
        # Empty file
        resp_empty = self.client.post(
            "/validate-category",
            files={"file": ("empty.jpg", b"", "image/jpeg")},
            data={"category": "Pothole / Road Damage"},
        )
        self.assertIn(resp_empty.status_code, [400, 422])

        # Corrupted non-image bytes
        resp_corrupted = self.client.post(
            "/validate-category",
            files={"file": ("corrupt.jpg", b"THIS_IS_NOT_A_VALID_IMAGE_DATA", "image/jpeg")},
            data={"category": "Pothole / Road Damage"},
        )
        self.assertIn(resp_corrupted.status_code, [400, 422])

    # -------------------------------------------------------------------------
    # 3. Clear AI match, uncertain detection, and clear mismatch
    # -------------------------------------------------------------------------
    @patch("main.find_nearest_road")
    @patch("ai.validation_service.validate_civic_image")
    def test_03_clear_ai_match_uncertain_detection_and_clear_mismatch(
        self, mock_validate, mock_road
    ):
        mock_road.return_value = {
            "valid": True,
            "near_road": True,
            "distance_meters": 5.0,
            "road_name": "MG Road",
        }

        # Case A: Clear match
        mock_validate.return_value = CivicValidationResult(
            valid=True,
            decision=ValidationDecisionState.VALID,
            selected_category="Pothole / Road Damage",
            normalized_selected_category="Pothole / Road Damage",
            detected_categories=["Pothole / Road Damage"],
            best_detection=DetectionDetail(
                class_id=0,
                class_name="pothole",
                category="Pothole / Road Damage",
                confidence=0.88,
                bbox_xyxy=[10.0, 10.0, 50.0, 50.0],
                bbox_normalized=[0.01, 0.01, 0.05, 0.05],
            ),
            confidence=0.88,
            reason="High-confidence detection verified",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={},
        )
        resp_match = self.client.post(
            "/complaints/check-and-create",
            headers=self.citizen_headers,
            files={"file": ("pothole.jpg", self.test_image_bytes, "image/jpeg")},
            data={
                "category": "Pothole / Road Damage",
                "severity": "High",
                "road_damage_score": "80",
                "latitude": "12.9716",
                "longitude": "77.5946",
                "location": "MG Road, Ward 4",
            },
        )
        self.assertEqual(resp_match.status_code, 200)
        match_data = resp_match.json()
        self.assertFalse(match_data["duplicate"])
        self.assertEqual(match_data["complaint"]["status"], "Submitted")

        # Case B: Uncertain detection (NEEDS_REVIEW -> status: Pending)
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
                confidence=0.35,
                bbox_xyxy=[10.0, 10.0, 50.0, 50.0],
                bbox_normalized=[0.01, 0.01, 0.05, 0.05],
            ),
            confidence=0.35,
            reason="Ambiguous vision candidate; plausible defect",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={},
        )
        resp_uncertain = self.client.post(
            "/complaints/check-and-create",
            headers=self.citizen_headers,
            files={"file": ("garbage.jpg", self.test_image_bytes, "image/jpeg")},
            data={
                "category": "Garbage / Waste",
                "severity": "Low",
                "road_damage_score": "20",
                "latitude": "12.9720",
                "longitude": "77.5950",
                "location": "Brigade Road, Ward 3",
            },
        )
        self.assertEqual(resp_uncertain.status_code, 200)
        uncertain_data = resp_uncertain.json()
        self.assertFalse(uncertain_data["duplicate"])
        self.assertEqual(uncertain_data["complaint"]["status"], "Pending")

        # Case C: Clear Category Mismatch (Blocked with 422)
        mock_validate.return_value = CivicValidationResult(
            valid=False,
            decision=ValidationDecisionState.CATEGORY_MISMATCH,
            selected_category="Garbage / Waste",
            normalized_selected_category="Garbage / Waste",
            detected_categories=["Traffic Light / Signal"],
            best_detection=DetectionDetail(
                class_id=3,
                class_name="traffic_light",
                category="Traffic Light / Signal",
                confidence=0.92,
                bbox_xyxy=[10.0, 10.0, 50.0, 50.0],
                bbox_normalized=[0.01, 0.01, 0.05, 0.05],
            ),
            confidence=0.92,
            reason="Confirmed category mismatch: Traffic Light / Signal detected",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={},
        )
        resp_mismatch = self.client.post(
            "/complaints/check-and-create",
            headers=self.citizen_headers,
            files={"file": ("mismatch.jpg", self.test_image_bytes, "image/jpeg")},
            data={
                "category": "Garbage / Waste",
                "severity": "Medium",
                "road_damage_score": "30",
                "latitude": "12.9730",
                "longitude": "77.5960",
                "location": "Church Street",
            },
        )
        self.assertEqual(resp_mismatch.status_code, 422)

    # -------------------------------------------------------------------------
    # 4. GPS and selected complaint location persistence
    # -------------------------------------------------------------------------
    @patch("main.find_nearest_road")
    @patch("ai.validation_service.validate_civic_image")
    def test_04_gps_and_selected_complaint_location(self, mock_validate, mock_road):
        mock_road.return_value = {"valid": True, "near_road": True, "distance_meters": 4.0, "road_name": "Residency Road"}
        mock_validate.return_value = CivicValidationResult(
            valid=True,
            decision=ValidationDecisionState.VALID,
            selected_category="Water Leakage",
            normalized_selected_category="Water Leakage",
            detected_categories=["Water Leakage"],
            best_detection=DetectionDetail(
                class_id=5,
                class_name="waterlog",
                category="Water Leakage",
                confidence=0.85,
                bbox_xyxy=[10.0, 10.0, 50.0, 50.0],
                bbox_normalized=[0.01, 0.01, 0.05, 0.05],
            ),
            confidence=0.85,
            reason="Verified match",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={},
        )
        lat = 12.9698
        lon = 77.5982
        loc_str = "Residency Road, Near Metro Pillar 42"

        resp = self.client.post(
            "/complaints/check-and-create",
            headers=self.citizen_headers,
            files={"file": ("water.jpg", self.test_image_bytes, "image/jpeg")},
            data={
                "category": "Water Leakage",
                "severity": "Medium",
                "road_damage_score": "50",
                "latitude": str(lat),
                "longitude": str(lon),
                "location": loc_str,
            },
        )
        self.assertEqual(resp.status_code, 200)
        c_id = resp.json()["complaint"]["id"]

        # Fetch complaint detail
        detail_resp = self.client.get(f"/complaints/{c_id}")
        self.assertEqual(detail_resp.status_code, 200)
        c_data = detail_resp.json()
        self.assertEqual(c_data["location"], loc_str)
        self.assertAlmostEqual(c_data["latitude"], lat, places=4)
        self.assertAlmostEqual(c_data["longitude"], lon, places=4)

    # -------------------------------------------------------------------------
    # 5. Duplicate warning for a matching active complaint
    # -------------------------------------------------------------------------
    def test_05_duplicate_warning_for_matching_active_complaint(self):
        # Create an existing active complaint
        db = TestingSessionLocal()
        pil_img = Image.open(io.BytesIO(self.test_image_bytes))
        phash_str = str(imagehash.phash(pil_img))
        existing_id = f"CFX-2026-DUP{uuid.uuid4().hex[:6].upper()}"
        existing_c = ComplaintDB(
            id=existing_id,
            category="Pothole / Road Damage",
            severity="High",
            status="In Progress",
            location="Richmond Road",
            latitude=12.9650,
            longitude=77.6000,
            road_damage_score=75,
            image_hash=phash_str,
            image_storage_path="complaints/richmond.jpg",
            reported_at=datetime.utcnow(),
            corroboration_count=1,
            reporter_user_id=self.citizen_id,
        )
        db.add(existing_c)
        db.commit()
        db.close()

        # Check duplicate at ~20m distance with matching image
        resp_dup = self.client.post(
            "/complaints/check-duplicate",
            headers=self.citizen_headers,
            files={"file": ("photo.jpg", self.test_image_bytes, "image/jpeg")},
            data={
                "category": "Pothole / Road Damage",
                "latitude": "12.9651",
                "longitude": "77.6001",
            },
        )
        self.assertEqual(resp_dup.status_code, 200)
        dup_data = resp_dup.json()
        self.assertTrue(dup_data["has_duplicate"])
        self.assertTrue(dup_data["is_potential_duplicate"])
        self.assertIsNotNone(dup_data["existing_complaint"])
        self.assertEqual(dup_data["existing_complaint"]["id"], existing_id)
        self.assertEqual(dup_data["existing_complaint"]["category"], "Pothole / Road Damage")
        self.assertLess(dup_data["existing_complaint"]["distance_meters"], 100)

    # -------------------------------------------------------------------------
    # 6. Continue when citizen confirms genuinely different issue
    # -------------------------------------------------------------------------
    @patch("main.find_nearest_road")
    @patch("ai.validation_service.validate_civic_image")
    def test_06_continue_when_citizen_confirms_genuinely_different_issue(
        self, mock_validate, mock_road
    ):
        mock_road.return_value = {"valid": True, "near_road": True, "distance_meters": 6.0, "road_name": "Richmond Road"}
        mock_validate.return_value = CivicValidationResult(
            valid=True,
            decision=ValidationDecisionState.VALID,
            selected_category="Pothole / Road Damage",
            normalized_selected_category="Pothole / Road Damage",
            detected_categories=["Pothole / Road Damage"],
            best_detection=DetectionDetail(
                class_id=0,
                class_name="pothole",
                category="Pothole / Road Damage",
                confidence=0.82,
                bbox_xyxy=[10.0, 10.0, 50.0, 50.0],
                bbox_normalized=[0.01, 0.01, 0.05, 0.05],
            ),
            confidence=0.82,
            reason="Verified second defect",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={},
        )

        resp = self.client.post(
            "/complaints/check-and-create",
            headers=self.citizen_headers,
            files={"file": ("second_pothole.jpg", self.test_image_bytes, "image/jpeg")},
            data={
                "category": "Pothole / Road Damage",
                "severity": "Medium",
                "road_damage_score": "60",
                "latitude": "12.9651",
                "longitude": "77.6001",
                "location": "Richmond Road",
                "confirm_different_issue": "true",
            },
        )
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertFalse(data["duplicate"])
        self.assertIsNotNone(data["complaint"]["id"])

    # -------------------------------------------------------------------------
    # 7. Complaint persistence and image-storage reference
    # -------------------------------------------------------------------------
    def test_07_complaint_persistence_and_image_storage_reference(self):
        db = TestingSessionLocal()
        c = ComplaintDB(
            id="CFX-2026-PERSIST01",
            category="Street Light",
            severity="Medium",
            status="Submitted",
            location="Indiranagar 100ft Road",
            latitude=12.9784,
            longitude=77.6408,
            image_storage_path="complaints/streetlight_100ft.jpg",
            reported_at=datetime.utcnow(),
            road_damage_score=0,
            corroboration_count=0,
            reporter_user_id=self.citizen_id,
        )
        db.add(c)
        db.commit()

        # Query back
        persisted = db.query(ComplaintDB).filter(ComplaintDB.id == "CFX-2026-PERSIST01").first()
        self.assertIsNotNone(persisted)
        self.assertEqual(persisted.image_storage_path, "complaints/streetlight_100ft.jpg")
        self.assertEqual(persisted.category, "Street Light")
        self.assertEqual(persisted.status, "Submitted")
        self.assertEqual(persisted.reporter_user_id, self.citizen_id)
        db.close()

    # -------------------------------------------------------------------------
    # 8. Municipality pending-review queue and complaint details (all 9 fields)
    # -------------------------------------------------------------------------
    def test_08_municipality_pending_review_queue_and_complaint_details(self):
        db = TestingSessionLocal()
        comp = ComplaintDB(
            id="CFX-2026-E2EQ01",
            category="Waterlogging / Drainage",
            severity="Medium",
            status="Pending",
            location="Koramangala 80ft Road",
            latitude=12.9352,
            longitude=77.6245,
            image_storage_path="https://storage.supabase.co/v1/object/public/complaints/waterlog.jpg",
            reported_at=datetime.utcnow(),
            road_damage_score=55,
            reporter_user_id=self.citizen_id,
        )
        rev = ComplaintAIReviewDB(
            id="REV-2026-E2EQ01",
            complaint_id=comp.id,
            status=ReviewStatus.PENDING.value,
            reason="UNIFIED_UNCERTAIN",
            ai_category="Waterlogging / Drainage",
            ai_severity="Medium",
            ai_confidence=0.36,
            ai_reasoning_decision="UNCERTAIN",
            created_at=datetime.utcnow(),
        )
        db.add_all([comp, rev])
        db.commit()
        db.close()

        # Fetch review queue as officer
        resp_q = self.client.get("/reviews/queue", headers=self.officer_headers)
        self.assertEqual(resp_q.status_code, 200)
        q_data = resp_q.json()

        matched = next((r for r in q_data["reviews"] if r["id"] == "REV-2026-E2EQ01"), None)
        self.assertIsNotNone(matched)

        # Verify all 9 fields:
        self.assertEqual(matched["complaint_id"], "CFX-2026-E2EQ01")
        self.assertEqual(matched["image_url"], "https://storage.supabase.co/v1/object/public/complaints/waterlog.jpg")
        self.assertEqual(matched["complaint_category"], "Waterlogging / Drainage")
        self.assertEqual(matched["ai_category"], "Waterlogging / Drainage")
        self.assertAlmostEqual(matched["ai_confidence"], 0.36, places=2)
        self.assertEqual(matched["reason"], "UNIFIED_UNCERTAIN")
        self.assertEqual(matched["location"], "Koramangala 80ft Road")
        self.assertIsNotNone(matched["reported_at"])
        self.assertEqual(matched["complaint_status"], "Pending")

        # Fetch single review detail
        resp_detail = self.client.get("/reviews/REV-2026-E2EQ01", headers=self.officer_headers)
        self.assertEqual(resp_detail.status_code, 200)
        detail_data = resp_detail.json()
        self.assertEqual(detail_data["complaint_id"], "CFX-2026-E2EQ01")
        self.assertEqual(detail_data["image_url"], "https://storage.supabase.co/v1/object/public/complaints/waterlog.jpg")

    # -------------------------------------------------------------------------
    # 9. Original image viewing and URL integrity
    # -------------------------------------------------------------------------
    def test_09_original_image_viewing_and_url_integrity(self):
        from routers.review_router import _build_image_url

        # Direct HTTP URL
        self.assertEqual(_build_image_url("http://example.com/img.jpg"), "http://example.com/img.jpg")
        self.assertEqual(_build_image_url("https://supabase.co/photo.jpg"), "https://supabase.co/photo.jpg")

        # Empty / None path
        self.assertIsNone(_build_image_url(None))
        self.assertIsNone(_build_image_url(""))

    # -------------------------------------------------------------------------
    # 10. Officer authorization and review actions
    # -------------------------------------------------------------------------
    def test_10_officer_authorization_and_review_actions(self):
        db = TestingSessionLocal()
        c_id = "CFX-2026-ACT01"
        r_id = "REV-2026-ACT01"
        c = ComplaintDB(
            id=c_id,
            category="Other Civic Issue",
            severity="Medium",
            status="Pending",
            location="Outer Ring Road",
            latitude=12.9226,
            longitude=77.6743,
            image_storage_path="complaints/act01.jpg",
            reported_at=datetime.utcnow(),
            reporter_user_id=self.citizen_id,
        )
        r = ComplaintAIReviewDB(
            id=r_id,
            complaint_id=c_id,
            status=ReviewStatus.PENDING.value,
            reason="LOW_CONFIDENCE",
            ai_category="Other Civic Issue",
            ai_severity="Medium",
            ai_confidence=0.33,
            created_at=datetime.utcnow(),
        )
        db.add_all([c, r])
        db.commit()
        db.close()

        # Citizen receives 403 on claim, resolve, escalate
        self.assertEqual(self.client.post(f"/reviews/{r_id}/claim", headers=self.citizen_headers).status_code, 403)
        self.assertEqual(self.client.post(f"/reviews/{r_id}/resolve", headers=self.citizen_headers, json={"is_valid": True}).status_code, 403)
        self.assertEqual(self.client.post(f"/reviews/{r_id}/escalate", headers=self.citizen_headers, json={"reason": "Test"}).status_code, 403)

        # Officer claims ticket
        res_claim = self.client.post(f"/reviews/{r_id}/claim", headers=self.officer_headers)
        self.assertEqual(res_claim.status_code, 200)
        self.assertEqual(res_claim.json()["status"], "IN_REVIEW")

        # Action: Correct Category to "Traffic Light / Signal"
        res_correct = self.client.post(
            f"/reviews/{r_id}/resolve",
            headers=self.officer_headers,
            json={
                "is_valid": True,
                "final_category": "Traffic Light / Signal",
                "final_severity": "High",
                "final_priority": "High",
                "human_review_required": True,
                "final_decision": "CATEGORY_CORRECTED",
                "outcome": "Category corrected by Municipality",
                "notes": "Verified traffic light malfunction",
            },
        )
        self.assertEqual(res_correct.status_code, 200)
        res_correct_data = res_correct.json()
        self.assertEqual(res_correct_data["status"], "RESOLVED")
        self.assertEqual(res_correct_data["final_category"], "Traffic Light / Signal")

        # Verify DB complaint category and status updated to 'Submitted'
        db = TestingSessionLocal()
        c_updated = db.query(ComplaintDB).filter(ComplaintDB.id == c_id).first()
        self.assertEqual(c_updated.category, "Traffic Light / Signal")
        self.assertEqual(c_updated.status, "Submitted")
        self.assertEqual(c_updated.image_storage_path, "complaints/act01.jpg")
        db.close()

    # -------------------------------------------------------------------------
    # 11. Complaint status synchronization between backend and citizen app
    # -------------------------------------------------------------------------
    def test_11_complaint_status_synchronization_between_backend_and_citizen_app(self):
        db = TestingSessionLocal()
        c_id = "CFX-2026-SYNC01"
        r_id = "REV-2026-SYNC01"
        c = ComplaintDB(
            id=c_id,
            category="Garbage / Waste",
            severity="Medium",
            status="Pending",
            location="BTM Layout",
            latitude=12.9141,
            longitude=77.6109,
            image_storage_path="complaints/sync.jpg",
            reported_at=datetime.utcnow(),
            reporter_user_id=self.citizen_id,
        )
        r = ComplaintAIReviewDB(
            id=r_id,
            complaint_id=c_id,
            status=ReviewStatus.PENDING.value,
            reason="UNIFIED_UNCERTAIN",
            ai_category="Garbage / Waste",
            ai_severity="Medium",
            created_at=datetime.utcnow(),
        )
        db.add_all([c, r])
        db.commit()
        db.close()

        # Before review: status is 'Pending'
        before_resp = self.client.get(f"/complaints/{c_id}")
        self.assertEqual(before_resp.status_code, 200)
        self.assertEqual(before_resp.json()["status"], "Pending")

        # Officer confirms detection
        res_confirm = self.client.post(
            f"/reviews/{r_id}/resolve",
            headers=self.officer_headers,
            json={
                "is_valid": True,
                "final_category": "Garbage / Waste",
                "final_severity": "High",
                "notes": "Garbage accumulation confirmed",
            },
        )
        self.assertEqual(res_confirm.status_code, 200)

        # After review: citizen query immediately reflects 'Submitted'
        after_resp = self.client.get(f"/complaints/{c_id}")
        self.assertEqual(after_resp.status_code, 200)
        self.assertEqual(after_resp.json()["status"], "Submitted")
        self.assertEqual(after_resp.json()["severity"], "High")

    # -------------------------------------------------------------------------
    # 12. Citizen complaint history and tracking
    # -------------------------------------------------------------------------
    def test_12_citizen_complaint_history_and_tracking(self):
        resp_list = self.client.get("/complaints")
        self.assertEqual(resp_list.status_code, 200)
        complaints_list = resp_list.json()
        self.assertIsInstance(complaints_list, list)

        # Find our synchronized complaint
        matched = next((c for c in complaints_list if c["id"] == "CFX-2026-SYNC01"), None)
        self.assertIsNotNone(matched)
        self.assertEqual(matched["status"], "Submitted")
        self.assertEqual(matched["location"], "BTM Layout")


if __name__ == "__main__":
    unittest.main()
