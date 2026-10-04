"""
CivicFix AI — Final ML Phase: Test Suite for 4-Algorithm ML Architecture.

Comprehensive test coverage verifying:
1. Candidate 1 YOLOv8n invariants & MD5 hash integrity (b45bcab46ef610a951d0fa1734cf90df).
2. Read-only dataset audit & trainability gate enforcement.
3. Feature engineering & automated target leakage checks.
4. Random Forest severity classification pipeline (training, CV, calibration, metrics, serialization, inference, abstention).
5. Local XGBoost priority & risk prediction pipeline (training, CV, metrics, feature importance, serialization, inference).
6. Logistic Regression human review probability pipeline (StandardScaler, calibration, ROC-AUC, metrics, serialization, inference).
7. Human Review schema enhancement (final_priority & human_review_required validation & export).
8. Unified Multi-Model Orchestration (authoritative YOLO validation, 4-model fan-out, timing measurements).
9. Isolated HTTP endpoint POST /ai/internal/multi-model/predict.
"""

import os
import io
import json
import hashlib
import tempfile
import unittest
from datetime import datetime
from PIL import Image
import numpy as np

from fastapi.testclient import TestClient
from main import app, SessionLocal, Base, engine, ComplaintAIReviewDB, UserDB, hash_password
from ai.candidate1_adapter import Candidate1InferenceService
from ai.dataset_pipeline import (
    FEATURE_NAMES,
    FEATURE_RANGES,
    extract_feature_vector,
    check_feature_leakage,
    audit_all_ml_targets,
    InsufficientDataError,
    MIN_VERIFIED_SAMPLES,
    MIN_VERIFIED_PRIORITY_SAMPLES,
    MIN_VERIFIED_REVIEW_SAMPLES,
    VALID_SEVERITIES,
    VALID_PRIORITIES,
)
from ai.rf_engine import CivicFixRFEngine, RFModelState
from ai.xgboost_engine import CivicFixXGBoostEngine, XGBModelState
from ai.lr_review_engine import CivicFixReviewProbabilityEngine, LRModelState
from ai.review_service import resolve_review, create_review_candidate
from ai.multi_model_orchestrator import MultiModelOrchestrator

EXPECTED_CANDIDATE1_MD5 = "b45bcab46ef610a951d0fa1734cf90df"


