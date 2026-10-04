"""
CivicFix AI — Phase 8C: Multi-Feature Random Forest Severity & Scoring Engine (Hardened).

Production-grade classifier with calibrated probability output, 22 engineered features,
feature importance tracking, strict gate validation against unverified training data,
confidence-based abstention (NEEDS_HUMAN_REVIEW), and baseline benchmarking.
"""

import os
import json
import pickle
import logging
import threading
from enum import Enum

from typing import Dict, Any, List, Optional, Tuple
from datetime import datetime

logger = logging.getLogger("civicfix.ai.rf_engine")

from ai.dataset_pipeline import (
    FEATURE_NAMES,
    FEATURE_SCHEMA_VERSION,
    InsufficientDataError,
    MIN_VERIFIED_SAMPLES,
    VALID_SEVERITIES,
)

MODEL_SCHEMA_VERSION = "civicfix_rf_v1.0"
ABSTENTION_THRESHOLD = 0.45


class RFModelState(str, Enum):
    NOT_REACHED = "NOT_REACHED"
    TRAINED = "TRAINED"
    SHADOW = "SHADOW"
    ACTIVE = "ACTIVE"
    FALLBACK = "FALLBACK"


class CivicFixRFEngine:
    """
    Random Forest Severity Engine for CivicFix.
    Combines visual detection geometry, class identity, and complaint context.
    """

    _instance: Optional["CivicFixRFEngine"] = None
    _lock = threading.Lock()

    def __init__(self, model_path: Optional[str] = None):
        self.model_path = model_path
        self.model = None
        self.calibrated_model = None
        self.feature_names = list(FEATURE_NAMES)
        self.feature_schema_version = FEATURE_SCHEMA_VERSION
        self.model_schema_version = MODEL_SCHEMA_VERSION
        self.state = RFModelState.NOT_REACHED
        self.training_metadata: Dict[str, Any] = {}
        self.classes_ = ["Low", "Medium", "High"]

        if model_path and os.path.exists(model_path):
            self.load(model_path)

    @classmethod
    def get_instance(cls, model_path: Optional[str] = None) -> "CivicFixRFEngine":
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
        return self.model is not None and self.state in (RFModelState.TRAINED, RFModelState.SHADOW, RFModelState.ACTIVE)

    def train(
        self,
        samples: List[Dict[str, Any]],
        labels: List[str],
        n_splits: int = 5,
        test_size: float = 0.20,
    ) -> Dict[str, Any]:
        """
        Trains the Random Forest on real verified human labels.
        STRICT SAFETY RULE: Refuses to train if sample count is under MIN_VERIFIED_SAMPLES.
        """
        if len(samples) < MIN_VERIFIED_SAMPLES:
            self.state = RFModelState.NOT_REACHED
            raise InsufficientDataError(
                f"Cannot train Random Forest: sample count {len(samples)} is below required "
                f"gate threshold of {MIN_VERIFIED_SAMPLES} verified human labels."
            )

        from sklearn.ensemble import RandomForestClassifier
        from sklearn.calibration import CalibratedClassifierCV
        from sklearn.model_selection import StratifiedKFold, train_test_split
        from sklearn.metrics import (
            accuracy_score,
            precision_score,
            recall_score,
            f1_score,
            confusion_matrix,
        )
        from collections import Counter
        import numpy as np

        class_counts = Counter(labels)
        X = np.array([[float(s.get(f, 0.0)) for f in self.feature_names] for s in samples], dtype=np.float32)
        y = np.array(labels)

        X_train, X_test, y_train, y_test = train_test_split(
            X, y, test_size=test_size, random_state=42, stratify=y
        )

        # Cross-validation
        k_splits = max(2, min(n_splits, min(class_counts.values())))
        skf = StratifiedKFold(n_splits=k_splits, shuffle=True, random_state=42)
        cv_scores = []
        for train_idx, val_idx in skf.split(X_train, y_train):
            cv_rf = RandomForestClassifier(
                n_estimators=100,
                max_depth=6,
                min_samples_split=5,
                min_samples_leaf=2,
                class_weight="balanced",
                random_state=42,
                n_jobs=1,
            )
            cv_rf.fit(X_train[train_idx], y_train[train_idx])
            val_preds = cv_rf.predict(X_train[val_idx])
            cv_scores.append(accuracy_score(y_train[val_idx], val_preds))

        rf = RandomForestClassifier(
            n_estimators=100,
            max_depth=6,
            min_samples_split=5,
            min_samples_leaf=2,
            class_weight="balanced",
            random_state=42,
            n_jobs=1,
        )
        rf.fit(X_train, y_train)

        calibrated = CalibratedClassifierCV(estimator=rf, method="sigmoid", cv=3)
        calibrated.fit(X_train, y_train)

        self.model = rf
        self.calibrated_model = calibrated
        self.state = RFModelState.TRAINED
        self.classes_ = list(rf.classes_)

        y_pred = calibrated.predict(X_test)
        acc = float(accuracy_score(y_test, y_pred))
        prec_macro = float(precision_score(y_test, y_pred, average="macro", zero_division=0))
        rec_macro = float(recall_score(y_test, y_pred, average="macro", zero_division=0))
        f1_macro = float(f1_score(y_test, y_pred, average="macro", zero_division=0))
        f1_weighted = float(f1_score(y_test, y_pred, average="weighted", zero_division=0))
        cm = confusion_matrix(y_test, y_pred, labels=self.classes_).tolist()

        importances = {
            f: round(float(imp), 4)
            for f, imp in zip(self.feature_names, rf.feature_importances_)
        }

        self.training_metadata = {
            "model_schema_version": self.model_schema_version,
            "feature_schema_version": self.feature_schema_version,
            "trained_at": datetime.utcnow().isoformat(),
            "sample_count": len(samples),
            "train_samples": len(X_train),
            "test_samples": len(X_test),
            "n_features": len(self.feature_names),
            "classes": self.classes_,
            "cv_accuracy_mean": round(float(np.mean(cv_scores)), 4) if cv_scores else 0.0,
            "test_metrics": {
                "accuracy": round(acc, 4),
                "precision_macro": round(prec_macro, 4),
                "recall_macro": round(rec_macro, 4),
                "f1_macro": round(f1_macro, 4),
                "f1_weighted": round(f1_weighted, 4),
                "confusion_matrix": cm,
            },
            "feature_importances": importances,
        }
        return self.training_metadata


    def predict(
        self,
        feature_dict: Dict[str, float],
        abstention_threshold: float = ABSTENTION_THRESHOLD,
    ) -> Tuple[str, float, Dict[str, float], bool]:
        """
        Infers severity with probability calibration and abstention guard.
        Returns: (predicted_severity, confidence, class_probabilities, is_abstained)
        """
        if not self.is_ready():
            # Fallback heuristic prediction when model is not reached
            sev, conf, probs = self._heuristic_fallback(feature_dict)
            return sev, conf, probs, False

        import numpy as np
        vector = np.array([[feature_dict.get(f, 0.0) for f in self.feature_names]])

        if self.calibrated_model:
            probs = self.calibrated_model.predict_proba(vector)[0]
        else:
            probs = self.model.predict_proba(vector)[0]

        best_idx = int(np.argmax(probs))
        max_prob = float(probs[best_idx])
        prob_dict = {cls_name: round(float(p), 4) for cls_name, p in zip(self.classes_, probs)}

        # Abstention Guard: If confidence is below threshold, flag for human review
        if max_prob < abstention_threshold:
            logger.info(f"RF confidence {max_prob:.3f} < threshold {abstention_threshold}; abstaining to NEEDS_HUMAN_REVIEW")
            return "NEEDS_HUMAN_REVIEW", round(max_prob, 4), prob_dict, True

        pred_label = self.classes_[best_idx]
        return pred_label, round(max_prob, 4), prob_dict, False

    def _heuristic_fallback(self, feature_dict: Dict[str, float]) -> Tuple[str, float, Dict[str, float]]:
        """Deterministic rule-based baseline fallback."""
        score = feature_dict.get("road_damage_score_heuristic", 0.0)
        max_conf = feature_dict.get("max_confidence", 0.5)
        high_sev = feature_dict.get("high_severity_class_detected", 0.0)

        if score >= 75.0 or (high_sev > 0 and score >= 60.0):
            label = "High"
            probs = {"Low": 0.05, "Medium": 0.20, "High": 0.75}
        elif score >= 40.0:
            label = "Medium"
            probs = {"Low": 0.20, "Medium": 0.65, "High": 0.15}
        else:
            label = "Low"
            probs = {"Low": 0.75, "Medium": 0.20, "High": 0.05}

        return label, round(max_conf, 4), probs

    def evaluate_against_baselines(
        self,
        X_test: List[Dict[str, float]],
        y_test: List[str],
    ) -> Dict[str, Any]:
        """
        Benchmarks Random Forest against Majority Class baseline and Rule-Based Heuristic baseline.
        """
        from collections import Counter
        import numpy as np

        if not X_test or not y_test:
            return {}

        # 1. Majority class baseline
        counts = Counter(y_test)
        majority_class = counts.most_common(1)[0][0]
        maj_preds = [majority_class] * len(y_test)
        maj_acc = sum(1 for p, y in zip(maj_preds, y_test) if p == y) / len(y_test)

        # 2. Rule-based heuristic baseline
        heur_preds = []
        for feat in X_test:
            sev, _, _ = self._heuristic_fallback(feat)
            heur_preds.append(sev)
        heur_acc = sum(1 for p, y in zip(heur_preds, y_test) if p == y) / len(y_test)

        # 3. Random Forest (if ready)
        rf_metrics = {}
        if self.is_ready():
            rf_preds = []
            abstained_count = 0
            for feat in X_test:
                sev, _, _, abstained = self.predict(feat)
                if abstained:
                    abstained_count += 1
                    # fallback to heuristic for abstained cases to evaluate accuracy
                    sev, _, _ = self._heuristic_fallback(feat)
                rf_preds.append(sev)
            rf_acc = sum(1 for p, y in zip(rf_preds, y_test) if p == y) / len(y_test)
            rf_metrics = {
                "rf_accuracy": round(rf_acc, 4),
                "abstained_count": abstained_count,
                "abstained_rate": round(abstained_count / len(y_test), 4),
            }

        return {
            "test_sample_size": len(y_test),
            "majority_class": majority_class,
            "majority_class_accuracy": round(maj_acc, 4),
            "heuristic_rule_accuracy": round(heur_acc, 4),
            **rf_metrics,
        }

    def save(self, output_path: str):
        if not self.model:
            raise ValueError("No model to save")
        payload = {
            "model": self.model,
            "calibrated": self.calibrated_model,
            "feature_names": self.feature_names,
            "classes": self.classes_,
            "feature_schema_version": self.feature_schema_version,
            "model_schema_version": self.model_schema_version,
            "metadata": self.training_metadata,
        }
        with open(output_path, "wb") as f:
            pickle.dump(payload, f)

    def load(self, input_path: str):
        with open(input_path, "rb") as f:
            payload = pickle.load(f)
        # Schema validation upon load
        if payload.get("feature_schema_version") != self.feature_schema_version:
            logger.warning(
                f"Feature schema version mismatch: {payload.get('feature_schema_version')} vs {self.feature_schema_version}"
            )
        self.model = payload["model"]
        self.calibrated_model = payload.get("calibrated")
        self.feature_names = payload.get("feature_names", self.feature_names)
        self.classes_ = payload.get("classes", self.classes_)
        self.training_metadata = payload.get("metadata", {})
        self.state = RFModelState.TRAINED
