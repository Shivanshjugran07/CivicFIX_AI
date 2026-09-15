"""
CivicFix AI — Phase 8B-8F Hardened Test Suite.

Tests:
1. Feature snapshot extraction & Range validation
2. Target leakage check (verifies no target fields in features)
3. Anti-leakage grouped dataset splitting (no image or duplicate across splits)
4. Multi-annotator disagreement detection & adjudication filtering
5. Dataset quality gate fail-closed behavior
6. RF engine training refusal on insufficient labels (< 300)
7. RF engine confidence-based abstention (NEEDS_HUMAN_REVIEW)
8. RF engine baseline comparison (majority class vs heuristic vs RF)
9. Shadow mode side-effect quarantine & human-grounded evaluation
10. PSI drift calculation with sample size guard (< 50 -> INSUFFICIENT_SAMPLE)
11. Active learning candidate mining deduplication
12. Retraining recommendation logic (recommendation-only)
13. Model registry full schema & checksum integrity verification
"""

import os
import sys
import unittest
import json
import tempfile
from unittest.mock import MagicMock
from datetime import datetime
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

backend_dir = os.path.dirname(os.path.abspath(__file__))
if backend_dir not in sys.path:
    sys.path.insert(0, backend_dir)

from main import Base, ComplaintDB, ComplaintAIReviewDB
from ai.dataset_pipeline import (
    FEATURE_NAMES,
    FEATURE_RANGES,
    extract_feature_vector,
    check_feature_leakage,
    validate_dataset_quality,
    create_leakage_free_splits,
    audit_dataset_readiness,
    export_dataset_manifest,
    InsufficientDataError,
    MIN_VERIFIED_SAMPLES,
)
from ai.rf_engine import CivicFixRFEngine, RFModelState, ABSTENTION_THRESHOLD
from ai.rf_shadow import RFShadowEvaluator
from ai.performance_monitor import (
    AIPerformanceMonitor,
    calculate_psi,
    BASELINE_CLASS_DISTRIBUTION,
    MIN_SAMPLE_SIZE_FOR_DRIFT,
)
from ai.model_registry import ModelRegistry, CANONICAL_MODELS, ModelStatus

# SQLite in-memory DB
TEST_DATABASE_URL = "sqlite:///:memory:"
engine = create_engine(TEST_DATABASE_URL, connect_args={"check_same_thread": False}, poolclass=StaticPool)
TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)