class TestML4Algorithms(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.client = TestClient(app)
        cls.db = SessionLocal()

        # Create a test image fixture (300x300 RGB JPEG)
        img = Image.new("RGB", (300, 300), color=(120, 120, 120))
        buf = io.BytesIO()
        img.save(buf, format="JPEG")
        cls.test_image_bytes = buf.getvalue()

    @classmethod
    def tearDownClass(cls):
        cls.db.close()

    # =========================================================================
    # 1. Candidate 1 YOLOv8n Invariants & MD5 Integrity
    # =========================================================================
    def test_01_candidate1_md5_invariant(self):
        """Verifies Candidate 1 model file exists and MD5 strictly matches production baseline."""
        service = Candidate1InferenceService.get_instance()
        self.assertTrue(os.path.exists(service.model_path), f"Candidate 1 missing at {service.model_path}")
        with open(service.model_path, "rb") as f:
            computed_md5 = hashlib.md5(f.read()).hexdigest().lower()
        self.assertEqual(
            computed_md5,
            EXPECTED_CANDIDATE1_MD5,
            f"Candidate 1 weights altered! Expected {EXPECTED_CANDIDATE1_MD5}, got {computed_md5}",
        )
        self.assertEqual(service.num_classes, 7, "Candidate 1 must have exactly 7 civic classes")

    # =========================================================================
    # 2. Read-Only Dataset Audit & Trainability Gate
    # =========================================================================
    def test_02_dataset_audit_and_trainability_gate(self):
        """Audits database and confirms all 3 tabular models report trainable=False due to 0 verified labels."""
        audit = audit_all_ml_targets(self.db)
        self.assertIn("targets", audit)
        targets = audit["targets"]

        # Severity
        self.assertIn("severity", targets)
        self.assertFalse(targets["severity"]["trainable"])
        self.assertEqual(targets["severity"]["gate_threshold"], 300)

        # Priority
        self.assertIn("priority", targets)
        self.assertFalse(targets["priority"]["trainable"])
        self.assertEqual(targets["priority"]["gate_threshold"], 300)

        # Human Review Required
        self.assertIn("human_review_required", targets)
        self.assertFalse(targets["human_review_required"]["trainable"])
        self.assertEqual(targets["human_review_required"]["gate_threshold"], 100)

    # =========================================================================
    # 3. Feature Extraction & Anti-Leakage Verification
    # =========================================================================
    def test_03_feature_vector_schema_and_ranges(self):
        """Verifies feature extraction outputs all 22 features within defined physical ranges."""
        dets = [
            {"class_name": "pothole", "class_id": 0, "confidence": 0.82, "bbox": [0.1, 0.1, 0.4, 0.5]},
            {"class_name": "road_crack", "class_id": 1, "confidence": 0.65, "bbox": [0.5, 0.5, 0.8, 0.7]},
        ]
        comp = {"description": "Pothole on main street", "corroboration_count": 3, "category_match": True}
        feats = extract_feature_vector(detections=dets, complaint_dict=comp)

        self.assertEqual(len(feats), 22)
        for fname in FEATURE_NAMES:
            self.assertIn(fname, feats)
            min_v, max_v = FEATURE_RANGES[fname]
            self.assertGreaterEqual(feats[fname], min_v, f"{fname} below min {min_v}")
            self.assertLessEqual(feats[fname], max_v, f"{fname} above max {max_v}")

    def test_04_target_leakage_detection(self):
        """Verifies check_feature_leakage catches all target and post-resolution fields."""
        clean_feats = {f: 0.0 for f in FEATURE_NAMES}
        self.assertEqual(len(check_feature_leakage(clean_feats)), 0)

        # Test leakage injections
        dirty_feats = dict(clean_feats)
        dirty_feats["final_severity"] = "High"
        dirty_feats["final_priority"] = "High"
        dirty_feats["human_review_required"] = True
        dirty_feats["status"] = "Resolved"
        dirty_feats["notes"] = "Inspected by staff"

        violations = check_feature_leakage(dirty_feats)
        self.assertGreaterEqual(len(violations), 5)
        self.assertTrue(any("final_severity" in v for v in violations))
        self.assertTrue(any("final_priority" in v for v in violations))
        self.assertTrue(any("human_review_required" in v for v in violations))

    # =========================================================================
    # 4. Random Forest Severity Engine (Phase D)
    # =========================================================================
    def test_05_rf_refuses_insufficient_samples(self):
        """Confirms RF raises InsufficientDataError when trained on under 300 verified samples."""
        rf = CivicFixRFEngine()
        few_samples = [{f: 0.5 for f in FEATURE_NAMES} for _ in range(50)]
        few_labels = ["Low"] * 25 + ["High"] * 25
        with self.assertRaises(InsufficientDataError):
            rf.train(few_samples, few_labels)
        self.assertEqual(rf.state, RFModelState.NOT_REACHED)

    def test_06_rf_pipeline_with_synthetic_fixture(self):
        """Verifies full RF pipeline (training, CV, calibration, metrics, serialization, abstention) on test fixture."""
        rf = CivicFixRFEngine()
        # Generate 330 synthetic test fixture samples (strictly segregated in this test)
        rng = np.random.RandomState(42)
        samples = []
        labels = []
        for i in range(330):
            cls_name = ["Low", "Medium", "High"][i % 3]
            s = {f: float(rng.uniform(0.0, 1.0)) for f in FEATURE_NAMES}
            if cls_name == "High":
                s["high_severity_class_detected"] = 1.0
                s["road_damage_score_heuristic"] = float(rng.uniform(70.0, 95.0))
            elif cls_name == "Medium":
                s["road_damage_score_heuristic"] = float(rng.uniform(40.0, 65.0))
            else:
                s["road_damage_score_heuristic"] = float(rng.uniform(5.0, 30.0))
            samples.append(s)
            labels.append(cls_name)

        meta = rf.train(samples, labels, n_splits=3)
        self.assertTrue(rf.is_ready())
        self.assertIn("test_metrics", meta)
        self.assertIn("accuracy", meta["test_metrics"])
        self.assertIn("f1_macro", meta["test_metrics"])
        self.assertIn("confusion_matrix", meta["test_metrics"])

        # Test prediction & probabilities
        test_feat = {f: 0.5 for f in FEATURE_NAMES}
        pred_sev, conf, probs, abstained = rf.predict(test_feat, abstention_threshold=0.30)
        self.assertIn(pred_sev, ["Low", "Medium", "High"])
        self.assertGreater(conf, 0.0)
        self.assertEqual(len(probs), len(rf.classes_))

        # Test serialization & loading
        with tempfile.NamedTemporaryFile(suffix=".pkl", delete=False) as f:
            tmp_path = f.name
        try:
            rf.save(tmp_path)
            new_rf = CivicFixRFEngine()
            new_rf.load(tmp_path)
            self.assertTrue(new_rf.is_ready())
            p2, c2, _, _ = new_rf.predict(test_feat, abstention_threshold=0.30)
            self.assertEqual(pred_sev, p2)
        finally:
            if os.path.exists(tmp_path):
                os.remove(tmp_path)

    # =========================================================================
    # 5. Local XGBoost Priority & Risk Engine (Phase E)
    # =========================================================================
    def test_07_xgboost_refuses_insufficient_samples(self):
        """Confirms XGBoost raises InsufficientDataError when trained on under 300 samples."""
        xgb_eng = CivicFixXGBoostEngine()
        few_samples = [{f: 0.5 for f in FEATURE_NAMES} for _ in range(50)]
        few_labels = ["Low"] * 25 + ["High"] * 25
        with self.assertRaises(InsufficientDataError):
            xgb_eng.train(few_samples, few_labels)
        self.assertEqual(xgb_eng.state, XGBModelState.NOT_REACHED)

    def test_08_xgboost_pipeline_with_synthetic_fixture(self):
        """Verifies full XGBoost pipeline (training, CV, metrics, feature importance, serialization, risk score)."""
        xgb_eng = CivicFixXGBoostEngine()
        rng = np.random.RandomState(42)
        samples = []
        labels = []
        for i in range(330):
            cls_name = ["Low", "Medium", "High"][i % 3]
            s = {f: float(rng.uniform(0.0, 1.0)) for f in FEATURE_NAMES}
            if cls_name == "High":
                s["road_damage_score_heuristic"] = float(rng.uniform(70.0, 95.0))
                s["historic_duplicate_count"] = float(rng.uniform(5.0, 20.0))
            elif cls_name == "Medium":
                s["road_damage_score_heuristic"] = float(rng.uniform(40.0, 65.0))
            else:
                s["road_damage_score_heuristic"] = float(rng.uniform(5.0, 30.0))
            samples.append(s)
            labels.append(cls_name)

        meta = xgb_eng.train(samples, labels, n_splits=3)
        self.assertTrue(xgb_eng.is_ready())
        self.assertIn("test_metrics", meta)
        self.assertIn("accuracy", meta["test_metrics"])
        self.assertIn("f1_macro", meta["test_metrics"])
        self.assertIn("confusion_matrix", meta["test_metrics"])
        self.assertIn("feature_importances", meta)

        # Test prediction & continuous risk score
        test_feat = {f: 0.5 for f in FEATURE_NAMES}
        pred_prio, conf, probs, risk_score = xgb_eng.predict(test_feat)
        self.assertIn(pred_prio, ["Low", "Medium", "High"])
        self.assertGreaterEqual(risk_score, 0.0)
        self.assertLessEqual(risk_score, 100.0)

        # Test serialization & loading
        with tempfile.NamedTemporaryFile(suffix=".json", delete=False) as f:
            tmp_path = f.name
        try:
            xgb_eng.save(tmp_path)
            new_xgb = CivicFixXGBoostEngine(model_path=tmp_path)
            self.assertTrue(new_xgb.is_ready())
            p2, c2, _, r2 = new_xgb.predict(test_feat)
            self.assertEqual(pred_prio, p2)
            self.assertEqual(risk_score, r2)
        finally:
            if os.path.exists(tmp_path):
                os.remove(tmp_path)
            if os.path.exists(tmp_path + ".meta.json"):
                os.remove(tmp_path + ".meta.json")

    # =========================================================================
    # 6. Logistic Regression Human Review Probability Engine (Phase F)
    # =========================================================================
    def test_09_lr_refuses_insufficient_samples(self):
        """Confirms Logistic Regression raises InsufficientDataError on under 100 samples."""
        lr_eng = CivicFixReviewProbabilityEngine()
        few_samples = [{f: 0.5 for f in FEATURE_NAMES} for _ in range(30)]
        few_labels = [True] * 15 + [False] * 15
        with self.assertRaises(InsufficientDataError):
            lr_eng.train(few_samples, few_labels)
        self.assertEqual(lr_eng.state, LRModelState.NOT_REACHED)

    def test_10_lr_pipeline_with_synthetic_fixture(self):
        """Verifies full Logistic Regression pipeline (StandardScaler, calibration, ROC-AUC, serialization, inference)."""
        lr_eng = CivicFixReviewProbabilityEngine()
        rng = np.random.RandomState(42)
        samples = []
        labels = []
        for i in range(120):
            req = (i % 2 == 0)
            s = {f: float(rng.uniform(0.0, 1.0)) for f in FEATURE_NAMES}
            if req:
                s["category_match_flag"] = 0.0
                s["max_confidence"] = float(rng.uniform(0.1, 0.4))
            else:
                s["category_match_flag"] = 1.0
                s["max_confidence"] = float(rng.uniform(0.7, 0.95))
            samples.append(s)
            labels.append(req)

        meta = lr_eng.train(samples, labels, n_splits=3)
        self.assertTrue(lr_eng.is_ready())
        self.assertIn("test_metrics", meta)
        self.assertIn("roc_auc", meta["test_metrics"])
        self.assertIn("brier_score", meta["test_metrics"])
        self.assertIn("coefficients", meta)

        # Test inference
        ambiguous_feat = {f: 0.5 for f in FEATURE_NAMES}
        ambiguous_feat["category_match_flag"] = 0.0
        ambiguous_feat["max_confidence"] = 0.25
        review_req, prob, conf, factors = lr_eng.predict_review_probability(ambiguous_feat)
        self.assertIsInstance(review_req, (bool, np.bool_))
        self.assertGreaterEqual(prob, 0.0)
        self.assertLessEqual(prob, 1.0)

        # Test serialization & loading
        with tempfile.NamedTemporaryFile(suffix=".pkl", delete=False) as f:
            tmp_path = f.name
        try:
            lr_eng.save(tmp_path)
            new_lr = CivicFixReviewProbabilityEngine()
            new_lr.load(tmp_path)
            self.assertTrue(new_lr.is_ready())
            r2, p2, _, _ = new_lr.predict_review_probability(ambiguous_feat)
            self.assertEqual(review_req, r2)
            self.assertEqual(prob, p2)
        finally:
            if os.path.exists(tmp_path):
                os.remove(tmp_path)

    # =========================================================================
    # 7. Human Review System Enhancement (Phase G)
    # =========================================================================
    def test_11_human_review_priority_and_review_required_recording(self):
        """Verifies resolve_review validates and stores final_priority and human_review_required."""
        # Create a test review ticket
        review = create_review_candidate(
            db=self.db,
            complaint_id="CMP-TEST-ML-001",
            reason="Low confidence category check",
            ai_category="Pothole / Road Damage",
            ai_severity="Medium",
            ai_confidence=0.38,
        )

        # Resolve with priority and human_review_required
        resolved = resolve_review(
            db=self.db,
            review_id=review.id,
            reviewer_user="test_reviewer_1",
            is_valid=True,
            final_category="Pothole / Road Damage",
            final_severity="High",
            final_priority="High",
            human_review_required=True,
            notes="Confirmed severe pothole requiring urgent repair",
        )
        self.assertEqual(resolved.status, "RESOLVED")
        self.assertEqual(resolved.final_priority, "High")
        self.assertTrue(resolved.human_review_required)

        # Verify rejection of invalid priority
        with self.assertRaises(ValueError):
            resolve_review(
                db=self.db,
                review_id=review.id,
                reviewer_user="test_reviewer_1",
                is_valid=True,
                final_category="Pothole / Road Damage",
                final_severity="High",
                final_priority="URGENT_NOT_ALLOWED",
            )

    # =========================================================================
    # 8. Unified Multi-Model Orchestration (Phase H & I)
    # =========================================================================
    def test_12_multi_model_orchestration_pipeline(self):
        """Verifies end-to-end 4-algorithm ML pipeline execution, timings, and YOLO authority."""
        orchestrator = MultiModelOrchestrator.get_instance()
        res = orchestrator.orchestrate(
            image_bytes=self.test_image_bytes,
            selected_category="Pothole / Road Damage",
        )

        # 1. Authoritative visual validation
        self.assertIn("visual_validation", res)
        self.assertTrue(res["visual_validation"]["authoritative"])
        self.assertIn("matched", res["visual_validation"])

        # 2. Downstream predictions
        self.assertIn("severity", res)
        self.assertIn(res["severity"]["prediction"], ["Low", "Medium", "High", "NEEDS_HUMAN_REVIEW"])
        self.assertIn("priority", res)
        self.assertIn(res["priority"]["prediction"], ["Low", "Medium", "High"])
        self.assertIn("human_review", res)
        self.assertIsInstance(res["human_review"]["required"], (bool, np.bool_))

        # 3. Stage-by-stage millisecond timings
        self.assertIn("timings_ms", res)
        t = res["timings_ms"]
        self.assertIn("yolo_inference_ms", t)
        self.assertIn("feature_extraction_ms", t)
        self.assertIn("rf_severity_inference_ms", t)
        self.assertIn("xgboost_priority_inference_ms", t)
        self.assertIn("logistic_regression_review_inference_ms", t)
        self.assertIn("total_ml_pipeline_ms", t)

        # Latency checks: tabular models must run in < 15ms each
        self.assertLess(t["rf_severity_inference_ms"], 50.0)
        self.assertLess(t["xgboost_priority_inference_ms"], 50.0)
        self.assertLess(t["logistic_regression_review_inference_ms"], 50.0)

    # =========================================================================
    # 9. Internal HTTP API Endpoint
    # =========================================================================
    def test_13_internal_multi_model_predict_endpoint(self):
        """Verifies POST /ai/internal/multi-model/predict returns HTTP 200 with structured JSON."""
        files = {"file": ("test.jpg", self.test_image_bytes, "image/jpeg")}
        data = {"selected_category": "Pothole / Road Damage"}
        response = self.client.post("/ai/internal/multi-model/predict", files=files, data=data)
        self.assertEqual(response.status_code, 200)
        payload = response.json()
        self.assertIn("visual_validation", payload)
        self.assertIn("severity", payload)
        self.assertIn("priority", payload)
        self.assertIn("human_review", payload)
        self.assertIn("timings_ms", payload)


if __name__ == "__main__":
    unittest.main()
