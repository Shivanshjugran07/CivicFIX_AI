"""
CivicFix AI — Phase 2 Safe Duplicate Complaint Detection Test Suite.
Verifies all Phase 2 backend requirements:
1. Exact duplicate image within 100m is flagged as duplicate.
2. Visually similar image (pHash diff <= 12) is flagged as duplicate.
3. Same category within 100m but different image is NOT flagged (location alone never used).
4. Different category at same location is NOT flagged.
5. Distance > 100m is NOT flagged.
6. Rejected complaints are strictly excluded from duplicate candidates.
7. Resolved complaints are flagged as recurring issues (is_resolved=True, is_potential_duplicate=False) and do not block submission.
8. Pending / Pending Municipal Review complaints are flagged as active potential duplicates.
9. confirm_different_issue=True allows citizen to submit a separate complaint without overwriting.
10. confirm_different_issue=False intercepts active duplicates and increments corroboration for independent reporters.
11. /complaints/check-duplicate returns real complaint ID, category, distance, and status.
12. Multiple candidates prioritize active complaints over resolved complaints.
"""

import os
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

import main
from main import (
    app,
    Base,
    ComplaintDB,
    UserDB,
    get_db,
    find_duplicate_candidate,
    haversine_distance_meters,
    DUPLICATE_DISTANCE_METERS,
    DUPLICATE_HASH_MAX_DIFFERENCE,
    hash_password,
    create_access_token,
)
import imagehash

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


app.dependency_overrides[get_db] = override_get_db


def create_test_image_bytes(pattern: str = "cross", noise: int = 0) -> bytes:
    """Creates a deterministic test image and returns PNG bytes."""
    img = Image.new("RGB", (200, 200), color=(240, 240, 240))
    draw = ImageDraw.Draw(img)
    if pattern == "cross":
        draw.line((20, 20, 180, 180), fill=(200 + noise, 0, 0), width=15)
        draw.line((180, 20, 20, 180), fill=(0, 200 + noise, 0), width=15)
        draw.rectangle((80, 80, 120, 120), fill=(0, 0, 200 + noise))
    elif pattern == "circles":
        draw.ellipse((30, 30, 170, 170), fill=(0, 150, 150))
        draw.ellipse((60, 60, 140, 140), fill=(255, 255, 0))
    elif pattern == "grid":
        for i in range(10, 190, 20):
            draw.line((i, 10, i, 190), fill=(50, 50, 50), width=3)
            draw.line((10, i, 190, i), fill=(50, 50, 50), width=3)
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


