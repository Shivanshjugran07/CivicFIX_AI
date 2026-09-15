"""
CivicFix AI — Phase 8F: Continuous AI Performance Analysis & Retraining Pipeline (Hardened).

Tracks YOLO Candidate 1, Language Reasoner, and Severity distributions,
detects distribution drift with robust sample-size guarding, deduplicates
active-learning retraining candidates, and outputs recommendation-only retraining advice.
"""

import os
import math
import json
import logging
from typing import Dict, Any, List, Optional, Tuple, Set
from datetime import datetime

logger = logging.getLogger("civicfix.ai.performance_monitor")

# Phase 6B Test Set Baseline Class Distribution
BASELINE_CLASS_DISTRIBUTION = {
    "pothole": 0.284,
    "road_crack": 0.216,
    "garbage_waste": 0.162,
    "street_light": 0.121,
    "water_leak": 0.095,
    "waterlog": 0.082,
    "traffic_light": 0.040,
}

MIN_SAMPLE_SIZE_FOR_DRIFT = 50


def calculate_psi(
    expected: Dict[str, float],
    actual: Dict[str, float],
    total_samples: int = 100,
    epsilon: float = 1e-4,
) -> Tuple[Optional[float], str]:
    """
    Computes Population Stability Index (PSI) with strict mathematical safeguards:
    - If total_samples < MIN_SAMPLE_SIZE_FOR_DRIFT: returns (None, 'INSUFFICIENT_SAMPLE')
    - Handles NaN, Inf, zero bins, and empty inputs with epsilon smoothing
    - Normalizes probability distributions
    Formula: PSI = sum((q_i - p_i) * ln(q_i / p_i))
    Alert thresholds:
      PSI < 0.10: STABLE
      0.10 <= PSI < 0.25: MODERATE_DRIFT
      PSI >= 0.25: SIGNIFICANT_DRIFT_ALERT
    """
    if total_samples < MIN_SAMPLE_SIZE_FOR_DRIFT:
        return None, "INSUFFICIENT_SAMPLE"

    all_keys = sorted(list(set(expected.keys()) | set(actual.keys())))
    if not all_keys:
        return None, "INSUFFICIENT_SAMPLE"

    # Sanitize and normalize expected distribution
    sum_exp = sum(max(0.0, float(expected.get(k, 0.0))) for k in all_keys)
    if sum_exp <= 0.0:
        return None, "INSUFFICIENT_SAMPLE"
    norm_exp = {k: max(0.0, float(expected.get(k, 0.0))) / sum_exp for k in all_keys}

    # Sanitize and normalize actual distribution
    sum_act = sum(max(0.0, float(actual.get(k, 0.0))) for k in all_keys)
    if sum_act <= 0.0:
        return None, "INSUFFICIENT_SAMPLE"
    norm_act = {k: max(0.0, float(actual.get(k, 0.0))) / sum_act for k in all_keys}

    psi = 0.0
    for k in all_keys:
        p = max(norm_exp.get(k, 0.0), epsilon)
        q = max(norm_act.get(k, 0.0), epsilon)
        # Check for NaN or Inf
        if math.isnan(p) or math.isnan(q) or math.isinf(p) or math.isinf(q):
            continue
        term = (q - p) * math.log(q / p)
        if not (math.isnan(term) or math.isinf(term)):
            psi += term

    psi_val = round(max(0.0, float(psi)), 4)
    if psi_val < 0.10:
        status = "STABLE"
    elif psi_val < 0.25:
        status = "MODERATE_DRIFT"
    else:
        status = "SIGNIFICANT_DRIFT_ALERT"

    return psi_val, status


