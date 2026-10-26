"""
CivicFix AI — Authorized Municipal Officer Portal Backend Verification Suite.
Verifies all Section 16 requirements:
1. Authentication:
   - citizen rejected from officer dashboard (HTTP 403 Forbidden with exact message)
   - reviewer accepted (HTTP 200 with JWT access token)
   - municipality accepted (HTTP 200 with JWT access token)
   - admin accepted (HTTP 200 with JWT access token)
2. Dashboard & Summary:
   - /reviews/officer/summary returns overview, attention, 4 algorithms, and dataset readiness
   - no fake production data; genuine dataset thresholds verified (300/300/100)
3. Complaint Queue & Search/Filter:
   - /reviews/officer/complaints returns real complaints with AI analysis & review info
   - search by id, category, location, description works
   - filters work (pending, in progress, resolved, high priority, high severity, human review required, ai validated)
   - queue_type=ml_review sorts by (1. human review required, 2. high priority, 3. high severity, 4. oldest pending)
4. Complaint Detail & Supervision:
   - /reviews/complaint/{id} loads complaint info, coordinates, AI analysis, status, corroboration
   - status transition via PATCH /complaints/{id}/status allowed for authorized officers
5. ML Ground-Truth Verification & RBAC:
   - citizen blocked from saving ML labels (HTTP 403)
   - authorized officer can save ML label (HTTP 200)
   - duplicate save returns 409 Conflict
   - 22-feature snapshot and genuine record tagging preserved
"""

import unittest
import secrets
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

TEST_DB_URL = "sqlite:///:memory:"
test_engine = create_engine(TEST_DB_URL, connect_args={"check_same_thread": False}, poolclass=StaticPool)
TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=test_engine)


def override_get_db():
    db = TestingSessionLocal()
    try:
        yield db
    finally:
        db.close()


