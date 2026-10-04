"""
CivicFix AI — Supervised ML Phase: Logistic Regression Human Review Probability Engine.

Predicts complaint-level probability of requiring human municipal review (Yes / No)
using 22 inference-time features. Includes StandardScaler normalization, probability
calibration (CalibratedClassifierCV), ROC-AUC evaluation, and singleton lifecycle.
"""

import os
import json
import pickle
import logging
import threading
from enum import Enum
from typing import Dict, Any, List, Optional, Tuple
from datetime import datetime
import numpy as np

logger = logging.getLogger("civicfix.ai.lr_review_engine")

from ai.dataset_pipeline import (
    FEATURE_NAMES,
    FEATURE_SCHEMA_VERSION,
    InsufficientDataError,
    MIN_VERIFIED_REVIEW_SAMPLES,
)

MODEL_SCHEMA_VERSION = "civicfix_lr_review_v1.0"
DEFAULT_MODEL_PATH = os.path.join(os.path.dirname(__file__), "civicfix_lr_review_v1.pkl")
DECISION_THRESHOLD = 0.50


class LRModelState(str, Enum):
    NOT_REACHED = "NOT_REACHED"
    TRAINED = "TRAINED"
    SHADOW = "SHADOW"
    ACTIVE = "ACTIVE"
    FALLBACK = "FALLBACK"


