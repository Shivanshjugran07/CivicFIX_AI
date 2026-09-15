"""
CivicFix AI — Phase 8D: Random Forest Shadow Validation Service (Hardened).

Evaluates Random Forest severity alongside production heuristic with strict side-effect quarantine,
zero database mutation, zero FCM alerts, and human-grounded evaluation metrics.
"""

import os
import time
import logging
from typing import Dict, Any, Optional, List
from ai.rf_engine import CivicFixRFEngine, RFModelState

logger = logging.getLogger("civicfix.ai.rf_shadow")


class RFShadowEvaluator:
    """
    Executes non-blocking shadow evaluation comparing heuristic vs RF severity.
    STRICT SAFETY RULE: Never mutates database rows or alters client responses.
    """

    def __init__(self, rf_engine: Optional[CivicFixRFEngine] = None):
        self.rf_engine = rf_engine or CivicFixRFEngine()
        self.total_evaluations = 0
        self.agreements = 0
        self.disagreements = 0
        self.total_shadow_latency_ms = 0.0

    def evaluate(
        self,
        features: Dict[str, float],
        heuristic_severity: str,
        heuristic_score: float,
    ) -> Dict[str, Any]:
        """
        Executes shadow evaluation. Returns comparison metadata without modifying production state.
        """
        start = time.perf_counter()
        self.total_evaluations += 1

        if not self.rf_engine.is_ready():
            return {
                "shadow_active": False,
                "status": "INACTIVE_AWAITING_MODEL",
                "gate_status": "NOT_REACHED",
                "heuristic_severity": heuristic_severity,
                "heuristic_score": heuristic_score,
                "rf_severity": None,
                "rf_confidence": None,
                "agreement": None,
                "shadow_latency_ms": 0.0,
                "side_effects_quarantined": True,
            }

        rf_sev, rf_conf, prob_dict, is_abstained = self.rf_engine.predict(features)
        dur_ms = (time.perf_counter() - start) * 1000.0
        self.total_shadow_latency_ms += dur_ms

        agree = (rf_sev.lower() == heuristic_severity.lower()) if not is_abstained else False
        if agree:
            self.agreements += 1
        else:
            self.disagreements += 1

        return {
            "shadow_active": True,
            "status": "EVALUATED",
            "heuristic_severity": heuristic_severity,
            "heuristic_score": heuristic_score,
            "rf_severity": rf_sev,
            "rf_confidence": rf_conf,
            "class_probabilities": prob_dict,
            "is_abstained": is_abstained,
            "agreement": agree,
            "shadow_latency_ms": round(dur_ms, 2),
            "side_effects_quarantined": True,
        }

    def evaluate_against_human_ground_truth(
        self,
        shadow_records: List[Dict[str, Any]],
        human_verified_labels: List[str],
    ) -> Dict[str, Any]:
        """
        Human-Grounded Evaluation: Compares RF shadow predictions against true municipal labels.
        Refuses to report model quality unless real verified labels are provided.
        """
        if not human_verified_labels:
            return {
                "ground_truth_available": False,
                "status": "NO_VERIFIED_GROUND_TRUTH",
                "message": "Cannot evaluate model quality without human-verified ground-truth labels.",
            }

        correct = 0
        total = min(len(shadow_records), len(human_verified_labels))
        class_stats = {s: {"correct": 0, "total": 0} for s in ["Low", "Medium", "High", "Critical"]}

        for rec, true_label in zip(shadow_records[:total], human_verified_labels[:total]):
            pred = rec.get("rf_severity")
            if true_label in class_stats:
                class_stats[true_label]["total"] += 1
            if pred and pred.lower() == true_label.lower():
                correct += 1
                if true_label in class_stats:
                    class_stats[true_label]["correct"] += 1

        acc = (correct / total) if total > 0 else 0.0
        return {
            "ground_truth_available": True,
            "evaluated_samples": total,
            "human_grounded_accuracy": round(acc, 4),
            "by_class": class_stats,
        }

    def get_summary_stats(self) -> Dict[str, Any]:
        agree_rate = (self.agreements / self.total_evaluations) if self.total_evaluations > 0 else 0.0
        avg_lat = (self.total_shadow_latency_ms / self.total_evaluations) if self.total_evaluations > 0 else 0.0
        return {
            "total_evaluations": self.total_evaluations,
            "agreements": self.agreements,
            "disagreements": self.disagreements,
            "agreement_rate": round(agree_rate, 4),
            "avg_shadow_latency_ms": round(avg_lat, 2),
            "rf_model_state": self.rf_engine.state.value,
            "side_effects_quarantined": True,
        }


rf_shadow_evaluator = RFShadowEvaluator()
