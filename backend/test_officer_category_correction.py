"""
CivicFix AI — Regression Tests for Officer Category Correction & Persistence.

Tests verify:
1. Category normalization & alias mapping:
   - 'Traffic Light Malfunction' -> 'Traffic Light / Signal'
   - 'Traffic Light / Signal' -> 'Traffic Light / Signal'
   - Other UI aliases ('Garbage / Waste Dump', 'Streetlight Outage / Dark Spot', etc.)
   - is_recognized_category helper correctly classifies canonical and aliases vs invalid categories.
2. The operational resolution endpoint /reviews/{review_id}/resolve accepts:
   - 'Traffic Light Malfunction' and persists canonical 'Traffic Light / Signal'
   - 'Traffic Light / Signal' directly
3. Rejection of invalid categories with HTTP 422 without hiding errors.
4. Separate preservation of:
   - Original citizen-reported category
   - Original YOLO-predicted category (review.ai_category)
   - Officer-corrected category (review.final_category, complaint.category)
   - Audit trail metadata and reviewer information
5. Visual evidence integrity and non-destructive historical persistence.
"""

import unittest
import json
from datetime import datetime
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool
from starlette.testclient import TestClient

import main
from main import app, Base, get_db, ComplaintDB, ComplaintAIReviewDB
from ai.category_mapping import (
    CANONICAL_APP_CATEGORIES,
    CATEGORY_ALIAS_MAP,
    normalize_app_category,
    is_recognized_category,
)
from ai.review_service import ReviewStatus