class TestPhase8Bto8FHardened(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        Base.metadata.create_all(bind=engine)

    @classmethod
    def tearDownClass(cls):
        Base.metadata.drop_all(bind=engine)

    def setUp(self):
        self.db = TestingSessionLocal()
        self.db.query(ComplaintAIReviewDB).delete()
        self.db.query(ComplaintDB).delete()
        self.db.commit()

    def tearDown(self):
        self.db.close()

    def test_01_feature_extraction_and_ranges(self):
        """Feature extraction produces exact 22 features within valid biological/engineering ranges."""
        detections = [
            {"class_name": "pothole", "class_id": 0, "confidence": 0.85, "bbox": [0.1, 0.2, 0.5, 0.6]},
            {"class_name": "road_crack", "class_id": 1, "confidence": 0.72, "bbox": [0.3, 0.3, 0.6, 0.7]},
        ]
        complaint = {
            "description": "Deep pothole causing traffic jam",
            "road_damage_score": 65,
            "corroboration_count": 2,
            "category_match": True,
        }

        features = extract_feature_vector(detections, complaint, datetime(2026, 7, 15, 14, 30))

        self.assertEqual(len(features), 22)
        for f in FEATURE_NAMES:
            self.assertIn(f, features)
            val = features[f]
            min_v, max_v = FEATURE_RANGES[f]
            self.assertGreaterEqual(val, min_v, f"Feature {f} below min")
            self.assertLessEqual(val, max_v, f"Feature {f} above max")

    def test_02_feature_leakage_detector(self):
        """Feature leakage detector flags any target labels or reviewer fields inside feature dictionary."""
        clean_features = {f: 0.5 for f in FEATURE_NAMES}
        self.assertEqual(len(check_feature_leakage(clean_features)), 0)

        dirty_features = dict(clean_features)
        dirty_features["final_severity"] = "High"
        dirty_features["reviewer_id"] = "officer_99"

        violations = check_feature_leakage(dirty_features)
        self.assertEqual(len(violations), 2)
        self.assertTrue(any("final_severity" in v for v in violations))

    def test_03_anti_leakage_grouped_dataset_splitting(self):
        """Dataset splitting by cluster ensures identical images or duplicate complaints never cross splits."""
        # Create 100 mock records with 20 shared duplicate clusters
        records = []
        for i in range(100):
            cluster_id = f"CLUSTER-{i % 20}"  # 20 distinct image clusters
            records.append({
                "complaint_id": f"CMP-{i}",
                "image_hash": f"HASH-{i % 20}",
                "duplicate_of_complaint_id": cluster_id,
                "final_severity": "High" if i % 2 == 0 else "Medium",
                "features": {f: 0.5 for f in FEATURE_NAMES},
            })

        splits = create_leakage_free_splits(records, train_ratio=0.70, val_ratio=0.15, test_ratio=0.15, seed=42)

        train_images = {r["image_hash"] for r in splits["train"]}
        val_images = {r["image_hash"] for r in splits["val"]}
        test_images = {r["image_hash"] for r in splits["test"]}

        # Intersect checks: ZERO leakage across partitions
        self.assertEqual(len(train_images.intersection(val_images)), 0)
        self.assertEqual(len(train_images.intersection(test_images)), 0)
        self.assertEqual(len(val_images.intersection(test_images)), 0)
        self.assertTrue(splits["statistics"]["leakage_verified"])

    def test_04_multi_annotator_disagreement_detection(self):
        """Multi-annotator disagreement without admin adjudication is excluded from verified training set."""
        # Reviewer 1 said High
        r1 = ComplaintAIReviewDB(
            id="REV-DIS-1",
            complaint_id="CMP-DIS-001",
            status="RESOLVED",
            reason="Initial review",
            ai_category="Pothole / Road Damage",
            final_category="Pothole / Road Damage",
            ai_severity="Medium",
            final_severity="High",
            final_decision="VALID",
            human_confidence=0.9,
            ai_feature_snapshot=json.dumps({f: 0.5 for f in FEATURE_NAMES}),
        )
        # Reviewer 2 said Low
        r2 = ComplaintAIReviewDB(
            id="REV-DIS-2",
            complaint_id="CMP-DIS-001",
            status="RESOLVED",
            reason="Second review",
            ai_category="Pothole / Road Damage",
            final_category="Pothole / Road Damage",
            ai_severity="Medium",
            final_severity="Low",
            final_decision="VALID",
            human_confidence=0.8,
            ai_feature_snapshot=json.dumps({f: 0.5 for f in FEATURE_NAMES}),
        )
        self.db.add_all([r1, r2])
        self.db.commit()

        audit = audit_dataset_readiness(self.db)
        self.assertEqual(audit["unresolved_disagreements_count"], 1)
        self.assertEqual(audit["verified_human_labels_count"], 0)  # excluded!

    def test_05_dataset_readiness_audit_blocked_fail_closed(self):
        """Database with insufficient verified labels cleanly returns BLOCKED_INSUFFICIENT_LABELS."""
        # Insert 3 resolved reviews (< 300 required)
        for i in range(3):
            r = ComplaintAIReviewDB(
                id=f"REV-TEST-{i}",
                complaint_id=f"CMP-TEST-{i}",
                status="RESOLVED",
                reason="Test readiness audit",
                ai_category="Pothole / Road Damage",
                final_category="Pothole / Road Damage",
                ai_severity="Medium",
                final_severity="High",
                final_decision="VALID",
                human_confidence=0.95,
                ai_feature_snapshot=json.dumps({f: 0.5 for f in FEATURE_NAMES}),
            )
            self.db.add(r)
        self.db.commit()

        audit = audit_dataset_readiness(self.db)
        self.assertFalse(audit["gate_passed"])
        self.assertEqual(audit["status"], "BLOCKED_INSUFFICIENT_LABELS")
        self.assertEqual(audit["verified_human_labels_count"], 3)
        self.assertEqual(audit["min_required_threshold"], 300)
        self.assertEqual(audit["label_deficit"], 297)

    def test_06_rf_engine_refuses_training_under_threshold(self):
        """Random Forest engine strictly enforces >= 300 verified labels and raises InsufficientDataError."""
        engine = CivicFixRFEngine()
        self.assertFalse(engine.is_ready())
        self.assertEqual(engine.state, RFModelState.NOT_REACHED)

        dummy_samples = [{f: 0.5 for f in FEATURE_NAMES} for _ in range(25)]
        dummy_labels = ["Medium"] * 25

        with self.assertRaises(InsufficientDataError):
            engine.train(dummy_samples, dummy_labels)

        self.assertEqual(engine.state, RFModelState.NOT_REACHED)

    def test_07_rf_engine_abstention_on_low_confidence(self):
        """When trained model has low confidence (< 0.45), it safely abstains to NEEDS_HUMAN_REVIEW."""
        engine = CivicFixRFEngine()
        # Mock ready state
        engine.model = MagicMock()
        engine.state = RFModelState.ACTIVE
        # Equal probabilities -> max_prob = 0.25 (< 0.45 threshold)
        engine.calibrated_model = MagicMock()
        engine.calibrated_model.predict_proba.return_value = [[0.25, 0.25, 0.25, 0.25]]

        pred, conf, probs, is_abstained = engine.predict({f: 0.5 for f in FEATURE_NAMES})
        self.assertEqual(pred, "NEEDS_HUMAN_REVIEW")
        self.assertTrue(is_abstained)
        self.assertAlmostEqual(conf, 0.25)

    def test_08_rf_engine_baseline_comparison(self):
        """Evaluates model against majority class and rule-based heuristic baselines."""
        engine = CivicFixRFEngine()
        X_test = [
            {"road_damage_score_heuristic": 85.0, "max_confidence": 0.9, "high_severity_class_detected": 1.0},
            {"road_damage_score_heuristic": 50.0, "max_confidence": 0.6, "high_severity_class_detected": 0.0},
            {"road_damage_score_heuristic": 20.0, "max_confidence": 0.4, "high_severity_class_detected": 0.0},
        ]
        y_test = ["High", "Medium", "Low"]

        metrics = engine.evaluate_against_baselines(X_test, y_test)
        self.assertEqual(metrics["test_sample_size"], 3)
        self.assertIn("majority_class_accuracy", metrics)
        self.assertIn("heuristic_rule_accuracy", metrics)
        self.assertAlmostEqual(metrics["heuristic_rule_accuracy"], 1.0)  # heuristic matches synthetic labels perfectly

    def test_09_rf_shadow_quarantine_and_human_grounded_eval(self):
        """Shadow mode safely evaluates requests with zero side effects, and uses only human ground truth."""
        shadow = RFShadowEvaluator()
        features = {"road_damage_score_heuristic": 70.0, "max_confidence": 0.85}

        res = shadow.evaluate(features, heuristic_severity="High", heuristic_score=70.0)
        self.assertEqual(res["status"], "INACTIVE_AWAITING_MODEL")
        self.assertTrue(res["side_effects_quarantined"])

        # Refuses to evaluate model quality without human verified labels
        empty_eval = shadow.evaluate_against_human_ground_truth([], [])
        self.assertFalse(empty_eval["ground_truth_available"])

        # Evaluates cleanly with human verified labels
        mock_records = [{"rf_severity": "High"}, {"rf_severity": "Medium"}]
        mock_truth = ["High", "Medium"]
        grounded_eval = shadow.evaluate_against_human_ground_truth(mock_records, mock_truth)
        self.assertTrue(grounded_eval["ground_truth_available"])
        self.assertEqual(grounded_eval["human_grounded_accuracy"], 1.0)

    def test_10_psi_drift_sample_size_guard(self):
        """PSI calculation guards against small sample noise (< 50 samples returns INSUFFICIENT_SAMPLE)."""
        # Case A: Sample size < 50
        psi_small, status_small = calculate_psi(BASELINE_CLASS_DISTRIBUTION, {"pothole": 1.0}, total_samples=10)
        self.assertIsNone(psi_small)
        self.assertEqual(status_small, "INSUFFICIENT_SAMPLE")

        # Case B: Sufficient sample size (N = 100), stable distribution
        psi_stable, status_stable = calculate_psi(
            BASELINE_CLASS_DISTRIBUTION,
            BASELINE_CLASS_DISTRIBUTION,
            total_samples=100,
        )
        self.assertAlmostEqual(psi_stable, 0.0, places=3)
        self.assertEqual(status_stable, "STABLE")

    def test_11_active_learning_mining_deduplication(self):
        """Active learning candidate mining prevents duplicate entries for the same complaint."""
        monitor = AIPerformanceMonitor()
        added1 = monitor.mine_retraining_candidate(
            complaint_id="CMP-MINE-001",
            image_url="http://img.com/1.jpg",
            yolo_detections=[{"class_name": "pothole", "confidence": 0.35}],
            reason="ambiguous_detection",
        )
        self.assertTrue(added1)

        # Second attempt with same complaint ID is skipped
        added2 = monitor.mine_retraining_candidate(
            complaint_id="CMP-MINE-001",
            image_url="http://img.com/1.jpg",
            yolo_detections=[{"class_name": "pothole", "confidence": 0.35}],
            reason="duplicate_attempt",
        )
        self.assertFalse(added2)
        self.assertEqual(len(monitor.retraining_candidates), 1)

    def test_12_retraining_recommendation_logic(self):
        """Retraining engine provides recommendation-only advice without automatic deployment."""
        monitor = AIPerformanceMonitor()

        # Case 1: < 300 verified labels
        rec1 = monitor.evaluate_retraining_readiness(verified_labels_count=17)
        self.assertEqual(rec1["recommendation"], "COLLECT_MORE_LABELS")
        self.assertFalse(rec1["automated_retrain_allowed"])

        # Case 2: 350 labels, insufficient monitoring samples
        rec2 = monitor.evaluate_retraining_readiness(verified_labels_count=350)
        self.assertEqual(rec2["recommendation"], "INSUFFICIENT_EVIDENCE")

    def test_13_model_registry_full_schema_and_integrity(self):
        """Model registry validates files, verifies MD5 checksums, and rejects mismatches."""
        audit = ModelRegistry.audit_registry()
        self.assertEqual(audit["registry_status"], "VERIFIED")
        self.assertIn("models", audit)

        yolo1 = audit["models"]["yolo_candidate1"]
        self.assertTrue(yolo1["file_exists"])
        self.assertTrue(yolo1["checksum_verified"])
        self.assertEqual(yolo1["status"], ModelStatus.PRODUCTION.value)
        self.assertIn("dataset_version", yolo1)
        self.assertIn("feature_version", yolo1)

        legacy = audit["models"]["yolo_legacy"]
        self.assertTrue(legacy["file_exists"])
        self.assertTrue(legacy["checksum_verified"])
        self.assertEqual(legacy["status"], ModelStatus.RETIRED.value)


if __name__ == "__main__":
    unittest.main()
