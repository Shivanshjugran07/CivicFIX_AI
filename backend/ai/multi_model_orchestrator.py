"""
CivicFix AI — Final ML Phase: Multi-Model Orchestrator (Phase H & I).

Executes the unified 4-algorithm ML decision pipeline:
Citizen Image
      ↓
Image Preprocessing
      ↓
YOLOv8n (Authoritative Visual Detector)
      ↓
Detection + Civic Features (22 Features, Leakage-Free)
      ↓
 ┌──────────────┬──────────────┬────────────────┐
 ↓              ↓              ↓
Random Forest   XGBoost        Logistic Regression
 ↓              ↓              ↓
Severity        Priority       Human Review Prob
 ↓              ↓              ↓
 └──────────────┴──────────────┘
                ↓
      Civic Decision Layer

Rules:
1. YOLO remains strictly authoritative for visual category validation.
2. Tabular models NEVER override visual category validation.
3. All models are loaded once into memory via thread-safe singletons and reused.
4. Stage-by-stage millisecond timings are tracked and reported.
"""

import time
import logging
import threading
from typing import Dict, Any, List, Optional, Tuple
from datetime import datetime

logger = logging.getLogger("civicfix.ai.multi_model_orchestrator")

from ai.candidate1_adapter import Candidate1InferenceService
from ai.rf_engine import CivicFixRFEngine
from ai.xgboost_engine import CivicFixXGBoostEngine
from ai.lr_review_engine import CivicFixReviewProbabilityEngine
from ai.dataset_pipeline import extract_feature_vector, check_feature_leakage
from ai.validation_service import validate_civic_image, ValidationDecisionState


