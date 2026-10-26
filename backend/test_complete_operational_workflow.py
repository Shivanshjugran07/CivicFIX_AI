"""
CivicFix AI — Full Workflow & Action Verification Suite.
Validates the complete citizen-to-officer operational lifecycle using an isolated in-memory DB:
1. Citizen submits an uncertain complaint (Pending Municipal Review).
2. Complaint appears in officer queue (/reviews/officer/complaints).
3. Benchmark review & detail loads with original image & AI predictions.
4. Officer executes review actions:
   - CONFIRMED (resolves review, updates complaint to Submitted)
   - CATEGORY_CORRECTED (updates canonical category, updates complaint to Submitted)
   - INVALID (rejects review, updates complaint status to Rejected)
   - ESCALATE (escalates review, retains Pending complaint)
5. Review persistence & audit history validation.
6. Citizen tracking reflecting updated status.
7. Duplicate detection warning & explicit different-issue confirmation.
"""

import io
import unittest
from datetime import datetime
from unittest.mock import patch
from PIL import Image, ImageDraw
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool
from fastapi.testclient import TestClient

import os
import uuid
import main
from main import (
    app,
    Base,
    ComplaintDB,
    ComplaintAIReviewDB,
    UserDB,
    COMPLAINT_IMAGES_DIR,
    get_db,
    hash_password,
    create_access_token,
)
from ai.review_service import ReviewStatus
from ai.validation_service import (
    ValidationDecisionState,
    CivicValidationResult,
    DetectionDetail,
)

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


def create_test_image_bytes():
    img = Image.new("RGB", (200, 200), color=(220, 220, 220))
    draw = ImageDraw.Draw(img)
    draw.rectangle((40, 40, 160, 160), fill=(80, 80, 80))
    buf = io.BytesIO()
    img.save(buf, format="JPEG")
    return buf.getvalue()


