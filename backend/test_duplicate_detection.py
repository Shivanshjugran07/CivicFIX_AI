import sys
import os
import io
import unittest
from PIL import Image, ImageDraw
import imagehash
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker

# Add current directory to path
sys.path.insert(0, os.path.dirname(__file__))

import main

class TestDuplicateDetection(unittest.TestCase):
    def setUp(self):
        # In-memory test DB
        self.engine = create_engine("sqlite:///:memory:")
        main.Base.metadata.create_all(self.engine)
        self.Session = sessionmaker(bind=self.engine)
        self.db = self.Session()

    def tearDown(self):
        self.db.close()

    def _create_test_image(self, pattern_offset=0):
        img = Image.new("RGB", (300, 300), color=(150, 150, 150))
        d = ImageDraw.Draw(img)
        d.rectangle([(50 + pattern_offset, 50), (150 + pattern_offset, 150)], fill=(20, 20, 20))
        buf = io.BytesIO()
        img.save(buf, format="JPEG")
        return buf.getvalue()

    def test_same_image_same_location_duplicate_detection(self):
        img_bytes = self._create_test_image()
        img = Image.open(io.BytesIO(img_bytes)).convert("RGB")
        h1 = imagehash.phash(img)

        # 1. Insert original complaint
        c1 = main.ComplaintDB(
            id="CFX-2026-ORIG01",
            category="Pothole / Road Damage",
            severity="High",
            status="Submitted",
            location="Main Street, Dehradun",
            latitude=30.2899,
            longitude=78.1067,
            road_damage_score=85,
            image_hash=str(h1),
            corroboration_count=0,
        )
        self.db.add(c1)
        self.db.commit()

        # 2. Simulate second submission (same category, same coordinates, same image)
        category = "pothole" # Tests case & string normalization
        lat = 30.2899
        lon = 78.1067
        new_hash = h1

        normalized_category = main.normalize_category_name(category)
        candidates = (
            self.db.query(main.ComplaintDB)
            .filter(main.ComplaintDB.status != "Resolved")
            .filter(main.ComplaintDB.image_hash.isnot(None))
            .all()
        )

        matched_dup = None
        for existing in candidates:
            if main.normalize_category_name(existing.category) != normalized_category:
                continue
            dist = main.haversine_distance_meters(lat, lon, existing.latitude, existing.longitude)
            if dist > main.DUPLICATE_DISTANCE_METERS:
                continue
            existing_hash = imagehash.hex_to_hash(existing.image_hash)
            diff = new_hash - existing_hash
            if diff <= main.DUPLICATE_HASH_MAX_DIFFERENCE:
                existing.corroboration_count = (existing.corroboration_count or 0) + 1
                self.db.commit()
                matched_dup = existing
                break

        self.assertIsNotNone(matched_dup)
        self.assertEqual(matched_dup.id, "CFX-2026-ORIG01")
        self.assertEqual(matched_dup.corroboration_count, 1)

        # Confirm total rows in DB is still 1
        total_rows = self.db.query(main.ComplaintDB).count()
        self.assertEqual(total_rows, 1)

    def test_different_location_creates_new_complaint(self):
        img_bytes = self._create_test_image()
        img = Image.open(io.BytesIO(img_bytes)).convert("RGB")
        h1 = imagehash.phash(img)

        # 1. Insert original complaint in Dehradun
        c1 = main.ComplaintDB(
            id="CFX-2026-ORIG02",
            category="Garbage / Waste",
            severity="Medium",
            status="Submitted",
            location="Dehradun",
            latitude=30.2899,
            longitude=78.1067,
            road_damage_score=0,
            image_hash=str(h1),
            corroboration_count=0,
        )
        self.db.add(c1)
        self.db.commit()

        # 2. Simulate submission 500 meters away (lat offset ~0.005)
        category = "Garbage / Waste"
        lat = 30.2950
        lon = 78.1067
        new_hash = h1

        normalized_category = main.normalize_category_name(category)
        candidates = (
            self.db.query(main.ComplaintDB)
            .filter(main.ComplaintDB.status != "Resolved")
            .filter(main.ComplaintDB.image_hash.isnot(None))
            .all()
        )

        matched_dup = None
        for existing in candidates:
            if main.normalize_category_name(existing.category) != normalized_category:
                continue
            dist = main.haversine_distance_meters(lat, lon, existing.latitude, existing.longitude)
            if dist > main.DUPLICATE_DISTANCE_METERS:
                continue
            existing_hash = imagehash.hex_to_hash(existing.image_hash)
            diff = new_hash - existing_hash
            if diff <= main.DUPLICATE_HASH_MAX_DIFFERENCE:
                matched_dup = existing
                break

        self.assertIsNone(matched_dup)

    def test_resolved_complaint_does_not_block_new_report(self):
        img_bytes = self._create_test_image()
        img = Image.open(io.BytesIO(img_bytes)).convert("RGB")
        h1 = imagehash.phash(img)

        # 1. Insert already resolved complaint
        c1 = main.ComplaintDB(
            id="CFX-2026-RESOLVED",
            category="Pothole / Road Damage",
            severity="High",
            status="Resolved",
            location="Main Street",
            latitude=30.2899,
            longitude=78.1067,
            road_damage_score=85,
            image_hash=str(h1),
            corroboration_count=0,
        )
        self.db.add(c1)
        self.db.commit()

        # 2. Query candidates for active duplicate
        candidates = (
            self.db.query(main.ComplaintDB)
            .filter(main.ComplaintDB.status != "Resolved")
            .filter(main.ComplaintDB.image_hash.isnot(None))
            .all()
        )

        self.assertEqual(len(candidates), 0)

if __name__ == "__main__":
    unittest.main()
