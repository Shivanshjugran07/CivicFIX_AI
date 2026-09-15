"""
CivicFix AI — Phase 8F: Centralized Model & Artifact Registry (Hardened).

Tracks verified model artifacts, weights, checksums, runtime status,
and lineage across YOLO, Random Forest, and Language Reasoning components.
Enforces strict hash validation where any mismatch results in REJECTED status.
"""

import os
import hashlib
import json
from enum import Enum
from typing import Dict, Any, Optional
from datetime import datetime

BACKEND_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORKSPACE_DIR = os.path.abspath(os.path.join(BACKEND_DIR, ".."))


class ModelStatus(str, Enum):
    EXPERIMENTAL = "EXPERIMENTAL"
    SHADOW = "SHADOW"
    CANARY = "CANARY"
    PRODUCTION = "PRODUCTION"
    RETIRED = "RETIRED"
    REJECTED = "REJECTED"


def compute_file_md5(filepath: str) -> Optional[str]:
    if not os.path.exists(filepath):
        return None
    hasher = hashlib.md5()
    with open(filepath, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            hasher.update(chunk)
    return hasher.hexdigest()


# Known authoritative model metadata & checksums
CANONICAL_MODELS = {
    "yolo_candidate1": {
        "name": "CivicFix YOLOv8n Candidate 1",
        "version": "candidate1_v1.0",
        "type": "object_detection",
        "framework": "ultralytics_yolov8n",
        "dataset_version": "phase6_clean7",
        "feature_version": "yolo_7class",
        "training_date": "2026-09-12T14:30:00Z",
        "created_at": "2026-09-12T15:00:00Z",
        "classes": [
            "pothole",
            "road_crack",
            "garbage_waste",
            "street_light",
            "water_leak",
            "waterlog",
            "traffic_light",
        ],
        "path": os.path.join(WORKSPACE_DIR, "civicfix_phase6_yolov8n_candidate1_best.pt"),
        "expected_md5": "b45bcab46ef610a951d0fa1734cf90df",
        "production_role": "PRIMARY_ACTIVE_DETECTOR",
        "status": ModelStatus.PRODUCTION.value,
        "metrics": {
            "test_mAP50": 0.5613,
            "test_precision": 0.6336,
            "test_recall": 0.5481,
            "best_epoch": 98,
        },
    },
    "yolo_legacy": {
        "name": "Legacy YOLO Production Weights",
        "version": "legacy_v1.0",
        "type": "object_detection",
        "framework": "ultralytics_yolov8n",
        "dataset_version": "legacy_production",
        "feature_version": "legacy_detection",
        "training_date": "2026-08-01T00:00:00Z",
        "created_at": "2026-08-01T00:00:00Z",
        "path": os.path.join(BACKEND_DIR, "best.pt"),
        "expected_md5": "6453b5c04fbadbb6938fd78b99a8f1b9",
        "production_role": "LEGACY_FALLBACK",
        "status": ModelStatus.RETIRED.value,
        "metrics": {
            "legacy_status": "Pre-Phase 7 verified fallback weights",
        },
    },
    "rf_severity_v1": {
        "name": "Multi-Feature Random Forest Severity Engine",
        "version": "rf_severity_v1.0",
        "type": "tabular_severity_classifier",
        "framework": "scikit_learn_random_forest",
        "dataset_version": "civicfix_verified_severity_v1",
        "feature_version": "22_engineered_features_v1.0",
        "training_date": None,
        "created_at": "2026-09-14T00:00:00Z",
        "path": os.path.join(BACKEND_DIR, "ai", "models", "civicfix_rf_severity_v1.pkl"),
        "expected_md5": None,
        "production_role": "TABULAR_SEVERITY_SCORING",
        "status": ModelStatus.EXPERIMENTAL.value,
        "gate_state": "BLOCKED_INSUFFICIENT_LABELS",
        "required_min_samples": 300,
        "current_available_samples": 0,
        "metrics": {
            "status": "NOT_REACHED_AWAITING_HUMAN_LABELS",
        },
    },
    "language_reasoner_v1": {
        "name": "CivicFix Multimodal Language Reasoner",
        "version": "reasoner_v1.0",
        "type": "multimodal_llm_reasoner",
        "framework": "provider_abstraction",
        "dataset_version": "prompt_schema_v1",
        "feature_version": "multimodal_vision_text",
        "training_date": "2026-09-13T10:00:00Z",
        "created_at": "2026-09-13T10:00:00Z",
        "path": None,
        "expected_md5": None,
        "production_role": "OTHER_AND_AMBIGUOUS_FALLBACK",
        "status": ModelStatus.PRODUCTION.value,
        "metrics": {
            "timeout_ceiling_ms": 3500,
            "fallback_strategy": "deterministic_category_fallback",
        },
    },
}


class ModelRegistry:
    """Provides model verification, integrity checking, and status tracking."""

    @staticmethod
    def audit_registry() -> Dict[str, Any]:
        results = {}
        all_ok = True

        for model_key, meta in CANONICAL_MODELS.items():
            path = meta.get("path")
            expected_md5 = meta.get("expected_md5")
            actual_md5 = compute_file_md5(path) if path else None

            exists = os.path.exists(path) if path else False

            # Strict validation rule: If expected_md5 is set, actual_md5 MUST match
            if expected_md5:
                if not exists or actual_md5 != expected_md5:
                    all_ok = False
                    status_value = ModelStatus.REJECTED.value
                    rejection_reason = "Checksum mismatch or file missing"
                else:
                    status_value = meta["status"]
                    rejection_reason = None
            else:
                status_value = meta["status"]
                rejection_reason = None

            results[model_key] = {
                "name": meta["name"],
                "version": meta["version"],
                "type": meta["type"],
                "framework": meta["framework"],
                "dataset_version": meta["dataset_version"],
                "feature_version": meta["feature_version"],
                "training_date": meta["training_date"],
                "created_at": meta["created_at"],
                "production_role": meta["production_role"],
                "status": status_value,
                "rejection_reason": rejection_reason,
                "file_path": path,
                "file_exists": exists,
                "expected_md5": expected_md5,
                "actual_md5": actual_md5,
                "checksum_verified": (actual_md5 == expected_md5) if expected_md5 else True,
                "metrics": meta.get("metrics", {}),
            }

        return {
            "registry_status": "VERIFIED" if all_ok else "INTEGRITY_VIOLATION",
            "models": results,
            "audited_at": datetime.utcnow().isoformat(),
        }


model_registry = ModelRegistry()