class TestCompleteOperationalWorkflow(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        app.dependency_overrides[get_db] = override_get_db
        Base.metadata.create_all(bind=test_engine)
        cls.client = TestClient(app)

        db = TestingSessionLocal()
        cls.citizen_id = "user_citizen_flow"
        cls.officer_id = "user_officer_flow"

        cls.citizen = UserDB(
            id=cls.citizen_id,
            name="Rahul Citizen",
            email="rahul.citizen@example.com",
            hashed_password=hash_password("CitizenPass123!"),
            role="citizen",
            is_verified=True,
        )
        cls.officer = UserDB(
            id=cls.officer_id,
            name="Officer Verma",
            email="verma@civicfix.gov",
            hashed_password=hash_password("OfficerPass123!"),
            role="municipality",
            is_verified=True,
        )
        db.add_all([cls.citizen, cls.officer])
        db.commit()
        db.close()

        cls.citizen_token = create_access_token({"sub": cls.citizen_id, "role": "citizen"})
        cls.officer_token = create_access_token({"sub": cls.officer_id, "role": "municipality"})

        cls.citizen_headers = {"Authorization": f"Bearer {cls.citizen_token}"}
        cls.officer_headers = {"Authorization": f"Bearer {cls.officer_token}"}

        cls._orig_supabase_url = main.SUPABASE_URL
        cls._orig_supabase_key = main.SUPABASE_SERVICE_ROLE_KEY
        cls._orig_app_env = main.APP_ENV
        main.SUPABASE_URL = ""
        main.SUPABASE_SERVICE_ROLE_KEY = ""
        main.APP_ENV = "development"

    @classmethod
    def tearDownClass(cls):
        main.SUPABASE_URL = cls._orig_supabase_url
        main.SUPABASE_SERVICE_ROLE_KEY = cls._orig_supabase_key
        main.APP_ENV = cls._orig_app_env
        Base.metadata.drop_all(bind=test_engine)
        app.dependency_overrides.pop(get_db, None)

    def test_workflow_confirmed_action(self):
        """Workflow: Uncertain complaint -> Officer Confirms -> Status becomes Submitted."""
        db = TestingSessionLocal()
        c_id = "CFX-2026-WF-CONFIRM"
        r_id = "REV-2026-WF-CONFIRM"
        comp = ComplaintDB(
            id=c_id,
            category="Pothole / Road Damage",
            severity="Medium",
            status="Pending",
            location="Connaught Place Outer Circle",
            latitude=28.6315,
            longitude=77.2167,
            image_storage_path="https://storage.supabase.co/v1/object/public/complaints/cp_pothole.jpg",
            reported_at=datetime.utcnow(),
            reporter_user_id=self.citizen_id,
        )
        rev = ComplaintAIReviewDB(
            id=r_id,
            complaint_id=c_id,
            status=ReviewStatus.PENDING.value,
            reason="LOW_CONFIDENCE",
            ai_category="Pothole / Road Damage",
            ai_severity="Medium",
            ai_confidence=0.38,
            ai_reasoning_decision="UNCERTAIN",
            created_at=datetime.utcnow(),
        )
        db.add_all([comp, rev])
        db.commit()
        db.close()

        # 1. Verify complaint appears in officer queue under pending_municipal_review
        resp_q = self.client.get(
            "/reviews/officer/complaints?filter=pending_municipal_review",
            headers=self.officer_headers,
        )
        self.assertEqual(resp_q.status_code, 200)
        items = resp_q.json()["complaints"]
        matched = next((c for c in items if c["id"] == c_id), None)
        self.assertIsNotNone(matched, "Complaint must appear in pending municipal review queue")
        self.assertEqual(matched["image_url"], "https://storage.supabase.co/v1/object/public/complaints/cp_pothole.jpg")

        # 2. Officer inspects details via /reviews/complaint/{c_id}
        resp_detail = self.client.get(f"/reviews/complaint/{c_id}", headers=self.officer_headers)
        self.assertEqual(resp_detail.status_code, 200)
        detail = resp_detail.json()
        self.assertEqual(detail["review_id"], r_id)
        self.assertEqual(detail["ai_analysis"]["detected_category"], "Pothole / Road Damage")
        self.assertEqual(detail["image_storage_path"], "https://storage.supabase.co/v1/object/public/complaints/cp_pothole.jpg")

        # 3. Officer claims ticket
        resp_claim = self.client.post(f"/reviews/{r_id}/claim", headers=self.officer_headers)
        self.assertEqual(resp_claim.status_code, 200)
        self.assertEqual(resp_claim.json()["status"], "IN_REVIEW")

        # 4. Officer confirms detection
        resp_res = self.client.post(
            f"/reviews/{r_id}/resolve",
            headers=self.officer_headers,
            json={
                "is_valid": True,
                "final_decision": "CONFIRMED",
                "final_category": "Pothole / Road Damage",
                "final_severity": "High",
                "final_priority": "High",
                "human_review_required": True,
                "outcome": "Confirmed by Municipal Review",
                "notes": "Verified visually by municipal inspector",
            },
        )
        self.assertEqual(resp_res.status_code, 200)
        resolved_data = resp_res.json()
        self.assertEqual(resolved_data["status"], "RESOLVED")
        self.assertEqual(resolved_data["final_decision"], "VALID")
        self.assertEqual(resolved_data["final_severity"], "High")

        # 5. Check citizen complaint tracking reflects updated status 'Submitted'
        resp_cit = self.client.get(f"/complaints/{c_id}", headers=self.citizen_headers)
        self.assertEqual(resp_cit.status_code, 200)
        cit_data = resp_cit.json()
        self.assertEqual(cit_data["status"], "Submitted")
        self.assertEqual(cit_data["severity"], "High")

        # 6. Check database model directly preserves image storage path
        db = TestingSessionLocal()
        c_db = db.query(ComplaintDB).filter(ComplaintDB.id == c_id).first()
        self.assertEqual(c_db.image_storage_path, "https://storage.supabase.co/v1/object/public/complaints/cp_pothole.jpg")
        db.close()

    def test_workflow_category_corrected_action(self):
        """Workflow: Uncertain complaint -> Officer corrects category -> Saved & updated."""
        db = TestingSessionLocal()
        c_id = "CFX-2026-WF-CORRECT"
        r_id = "REV-2026-WF-CORRECT"
        comp = ComplaintDB(
            id=c_id,
            category="Other Civic Issue",
            severity="Low",
            status="Pending",
            location="Barakhamba Road",
            latitude=28.6295,
            longitude=77.2255,
            image_storage_path="complaints/leak.jpg",
            reported_at=datetime.utcnow(),
            reporter_user_id=self.citizen_id,
        )
        rev = ComplaintAIReviewDB(
            id=r_id,
            complaint_id=c_id,
            status=ReviewStatus.PENDING.value,
            reason="LOW_CONFIDENCE",
            ai_category="Other Civic Issue",
            ai_severity="Low",
            ai_confidence=0.25,
            created_at=datetime.utcnow(),
        )
        db.add_all([comp, rev])
        db.commit()
        db.close()

        # Officer corrects category to canonical "Water Leakage"
        resp_res = self.client.post(
            f"/reviews/{r_id}/resolve",
            headers=self.officer_headers,
            json={
                "is_valid": True,
                "final_decision": "CATEGORY_CORRECTED",
                "final_category": "Water Leakage",
                "final_severity": "Medium",
                "final_priority": "Medium",
                "human_review_required": True,
                "outcome": "Category corrected by Municipality",
                "notes": "Clearly a pipeline burst, correcting to Water Leakage",
            },
        )
        self.assertEqual(resp_res.status_code, 200)
        self.assertEqual(resp_res.json()["final_category"], "Water Leakage")

        # Citizen tracking immediately reflects Water Leakage and Submitted
        resp_cit = self.client.get(f"/complaints/{c_id}", headers=self.citizen_headers)
        self.assertEqual(resp_cit.status_code, 200)
        self.assertEqual(resp_cit.json()["category"], "Water Leakage")
        self.assertEqual(resp_cit.json()["status"], "Submitted")

    def test_workflow_reject_false_positive_action(self):
        """Workflow: Non-defect submission -> Officer rejects FP with reason -> Rejected."""
        db = TestingSessionLocal()
        c_id = "CFX-2026-WF-REJECT"
        r_id = "REV-2026-WF-REJECT"
        comp = ComplaintDB(
            id=c_id,
            category="Garbage / Waste",
            severity="Low",
            status="Pending",
            location="Janpath Road",
            latitude=28.6200,
            longitude=77.2180,
            image_storage_path="complaints/clean_lawn.jpg",
            reported_at=datetime.utcnow(),
            reporter_user_id=self.citizen_id,
        )
        rev = ComplaintAIReviewDB(
            id=r_id,
            complaint_id=c_id,
            status=ReviewStatus.PENDING.value,
            reason="UNIFIED_UNCERTAIN",
            ai_category="Garbage / Waste",
            ai_severity="Low",
            created_at=datetime.utcnow(),
        )
        db.add_all([comp, rev])
        db.commit()
        db.close()

        # Officer rejects with reason
        resp_res = self.client.post(
            f"/reviews/{r_id}/resolve",
            headers=self.officer_headers,
            json={
                "is_valid": False,
                "final_decision": "INVALID",
                "reason": "Not a municipal issue",
                "notes": "Private garden area, no municipal garbage present",
                "outcome": "Rejected as False Positive / Non-Defect",
            },
        )
        self.assertEqual(resp_res.status_code, 200)
        self.assertEqual(resp_res.json()["status"], "REJECTED")

        # Citizen tracking reflects Rejected
        resp_cit = self.client.get(f"/complaints/{c_id}", headers=self.citizen_headers)
        self.assertEqual(resp_cit.status_code, 200)
        self.assertEqual(resp_cit.json()["status"], "Rejected")

        # Database verification: image reference remains safely intact
        db = TestingSessionLocal()
        c_db = db.query(ComplaintDB).filter(ComplaintDB.id == c_id).first()
        self.assertEqual(c_db.image_storage_path, "complaints/clean_lawn.jpg")
        db.close()

    def test_workflow_escalate_survey_action(self):
        """Workflow: Blurry photo -> Officer marks for on-site survey -> Escalated & Pending."""
        db = TestingSessionLocal()
        c_id = "CFX-2026-WF-SURVEY"
        r_id = "REV-2026-WF-SURVEY"
        comp = ComplaintDB(
            id=c_id,
            category="Drainage / Sewer",
            severity="Medium",
            status="Pending",
            location="Mandir Marg",
            latitude=28.6250,
            longitude=77.2000,
            image_storage_path="complaints/blurry_drain.jpg",
            reported_at=datetime.utcnow(),
            reporter_user_id=self.citizen_id,
        )
        rev = ComplaintAIReviewDB(
            id=r_id,
            complaint_id=c_id,
            status=ReviewStatus.PENDING.value,
            reason="LOW_CONFIDENCE",
            ai_category="Drainage / Sewer",
            ai_severity="Medium",
            created_at=datetime.utcnow(),
        )
        db.add_all([comp, rev])
        db.commit()
        db.close()

        # Officer escalates for physical on-site survey
        resp_esc = self.client.post(
            f"/reviews/{r_id}/escalate",
            headers=self.officer_headers,
            json={
                "reason": "On-Site Survey Required: Blurry / Unclear image",
                "notes": "Field team must inspect physical drain depth and blockage",
            },
        )
        self.assertEqual(resp_esc.status_code, 200)
        self.assertEqual(resp_esc.json()["status"], "ESCALATED")

        # Complaint status remains Pending
        resp_cit = self.client.get(f"/complaints/{c_id}", headers=self.citizen_headers)
        self.assertEqual(resp_cit.status_code, 200)
        self.assertEqual(resp_cit.json()["status"], "Pending")

    @patch("main.find_nearest_road")
    @patch("ai.validation_service.validate_civic_image")
    def test_duplicate_warning_and_confirm_different_issue(self, mock_validate, mock_road):
        """Duplicate warning returns existing complaint; confirming different issue succeeds."""
        import imagehash
        mock_road.return_value = {
            "valid": True,
            "near_road": True,
            "distance_meters": 5.0,
            "road_name": "Ashoka Road",
        }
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
                confidence=0.85,
                bbox_xyxy=[10.0, 10.0, 50.0, 50.0],
                bbox_normalized=[0.01, 0.01, 0.05, 0.05],
            ),
            confidence=0.85,
            reason="Verified detection",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=0.40,
            timings={},
        )

        db = TestingSessionLocal()
        test_img = create_test_image_bytes()
        pil_img = Image.open(io.BytesIO(test_img))
        img_hash = str(imagehash.phash(pil_img))

        parent_c = ComplaintDB(
            id="CFX-2026-PARENT-01",
            category="Pothole / Road Damage",
            severity="High",
            status="In Progress",
            location="Ashoka Road",
            latitude=28.6210,
            longitude=77.2140,
            image_hash=img_hash,
            image_storage_path="complaints/ashoka.jpg",
            reported_at=datetime.utcnow(),
            corroboration_count=0,
            reporter_user_id=self.citizen_id,
        )
        db.add(parent_c)
        db.commit()
        db.close()

        # 1. Check duplicate at same location & category -> Returns warning
        resp_dup = self.client.post(
            "/complaints/check-duplicate",
            headers=self.citizen_headers,
            files={"file": ("report.jpg", test_img, "image/jpeg")},
            data={
                "category": "Pothole / Road Damage",
                "latitude": "28.62105",
                "longitude": "77.21405",
            },
        )
        self.assertEqual(resp_dup.status_code, 200)
        dup_data = resp_dup.json()
        self.assertTrue(dup_data["has_duplicate"])
        self.assertEqual(dup_data["existing_complaint"]["id"], "CFX-2026-PARENT-01")

        # 2. Citizen confirms genuinely different issue (confirm_different_issue=true)
        # Bypasses duplication and creates distinct complaint
        resp_create = self.client.post(
            "/complaints/check-and-create",
            headers=self.citizen_headers,
            files={"file": ("distinct.jpg", test_img, "image/jpeg")},
            data={
                "category": "Pothole / Road Damage",
                "severity": "High",
                "road_damage_score": "75",
                "latitude": "28.62105",
                "longitude": "77.21405",
                "location": "Ashoka Road - Northbound Lane",
                "confirm_different_issue": "true",
            },
        )
        self.assertEqual(resp_create.status_code, 200)
        create_data = resp_create.json()
        self.assertFalse(create_data["duplicate"])
        self.assertNotEqual(create_data["complaint"]["id"], "CFX-2026-PARENT-01")
        self.assertEqual(create_data["complaint"]["location"], "Ashoka Road - Northbound Lane")

        stored_path = create_data["complaint"].get("image_storage_path")
        if stored_path:
            rel_path = stored_path[len("complaints/"):] if stored_path.startswith("complaints/") else stored_path
            disk_path = os.path.join(COMPLAINT_IMAGES_DIR, *rel_path.split("/"))
            if os.path.exists(disk_path):
                os.remove(disk_path)

    def test_evidence_integrity_missing_image_returns_404_with_diagnostic(self):
        """
        Evidence Integrity Rule:
        When a complaint has no persisted image (image_storage_path is null or missing),
        the system must NEVER substitute a fake or benchmark image.
        It must return 404 with 'Original citizen image unavailable' and keep
        all supervisory / review workflows functional.
        """
        c_id = f"CFX-2026-NOIMG-{uuid.uuid4().hex[:4].upper()}"
        r_id = f"REV-2026-NOIMG-{uuid.uuid4().hex[:4].upper()}"
        db = TestingSessionLocal()
        comp = ComplaintDB(
            id=c_id,
            category="Street Light",
            severity="Medium",
            status="Pending",
            location="MG Road Pole 42",
            latitude=28.62,
            longitude=77.21,
            image_storage_path=None,  # Null storage path like CFX-2026-54BD32
            reported_at=datetime.utcnow(),
            reporter_user_id=self.citizen_id,
        )
        rev = ComplaintAIReviewDB(
            id=r_id,
            complaint_id=c_id,
            status=ReviewStatus.PENDING.value,
            reason="LOW_CONFIDENCE",
            ai_category="Street Light",
            ai_severity="Medium",
            ai_confidence=0.35,
            created_at=datetime.utcnow(),
        )
        db.add_all([comp, rev])
        db.commit()
        db.close()

        # 1. Image endpoint returns 404 with explicit "Original citizen image unavailable" diagnostic
        resp_img = self.client.get(f"/complaints/{c_id}/image", headers=self.officer_headers)
        self.assertEqual(resp_img.status_code, 404)
        detail = resp_img.json().get("detail", "")
        self.assertIn("Original citizen image unavailable", detail)
        self.assertIn("image_storage_path is null", detail)

        # 2. Officer inspection endpoint returns 200 with image_url = None and full complaint metadata
        resp_detail = self.client.get(f"/reviews/complaint/{c_id}", headers=self.officer_headers)
        self.assertEqual(resp_detail.status_code, 200)
        detail_data = resp_detail.json()
        self.assertEqual(detail_data["complaint_id"], c_id)
        self.assertEqual(detail_data["category"], "Street Light")
        self.assertIsNone(detail_data["image_url"])
        self.assertEqual(detail_data["ai_analysis"]["detected_category"], "Street Light")

        # 3. Officer supervisory and review action succeeds normally
        resp_resolve = self.client.post(
            f"/reviews/{r_id}/resolve",
            headers=self.officer_headers,
            json={
                "is_valid": True,
                "final_decision": "DETECTION_CONFIRMED",
                "final_category": "Street Light",
                "final_severity": "Medium",
                "final_priority": "Medium",
                "human_review_required": True,
                "outcome": "Confirmed by Municipal Officer",
            },
        )
        self.assertEqual(resp_resolve.status_code, 200)

    def test_authentic_image_retrieval_serves_citizen_bytes(self):
        """
        Authentic Image Retrieval:
        When a complaint image exists on disk, GET /complaints/{id}/image serves
        the genuine original image bytes with image/jpeg or image/png content type.
        """
        c_id = f"CFX-2026-IMG-{uuid.uuid4().hex[:4].upper()}"
        db = TestingSessionLocal()
        rel_filename = f"{c_id}.jpg"
        full_path = os.path.join(COMPLAINT_IMAGES_DIR, rel_filename)
        fake_jpeg_bytes = b"\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00\xff\xdb"
        with open(full_path, "wb") as f:
            f.write(fake_jpeg_bytes)

        try:
            comp = ComplaintDB(
                id=c_id,
                category="Pothole / Road Damage",
                severity="High",
                status="Submitted",
                location="Connaught Place Outer Circle",
                latitude=28.632,
                longitude=77.218,
                image_storage_path=rel_filename,
                reported_at=datetime.utcnow(),
                reporter_user_id=self.citizen_id,
            )
            db.add(comp)
            db.commit()

            resp = self.client.get(f"/complaints/{c_id}/image", headers=self.officer_headers)
            self.assertEqual(resp.status_code, 200)
            self.assertEqual(resp.content, fake_jpeg_bytes)
            self.assertIn("image/jpeg", resp.headers.get("content-type", ""))

            # Verify image_url is generated as local backend endpoint rather than dead external Supabase URL
            resp_comp = self.client.get(f"/complaints/{c_id}", headers=self.officer_headers)
            self.assertEqual(resp_comp.status_code, 200)
            self.assertEqual(resp_comp.json()["image_url"], f"/complaints/{c_id}/image")
        finally:
            db.close()
            if os.path.exists(full_path):
                os.remove(full_path)


if __name__ == "__main__":
    unittest.main()