class AIPerformanceMonitor:
    """
    Monitors live inference metrics, tracks drift, and collects active-learning retraining candidates.
    """

    def __init__(self):
        self.yolo_inferences = 0
        self.lang_inferences = 0
        self.class_counts: Dict[str, int] = {k: 0 for k in BASELINE_CLASS_DISTRIBUTION}
        self.confidences: List[float] = []
        self.retraining_candidates: List[Dict[str, Any]] = []
        self._mined_complaint_ids: Set[str] = set()

    def record_inference(
        self,
        model_version: str,
        detected_classes: List[str],
        confidence: float,
        latency_ms: float,
        was_short_circuited: bool = False,
        routed_to_llm: bool = False,
    ):
        self.yolo_inferences += 1
        if routed_to_llm:
            self.lang_inferences += 1

        self.confidences.append(confidence)
        for c in detected_classes:
            if c in self.class_counts:
                self.class_counts[c] += 1

    def mine_retraining_candidate(
        self,
        complaint_id: str,
        image_url: Optional[str],
        yolo_detections: List[Dict[str, Any]],
        human_correction: Optional[Dict[str, Any]] = None,
        reason: str = "uncertainty",
    ) -> bool:
        """
        Mines samples that meet active-learning criteria with complaint_id deduplication:
        - Reviewer changed category or severity
        - YOLO confidence was ambiguous (0.30 - 0.50)
        - Conflicting multi-defect detection
        - RF abstained
        """
        if complaint_id in self._mined_complaint_ids:
            logger.debug(f"Complaint {complaint_id} already in active-learning pool; skipping duplicate.")
            return False

        candidate = {
            "complaint_id": complaint_id,
            "mined_at": datetime.utcnow().isoformat(),
            "reason": reason,
            "yolo_detections": yolo_detections,
            "human_correction": human_correction,
            "image_url": image_url,
        }
        self.retraining_candidates.append(candidate)
        self._mined_complaint_ids.add(complaint_id)
        return True

    def compute_drift_metrics(self) -> Dict[str, Any]:
        """Computes PSI and distribution divergence against Phase 6B baseline with sample-size guard."""
        total_counts = sum(self.class_counts.values())
        if total_counts < MIN_SAMPLE_SIZE_FOR_DRIFT:
            observed_dist = {k: round(v, 4) for k, v in BASELINE_CLASS_DISTRIBUTION.items()}
            psi_score = 0.0
            drift_status = "INSUFFICIENT_SAMPLE"
        else:
            observed_dist = {k: round(self.class_counts[k] / total_counts, 4) for k in self.class_counts}
            psi_calc, drift_status = calculate_psi(BASELINE_CLASS_DISTRIBUTION, observed_dist, total_samples=total_counts)
            psi_score = psi_calc or 0.0

        mean_conf = (sum(self.confidences) / len(self.confidences)) if self.confidences else 0.0

        return {
            "psi_score": psi_score,
            "drift_status": drift_status,
            "min_sample_threshold": MIN_SAMPLE_SIZE_FOR_DRIFT,
            "total_detections_monitored": total_counts,
            "baseline_distribution": BASELINE_CLASS_DISTRIBUTION,
            "observed_distribution": observed_dist,
            "total_yolo_inferences": self.yolo_inferences,
            "total_llm_inferences": self.lang_inferences,
            "mean_confidence": round(mean_conf, 4),
            "retraining_candidates_mined": len(self.retraining_candidates),
            "evaluated_at": datetime.utcnow().isoformat(),
        }

    def evaluate_retraining_readiness(
        self,
        verified_labels_count: int,
        audit_accuracy: Optional[float] = None,
    ) -> Dict[str, Any]:
        """
        Evaluates retraining readiness.
        STRICT SAFETY RULE: Recommendation-only logic. Never automatically retrains or deploys models.
        Outcomes:
        - COLLECT_MORE_LABELS: < 300 verified labels
        - NO_RETRAIN_NEEDED: stable distribution, acceptable accuracy
        - RETRAIN_RECOMMENDED: significant drift (PSI >= 0.25) or > 100 high-priority candidates
        - MODEL_REGRESSION: accuracy on audit set dropped below 80%
        - INSUFFICIENT_EVIDENCE: insufficient monitoring samples
        """
        if verified_labels_count < 300:
            return {
                "recommendation": "COLLECT_MORE_LABELS",
                "reason": f"Verified labels ({verified_labels_count}) is below minimum requirement of 300.",
                "automated_retrain_allowed": False,
            }

        drift = self.compute_drift_metrics()
        if drift["drift_status"] == "INSUFFICIENT_SAMPLE":
            return {
                "recommendation": "INSUFFICIENT_EVIDENCE",
                "reason": "Insufficient production inference samples to evaluate drift.",
                "automated_retrain_allowed": False,
            }

        if audit_accuracy is not None and audit_accuracy < 0.80:
            return {
                "recommendation": "MODEL_REGRESSION",
                "reason": f"Audit accuracy ({audit_accuracy:.1%}) dropped below acceptable threshold (80%).",
                "automated_retrain_allowed": False,
            }

        if drift["drift_status"] == "SIGNIFICANT_DRIFT_ALERT" or len(self.retraining_candidates) >= 100:
            return {
                "recommendation": "RETRAIN_RECOMMENDED",
                "reason": f"Significant drift (PSI={drift['psi_score']:.3f}) or high candidate volume ({len(self.retraining_candidates)}).",
                "automated_retrain_allowed": False,
            }

        return {
            "recommendation": "NO_RETRAIN_NEEDED",
            "reason": "Model distribution is stable and performance meets expectations.",
            "automated_retrain_allowed": False,
        }


performance_monitor = AIPerformanceMonitor()