class TestOfficerCategoryCorrection(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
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

    @classmethod
    def tearDownClass(cls):
        Base.metadata.drop_all(bind=cls.test_engine)
        app.dependency_overrides.pop(get_db, None)

    def setUp(self):
        self.db = self.TestingSessionLocal()
        # Clean any leftover test records
        self._cleanup_test_data()
        # Ensure test officer user exists in DB
        officer = main.UserDB(
            id="rev_officer_99",
            name="Officer Test",
            email="officer.test@civicfix.gov",
            hashed_password=main.hash_password("Pass123!"),
            role="municipality",
            is_verified=True,
        )
        self.db.add(officer)
        self.db.commit()

    def tearDown(self):
        self._cleanup_test_data()
        self.db.close()

    def _cleanup_test_data(self):
        for cid in ["CFX-TEST-CC-01", "CFX-TEST-CC-02", "CFX-TEST-CC-03"]:
            self.db.query(ComplaintAIReviewDB).filter(ComplaintAIReviewDB.complaint_id == cid).delete()
            self.db.query(ComplaintDB).filter(ComplaintDB.id == cid).delete()
        self.db.query(main.UserDB).filter(main.UserDB.id == "rev_officer_99").delete()
        self.db.commit()

    def _create_mock_jwt(self, user_id: str = "rev_officer_99", role: str = "municipality") -> str:
        return main.create_access_token({"sub": user_id, "role": role})

    # =========================================================================
    # 1. Normalization & Alias Mapping Tests
    # =========================================================================

    def test_01_traffic_light_malfunction_resolves_to_canonical_category(self):
        """Proves 'Traffic Light Malfunction' and 'Traffic Light / Signal' normalize to canonical."""
        self.assertEqual(
            normalize_app_category("Traffic Light Malfunction"),
            "Traffic Light / Signal",
        )
        self.assertEqual(
            normalize_app_category("Traffic Light / Signal"),
            "Traffic Light / Signal",
        )
        self.assertEqual(
            normalize_app_category("traffic light malfunction"),
            "Traffic Light / Signal",
        )
        self.assertEqual(
            normalize_app_category("traffic-light-malfunction"),
            "Traffic Light / Signal",
        )
        self.assertEqual(
            normalize_app_category("traffic light outage"),
            "Traffic Light / Signal",
        )
        self.assertEqual(
            normalize_app_category("traffic signal malfunction"),
            "Traffic Light / Signal",
        )

    def test_02_all_flutter_officer_portal_aliases_resolve_to_canonical_categories(self):
        """Proves all Flutter officer portal alias variants map to the 7 canonical categories."""
        expected_mappings = {
            "Garbage / Waste Dump": "Garbage / Waste",
            "garbage / waste dump": "Garbage / Waste",
            "waste dump": "Garbage / Waste",
            "Streetlight Outage / Dark Spot": "Street Light",
            "streetlight outage": "Street Light",
            "dark spot": "Street Light",
            "Water Supply / Leakage": "Water Leakage",
            "water supply / leakage": "Water Leakage",
            "water supply": "Water Leakage",
            "Drainage / Sewage Overflow": "Waterlogging / Drainage",
            "drainage / sewage overflow": "Waterlogging / Drainage",
            "drainage / sewage": "Waterlogging / Drainage",
            "sewage overflow": "Waterlogging / Drainage",
            "Traffic Light Malfunction": "Traffic Light / Signal",
            "Traffic Light / Signal": "Traffic Light / Signal",
            "Pothole / Road Damage": "Pothole / Road Damage",
            "Other Civic Issue": "Other Civic Issue",
        }
        for alias, expected_canonical in expected_mappings.items():
            self.assertEqual(
                normalize_app_category(alias),
                expected_canonical,
                f"Expected '{alias}' to normalize to '{expected_canonical}'",
            )
            self.assertTrue(
                is_recognized_category(alias),
                f"Expected is_recognized_category('{alias}') to be True",
            )

    def test_03_is_recognized_category_rejects_unsupported_inputs(self):
        """Verifies unrecognized strings are rejected by is_recognized_category without hiding errors."""
        invalid_inputs = [
            "Alien Spaceship Landing",
            "Totally Invalid Civic Category 999",
            "Random Gibberish 12345",
            "",
            None,
        ]
        for inv in invalid_inputs:
            self.assertFalse(
                is_recognized_category(inv),
                f"Expected is_recognized_category('{inv}') to be False",
            )

    # =========================================================================
    # 2. Officer Category-Correction API Tests
    # =========================================================================

    def test_04_api_resolve_review_with_alias_traffic_light_malfunction(self):
        """
        Tests the actual officer resolution API when the Flutter app sends
        'Traffic Light Malfunction'.
        Verifies:
        - 200 OK returned
        - Normalized to 'Traffic Light / Signal'
        - complaint.category updated to 'Traffic Light / Signal'
        - complaint.image_storage_path preserved intact
        - review.final_category is 'Traffic Light / Signal'
        - review.ai_category preserved as original 'Waterlogging / Drainage'
        - review.audit_metadata records original citizen category and officer correction
        """
        complaint = ComplaintDB(
            id="CFX-TEST-CC-01",
            category="Waterlogging / Drainage",
            severity="Low",
            status="Pending",
            location="MG Road Signal, Sector 12",
            latitude=28.4595,
            longitude=77.0266,
            road_damage_score=0,
            image_storage_path="complaints/2026/10/12/authentic-traffic-signal.png",
            reported_at=datetime.utcnow(),
        )
        self.db.add(complaint)

        review = ComplaintAIReviewDB(
            id="REV-TEST-CC-01",
            complaint_id="CFX-TEST-CC-01",
            status=ReviewStatus.PENDING.value,
            reason="AMBIGUOUS_VISION",
            ai_category="Waterlogging / Drainage",
            ai_severity="Low",
            ai_confidence=0.172,
            ai_reasoning_decision="AMBIGUOUS_VISION",
            audit_metadata=json.dumps({
                "user_description": "Traffic light stopped working at intersection",
                "candidate1_confidence_available": True,
                "needs_human_review": True,
            }),
            created_at=datetime.utcnow(),
        )
        self.db.add(review)
        self.db.commit()

        token = self._create_mock_jwt(user_id="rev_officer_99", role="municipality")
        response = self.client.post(
            f"/reviews/{review.id}/resolve",
            headers={"Authorization": f"Bearer {token}"},
            json={
                "is_valid": True,
                "final_decision": "CATEGORY_CORRECTED",
                "final_category": "Traffic Light Malfunction",
                "final_severity": "High",
                "final_priority": "High",
                "human_review_required": True,
                "outcome": "Category corrected by Municipality",
                "notes": "Evidence clearly shows traffic signal outage at major junction",
            },
        )

        self.assertEqual(response.status_code, 200, response.text)
        data = response.json()
        self.assertEqual(data["status"], "RESOLVED")
        self.assertEqual(data["final_category"], "Traffic Light / Signal")
        self.assertEqual(data["ai_category"], "Waterlogging / Drainage")

        # Expire session cache to read committed state from DB
        self.db.expire_all()

        # Verify DB Complaint state
        updated_complaint = self.db.query(ComplaintDB).filter(ComplaintDB.id == "CFX-TEST-CC-01").first()
        self.assertEqual(updated_complaint.category, "Traffic Light / Signal")
        self.assertEqual(updated_complaint.severity, "High")
        self.assertEqual(updated_complaint.status, "Submitted")
        self.assertEqual(updated_complaint.image_storage_path, "complaints/2026/10/12/authentic-traffic-signal.png")

        # Verify DB Review state & separate preservation of categories
        updated_review = self.db.query(ComplaintAIReviewDB).filter(ComplaintAIReviewDB.id == "REV-TEST-CC-01").first()
        self.assertEqual(updated_review.status, "RESOLVED")
        self.assertEqual(updated_review.final_category, "Traffic Light / Signal")
        self.assertEqual(updated_review.ai_category, "Waterlogging / Drainage")
        self.assertAlmostEqual(updated_review.ai_confidence, 0.172, places=3)
        self.assertEqual(updated_review.ai_reasoning_decision, "AMBIGUOUS_VISION")
        self.assertEqual(updated_review.reviewer_id, "rev_officer_99")

        # Verify Audit metadata preservation
        meta = json.loads(updated_review.audit_metadata)
        self.assertEqual(meta["original_citizen_category"], "Waterlogging / Drainage")
        self.assertEqual(meta["original_yolo_category"], "Waterlogging / Drainage")
        self.assertEqual(meta["officer_corrected_category"], "Traffic Light / Signal")

    def test_05_api_resolve_review_with_canonical_traffic_light_signal(self):
        """
        Tests the actual officer resolution API when the Flutter app sends
        the canonical category 'Traffic Light / Signal'.
        """
        complaint = ComplaintDB(
            id="CFX-TEST-CC-02",
            category="Waterlogging / Drainage",
            severity="Medium",
            status="Pending",
            location="Connaught Place Outer Circle",
            latitude=28.6328,
            longitude=77.2197,
            road_damage_score=0,
            image_storage_path="complaints/2026/10/12/signal-pole.jpg",
            reported_at=datetime.utcnow(),
        )
        self.db.add(complaint)

        review = ComplaintAIReviewDB(
            id="REV-TEST-CC-02",
            complaint_id="CFX-TEST-CC-02",
            status=ReviewStatus.PENDING.value,
            reason="AMBIGUOUS_VISION",
            ai_category="Waterlogging / Drainage",
            ai_severity="Medium",
            ai_confidence=0.172,
            ai_reasoning_decision="AMBIGUOUS_VISION",
            audit_metadata=json.dumps({"user_description": "Traffic light defect"}),
            created_at=datetime.utcnow(),
        )
        self.db.add(review)
        self.db.commit()

        token = self._create_mock_jwt(user_id="rev_officer_99", role="municipality")
        response = self.client.post(
            f"/reviews/{review.id}/resolve",
            headers={"Authorization": f"Bearer {token}"},
            json={
                "is_valid": True,
                "final_decision": "CATEGORY_CORRECTED",
                "final_category": "Traffic Light / Signal",
                "final_severity": "High",
                "final_priority": "High",
                "human_review_required": True,
                "outcome": "Category corrected by Municipality",
                "notes": "Verified traffic signal pole defect",
            },
        )

        self.assertEqual(response.status_code, 200, response.text)
        data = response.json()
        self.assertEqual(data["status"], "RESOLVED")
        self.assertEqual(data["final_category"], "Traffic Light / Signal")
        self.assertEqual(data["ai_category"], "Waterlogging / Drainage")

        self.db.expire_all()
        updated_complaint = self.db.query(ComplaintDB).filter(ComplaintDB.id == "CFX-TEST-CC-02").first()
        self.assertEqual(updated_complaint.category, "Traffic Light / Signal")
        self.assertEqual(updated_complaint.image_storage_path, "complaints/2026/10/12/signal-pole.jpg")

    def test_06_api_resolve_review_rejects_invalid_category_with_422(self):
        """
        Tests that an arbitrary/bogus category is rejected with HTTP 422
        and database records are completely unchanged.
        """
        complaint = ComplaintDB(
            id="CFX-TEST-CC-03",
            category="Waterlogging / Drainage",
            severity="Low",
            status="Pending",
            location="Ring Road",
            latitude=28.5800,
            longitude=77.2300,
            road_damage_score=0,
            image_storage_path="complaints/2026/10/12/road-photo.jpg",
            reported_at=datetime.utcnow(),
        )
        self.db.add(complaint)

        review = ComplaintAIReviewDB(
            id="REV-TEST-CC-03",
            complaint_id="CFX-TEST-CC-03",
            status=ReviewStatus.PENDING.value,
            reason="AMBIGUOUS_VISION",
            ai_category="Waterlogging / Drainage",
            ai_severity="Low",
            ai_confidence=0.172,
            ai_reasoning_decision="AMBIGUOUS_VISION",
            created_at=datetime.utcnow(),
        )
        self.db.add(review)
        self.db.commit()

        token = self._create_mock_jwt(user_id="rev_officer_99", role="municipality")
        response = self.client.post(
            f"/reviews/{review.id}/resolve",
            headers={"Authorization": f"Bearer {token}"},
            json={
                "is_valid": True,
                "final_decision": "CATEGORY_CORRECTED",
                "final_category": "Nonexistent Fake Category 123",
                "final_severity": "High",
                "outcome": "Category corrected by Municipality",
                "notes": "Testing invalid category",
            },
        )

        self.assertEqual(response.status_code, 422, response.text)
        self.assertIn("Invalid category 'Nonexistent Fake Category 123'", response.json()["detail"])

        # Verify DB records remain unchanged in PENDING status
        db_review = self.db.query(ComplaintAIReviewDB).filter(ComplaintAIReviewDB.id == "REV-TEST-CC-03").first()
        self.assertEqual(db_review.status, "PENDING")
        self.assertIsNone(db_review.final_category)
        db_complaint = self.db.query(ComplaintDB).filter(ComplaintDB.id == "CFX-TEST-CC-03").first()
        self.assertEqual(db_complaint.category, "Waterlogging / Drainage")


if __name__ == "__main__":
    unittest.main()
