import sys
import os
import unittest
from unittest.mock import patch

backend_dir = os.path.dirname(os.path.abspath(__file__))
if backend_dir not in sys.path:
    sys.path.insert(0, backend_dir)

from ai.candidate1_adapter import DetectionItem, Candidate1DetectionResponse, TimingsMs
from ai.feature_extractor import extract_severity_features, SeverityFeatureVector
from ai.validation_service import validate_civic_image, ValidationDecisionState


class TestSeverityReadinessAndFeatureExtractor(unittest.TestCase):
    def test_01_feature_extractor_zero_detections(self):
        """Zero detections produces valid, non-null, bounded feature vector."""
        vec = extract_severity_features([], 640, 480)
        self.assertIsInstance(vec, SeverityFeatureVector)
        self.assertEqual(vec.detection_count, 0)
        self.assertEqual(vec.max_confidence, 0.0)
        self.assertEqual(vec.mean_confidence, 0.0)
        self.assertEqual(vec.confidence_std, 0.0)
        self.assertEqual(vec.total_bbox_area_ratio, 0.0)
        self.assertEqual(vec.spatial_spread, 0.0)
        features = vec.to_feature_list()
        self.assertEqual(len(features), 22)
        for f in features:
            self.assertFalse(f is None or f != f, "Feature contains NaN/None")

    def test_02_feature_extractor_single_detection(self):
        """Single detection extracts exact bounding area and confidence."""
        det = DetectionItem(
            class_id=0,
            class_name="pothole",
            confidence=0.88,
            bbox_xyxy=[100.0, 100.0, 200.0, 200.0],
            bbox_normalized=[0.1, 0.1, 0.2, 0.2],
        )
        vec = extract_severity_features([det], 1000, 1000)
        self.assertEqual(vec.detection_count, 1)
        self.assertEqual(vec.max_confidence, 0.88)
        self.assertEqual(vec.mean_confidence, 0.88)
        self.assertEqual(vec.confidence_std, 0.0)
        # Area: 100*100 / 1000*1000 = 0.01
        self.assertAlmostEqual(vec.total_bbox_area_ratio, 0.01, places=3)
        self.assertEqual(vec.has_pothole, 1)
        self.assertEqual(vec.has_garbage_waste, 0)

    def test_03_feature_extractor_multiple_detections_and_spatial_spread(self):
        """Multiple detections computes non-zero standard deviation and spatial spread."""
        det1 = DetectionItem(
            class_id=0,
            class_name="pothole",
            confidence=0.90,
            bbox_xyxy=[100.0, 100.0, 200.0, 200.0],
            bbox_normalized=[0.1, 0.1, 0.2, 0.2],
        )
        det2 = DetectionItem(
            class_id=3,
            class_name="street_light",
            confidence=0.70,
            bbox_xyxy=[700.0, 800.0, 900.0, 950.0],
            bbox_normalized=[0.7, 0.8, 0.9, 0.95],
        )
        vec = extract_severity_features([det1, det2], 1000, 1000)
        self.assertEqual(vec.detection_count, 2)
        self.assertEqual(vec.max_confidence, 0.90)
        self.assertAlmostEqual(vec.mean_confidence, 0.80, places=3)
        self.assertGreater(vec.confidence_std, 0.0)
        self.assertGreater(vec.spatial_spread, 0.5)  # Points are far apart
        self.assertEqual(vec.has_pothole, 1)
        self.assertEqual(vec.has_street_light, 1)
        self.assertEqual(vec.has_traffic_light, 0)

    def test_04_feature_extractor_clamping_and_robustness(self):
        """Handles negative/out-of-bounds bounding boxes safely."""
        det = DetectionItem(
            class_id=2,
            class_name="garbage_waste",
            confidence=0.95,
            bbox_xyxy=[-10.0, -10.0, 2000.0, 2000.0],  # Huge out-of-bounds box
            bbox_normalized=[-0.01, -0.01, 2.0, 2.0],
        )
        vec = extract_severity_features([det], 1000, 1000)
        self.assertLessEqual(vec.total_bbox_area_ratio, 1.0)
        self.assertLessEqual(vec.max_bbox_area_ratio, 1.0)
        self.assertLessEqual(vec.affected_area_ratio, 1.0)

    def test_05_feature_flag_rf_severity_disabled_by_default(self):
        """Verify CIVICFIX_RF_SEVERITY_ENABLED is disabled by default (Phase 7D safety)."""
        enabled = os.getenv("CIVICFIX_RF_SEVERITY_ENABLED", "false").lower() == "true"
        self.assertFalse(enabled, "RF severity must remain disabled by default in Phase 7D")

    def test_06_validation_layer_unaffected_by_severity_readiness(self):
        """Phase 7C visual validation remains 100% operational."""
        res = validate_civic_image(b"dummy", "Other Civic Issue")
        self.assertEqual(res.decision, ValidationDecisionState.DEFERRED_TO_LANGUAGE_REASONING)
        self.assertTrue(res.valid)


if __name__ == "__main__":
    unittest.main()
