"""
Regression test suite for CivicFix AI bugfixes in:
1. Other Civic Issue Image Validation
2. Category Normalization Consistency
3. False Corroboration Prevention & Duplicate Retries
"""

import os
import sys
import io
import time
import unittest
from unittest.mock import patch
from PIL import Image, ImageDraw
import imagehash

backend_dir = os.path.dirname(os.path.abspath(__file__))
if backend_dir not in sys.path:
    sys.path.insert(0, backend_dir)

os.environ.setdefault("DATABASE_URL", "sqlite:///:memory:")
os.environ.setdefault("JWT_SECRET_KEY", "test-secret-key-12345678901234567890")

from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool
from fastapi.testclient import TestClient
import main
from main import (
    app,
    get_db,
    ComplaintDB,
    UserDB,
    normalize_category_name,
    validate_category_local,
    should_increment_corroboration,
    _corroborator_user_cache,
    _submission_retry_cache,
)
from ai.category_mapping import (
    CANONICAL_APP_CATEGORIES,
    CATEGORY_ALIAS_MAP,
    normalize_app_category,
)
from ai.validation_service import (
    validate_civic_image,
    ValidationDecisionState,
)
from ai.unified_validator import (
    validate_civic_report,
    UnifiedDecisionState,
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


class TestPipelineBugfixRegression(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        app.dependency_overrides[get_db] = override_get_db
        main.Base.metadata.create_all(bind=test_engine)
        cls.client = TestClient(app)

        # Generate a valid test JPEG image in memory
        img = Image.new("RGB", (320, 240), color=(120, 150, 180))
        d = ImageDraw.Draw(img)
        d.rectangle([(40, 40), (120, 120)], fill=(40, 40, 40))
        buf = io.BytesIO()
        img.save(buf, format="JPEG")
        cls.valid_image_bytes = buf.getvalue()

        # Generate corrupt bytes
        cls.corrupted_image_bytes = b"\xFF\xD8\xFF\xE0\x00\x10JFIF\x00_truncated_garbage_bytes_12345"
        cls.empty_image_bytes = b""

    @classmethod
    def tearDownClass(cls):
        main.Base.metadata.drop_all(bind=test_engine)
        app.dependency_overrides.pop(get_db, None)

    def setUp(self):
        # Clear in-memory caches between tests
        _corroborator_user_cache.clear()
        _submission_retry_cache.clear()

        # Set up a fresh DB session
        self.db = TestingSessionLocal()
        try:
            self.db.query(ComplaintDB).delete()
            self.db.query(UserDB).delete()
            self.db.commit()
        except Exception:
            self.db.rollback()

    def tearDown(self):
        try:
            self.db.query(ComplaintDB).delete()
            self.db.query(UserDB).delete()
            self.db.commit()
        except Exception:
            self.db.rollback()
        finally:
            self.db.close()

    # =========================================================================
    # 1. OTHER CIVIC ISSUE IMAGE VALIDATION (Scenarios 1 - 5)
    # =========================================================================

    def test_01_other_civic_issue_empty_bytes_rejected(self):
        """1. Empty image bytes are rejected with INVALID_IMAGE for Other Civic Issue."""
        # Test validation_service
        res_legacy = validate_civic_image(self.empty_image_bytes, "Other Civic Issue")
        self.assertFalse(res_legacy.valid)
        self.assertEqual(res_legacy.decision, ValidationDecisionState.INVALID_IMAGE)
        self.assertIn("empty", res_legacy.reason.lower())

        # Test unified_validator
        res_unified = validate_civic_report(self.empty_image_bytes, "Other Civic Issue")
        self.assertFalse(res_unified.valid)
        self.assertEqual(res_unified.decision, UnifiedDecisionState.INVALID_IMAGE)

    def test_02_other_civic_issue_corrupted_bytes_rejected(self):
        """2. Corrupted image bytes are rejected with INVALID_IMAGE for Other Civic Issue."""
        # Test validation_service
        res_legacy = validate_civic_image(self.corrupted_image_bytes, "Other Civic Issue")
        self.assertFalse(res_legacy.valid)
        self.assertEqual(res_legacy.decision, ValidationDecisionState.INVALID_IMAGE)
        self.assertIn("failed to decode", res_legacy.reason.lower())

        # Test unified_validator
        res_unified = validate_civic_report(self.corrupted_image_bytes, "Other Civic Issue")
        self.assertFalse(res_unified.valid)
        self.assertEqual(res_unified.decision, UnifiedDecisionState.INVALID_IMAGE)

    def test_03_other_civic_issue_valid_image_proceeds(self):
        """3. Valid image bytes proceed through the supported Other Civic Issue workflow."""
        res = validate_civic_image(self.valid_image_bytes, "Other Civic Issue")
        self.assertTrue(res.valid)
        self.assertEqual(res.decision, ValidationDecisionState.DEFERRED_TO_LANGUAGE_REASONING)
        self.assertEqual(res.normalized_selected_category, "Other Civic Issue")

    def test_04_unsupported_civic_categories_not_mapped_to_unrelated_yolo_classes(self):
        """4. Unsupported civic categories are safely categorized as Other Civic Issue, not forced to YOLO."""
        unsupported = [
            "Fallen tree across road",
            "Illegal building encroachment",
            "Broken sidewalk paver",
            "Stray cattle blocking market",
            "Public park bench damaged",
            "Noise pollution near hospital",
        ]
        for cat in unsupported:
            normalized = normalize_app_category(cat)
            self.assertEqual(
                normalized,
                "Other Civic Issue",
                f"Expected '{cat}' to normalize to 'Other Civic Issue', got '{normalized}'",
            )
            # Ensure it did NOT get forced into any of the 6 YOLO classes
            self.assertNotEqual(normalized, "Pothole / Road Damage")
            self.assertNotEqual(normalized, "Garbage / Waste")
            self.assertNotEqual(normalized, "Street Light")

    def test_05_validation_errors_return_expected_response_format(self):
        """5. Validation errors return the expected response format and structure."""
        result = validate_category_local(self.corrupted_image_bytes, "Other Civic Issue")
        self.assertFalse(result["matched"])
        self.assertEqual(result["detected_category"], "Unclear / Unsupported")
        self.assertEqual(result["confidence"], 0.0)
        self.assertTrue(len(result["reason"]) > 0)

    # =========================================================================
    # 2. CATEGORY NORMALIZATION (Scenarios 6 - 10)
    # =========================================================================

    def test_06_equivalent_supported_category_aliases_normalize_consistently(self):
        """6. Equivalent supported category aliases normalize consistently across implementations."""
        test_pairs = [
            ("pothole", "Pothole / Road Damage"),
            ("potholes", "Pothole / Road Damage"),
            ("road_damage", "Pothole / Road Damage"),
            ("road damage", "Pothole / Road Damage"),
            ("garbage", "Garbage / Waste"),
            ("waste", "Garbage / Waste"),
            ("trash", "Garbage / Waste"),
            ("street_light", "Street Light"),
            ("streetlight", "Street Light"),
            ("lamp", "Street Light"),
            ("water_leak", "Water Leakage"),
            ("water leakage", "Water Leakage"),
            ("waterlog", "Waterlogging / Drainage"),
            ("waterlogging", "Waterlogging / Drainage"),
            ("drainage", "Waterlogging / Drainage"),
            ("traffic_light", "Traffic Light / Signal"),
            ("traffic signal", "Traffic Light / Signal"),
            ("other", "Other Civic Issue"),
        ]
        for alias, expected in test_pairs:
            # Check ai.category_mapping
            self.assertEqual(normalize_app_category(alias), expected)
            # Check main.py
            self.assertEqual(normalize_category_name(alias), expected)

    def test_07_road_crack_aliases_behave_consistently(self):
        """7. Road-crack aliases behave consistently across validation and duplicate detection."""
        crack_variants = [
            "road_crack",
            "road crack",
            "road-crack",
            "crack",
            "cracks",
            "road_cracks",
            "road cracks",
            "road-cracks",
        ]
        for variant in crack_variants:
            self.assertEqual(
                normalize_category_name(variant),
                "Pothole / Road Damage",
                f"normalize_category_name failed for '{variant}'",
            )
            self.assertEqual(
                normalize_app_category(variant),
                "Pothole / Road Damage",
                f"normalize_app_category failed for '{variant}'",
            )

    def test_08_case_and_whitespace_variations_handled_consistently(self):
        """8. Case and whitespace variations are handled consistently."""
        variations = [
            ("  POTHOLE  ", "Pothole / Road Damage"),
            ("\t\tgarbage / waste\n", "Garbage / Waste"),
            ("  STREET light  ", "Street Light"),
            ("Water_Leakage   ", "Water Leakage"),
            ("   wAtErLoGgInG / dRaInAgE  ", "Waterlogging / Drainage"),
            (" TRAFFIC LIGHT / SIGNAL ", "Traffic Light / Signal"),
            ("   OtHeR cIvIc IsSuE   ", "Other Civic Issue"),
        ]
        for raw, expected in variations:
            self.assertEqual(normalize_category_name(raw), expected)
            self.assertEqual(normalize_app_category(raw), expected)

    def test_09_unknown_categories_safely_fallback_without_unrelated_class(self):
        """9. Unknown categories are not silently treated as unrelated valid categories."""
        unknowns = [
            "random_unrelated_text_123",
            "unknown_phenomenon",
            "alien_invasion",
            "barking_dogs_at_night",
        ]
        for unk in unknowns:
            res = normalize_category_name(unk)
            self.assertEqual(res, "Other Civic Issue")
            # Must NOT map to Pothole, Garbage, Street Light, etc.
            self.assertNotIn(res, CANONICAL_APP_CATEGORIES[:6])

    def test_10_existing_supported_categories_retain_intended_mapping(self):
        """10. Existing supported categories retain their exact canonical mappings."""
        for canonical in CANONICAL_APP_CATEGORIES:
            self.assertEqual(normalize_category_name(canonical), canonical)
            self.assertEqual(normalize_app_category(canonical), canonical)

    # =========================================================================
    # 3. DUPLICATE RETRIES & CORROBORATION (Scenarios 11 - 15)
    # =========================================================================

    def test_11_repeating_same_submission_does_not_increase_corroboration(self):
        """11. Repeating the same submission does not increase corroboration more than once for that reporter."""
        user_a = UserDB(
            id="USR-ALICE-01",
            name="Alice",
            email="alice@civicfix.test",
            hashed_password="hashed_pwd",
            is_verified=True,
            role="citizen",
        )
        self.db.add(user_a)

        ph = imagehash.phash(Image.open(io.BytesIO(self.valid_image_bytes)))
        c1 = ComplaintDB(
            id="CFX-2026-ALICE-01",
            category="Pothole / Road Damage",
            severity="Medium",
            status="Submitted",
            location="Rajpur Road",
            latitude=30.3200,
            longitude=78.0400,
            road_damage_score=50,
            image_hash=str(ph),
            corroboration_count=0,
            reporter_user_id=user_a.id,
        )
        self.db.add(c1)
        self.db.commit()

        # Alice retries or resubmits the exact same complaint
        should_inc = should_increment_corroboration(
            existing=c1,
            current_user=user_a,
            new_hash=ph,
            latitude=30.3200,
            longitude=78.0400,
        )
        self.assertFalse(should_inc, "Original reporter resubmitting must NOT increment corroboration")

    def test_12_independent_report_from_another_citizen_counted_and_retried_safely(self):
        """12. Legitimate independent report from another citizen increments corroboration, but their retry does not."""
        user_a = UserDB(
            id="USR-ALICE-02",
            name="Alice",
            email="alice2@civicfix.test",
            hashed_password="pwd",
            is_verified=True,
            role="citizen",
        )
        user_b = UserDB(
            id="USR-BOB-02",
            name="Bob",
            email="bob2@civicfix.test",
            hashed_password="pwd",
            is_verified=True,
            role="citizen",
        )
        self.db.add_all([user_a, user_b])

        ph = imagehash.phash(Image.open(io.BytesIO(self.valid_image_bytes)))
        c1 = ComplaintDB(
            id="CFX-2026-INDEP-01",
            category="Pothole / Road Damage",
            severity="Medium",
            status="Submitted",
            location="Clock Tower",
            latitude=30.3250,
            longitude=78.0450,
            road_damage_score=50,
            image_hash=str(ph),
            corroboration_count=0,
            reporter_user_id=user_a.id,
        )
        self.db.add(c1)
        self.db.commit()

        # Bob reports the same issue independently -> should increment
        inc_first = should_increment_corroboration(
            existing=c1,
            current_user=user_b,
            new_hash=ph,
            latitude=30.3250,
            longitude=78.0450,
        )
        self.assertTrue(inc_first, "Independent citizen report must increment corroboration")

        # Simulate incrementing count as check_and_create_complaint does
        c1.corroboration_count += 1
        self.db.commit()

        # Bob retries after network timeout -> must NOT increment again
        inc_retry = should_increment_corroboration(
            existing=c1,
            current_user=user_b,
            new_hash=ph,
            latitude=30.3250,
            longitude=78.0450,
        )
        self.assertFalse(inc_retry, "Bob's retry must NOT increment corroboration a second time")
        self.assertEqual(c1.corroboration_count, 1)

    @patch("main.find_nearest_road", return_value={"near_road": True, "distance_meters": 10.0})
    def test_13_duplicate_response_does_not_create_additional_complaint(self, mock_road):
        """13. A duplicate response returns the existing complaint without creating another record."""
        # Create an initial complaint
        ph = imagehash.phash(Image.open(io.BytesIO(self.valid_image_bytes)))
        c1 = ComplaintDB(
            id="CFX-2026-INITIAL-01",
            category="Pothole / Road Damage",
            severity="High",
            status="Submitted",
            location="Test Street",
            latitude=30.3200,
            longitude=78.0400,
            road_damage_score=80,
            image_hash=str(ph),
            corroboration_count=0,
            reporter_user_id="USR-TEST-01",
        )
        self.db.add(c1)
        self.db.commit()

        initial_count = self.db.query(ComplaintDB).count()
        self.assertEqual(initial_count, 1)

        # Submit duplicate via API endpoint
        files = {"file": ("test.jpg", self.valid_image_bytes, "image/jpeg")}
        data = {
            "category": "Pothole / Road Damage",
            "severity": "High",
            "road_damage_score": "80",
            "latitude": "30.3200",
            "longitude": "78.0400",
            "location": "Test Street",
        }
        resp = self.client.post("/complaints/check-and-create", files=files, data=data)
        self.assertEqual(resp.status_code, 200)
        body = resp.json()
        self.assertTrue(body.get("duplicate"))
        self.assertEqual(body["complaint"]["id"], "CFX-2026-INITIAL-01")

        # Verify no new row was added
        final_count = self.db.query(ComplaintDB).count()
        self.assertEqual(final_count, 1)

    def test_14_missing_reporter_identity_handled_safely(self):
        """14. Missing reporter identity is handled safely (anonymous retry does not increment repeatedly)."""
        ph = imagehash.phash(Image.open(io.BytesIO(self.valid_image_bytes)))
        c_anon = ComplaintDB(
            id="CFX-2026-ANON-01",
            category="Garbage / Waste",
            severity="Medium",
            status="Submitted",
            location="Market",
            latitude=30.3150,
            longitude=78.0350,
            road_damage_score=0,
            image_hash=str(ph),
            corroboration_count=0,
            reporter_user_id=None,  # Anonymous author
        )
        self.db.add(c_anon)
        self.db.commit()

        # Anonymous first duplicate
        first_anon = should_increment_corroboration(
            existing=c_anon,
            current_user=None,
            new_hash=ph,
            latitude=30.3150,
            longitude=78.0350,
        )
        self.assertTrue(first_anon)

        # Anonymous retry of the exact same submission (same fingerprint)
        retry_anon = should_increment_corroboration(
            existing=c_anon,
            current_user=None,
            new_hash=ph,
            latitude=30.3150,
            longitude=78.0350,
        )
        self.assertFalse(retry_anon, "Anonymous repeated retry must NOT increment corroboration")

        # Anonymous submission against a complaint with a KNOWN author
        c_known = ComplaintDB(
            id="CFX-2026-KNOWN-01",
            category="Garbage / Waste",
            severity="Medium",
            status="Submitted",
            location="Market",
            latitude=30.3150,
            longitude=78.0350,
            road_damage_score=0,
            image_hash=str(ph),
            corroboration_count=0,
            reporter_user_id="USR-KNOWN-AUTHOR",
        )
        anon_against_known = should_increment_corroboration(
            existing=c_known,
            current_user=None,
            new_hash=ph,
            latitude=30.3150,
            longitude=78.0350,
        )
        self.assertFalse(anon_against_known, "Cannot assume anonymous submission is a different citizen from known author")

    def test_15_idempotency_token_header_prevents_corroboration_inflation(self):
        """15. Idempotency-Key / X-Request-ID header prevents repeated increment on retry."""
        ph = imagehash.phash(Image.open(io.BytesIO(self.valid_image_bytes)))
        c = ComplaintDB(
            id="CFX-2026-TOKEN-01",
            category="Street Light",
            severity="Medium",
            status="Submitted",
            location="Gandhi Road",
            latitude=30.3100,
            longitude=78.0300,
            road_damage_score=0,
            image_hash=str(ph),
            corroboration_count=0,
            reporter_user_id="USR-ORIGINAL",
        )
        self.db.add(c)
        self.db.commit()

        token = "sub-req-uuid-987654321"
        user_c = UserDB(
            id="USR-CHARLIE-01",
            name="Charlie",
            email="charlie@test.com",
            hashed_password="pwd",
            is_verified=True,
            role="citizen",
        )

        # First request with token
        res1 = should_increment_corroboration(
            existing=c,
            current_user=user_c,
            new_hash=ph,
            latitude=30.3100,
            longitude=78.0300,
            submission_token=token,
        )
        self.assertTrue(res1)

        # Retry with the exact same token
        res2 = should_increment_corroboration(
            existing=c,
            current_user=user_c,
            new_hash=ph,
            latitude=30.3100,
            longitude=78.0300,
            submission_token=token,
        )
        self.assertFalse(res2, "Submission with identical idempotency token must be recognized as retry")


if __name__ == "__main__":
    unittest.main()
