"""
CivicFix AI — Phase 3 Municipality Dashboard Review Workflow Test Suite.

Verifies:
1. Review queue listing returns all real complaint metadata, including original photo URL.
2. Single review ticket retrieval includes linked complaint metadata and image URL.
3. Strict officer RBAC: Citizens receive HTTP 403 on all review endpoints; officers/admins succeed.
4. Confirm Detection: Authorized officer confirms AI detection, updating complaint to 'Submitted'.
5. Correct Category: Officer corrects complaint to each of the 7 canonical categories.
6. Reject Prediction / False Positive: Officer rejects non-defect; complaint transitions to 'Rejected'
   without deleting records or images.
7. Mark Uncertain / On-Site Survey: Officer flags ticket for physical survey; complaint stays 'Pending'.
8. Non-deletion & Data Safety: Resolving/rejecting never creates duplicates, never deletes complaints or photos.
"""

import os
import unittest
from datetime import datetime
from unittest.mock import patch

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
    hash_password,
    create_access_token,
)
from ai.review_service import ReviewStatus
from ai.category_mapping import CANONICAL_APP_CATEGORIES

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


class TestPhase3MunicipalityReview(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        app.dependency_overrides[get_db] = override_get_db
        Base.metadata.create_all(bind=test_engine)
        cls.client = TestClient(app)

        # Create test users: Officer, Admin, Citizen
        db = TestingSessionLocal()
        cls.officer_id = "usr-officer-01"
        cls.admin_id = "usr-admin-01"
        cls.citizen_id = "usr-citizen-01"

        officer_user = UserDB(
            id=cls.officer_id,
            name="Officer Priya",
            email="officer.priya@civicfix.gov",
            hashed_password=hash_password("SecureOfficer123!"),
            role="municipality",
            is_verified=True,
        )
        admin_user = UserDB(
            id=cls.admin_id,
            name="Admin Sharma",
            email="admin.sharma@civicfix.gov",
            hashed_password=hash_password("SecureAdmin123!"),
            role="admin",
            is_verified=True,
        )
        citizen_user = UserDB(
            id=cls.citizen_id,
            name="Citizen Rahul",
            email="rahul.citizen@example.com",
            hashed_password=hash_password("CitizenPass123!"),
            role="citizen",
            is_verified=True,
        )
        other_officer = UserDB(
            id="usr-officer-99",
            name="Officer Dev",
            email="dev.officer@civicfix.gov",
            hashed_password=hash_password("DevPass123!"),
            role="municipality",
            is_verified=True,
        )
        db.add_all([officer_user, admin_user, citizen_user, other_officer])
        db.commit()
        db.close()

        cls.officer_token = create_access_token({"sub": cls.officer_id, "role": "municipality"})
        cls.admin_token = create_access_token({"sub": cls.admin_id, "role": "admin"})
        cls.citizen_token = create_access_token({"sub": cls.citizen_id, "role": "citizen"})

        cls.officer_headers = {"Authorization": f"Bearer {cls.officer_token}"}
        cls.admin_headers = {"Authorization": f"Bearer {cls.admin_token}"}
        cls.citizen_headers = {"Authorization": f"Bearer {cls.citizen_token}"}

    @classmethod
    def tearDownClass(cls):
        Base.metadata.drop_all(bind=test_engine)
        app.dependency_overrides.pop(get_db, None)

    def _create_sample_complaint_and_review(
        self,
        complaint_id="CFX-2026-P3TEST01",
        review_id="REV-2026-P3TEST01",
        category="Pothole / Road Damage",
        status="Pending",
        image_path="complaints/test_road.jpg",
        location="123 MG Road, Ward 4",
        reason="LOW_CONFIDENCE",
        ai_category="Pothole / Road Damage",
        ai_confidence=0.35,
    ):
        db = TestingSessionLocal()
        c = ComplaintDB(
            id=complaint_id,
            category=category,
            severity="Medium",
            status=status,
            location=location,
            latitude=12.9716,
            longitude=77.5946,
            image_storage_path=image_path,
            reported_at=datetime.utcnow(),
            road_damage_score=45,
            reporter_user_id=self.citizen_id,
        )
        r = ComplaintAIReviewDB(
            id=review_id,
            complaint_id=complaint_id,
            status=ReviewStatus.PENDING.value,
            reason=reason,
            ai_category=ai_category,
            ai_severity="Medium",
            ai_confidence=ai_confidence,
            ai_reasoning_decision="UNCERTAIN",
            created_at=datetime.utcnow(),
        )
        db.add(c)
        db.add(r)
        db.commit()
        db.close()
        return complaint_id, review_id

    # -------------------------------------------------------------
    # Test 1: Review Queue Listing with Real Complaint & Photo URL
    # -------------------------------------------------------------
    def test_01_review_queue_listing_contains_real_complaint_and_photo_url(self):
        c_id, r_id = self._create_sample_complaint_and_review(
            complaint_id="CFX-2026-Q01",
            review_id="REV-2026-Q01",
            category="Pothole / Road Damage",
            image_path="https://storage.supabase.co/v1/object/public/complaints/q01.jpg",
            location="Brigade Road, Ward 2",
        )

        res = self.client.get("/reviews/queue", headers=self.officer_headers)
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertIn("reviews", data)
        self.assertGreaterEqual(data["total"], 1)

        matched = next((rev for rev in data["reviews"] if rev["id"] == r_id), None)
        self.assertIsNotNone(matched)
        self.assertEqual(matched["complaint_id"], c_id)
        self.assertEqual(matched["image_url"], "https://storage.supabase.co/v1/object/public/complaints/q01.jpg")
        self.assertEqual(matched["location"], "Brigade Road, Ward 2")
        self.assertEqual(matched["complaint_category"], "Pothole / Road Damage")
        self.assertEqual(matched["complaint_status"], "Pending")
        self.assertIsNotNone(matched["reported_at"])
        self.assertEqual(matched["ai_category"], "Pothole / Road Damage")
        self.assertEqual(matched["reason"], "LOW_CONFIDENCE")

        # Nested complaint dict check
        self.assertIn("complaint", matched)
        self.assertEqual(matched["complaint"]["id"], c_id)
        self.assertEqual(matched["complaint"]["image_url"], "https://storage.supabase.co/v1/object/public/complaints/q01.jpg")

    # -------------------------------------------------------------
    # Test 2: Single Review Ticket Retrieval
    # -------------------------------------------------------------
    def test_02_get_single_review_ticket_returns_enriched_complaint_data(self):
        c_id, r_id = self._create_sample_complaint_and_review(
            complaint_id="CFX-2026-S01",
            review_id="REV-2026-S01",
            category="Garbage / Waste",
            image_path="https://storage.supabase.co/v1/object/public/complaints/garbage.jpg",
            location="Commercial Street, Ward 1",
            ai_category="Garbage / Waste",
            ai_confidence=0.38,
        )

        res = self.client.get(f"/reviews/{r_id}", headers=self.officer_headers)
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertEqual(data["id"], r_id)
        self.assertEqual(data["complaint_id"], c_id)
        self.assertEqual(data["location"], "Commercial Street, Ward 1")
        self.assertEqual(data["image_url"], "https://storage.supabase.co/v1/object/public/complaints/garbage.jpg")
        self.assertEqual(data["complaint_category"], "Garbage / Waste")
        self.assertAlmostEqual(data["ai_confidence"], 0.38, places=2)

    # -------------------------------------------------------------
    # Test 3: Officer RBAC Enforcement — Citizens Blocked (403)
    # -------------------------------------------------------------
    def test_03_citizen_is_blocked_from_all_review_endpoints(self):
        c_id, r_id = self._create_sample_complaint_and_review(
            complaint_id="CFX-2026-RBAC",
            review_id="REV-2026-RBAC",
        )

        # GET /reviews/queue
        res_queue = self.client.get("/reviews/queue", headers=self.citizen_headers)
        self.assertEqual(res_queue.status_code, 403)

        # GET /reviews/{id}
        res_detail = self.client.get(f"/reviews/{r_id}", headers=self.citizen_headers)
        self.assertEqual(res_detail.status_code, 403)

        # POST /reviews/{id}/claim
        res_claim = self.client.post(f"/reviews/{r_id}/claim", headers=self.citizen_headers)
        self.assertEqual(res_claim.status_code, 403)

        # POST /reviews/{id}/resolve
        res_resolve = self.client.post(
            f"/reviews/{r_id}/resolve",
            headers=self.citizen_headers,
            json={
                "is_valid": True,
                "final_category": "Pothole / Road Damage",
                "final_severity": "High",
                "final_priority": "High",
                "human_review_required": True,
            },
        )
        self.assertEqual(res_resolve.status_code, 403)

        # POST /reviews/{id}/escalate
        res_esc = self.client.post(
            f"/reviews/{r_id}/escalate",
            headers=self.citizen_headers,
            json={"reason": "Citizen attempt"},
        )
        self.assertEqual(res_esc.status_code, 403)

    # -------------------------------------------------------------
    # Test 4: Confirm AI Detection Action
    # -------------------------------------------------------------
    def test_04_officer_confirms_ai_detection_updates_complaint_to_submitted(self):
        c_id, r_id = self._create_sample_complaint_and_review(
            complaint_id="CFX-2026-CONFIRM01",
            review_id="REV-2026-CONFIRM01",
            category="Street Light",
            status="Pending",
            ai_category="Street Light",
        )

        res = self.client.post(
            f"/reviews/{r_id}/resolve",
            headers=self.officer_headers,
            json={
                "is_valid": True,
                "final_category": "Street Light",
                "final_severity": "High",
                "final_priority": "High",
                "human_review_required": True,
                "final_decision": "CONFIRMED",
                "outcome": "Confirmed by Municipal Review",
                "notes": "Verified street light failure by municipal inspector",
            },
        )
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertEqual(data["status"], "RESOLVED")
        self.assertEqual(data["final_decision"], "VALID")
        self.assertEqual(data["final_category"], "Street Light")
        self.assertEqual(data["final_severity"], "High")

        # Verify DB state of linked complaint: status should be 'Submitted'
        db = TestingSessionLocal()
        complaint = db.query(ComplaintDB).filter(ComplaintDB.id == c_id).first()
        self.assertIsNotNone(complaint)
        self.assertEqual(complaint.status, "Submitted")
        self.assertEqual(complaint.category, "Street Light")
        self.assertEqual(complaint.severity, "High")
        # Ensure image storage path is intact
        self.assertEqual(complaint.image_storage_path, "complaints/test_road.jpg")
        db.close()

    # -------------------------------------------------------------
    # Test 5: Correct Category to Each of 7 Canonical Categories
    # -------------------------------------------------------------
    def test_05_category_correction_across_all_canonical_categories(self):
        for idx, target_category in enumerate(CANONICAL_APP_CATEGORIES):
            c_id, r_id = self._create_sample_complaint_and_review(
                complaint_id=f"CFX-2026-CAT-{idx}",
                review_id=f"REV-2026-CAT-{idx}",
                category="Other Civic Issue",
                status="Pending",
            )

            res = self.client.post(
                f"/reviews/{r_id}/resolve",
                headers=self.officer_headers,
                json={
                    "is_valid": True,
                    "final_category": target_category,
                    "final_severity": "Medium",
                    "final_priority": "Low",
                    "human_review_required": True,
                    "final_decision": "CATEGORY_CORRECTED",
                    "outcome": "Category corrected by Municipality",
                    "notes": f"Reclassified to canonical category {target_category}",
                },
            )
            self.assertEqual(res.status_code, 200, f"Failed for category: {target_category}")
            data = res.json()
            self.assertEqual(data["status"], "RESOLVED")
            self.assertEqual(data["final_category"], target_category)

            # DB check
            db = TestingSessionLocal()
            c = db.query(ComplaintDB).filter(ComplaintDB.id == c_id).first()
            self.assertEqual(c.status, "Submitted")
            self.assertEqual(c.category, target_category)
            db.close()

        # Negative test: Non-canonical category rejected
        c_bad, r_bad = self._create_sample_complaint_and_review(
            complaint_id="CFX-2026-CAT-BAD",
            review_id="REV-2026-CAT-BAD",
        )
        res_bad = self.client.post(
            f"/reviews/{r_bad}/resolve",
            headers=self.officer_headers,
            json={
                "is_valid": True,
                "final_category": "Alien UFO Damage",
                "final_severity": "High",
            },
        )
        self.assertEqual(res_bad.status_code, 422)

    # -------------------------------------------------------------
    # Test 6: Reject Prediction / False Positive
    # -------------------------------------------------------------
    def test_06_officer_rejects_false_positive_transitions_to_rejected_without_deletion(self):
        c_id, r_id = self._create_sample_complaint_and_review(
            complaint_id="CFX-2026-REJECT01",
            review_id="REV-2026-REJECT01",
            category="Pothole / Road Damage",
            status="Pending",
            image_path="complaints/non_defect_pavement.jpg",
        )

        res = self.client.post(
            f"/reviews/{r_id}/resolve",
            headers=self.officer_headers,
            json={
                "is_valid": False,
                "final_decision": "INVALID",
                "reason": "Not a civic defect / Normal pavement texture",
                "notes": "Inspected photo closely; surface variation is within standard tolerances.",
                "outcome": "Rejected as False Positive / Non-Defect",
            },
        )
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertEqual(data["status"], "REJECTED")
        self.assertEqual(data["final_decision"], "INVALID")

        # Verify DB: Complaint is NOT deleted, status is 'Rejected', image is preserved
        db = TestingSessionLocal()
        c = db.query(ComplaintDB).filter(ComplaintDB.id == c_id).first()
        self.assertIsNotNone(c)
        self.assertEqual(c.status, "Rejected")
        self.assertEqual(c.image_storage_path, "complaints/non_defect_pavement.jpg")
        # Ensure only 1 complaint exists (no duplicate generated)
        all_matches = db.query(ComplaintDB).filter(ComplaintDB.id == c_id).all()
        self.assertEqual(len(all_matches), 1)
        db.close()

    # -------------------------------------------------------------
    # Test 7: Mark Uncertain / On-Site Survey (Escalation)
    # -------------------------------------------------------------
    def test_07_officer_marks_uncertain_for_on_site_survey_leaves_complaint_pending(self):
        c_id, r_id = self._create_sample_complaint_and_review(
            complaint_id="CFX-2026-SURVEY01",
            review_id="REV-2026-SURVEY01",
            status="Pending",
        )

        res = self.client.post(
            f"/reviews/{r_id}/escalate",
            headers=self.officer_headers,
            json={
                "reason": "On-Site Survey: Night photo is severely shadowed and inconclusive",
                "notes": "Field engineer dispatched to verify water leakage valve on-site.",
            },
        )
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertEqual(data["status"], "ESCALATED")

        # DB check: Complaint status remains 'Pending' for physical inspection discovery
        db = TestingSessionLocal()
        c = db.query(ComplaintDB).filter(ComplaintDB.id == c_id).first()
        self.assertIsNotNone(c)
        self.assertEqual(c.status, "Pending")
        db.close()

    # -------------------------------------------------------------
    # Test 8: Data Safety & Duplicate Protection
    # -------------------------------------------------------------
    def test_08_claim_and_multiple_actions_safeguard_complaint_integrity(self):
        c_id, r_id = self._create_sample_complaint_and_review(
            complaint_id="CFX-2026-SAFE01",
            review_id="REV-2026-SAFE01",
        )

        # Claim ticket
        res_claim = self.client.post(f"/reviews/{r_id}/claim", headers=self.officer_headers)
        self.assertEqual(res_claim.status_code, 200)
        self.assertEqual(res_claim.json()["status"], "IN_REVIEW")
        self.assertEqual(res_claim.json()["reviewer_id"], self.officer_id)

        # Other reviewer cannot resolve claimed ticket
        other_officer_token = create_access_token({"sub": "usr-officer-99", "role": "municipality"})
        res_conflict = self.client.post(
            f"/reviews/{r_id}/resolve",
            headers={"Authorization": f"Bearer {other_officer_token}"},
            json={
                "is_valid": True,
                "final_category": "Pothole / Road Damage",
                "final_severity": "High",
            },
        )
        self.assertEqual(res_conflict.status_code, 422)

        # Admin CAN resolve claimed ticket (admin override)
        res_admin = self.client.post(
            f"/reviews/{r_id}/resolve",
            headers=self.admin_headers,
            json={
                "is_valid": True,
                "final_category": "Pothole / Road Damage",
                "final_severity": "High",
                "notes": "Admin arbitration resolution",
            },
        )
        self.assertEqual(res_admin.status_code, 200)
        self.assertEqual(res_admin.json()["status"], "RESOLVED")


if __name__ == "__main__":
    unittest.main()