class Phase2SafeDuplicateDetectionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        app.dependency_overrides[get_db] = override_get_db
        Base.metadata.create_all(bind=test_engine)
        cls.client = TestClient(app)

    @classmethod
    def tearDownClass(cls):
        Base.metadata.drop_all(bind=test_engine)
        app.dependency_overrides.pop(get_db, None)

    def setUp(self):
        self.db = TestingSessionLocal()
        # Clean complaints and users
        self.db.query(ComplaintDB).delete()
        self.db.query(UserDB).delete()
        self.db.commit()

        # Seed authenticated users
        self.user1 = UserDB(
            id="user-p2-001",
            name="Citizen One",
            email="citizen1@example.com",
            hashed_password=hash_password("Password123!"),
            role="citizen",
            is_verified=True,
        )
        self.user2 = UserDB(
            id="user-p2-002",
            name="Citizen Two",
            email="citizen2@example.com",
            hashed_password=hash_password("Password123!"),
            role="citizen",
            is_verified=True,
        )
        self.db.add_all([self.user1, self.user2])
        self.db.commit()

        self.token1 = create_access_token({"sub": self.user1.id, "role": "citizen"})
        self.token2 = create_access_token({"sub": self.user2.id, "role": "citizen"})

        # Reference image
        self.ref_image_bytes = create_test_image_bytes("cross", noise=0)
        ref_pil = Image.open(io.BytesIO(self.ref_image_bytes))
        self.ref_hash = str(imagehash.phash(ref_pil))

        # Base reference coordinates
        self.ref_lat = 30.2899
        self.ref_lon = 78.1067

    def tearDown(self):
        self.db.close()

    def _seed_complaint(self, **kwargs):
        defaults = {
            "id": f"CFX-2026-{uuid.uuid4().hex[:6].upper()}",
            "category": "Pothole",
            "severity": "Medium",
            "status": "Submitted",
            "location": "Main Road, Sector 4",
            "latitude": self.ref_lat,
            "longitude": self.ref_lon,
            "road_damage_score": 60,
            "image_hash": self.ref_hash,
            "image_storage_path": "complaints/test.jpg",
            "duplicate_of_complaint_id": None,
            "corroboration_count": 0,
            "reporter_user_id": self.user1.id,
            "reported_at": datetime.utcnow(),
        }
        defaults.update(kwargs)
        complaint = ComplaintDB(**defaults)
        self.db.add(complaint)
        self.db.commit()
        self.db.refresh(complaint)
        return complaint

    # ------------------------------------------------------------
    # 1. Exact Duplicate Image within 100m
    # ------------------------------------------------------------
    def test_01_exact_duplicate_within_100m(self):
        existing = self._seed_complaint(status="Submitted")

        resp = self.client.post(
            "/complaints/check-duplicate",
            files={"file": ("photo.png", self.ref_image_bytes, "image/png")},
            data={
                "category": "Pothole",
                "latitude": str(self.ref_lat + 0.0001),  # ~11 meters away
                "longitude": str(self.ref_lon),
            },
        )
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertTrue(data["has_duplicate"])
        self.assertTrue(data["is_potential_duplicate"])
        self.assertFalse(data["is_resolved"])
        self.assertEqual(data["existing_complaint"]["id"], existing.id)
        self.assertEqual(data["existing_complaint"]["category"], "Pothole")
        self.assertEqual(data["existing_complaint"]["status"], "Submitted")
        self.assertLessEqual(data["existing_complaint"]["distance_meters"], 100)

    # ------------------------------------------------------------
    # 2. Similar Image from Different Angle/Lighting (pHash diff <= 12)
    # ------------------------------------------------------------
    def test_02_similar_image_within_hash_threshold(self):
        existing = self._seed_complaint(status="Submitted")

        # Slightly modified image with minor noise
        similar_bytes = create_test_image_bytes("cross", noise=10)
        similar_pil = Image.open(io.BytesIO(similar_bytes))
        hash_diff = imagehash.hex_to_hash(self.ref_hash) - imagehash.phash(similar_pil)
        self.assertLessEqual(hash_diff, DUPLICATE_HASH_MAX_DIFFERENCE)

        resp = self.client.post(
            "/complaints/check-duplicate",
            files={"file": ("photo.png", similar_bytes, "image/png")},
            data={
                "category": "Pothole",
                "latitude": str(self.ref_lat),
                "longitude": str(self.ref_lon),
            },
        )
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertTrue(data["has_duplicate"])
        self.assertTrue(data["is_potential_duplicate"])
        self.assertEqual(data["existing_complaint"]["id"], existing.id)

    # ------------------------------------------------------------
    # 3. Location Alone NEVER Declares Duplicate (different image at exact GPS)
    # ------------------------------------------------------------
    def test_03_same_location_different_image_not_duplicate(self):
        self._seed_complaint(status="Submitted")

        # Completely different image (circles vs cross)
        different_bytes = create_test_image_bytes("circles")
        diff_pil = Image.open(io.BytesIO(different_bytes))
        hash_diff = imagehash.hex_to_hash(self.ref_hash) - imagehash.phash(diff_pil)
        self.assertGreater(hash_diff, DUPLICATE_HASH_MAX_DIFFERENCE)

        resp = self.client.post(
            "/complaints/check-duplicate",
            files={"file": ("photo.png", different_bytes, "image/png")},
            data={
                "category": "Pothole",
                "latitude": str(self.ref_lat),
                "longitude": str(self.ref_lon),
            },
        )
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertFalse(data["has_duplicate"])
        self.assertFalse(data["is_potential_duplicate"])
        self.assertIsNone(data["existing_complaint"])

    # ------------------------------------------------------------
    # 4. Different Category at Same Location NOT Duplicate
    # ------------------------------------------------------------
    def test_04_different_category_same_location_not_duplicate(self):
        self._seed_complaint(category="Garbage", status="Submitted")

        resp = self.client.post(
            "/complaints/check-duplicate",
            files={"file": ("photo.png", self.ref_image_bytes, "image/png")},
            data={
                "category": "Pothole",  # Different from Garbage
                "latitude": str(self.ref_lat),
                "longitude": str(self.ref_lon),
            },
        )
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertFalse(data["has_duplicate"])
        self.assertIsNone(data["existing_complaint"])

    # ------------------------------------------------------------
    # 5. Distance Beyond 100m NOT Duplicate
    # ------------------------------------------------------------
    def test_05_distance_beyond_100m_not_duplicate(self):
        self._seed_complaint(status="Submitted")

        # ~300 meters away (0.003 degrees latitude difference ~ 333m)
        far_lat = self.ref_lat + 0.003
        dist = haversine_distance_meters(self.ref_lat, self.ref_lon, far_lat, self.ref_lon)
        self.assertGreater(dist, 100)

        resp = self.client.post(
            "/complaints/check-duplicate",
            files={"file": ("photo.png", self.ref_image_bytes, "image/png")},
            data={
                "category": "Pothole",
                "latitude": str(far_lat),
                "longitude": str(self.ref_lon),
            },
        )
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertFalse(data["has_duplicate"])

    # ------------------------------------------------------------
    # 6. Rejected Historical Complaints Strictly Excluded
    # ------------------------------------------------------------
    def test_06_rejected_complaint_excluded_from_duplicates(self):
        self._seed_complaint(status="Rejected")

        resp = self.client.post(
            "/complaints/check-duplicate",
            files={"file": ("photo.png", self.ref_image_bytes, "image/png")},
            data={
                "category": "Pothole",
                "latitude": str(self.ref_lat),
                "longitude": str(self.ref_lon),
            },
        )
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertFalse(data["has_duplicate"])
        self.assertIsNone(data["existing_complaint"])

    # ------------------------------------------------------------
    # 7. Resolved Historical Complaints Flagged as Recurring (Not Blocking)
    # ------------------------------------------------------------
    def test_07_resolved_complaint_evaluated_as_recurring(self):
        existing = self._seed_complaint(status="Resolved")

        # 7a. Pre-check marks as resolved recurring issue
        resp = self.client.post(
            "/complaints/check-duplicate",
            files={"file": ("photo.png", self.ref_image_bytes, "image/png")},
            data={
                "category": "Pothole",
                "latitude": str(self.ref_lat),
                "longitude": str(self.ref_lon),
            },
        )
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertTrue(data["has_duplicate"])
        self.assertTrue(data["is_resolved"])
        self.assertFalse(data["is_potential_duplicate"])
        self.assertEqual(data["existing_complaint"]["status"], "Resolved")

        # 7b. Submission does NOT block or intercept resolved complaints
        with patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 5, "road_name": "Test Road"}), \
             patch("main.store_complaint_image", return_value="complaints/new.jpg"), \
             patch("ai.validation_service.validate_civic_image") as mock_val:
            mock_val.return_value = MagicMock(
                valid=True,
                decision=MagicMock(value="MATCH"),
                normalized_selected_category="Pothole",
                category_matches=True,
                detected_categories=["pothole"],
                best_detection=MagicMock(confidence=0.95),
                detections=[{"label": "pothole", "confidence": 0.95, "bbox": [10.0, 10.0, 50.0, 50.0]}],
                severity="High",
                road_damage_score=85,
                needs_human_review=False,
            )
            submit_resp = self.client.post(
                "/complaints/check-and-create",
                files={"file": ("photo.png", self.ref_image_bytes, "image/png")},
                data={
                    "category": "Pothole",
                    "severity": "High",
                    "road_damage_score": "85",
                    "latitude": str(self.ref_lat),
                    "longitude": str(self.ref_lon),
                    "location": "Main Road",
                },
                headers={"Authorization": f"Bearer {self.token1}"},
            )
            self.assertEqual(submit_resp.status_code, 200)
            submit_data = submit_resp.json()
            self.assertFalse(submit_data["duplicate"])
            self.assertNotEqual(submit_data["complaint"]["id"], existing.id)
            self.assertEqual(submit_data["complaint"]["status"], "Submitted")

    # ------------------------------------------------------------
    # 8. Pending Municipal Review Flagged as Active Potential Duplicate
    # ------------------------------------------------------------
    def test_08_pending_review_flagged_as_potential_duplicate(self):
        existing = self._seed_complaint(status="Pending")

        resp = self.client.post(
            "/complaints/check-duplicate",
            files={"file": ("photo.png", self.ref_image_bytes, "image/png")},
            data={
                "category": "Pothole",
                "latitude": str(self.ref_lat),
                "longitude": str(self.ref_lon),
            },
        )
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertTrue(data["has_duplicate"])
        self.assertTrue(data["is_potential_duplicate"])
        self.assertFalse(data["is_resolved"])
        self.assertEqual(data["existing_complaint"]["id"], existing.id)
        self.assertEqual(data["existing_complaint"]["status"], "Pending")

    # ------------------------------------------------------------
    # 9. confirm_different_issue=True Allows Separate Complaint
    # ------------------------------------------------------------
    def test_09_confirm_different_issue_creates_separate_complaint(self):
        existing = self._seed_complaint(status="Submitted")

        with patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 5, "road_name": "Test Road"}), \
             patch("main.store_complaint_image", return_value="complaints/separate.jpg"), \
             patch("ai.validation_service.validate_civic_image") as mock_val:
            mock_val.return_value = MagicMock(
                valid=True,
                decision=MagicMock(value="MATCH"),
                normalized_selected_category="Pothole",
                category_matches=True,
                detected_categories=["pothole"],
                best_detection=MagicMock(confidence=0.91),
                detections=[{"label": "pothole", "confidence": 0.91, "bbox": [10.0, 10.0, 50.0, 50.0]}],
                severity="Medium",
                road_damage_score=60,
                needs_human_review=False,
            )
            submit_resp = self.client.post(
                "/complaints/check-and-create",
                files={"file": ("photo.png", self.ref_image_bytes, "image/png")},
                data={
                    "category": "Pothole",
                    "severity": "Medium",
                    "road_damage_score": "60",
                    "latitude": str(self.ref_lat),
                    "longitude": str(self.ref_lon),
                    "location": "Main Road",
                    "confirm_different_issue": "true",
                },
                headers={"Authorization": f"Bearer {self.token2}"},
            )
            self.assertEqual(submit_resp.status_code, 200)
            submit_data = submit_resp.json()
            self.assertFalse(submit_data["duplicate"])
            new_id = submit_data["complaint"]["id"]
            self.assertNotEqual(new_id, existing.id)

            # Verify existing complaint was NOT overwritten
            refreshed_existing = self.db.query(ComplaintDB).filter(ComplaintDB.id == existing.id).first()
            self.assertEqual(refreshed_existing.status, "Submitted")
            self.assertEqual(refreshed_existing.corroboration_count, 0)

            # Verify new complaint exists in database
            new_complaint = self.db.query(ComplaintDB).filter(ComplaintDB.id == new_id).first()
            self.assertIsNotNone(new_complaint)
            self.assertEqual(new_complaint.reporter_user_id, self.user2.id)

    # ------------------------------------------------------------
    # 10. Duplicate Submission Increments Corroboration for Independent User
    # ------------------------------------------------------------
    def test_10_duplicate_submission_increments_corroboration(self):
        existing = self._seed_complaint(status="Submitted", corroboration_count=0)

        with patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 5, "road_name": "Test Road"}):
            submit_resp = self.client.post(
                "/complaints/check-and-create",
                files={"file": ("photo.png", self.ref_image_bytes, "image/png")},
                data={
                    "category": "Pothole",
                    "severity": "Medium",
                    "road_damage_score": "60",
                    "latitude": str(self.ref_lat),
                    "longitude": str(self.ref_lon),
                    "location": "Main Road",
                    "confirm_different_issue": "false",
                },
                headers={"Authorization": f"Bearer {self.token2}"},  # User 2 corroborating User 1's report
            )
            self.assertEqual(submit_resp.status_code, 200)
            submit_data = submit_resp.json()
            self.assertTrue(submit_data["duplicate"])
            self.assertEqual(submit_data["complaint"]["id"], existing.id)

            # Verify corroboration count incremented in DB
            self.db.refresh(existing)
            self.assertEqual(existing.corroboration_count, 1)

    # ------------------------------------------------------------
    # 11. Multiple Candidates Prioritizes Active over Resolved
    # ------------------------------------------------------------
    def test_11_multiple_candidates_prioritizes_active_over_resolved(self):
        # Resolved complaint closer (5m)
        resolved = self._seed_complaint(
            id="CFX-RESOLVED-1",
            status="Resolved",
            latitude=self.ref_lat,
            longitude=self.ref_lon,
        )
        # Active complaint slightly further (20m)
        active = self._seed_complaint(
            id="CFX-ACTIVE-2",
            status="Submitted",
            latitude=self.ref_lat + 0.00018,
            longitude=self.ref_lon,
        )

        candidate = find_duplicate_candidate(
            db=self.db,
            new_hash=imagehash.hex_to_hash(self.ref_hash),
            category="Pothole",
            latitude=self.ref_lat,
            longitude=self.ref_lon,
        )
        self.assertIsNotNone(candidate)
        # Must choose active over resolved so citizen is alerted to current issue
        self.assertEqual(candidate["complaint"].id, active.id)
        self.assertTrue(candidate["is_potential_duplicate"])


if __name__ == "__main__":
    unittest.main()