class MultiModelOrchestrator:
    """
    Central orchestrator coordinating the 4 supervised ML algorithms:
    - Candidate1 YOLOv8n (Vision)
    - Random Forest (Severity)
    - XGBoost (Priority & Risk)
    - Logistic Regression (Human Review Probability)
    """

    _instance: Optional["MultiModelOrchestrator"] = None
    _lock = threading.Lock()

    def __init__(self):
        # Lazy singleton references to avoid memory duplication
        self.yolo_service = Candidate1InferenceService.get_instance()
        self.rf_engine = CivicFixRFEngine.get_instance()
        self.xgb_engine = CivicFixXGBoostEngine.get_instance()
        self.lr_engine = CivicFixReviewProbabilityEngine.get_instance()

    @classmethod
    def get_instance(cls) -> "MultiModelOrchestrator":
        if cls._instance is None:
            with cls._lock:
                if cls._instance is None:
                    cls._instance = cls()
        return cls._instance

    def orchestrate(
        self,
        image_bytes: bytes,
        selected_category: str,
        complaint_dict: Optional[Dict[str, Any]] = None,
        reported_at: Optional[datetime] = None,
    ) -> Dict[str, Any]:
        """
        Runs the end-to-end 4-algorithm ML pipeline with precise latency measurements.
        """
        t_pipeline_start = time.perf_counter()

        # -------------------------------------------------------------
        # Stage 1: YOLOv8n Category Validation (AUTHORITATIVE)
        # -------------------------------------------------------------
        t_yolo_start = time.perf_counter()
        validation_result = validate_civic_image(
            image_bytes=image_bytes,
            selected_category=selected_category,
        )
        t_yolo_ms = round((time.perf_counter() - t_yolo_start) * 1000.0, 2)


        # Extract YOLO detections
        detections = [d.dict() for d in validation_result.all_detections]

        # -------------------------------------------------------------
        # Stage 2: Feature Extraction & Anti-Leakage Verification
        # -------------------------------------------------------------
        t_feat_start = time.perf_counter()
        comp_meta = complaint_dict or {}
        comp_meta["category_match"] = validation_result.valid
        comp_meta["road_damage_score"] = comp_meta.get("road_damage_score", 0.0)

        feature_vector = extract_feature_vector(
            detections=detections,
            complaint_dict=comp_meta,
            reported_at=reported_at or datetime.utcnow(),
        )

        leakage_violations = check_feature_leakage(feature_vector)
        if leakage_violations:
            logger.error(f"Leakage check failed in multi-model pipeline: {leakage_violations}")
            raise ValueError(f"Feature leakage detected: {leakage_violations}")

        t_feat_ms = round((time.perf_counter() - t_feat_start) * 1000.0, 2)

        # -------------------------------------------------------------
        # Stage 3: Random Forest (Severity Prediction)
        # -------------------------------------------------------------
        t_rf_start = time.perf_counter()
        rf_sev, rf_conf, rf_probs, rf_abstained = self.rf_engine.predict(feature_vector)
        rf_ready = self.rf_engine.is_ready()
        rf_source = "random_forest" if rf_ready else "heuristic_fallback"
        rf_status = "TRAINED" if rf_ready else "TRAINING_GATED"
        rf_pred_type = "MODEL_PREDICTION" if rf_ready else "SAFE_FALLBACK"
        t_rf_ms = round((time.perf_counter() - t_rf_start) * 1000.0, 2)

        # -------------------------------------------------------------
        # Stage 4: XGBoost (Priority & Risk Prediction)
        # -------------------------------------------------------------
        t_xgb_start = time.perf_counter()
        xgb_prio, xgb_conf, xgb_probs, risk_score = self.xgb_engine.predict(feature_vector)
        xgb_ready = self.xgb_engine.is_ready()
        xgb_source = "xgboost" if xgb_ready else "heuristic_fallback"
        xgb_status = "TRAINED" if xgb_ready else "TRAINING_GATED"
        xgb_pred_type = "MODEL_PREDICTION" if xgb_ready else "SAFE_FALLBACK"
        t_xgb_ms = round((time.perf_counter() - t_xgb_start) * 1000.0, 2)

        # -------------------------------------------------------------
        # Stage 5: Logistic Regression (Review Probability)
        # -------------------------------------------------------------
        t_lr_start = time.perf_counter()
        review_req, review_prob, lr_conf, lr_factors = self.lr_engine.predict_review_probability(feature_vector)
        lr_ready = self.lr_engine.is_ready()
        lr_source = "logistic_regression" if lr_ready else "heuristic_fallback"
        lr_status = "TRAINED" if lr_ready else "TRAINING_GATED"
        lr_pred_type = "MODEL_PREDICTION" if lr_ready else "SAFE_FALLBACK"
        t_lr_ms = round((time.perf_counter() - t_lr_start) * 1000.0, 2)

        t_pipeline_total_ms = round((time.perf_counter() - t_pipeline_start) * 1000.0, 2)

        # -------------------------------------------------------------
        # Stage 6: Civic Decision Layer Integration
        # -------------------------------------------------------------
        return {
            "visual_validation": {
                "authoritative": True,
                "matched": validation_result.valid,
                "decision": validation_result.decision.value if hasattr(validation_result.decision, "value") else str(validation_result.decision),
                "detected_categories": validation_result.detected_categories,
                "confidence": round(validation_result.confidence, 4),
                "reason": validation_result.reason,
                "model": validation_result.model,
            },
            "severity": {
                "prediction": rf_sev,
                "confidence": rf_conf,
                "probabilities": rf_probs,
                "abstained": rf_abstained,
                "source": rf_source,
                "model_status": rf_status,
                "prediction_type": rf_pred_type,
                "is_model_trained": rf_ready,
            },
            "priority": {
                "prediction": xgb_prio,
                "confidence": xgb_conf,
                "probabilities": xgb_probs,
                "risk_score": risk_score,
                "source": xgb_source,
                "model_status": xgb_status,
                "prediction_type": xgb_pred_type,
                "is_model_trained": xgb_ready,
            },
            "human_review": {
                "required": review_req,
                "probability": review_prob,
                "confidence": lr_conf,
                "factors": lr_factors,
                "source": lr_source,
                "model_status": lr_status,
                "prediction_type": lr_pred_type,
                "is_model_trained": lr_ready,
            },
            "feature_snapshot": feature_vector,
            "timings_ms": {
                "yolo_inference_ms": t_yolo_ms,
                "feature_extraction_ms": t_feat_ms,
                "rf_severity_inference_ms": t_rf_ms,
                "xgboost_priority_inference_ms": t_xgb_ms,
                "logistic_regression_review_inference_ms": t_lr_ms,
                "total_ml_pipeline_ms": t_pipeline_total_ms,
            },
        }