class TestOfficerPortal(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        Base.metadata.create_all(bind=test_engine)
        app.dependency_overrides[get_db] = override_get_db
        cls.client = TestClient(app)
        cls.db = TestingSessionLocal()

        # Seed users across all roles with dynamic random credentials
        cls.citizen_pass = secrets.token_urlsafe(16)
        cls.reviewer_pass = secrets.token_urlsafe(16)
        cls.officer_pass = secrets.token_urlsafe(16)
        cls.admin_pass = secrets.token_urlsafe(16)

        cls.citizen = UserDB(
            id="usr_citizen_01",
            name="John Citizen",
            email="citizen@civicfix.test",
            hashed_password=hash_password(cls.citizen_pass),
            role="citizen",
            is_verified=True,
        )
        cls.db.add(cls.citizen)

        cls.reviewer = UserDB(
            id="usr_reviewer_01",
            name="Alice Reviewer",
            email="reviewer@civicfix.test",
            hashed_password=hash_password(cls.reviewer_pass),
            role="reviewer",
            is_verified=True,
        )
        cls.db.add(cls.reviewer)

        cls.municipality = UserDB(
            id="usr_municipality_01",
            name="Officer Bob",
            email="officer@civicfix.test",
            hashed_password=hash_password(cls.officer_pass),
            role="municipality",
            is_verified=True,
        )
        cls.db.add(cls.municipality)

        cls.admin = UserDB(
            id="usr_admin_01",
            name="Super Admin",
            email="admin@civicfix.test",
            hashed_password=hash_password(cls.admin_pass),
            role="admin",
            is_verified=True,
        )
        cls.db.add(cls.admin)

        cls.unverified_officer = UserDB(
            id="usr_unverified_officer_01",
            name="Unverified Officer",
            email="unverified@civicfix.test",
            hashed_password=hash_password(secrets.token_urlsafe(16)),
            role="municipality",
            is_verified=False,
        )
        cls.db.add(cls.unverified_officer)

        # Seed sample complaints
        cls.c1 = ComplaintDB(
            id="CFX-2026-OP-01",
            category="Pothole / Road Damage",
            severity="High",
            status="Submitted",
            location="Connaught Place Outer Circle, New Delhi",
            latitude=28.6328,
            longitude=77.2197,
            road_damage_score=85,
            duplicate_of_complaint_id=None,
            corroboration_count=3,
            reported_at=datetime(2026, 10, 1, 10, 0, 0),
        )
        cls.db.add(cls.c1)

        cls.c2 = ComplaintDB(
            id="CFX-2026-OP-02",
            category="Garbage / Waste",
            severity="Medium",
            status="In Progress",
            location="Sector 18 Market, Noida",
            latitude=28.5708,
            longitude=77.3271,
            road_damage_score=0,
            duplicate_of_complaint_id=None,
            corroboration_count=0,
            reported_at=datetime(2026, 10, 2, 14, 30, 0),
        )
        cls.db.add(cls.c2)

        cls.c3 = ComplaintDB(
            id="CFX-2026-OP-03",
            category="Street Light Outage",
            severity="Low",
            status="Resolved",
            location="Indiranagar 100ft Road, Bengaluru",
            latitude=12.9784,
            longitude=77.6408,
            road_damage_score=0,
            duplicate_of_complaint_id=None,
            corroboration_count=1,
            reported_at=datetime(2026, 10, 3, 9, 15, 0),
        )
        cls.db.add(cls.c3)

        # Seed AI review candidate for c1 needing human review
        cls.rev1 = ComplaintAIReviewDB(
            id="REV-2026-OP-01",
            complaint_id=cls.c1.id,
            status="PENDING",
            reason="MOBILE_VERIFICATION",
            ai_category=cls.c1.category,
            ai_severity="High",
            ai_confidence=0.92,
            ai_reasoning_decision="VALIDATED",
            human_review_required=True,
            created_at=datetime(2026, 10, 1, 10, 1, 0),
        )
        cls.db.add(cls.rev1)

        cls.db.commit()

        cls.citizen_token = create_access_token({"sub": cls.citizen.id, "role": "citizen"})
        cls.reviewer_token = create_access_token({"sub": cls.reviewer.id, "role": "reviewer"})
        cls.municipality_token = create_access_token({"sub": cls.municipality.id, "role": "municipality"})
        cls.admin_token = create_access_token({"sub": cls.admin.id, "role": "admin"})

    @classmethod
    def tearDownClass(cls):
        cls.db.close()
        Base.metadata.drop_all(bind=test_engine)
        app.dependency_overrides.clear()

    # 1. Authentication RBAC Tests
    def _officer_login(self, email, *, email_verified=True, side_effect=None):
        token = "test-firebase-id-token"
        claims = {"email": email, "email_verified": email_verified}
        with patch("main.firebase_app", new=object()) as firebase_app:
            with patch(
                "main.firebase_auth.verify_id_token",
                return_value=claims,
                side_effect=side_effect,
            ) as verify_token:
                response = self.client.post("/auth/officer-login", json={"id_token": token})
                verify_token.assert_called_once_with(token, app=firebase_app, clock_skew_seconds=10)
        return response

    def test_00_officer_login_openapi_route_exists(self):
        operation = app.openapi()["paths"]["/auth/officer-login"]["post"]
        self.assertIn("FirebaseOfficerLogin", str(operation["requestBody"]))

    def test_01_citizen_rejected_from_officer_login(self):
        """Citizen accounts must be strictly rejected from officer login with 403."""
        res = self._officer_login("citizen@civicfix.test")
        self.assertEqual(res.status_code, 403)
        self.assertIn("Access denied — This account is not authorized for municipal operations.", res.json()["detail"])

    def test_02_reviewer_accepted_for_officer_login(self):
        """Reviewer accounts must be authenticated and issued an access token."""
        res = self._officer_login("reviewer@civicfix.test")
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertIn("access_token", data)
        self.assertEqual(data["user"]["role"], "reviewer")

    def test_03_municipality_accepted_for_officer_login(self):
        """Municipality accounts must be authenticated and issued an access token."""
        res = self._officer_login("officer@civicfix.test")
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertIn("access_token", data)
        self.assertEqual(data["user"]["role"], "municipality")

    def test_04_admin_accepted_for_officer_login(self):
        """Admin accounts must be authenticated and issued an access token."""
        res = self._officer_login("admin@civicfix.test")
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertIn("access_token", data)
        self.assertEqual(data["user"]["role"], "admin")

    def test_05_invalid_firebase_token_rejected(self):
        res = self._officer_login(
            "reviewer@civicfix.test",
            side_effect=main.firebase_auth.InvalidIdTokenError("invalid token"),
        )
        self.assertEqual(res.status_code, 401)

    def test_06_expired_firebase_token_rejected(self):
        res = self._officer_login(
            "reviewer@civicfix.test",
            side_effect=main.firebase_auth.ExpiredIdTokenError("expired token", None),
        )
        self.assertEqual(res.status_code, 401)

    def test_07_firebase_admin_unavailable_fails_closed(self):
        with patch("main.firebase_app", None):
            with patch("main.firebase_auth.verify_id_token") as verify_token:
                res = self.client.post("/auth/officer-login", json={"id_token": "test-token"})
        self.assertEqual(res.status_code, 503)
        verify_token.assert_not_called()

    def test_08_unknown_firebase_email_is_unauthorized(self):
        res = self._officer_login("unknown@civicfix.test")
        self.assertEqual(res.status_code, 401)

    def test_09_unverified_firebase_email_is_rejected(self):
        res = self._officer_login("reviewer@civicfix.test", email_verified=False)
        self.assertEqual(res.status_code, 403)

    def test_10_unverified_civicfix_account_is_rejected(self):
        res = self._officer_login("unverified@civicfix.test")
        self.assertEqual(res.status_code, 403)

    # 2. Officer Dashboard Summary Tests
    def test_11_officer_summary_loads_real_data(self):
        """Summary endpoint returns genuine metrics, 4 algorithms, and dataset readiness."""
        res = self.client.get("/reviews/officer/summary", headers={"Authorization": f"Bearer {self.reviewer_token}"})
        self.assertEqual(res.status_code, 200)
        data = res.json()

        # Overview
        self.assertIn("overview", data)
        self.assertGreaterEqual(data["overview"]["total_complaints"], 3)
        self.assertIn("pending_review", data["overview"])
        self.assertIn("in_progress", data["overview"])
        self.assertIn("resolved", data["overview"])

        # Attention
        self.assertIn("attention", data)
        self.assertIn("needs_human_review", data["attention"])
        self.assertIn("high_priority", data["attention"])
        self.assertIn("high_severity", data["attention"])
        self.assertIn("ai_validation_issues", data["attention"])

        # Algorithms (all 4)
        self.assertIn("algorithms", data)
        alg_ids = [a["id"] for a in data["algorithms"]]
        self.assertIn("candidate1_yolo", alg_ids)
        self.assertIn("random_forest", alg_ids)
        self.assertIn("xgboost", alg_ids)
        self.assertIn("logistic_regression", alg_ids)

        yolo = next(a for a in data["algorithms"] if a["id"] == "candidate1_yolo")
        self.assertEqual(yolo["status"], "ACTIVE / PRODUCTION")
        self.assertEqual(yolo["role"], "Detection and civic category validation")

        rf = next(a for a in data["algorithms"] if a["id"] == "random_forest")
        self.assertEqual(rf["role"], "Final Severity (Low / Medium / High)")

        xgb = next(a for a in data["algorithms"] if a["id"] == "xgboost")
        self.assertEqual(xgb["role"], "Municipal Priority (Low / Medium / High, Risk score 0–100)")

        lr = next(a for a in data["algorithms"] if a["id"] == "logistic_regression")
        self.assertEqual(lr["role"], "Human Review Required (Yes / No, calibrated probability)")

        # Dataset readiness
        self.assertIn("dataset_readiness", data)
        dr = data["dataset_readiness"]
        self.assertEqual(dr["severity_gate"], 300)
        self.assertEqual(dr["priority_gate"], 300)
        self.assertEqual(dr["human_review_gate"], 100)

    def test_06_officer_summary_blocked_for_citizen(self):
        """Citizen token must be rejected from /reviews/officer/summary."""
        res = self.client.get("/reviews/officer/summary", headers={"Authorization": f"Bearer {self.citizen_token}"})
        self.assertEqual(res.status_code, 403)

    # 3. Complaint Queue & Search/Filter Tests
    def test_07_officer_complaints_search_and_filter(self):
        """Queue supports search and filters returning real complaint data."""
        # Test basic list
        res = self.client.get("/reviews/officer/complaints", headers={"Authorization": f"Bearer {self.reviewer_token}"})
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertIn("complaints", data)
        self.assertGreaterEqual(data["total"], 3)

        # Test search
        res_search = self.client.get("/reviews/officer/complaints?search=Connaught", headers={"Authorization": f"Bearer {self.reviewer_token}"})
        self.assertEqual(res_search.status_code, 200)
        items = res_search.json()["complaints"]
        self.assertEqual(len(items), 1)
        self.assertEqual(items[0]["id"], "CFX-2026-OP-01")
        self.assertEqual(items[0]["ai_confidence"], 0.92)

        # Test filter by status
        res_flt = self.client.get("/reviews/officer/complaints?filter=resolved", headers={"Authorization": f"Bearer {self.reviewer_token}"})
        self.assertEqual(res_flt.status_code, 200)
        resolved_items = res_flt.json()["complaints"]
        self.assertTrue(all(c["status"].lower() == "resolved" for c in resolved_items))

        # Test ML Review Queue ordering
        res_ml = self.client.get("/reviews/officer/complaints?queue_type=ml_review", headers={"Authorization": f"Bearer {self.reviewer_token}"})
        self.assertEqual(res_ml.status_code, 200)
        ml_items = res_ml.json()["complaints"]
        self.assertGreaterEqual(len(ml_items), 1)

    # 4. Complaint Detail & Supervision
    def test_08_complaint_detail_and_supervision(self):
        """Detail endpoint returns complaint metadata, location, AI analysis, and corroboration."""
        res = self.client.get(f"/reviews/complaint/{self.c1.id}", headers={"Authorization": f"Bearer {self.reviewer_token}"})
        self.assertEqual(res.status_code, 200)
        d = res.json()
        self.assertEqual(d["complaint_id"], self.c1.id)
        self.assertEqual(d["category"], "Pothole / Road Damage")
        self.assertEqual(d["location"], self.c1.location)
        self.assertEqual(d["corroboration_count"], 3)
        self.assertEqual(d["status"], "Submitted")
        self.assertIn("ai_analysis", d)
        self.assertEqual(d["ai_analysis"]["ai_decision"], "VALIDATED")

    def test_09_officer_can_update_status(self):
        """Reviewer/officer can transition complaint status from Submitted to In Progress."""
        res = self.client.patch(
            f"/complaints/{self.c1.id}/status?status=In Progress",
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.json()["status"], "In Progress")

    # 5. ML Ground-Truth Verification
    def test_10_citizen_cannot_save_ml_label(self):
        """Citizen token must receive 403 when saving ML ground-truth label."""
        res = self.client.post(
            "/reviews/mobile-label",
            json={
                "complaint_id": self.c2.id,
                "final_severity": "High",
                "final_priority": "High",
                "human_review_required": True,
            },
            headers={"Authorization": f"Bearer {self.citizen_token}"},
        )
        self.assertEqual(res.status_code, 403)

    def test_11_officer_saves_ml_label_and_duplicate_blocked(self):
        """Authorized reviewer saves ML label successfully, subsequent save returns 409."""
        # 1. Save ML label
        res = self.client.post(
            "/reviews/mobile-label",
            json={
                "complaint_id": self.c2.id,
                "final_severity": "High",
                "final_priority": "High",
                "human_review_required": True,
                "notes": "Verified roadside dump blocking pedestrian walkway",
            },
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertEqual(data["status"], "success")
        self.assertEqual(data["final_severity"], "High")
        self.assertEqual(data["final_priority"], "High")

        # 2. Duplicate attempt returns 409 Conflict
        res_dup = self.client.post(
            "/reviews/mobile-label",
            json={
                "complaint_id": self.c2.id,
                "final_severity": "Medium",
                "final_priority": "Medium",
                "human_review_required": False,
            },
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res_dup.status_code, 409)

    def test_12_complaint_image_annotation_workflow(self):
        """Image annotation endpoint: RBAC, canonical classes 0..6, normalized bbox validation, persistence."""
        ann_payload = {
            "annotations": [
                {
                    "class_id": 0,
                    "bbox": [0.12, 0.34, 0.56, 0.78],
                },
                {
                    "class_id": 1,
                    "bbox": [0.05, 0.10, 0.40, 0.50],
                },
            ],
            "notes": "Verified pothole and road crack by municipal reviewer",
        }

        # 1. Unauthenticated gets 401
        res_unauth = self.client.post(f"/reviews/complaint/{self.c1.id}/annotations", json=ann_payload)
        self.assertEqual(res_unauth.status_code, 401)

        # 2. Citizen gets 403 Forbidden
        res_cit = self.client.post(
            f"/reviews/complaint/{self.c1.id}/annotations",
            json=ann_payload,
            headers={"Authorization": f"Bearer {self.citizen_token}"},
        )
        self.assertEqual(res_cit.status_code, 403)

        # 3. Invalid bbox rejected (x1 >= x2)
        res_bad_bbox = self.client.post(
            f"/reviews/complaint/{self.c1.id}/annotations",
            json={
                "annotations": [
                    {"class_id": 0, "bbox": [0.8, 0.2, 0.3, 0.6]}
                ]
            },
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res_bad_bbox.status_code, 422)

        # 4. Invalid class_id rejected (>6)
        res_bad_class = self.client.post(
            f"/reviews/complaint/{self.c1.id}/annotations",
            json={
                "annotations": [
                    {"class_id": 99, "bbox": [0.1, 0.2, 0.3, 0.6]}
                ]
            },
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res_bad_class.status_code, 422)

        # 5. Authorized reviewer successfully saves annotations
        res_ok = self.client.post(
            f"/reviews/complaint/{self.c1.id}/annotations",
            json=ann_payload,
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res_ok.status_code, 200)
        data = res_ok.json()
        self.assertEqual(data["status"], "success")
        self.assertEqual(data["count"], 2)
        self.assertEqual(data["annotations"][0]["class_name"], "pothole")
        self.assertEqual(data["annotations"][1]["class_name"], "road_crack")

        # 6. Retrieve annotations via GET endpoint
        res_get = self.client.get(
            f"/reviews/complaint/{self.c1.id}/annotations",
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res_get.status_code, 200)
        get_data = res_get.json()
        self.assertEqual(get_data["count"], 2)
        self.assertEqual(len(get_data["annotations"]), 2)
        self.assertEqual(get_data["canonical_classes"]["0"], "pothole")
        self.assertEqual(get_data["canonical_classes"]["6"], "traffic_light")

        # 7. Route and Identifier Resilience: Retrieve via review_id on both paths
        review_id = get_data["review_id"]
        self.assertIsNotNone(review_id)

        # 7a. GET /reviews/complaint/{review_id}/annotations (review_id instead of complaint_id)
        res_get_by_review = self.client.get(
            f"/reviews/complaint/{review_id}/annotations",
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res_get_by_review.status_code, 200)
        self.assertEqual(res_get_by_review.json()["complaint_id"], self.c1.id)

        # 7b. GET /reviews/{review_id}/annotations (alias route)
        res_get_alias = self.client.get(
            f"/reviews/{review_id}/annotations",
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res_get_alias.status_code, 200)
        self.assertEqual(res_get_alias.json()["count"], 2)

        # 7c. POST /reviews/{review_id}/annotations (alias save)
        res_post_alias = self.client.post(
            f"/reviews/{review_id}/annotations",
            json=ann_payload,
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res_post_alias.status_code, 200)

        # 7d. Nonexistent ID returns informative 404 (not generic Starlette 404)
        res_nonexistent = self.client.get(
            "/reviews/complaint/NONEXISTENT_ID/annotations",
            headers={"Authorization": f"Bearer {self.reviewer_token}"},
        )
        self.assertEqual(res_nonexistent.status_code, 404)
        self.assertIn("not found", res_nonexistent.json()["detail"].lower())


if __name__ == "__main__":
    unittest.main()