class CivicFixReviewProbabilityEngine:
    """
    Production Logistic Regression Engine for estimating the probability
    that an incoming complaint requires municipal human review.
    """

    _instance: Optional["CivicFixReviewProbabilityEngine"] = None
    _lock = threading.Lock()

    def __init__(self, model_path: Optional[str] = None):
        self.model_path = model_path or DEFAULT_MODEL_PATH
        self.pipeline = None  # StandardScaler + Calibrated LogisticRegression
        self.scaler = None
        self.model = None
        self.feature_names = list(FEATURE_NAMES)
        self.classes_ = ["NO", "YES"]  # 0: Auto-triaged (No review), 1: Human review required
        self.state = LRModelState.NOT_REACHED
        self.training_metadata: Dict[str, Any] = {}
        self.coefficients_: Dict[str, float] = {}

        if self.model_path and os.path.exists(self.model_path):
            try:
                self.load(self.model_path)
            except Exception as e:
                logger.warning(f"Could not load Logistic Regression model from {self.model_path}: {e}")

    @classmethod
    def get_instance(cls, model_path: Optional[str] = None) -> "CivicFixReviewProbabilityEngine":
        if cls._instance is None:
            with cls._lock:
                if cls._instance is None:
                    cls._instance = cls(model_path=model_path)
        return cls._instance

    @classmethod
    def reset_instance(cls) -> None:
        with cls._lock:
            cls._instance = None

    def is_ready(self) -> bool:
        return self.pipeline is not None and self.state in (
            LRModelState.TRAINED,
            LRModelState.SHADOW,
            LRModelState.ACTIVE,
        )

    def train(
        self,
        samples: List[Dict[str, Any]],
        labels: List[bool],  # True: Review required, False: No review required
        n_splits: int = 5,
        test_size: float = 0.20,
    ) -> Dict[str, Any]:
        """
        Trains calibrated Logistic Regression on verified ground-truth review outcomes.
        Enforces MIN_VERIFIED_REVIEW_SAMPLES (100) gate.
        """
        if len(samples) < MIN_VERIFIED_REVIEW_SAMPLES:
            self.state = LRModelState.NOT_REACHED
            raise InsufficientDataError(
                f"Cannot train Logistic Regression: verified samples ({len(samples)}) is below "
                f"required gate threshold of {MIN_VERIFIED_REVIEW_SAMPLES} labels."
            )

        from collections import Counter
        class_counts = Counter(labels)
        if class_counts.get(True, 0) < 20 or class_counts.get(False, 0) < 20:
            raise InsufficientDataError(
                f"Severe imbalance: True={class_counts.get(True, 0)}, False={class_counts.get(False, 0)}. "
                f"Minimum 20 per binary class required."
            )

        from sklearn.linear_model import LogisticRegression
        from sklearn.preprocessing import StandardScaler
        from sklearn.calibration import CalibratedClassifierCV
        from sklearn.model_selection import StratifiedKFold, train_test_split
        from sklearn.metrics import (
            accuracy_score,
            precision_score,
            recall_score,
            f1_score,
            roc_auc_score,
            brier_score_loss,
            confusion_matrix,
        )

        X = np.array([[float(s.get(f, 0.0)) for f in self.feature_names] for s in samples], dtype=np.float64)
        y = np.array([1 if l else 0 for l in labels], dtype=np.int32)

        X_train, X_test, y_train, y_test = train_test_split(
            X, y, test_size=test_size, random_state=42, stratify=y
        )

        # Scale features
        scaler = StandardScaler()
        X_train_scaled = scaler.fit_transform(X_train)
        X_test_scaled = scaler.transform(X_test)

        # Cross-validation for ROC-AUC
        skf = StratifiedKFold(n_splits=min(n_splits, min(class_counts.values())), shuffle=True, random_state=42)
        cv_rocs = []
        for train_idx, val_idx in skf.split(X_train_scaled, y_train):
            cv_clf = LogisticRegression(class_weight="balanced", max_iter=500, solver="lbfgs", random_state=42)
            cv_clf.fit(X_train_scaled[train_idx], y_train[train_idx])
            val_probs = cv_clf.predict_proba(X_train_scaled[val_idx])[:, 1]
            try:
                cv_rocs.append(roc_auc_score(y_train[val_idx], val_probs))
            except Exception:
                pass

        # Fit base model
        base_lr = LogisticRegression(class_weight="balanced", max_iter=500, solver="lbfgs", random_state=42)
        base_lr.fit(X_train_scaled, y_train)

        # Calibrate probabilities with sigmoid
        calibrated = CalibratedClassifierCV(estimator=base_lr, method="sigmoid", cv=3)
        calibrated.fit(X_train_scaled, y_train)

        # Test evaluation
        y_prob = calibrated.predict_proba(X_test_scaled)[:, 1]
        y_pred = (y_prob >= DECISION_THRESHOLD).astype(int)

        acc = float(accuracy_score(y_test, y_pred))
        prec = float(precision_score(y_test, y_pred, zero_division=0))
        rec = float(recall_score(y_test, y_pred, zero_division=0))
        f1 = float(f1_score(y_test, y_pred, zero_division=0))
        roc = float(roc_auc_score(y_test, y_prob)) if len(np.unique(y_test)) > 1 else 0.50
        brier = float(brier_score_loss(y_test, y_prob))
        cm = confusion_matrix(y_test, y_pred).tolist()

        coefs = {
            f: round(float(c), 4)
            for f, c in zip(self.feature_names, base_lr.coef_[0])
        }

        self.scaler = scaler
        self.model = base_lr
        self.pipeline = calibrated
        self.state = LRModelState.TRAINED
        self.coefficients_ = coefs
        self.training_metadata = {
            "model_schema_version": MODEL_SCHEMA_VERSION,
            "feature_schema_version": FEATURE_SCHEMA_VERSION,
            "trained_at": datetime.utcnow().isoformat(),
            "sample_count": len(samples),
            "train_samples": len(X_train),
            "test_samples": len(X_test),
            "decision_threshold": DECISION_THRESHOLD,
            "cv_roc_auc_mean": round(float(np.mean(cv_rocs)), 4) if cv_rocs else 0.0,
            "test_metrics": {
                "accuracy": round(acc, 4),
                "precision": round(prec, 4),
                "recall": round(rec, 4),
                "f1": round(f1, 4),
                "roc_auc": round(roc, 4),
                "brier_score": round(brier, 4),
                "confusion_matrix": cm,
            },
            "coefficients": coefs,
        }
        return self.training_metadata

    def predict_review_probability(
        self, feature_dict: Dict[str, float]
    ) -> Tuple[bool, float, float, Dict[str, float]]:
        """
        Infers review probability.
        Returns: (review_required, probability, confidence, factors)
        """
        if not self.is_ready():
            return self._heuristic_fallback(feature_dict)

        vector = np.array(
            [[float(feature_dict.get(f, 0.0)) for f in self.feature_names]],
            dtype=np.float64,
        )
        scaled_vector = self.scaler.transform(vector)
        prob_yes = float(self.pipeline.predict_proba(scaled_vector)[0][1])

        review_required = prob_yes >= DECISION_THRESHOLD
        confidence = round(prob_yes if review_required else (1.0 - prob_yes), 4)

        # Identify top contributing features to review recommendation
        contributions = {}
        for f in self.feature_names:
            c = self.coefficients_.get(f, 0.0)
            val = float(feature_dict.get(f, 0.0))
            if abs(c) > 0.05 and val > 0:
                contributions[f] = round(c * val, 3)

        top_factors = dict(sorted(contributions.items(), key=lambda x: abs(x[1]), reverse=True)[:5])

        return review_required, round(prob_yes, 4), confidence, top_factors

    def _heuristic_fallback(
        self, feature_dict: Dict[str, float]
    ) -> Tuple[bool, float, float, Dict[str, float]]:
        """
        Fallback heuristic based on AI ambiguity, confidence margins, and multiple defect types.
        """
        max_conf = feature_dict.get("max_confidence", 0.5)
        cat_match = feature_dict.get("category_match_flag", 1.0)
        multi_defects = feature_dict.get("has_multiple_defect_types", 0.0)
        total_dets = feature_dict.get("total_detections", 0.0)

        prob = 0.15  # baseline 15% probability
        factors = {}

        if cat_match == 0.0:
            prob += 0.45
            factors["category_mismatch"] = 0.45
        if max_conf < 0.45:
            prob += 0.25
            factors["low_vision_confidence"] = 0.25
        if multi_defects > 0:
            prob += 0.15
            factors["multiple_defect_types"] = 0.15
        if total_dets == 0:
            prob += 0.30
            factors["no_vision_detections"] = 0.30

        prob = min(0.95, max(0.05, prob))
        review_required = prob >= DECISION_THRESHOLD
        confidence = round(prob if review_required else (1.0 - prob), 4)

        return review_required, round(prob, 4), confidence, factors

    def save(self, output_path: str) -> None:
        """Serializes the calibrated Logistic Regression model and metadata."""
        if not self.pipeline:
            raise ValueError("No model to save")
        payload = {
            "scaler": self.scaler,
            "base_model": self.model,
            "calibrated_pipeline": self.pipeline,
            "feature_names": self.feature_names,
            "classes": self.classes_,
            "coefficients": self.coefficients_,
            "feature_schema_version": FEATURE_SCHEMA_VERSION,
            "model_schema_version": MODEL_SCHEMA_VERSION,
            "training_metadata": self.training_metadata,
            "state": self.state.value,
        }
        with open(output_path, "wb") as f:
            pickle.dump(payload, f)
        logger.info(f"Saved Logistic Regression model to {output_path}")

    def load(self, input_path: str) -> None:
        """Loads serialized Logistic Regression model."""
        with open(input_path, "rb") as f:
            payload = pickle.load(f)
        self.scaler = payload["scaler"]
        self.model = payload["base_model"]
        self.pipeline = payload["calibrated_pipeline"]
        self.feature_names = payload.get("feature_names", self.feature_names)
        self.classes_ = payload.get("classes", self.classes_)
        self.coefficients_ = payload.get("coefficients", {})
        self.training_metadata = payload.get("training_metadata", {})
        self.state = LRModelState.TRAINED
        logger.info(f"Loaded Logistic Regression model from {input_path}")
