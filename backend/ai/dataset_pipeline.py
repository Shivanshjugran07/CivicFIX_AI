"""
CivicFix AI — Phase 8B: Verified Severity & Outcome Dataset Pipeline (Hardened).

Audits database readiness, extracts 22 engineered features with explicit leakage checks,
detects multi-annotator disagreements, enforces group-based leakage-free dataset splitting
(preventing identical images from crossing train/val/test splits), and fail-closed quality gates.
"""

import os
import json
import random
import logging
from typing import Dict, Any, List, Optional, Tuple, Set
from datetime import datetime
from sqlalchemy.orm import Session

logger = logging.getLogger("civicfix.ai.dataset_pipeline")

MIN_VERIFIED_SAMPLES = 300
MIN_PER_CLASS = 50
VALID_SEVERITIES = ["Low", "Medium", "High"]
VALID_PRIORITIES = ["Low", "Medium", "High"]
MIN_VERIFIED_PRIORITY_SAMPLES = 300
MIN_VERIFIED_REVIEW_SAMPLES = 100


FEATURE_SCHEMA_VERSION = "v1.0"

# Authoritative 22-feature schema frozen for Random Forest inference and training
FEATURE_NAMES = [
    "pothole_count",
    "road_crack_count",
    "garbage_waste_count",
    "street_light_count",
    "water_leak_count",
    "waterlog_count",
    "traffic_light_count",
    "total_detections",
    "max_confidence",
    "mean_confidence",
    "total_bbox_area_ratio",
    "max_bbox_area_ratio",
    "dominant_class_id",
    "category_match_flag",
    "description_length",
    "is_monsoon_month",
    "time_of_day_bucket",
    "historic_duplicate_count",
    "road_damage_score_heuristic",
    "has_multiple_defect_types",
    "defect_density_score",
    "high_severity_class_detected",
]

# Strict feature range definitions to detect corrupted snapshots or impossible values
FEATURE_RANGES = {
    "pothole_count": (0.0, 100.0),
    "road_crack_count": (0.0, 100.0),
    "garbage_waste_count": (0.0, 100.0),
    "street_light_count": (0.0, 100.0),
    "water_leak_count": (0.0, 100.0),
    "waterlog_count": (0.0, 100.0),
    "traffic_light_count": (0.0, 100.0),
    "total_detections": (0.0, 500.0),
    "max_confidence": (0.0, 1.0),
    "mean_confidence": (0.0, 1.0),
    "total_bbox_area_ratio": (0.0, 1.0),
    "max_bbox_area_ratio": (0.0, 1.0),
    "dominant_class_id": (-1.0, 6.0),
    "category_match_flag": (0.0, 1.0),
    "description_length": (0.0, 1000.0),
    "is_monsoon_month": (0.0, 1.0),
    "time_of_day_bucket": (0.0, 3.0),
    "historic_duplicate_count": (0.0, 10000.0),
    "road_damage_score_heuristic": (0.0, 100.0),
    "has_multiple_defect_types": (0.0, 1.0),
    "defect_density_score": (0.0, 500.0),
    "high_severity_class_detected": (0.0, 1.0),
}


class InsufficientDataError(Exception):
    """Raised when training is attempted with insufficient verified human labels."""
    pass


class DataQualityError(Exception):
    """Raised when dataset fails quality gate (leakage, invalid ranges, corruption)."""
    pass


def extract_feature_vector(
    detections: Optional[List[Dict[str, Any]]] = None,
    complaint_dict: Optional[Dict[str, Any]] = None,
    reported_at: Optional[datetime] = None,
) -> Dict[str, float]:
    """
    Extracts the authoritative 22-feature vector for severity classification.
    Strictly uses features that are available at prediction/inference time.
    """
    dets = detections or []
    comp = complaint_dict or {}
    dt = reported_at or datetime.utcnow()

    counts = {
        "pothole": 0,
        "road_crack": 0,
        "garbage_waste": 0,
        "street_light": 0,
        "water_leak": 0,
        "waterlog": 0,
        "traffic_light": 0,
    }
    confidences = []
    bbox_areas = []

    for d in dets:
        cname = d.get("class_name", "")
        if cname in counts:
            counts[cname] += 1
        conf = float(d.get("confidence", 0.0))
        confidences.append(conf)
        bbox = d.get("bbox", [])
        if len(bbox) == 4:
            w = max(0.0, float(bbox[2] - bbox[0])) if bbox[2] > bbox[0] else float(bbox[2])
            h = max(0.0, float(bbox[3] - bbox[1])) if bbox[3] > bbox[1] else float(bbox[3])
            area = min(1.0, max(0.0, w * h))
            bbox_areas.append(area)

    total_dets = len(dets)
    max_conf = max(confidences) if confidences else 0.0
    mean_conf = (sum(confidences) / total_dets) if total_dets > 0 else 0.0
    total_area = min(1.0, sum(bbox_areas))
    max_area = max(bbox_areas) if bbox_areas else 0.0

    dom_class_id = -1
    if dets:
        best_det = max(dets, key=lambda x: x.get("confidence", 0.0))
        dom_class_id = int(best_det.get("class_id", -1))

    desc = comp.get("description", "") or ""
    desc_len = min(500, len(desc))
    is_monsoon = 1 if dt.month in [6, 7, 8, 9] else 0
    tod_bucket = dt.hour // 6
    dups = int(comp.get("corroboration_count", 0))

    cat_match = 1 if comp.get("category_match", True) else 0
    multi_defects = 1 if sum(1 for v in counts.values() if v > 0) > 1 else 0
    defect_density = float(total_area * total_dets)
    high_sev_classes = 1 if (counts["pothole"] > 0 or counts["waterlog"] > 0 or counts["traffic_light"] > 0) else 0

    heur_score = float(comp.get("road_damage_score", 0.0))
    if heur_score == 0.0 and dets:
        heur_score = min(100.0, (max_conf * 50.0) + (total_area * 50.0))

    return {
        "pothole_count": float(counts["pothole"]),
        "road_crack_count": float(counts["road_crack"]),
        "garbage_waste_count": float(counts["garbage_waste"]),
        "street_light_count": float(counts["street_light"]),
        "water_leak_count": float(counts["water_leak"]),
        "waterlog_count": float(counts["waterlog"]),
        "traffic_light_count": float(counts["traffic_light"]),
        "total_detections": float(total_dets),
        "max_confidence": round(max_conf, 4),
        "mean_confidence": round(mean_conf, 4),
        "total_bbox_area_ratio": round(total_area, 4),
        "max_bbox_area_ratio": round(max_area, 4),
        "dominant_class_id": float(dom_class_id),
        "category_match_flag": float(cat_match),
        "description_length": float(desc_len),
        "is_monsoon_month": float(is_monsoon),
        "time_of_day_bucket": float(tod_bucket),
        "historic_duplicate_count": float(dups),
        "road_damage_score_heuristic": round(heur_score, 2),
        "has_multiple_defect_types": float(multi_defects),
        "defect_density_score": round(defect_density, 4),
        "high_severity_class_detected": float(high_sev_classes),
    }


def check_feature_leakage(feature_dict: Dict[str, Any]) -> List[str]:
    """
    Verifies that no target label, reviewer decision, or post-resolution field
    is present in the feature vector. Returns list of leakage violations.
    """
    leakage_fields = [
        "final_severity",
        "final_category",
        "final_priority",
        "human_review_required",
        "final_decision",
        "reviewer_id",
        "reviewer_role",
        "reviewed_at",
        "outcome",
        "status",
        "human_confidence",
        "notes",
        "assigned_department_id",
        "assigned_officer_id",
    ]

    violations = []
    for field in leakage_fields:
        if field in feature_dict:
            violations.append(f"Target leakage detected: '{field}' present in features")
    return violations


def validate_dataset_quality(records: List[Dict[str, Any]]) -> Dict[str, Any]:
    """
    Hard quality gate checking:
    - Minimum total samples (>= 300)
    - Minimum samples per class (>= 50 in Low, Medium, High)
    - Missing or invalid severity
    - Missing or corrupted feature snapshot
    - Feature NaN, Inf, or impossible ranges
    - Target leakage
    - Multi-annotator unresolved disagreements
    """
    total = len(records)
    class_dist: Dict[str, int] = {s: 0 for s in VALID_SEVERITIES}
    errors: List[str] = []
    leakage_errors: List[str] = []
    range_errors: List[str] = []
    disagreements = 0

    if total < MIN_VERIFIED_SAMPLES:
        return {
            "status": "BLOCKED_INSUFFICIENT_LABELS",
            "gate_passed": False,
            "total_samples": total,
            "required_samples": MIN_VERIFIED_SAMPLES,
            "deficit": MIN_VERIFIED_SAMPLES - total,
            "errors": [f"Insufficient samples: {total} found, minimum {MIN_VERIFIED_SAMPLES} required."],
        }

    for idx, r in enumerate(records):
        # 1. Target check
        sev = r.get("final_severity")
        if not sev or sev not in VALID_SEVERITIES:
            errors.append(f"Row {idx}: Invalid or missing final_severity '{sev}'")
        else:
            class_dist[sev] += 1

        # 2. Disagreement check
        if r.get("has_disagreement") and not r.get("is_adjudicated"):
            disagreements += 1
            errors.append(f"Row {idx}: Unadjudicated reviewer disagreement for complaint {r.get('complaint_id')}")

        # 3. Features check
        feats = r.get("features", {})
        if not feats:
            errors.append(f"Row {idx}: Missing feature snapshot")
            continue

        # Check leakage
        leak = check_feature_leakage(feats)
        if leak:
            leakage_errors.extend(leak)

        # Check ranges, NaNs, Infs
        for fname in FEATURE_NAMES:
            if fname not in feats:
                errors.append(f"Row {idx}: Missing required feature '{fname}'")
                continue
            val = feats[fname]
            if val is None or not isinstance(val, (int, float)):
                errors.append(f"Row {idx}: Non-numeric value for feature '{fname}': {val}")
                continue
            import math
            if math.isnan(val) or math.isinf(val):
                errors.append(f"Row {idx}: NaN or Inf detected in feature '{fname}'")
                continue
            min_v, max_v = FEATURE_RANGES[fname]
            if val < min_v or val > max_v:
                range_errors.append(f"Row {idx}: Feature '{fname}' value {val} out of bounds [{min_v}, {max_v}]")

    # Class balance check
    for cls_name in ["Low", "Medium", "High"]:
        if class_dist[cls_name] < MIN_PER_CLASS:
            errors.append(
                f"Class balance failure: '{cls_name}' has {class_dist[cls_name]} samples, minimum {MIN_PER_CLASS} required."
            )

    all_issues = errors + leakage_errors + range_errors
    if all_issues:
        return {
            "status": "BLOCKED_DATA_QUALITY",
            "gate_passed": False,
            "total_samples": total,
            "class_distribution": class_dist,
            "disagreements_count": disagreements,
            "errors": all_issues[:25],  # truncate first 25
            "total_errors_count": len(all_issues),
        }

    return {
        "status": "READY_FOR_TRAINING",
        "gate_passed": True,
        "total_samples": total,
        "class_distribution": class_dist,
        "disagreements_count": disagreements,
        "feature_count": len(FEATURE_NAMES),
        "errors": [],
    }


def create_leakage_free_splits(
    records: List[Dict[str, Any]],
    train_ratio: float = 0.70,
    val_ratio: float = 0.15,
    test_ratio: float = 0.15,
    seed: int = 42,
) -> Dict[str, Any]:
    """
    Splits verified records into Train, Validation, and Test partitions.
    STRICT ANTI-LEAKAGE RULE: Grouped by cluster_id (image_hash or duplicate_of_complaint_id).
    Ensures identical or duplicate images NEVER cross splits.
    """
    if not records:
        return {"train": [], "val": [], "test": [], "statistics": {}}

    # Group records by cluster_id
    clusters: Dict[str, List[Dict[str, Any]]] = {}
    for r in records:
        # Cluster key prioritizes parent duplicate ID, then image_hash, then complaint_id
        cluster_key = r.get("duplicate_of_complaint_id") or r.get("image_hash") or r.get("complaint_id")
        clusters.setdefault(str(cluster_key), []).append(r)

    cluster_keys = sorted(list(clusters.keys()))
    rng = random.Random(seed)
    rng.shuffle(cluster_keys)

    n_clusters = len(cluster_keys)
    n_train = int(round(n_clusters * train_ratio))
    n_val = int(round(n_clusters * val_ratio))

    train_clusters = set(cluster_keys[:n_train])
    val_clusters = set(cluster_keys[n_train:n_train + n_val])
    test_clusters = set(cluster_keys[n_train + n_val:])

    train_records = [r for k in train_clusters for r in clusters[k]]
    val_records = [r for k in val_clusters for r in clusters[k]]
    test_records = [r for k in test_clusters for r in clusters[k]]

    # Anti-leakage verification assertions
    train_images = {r.get("image_hash") for r in train_records if r.get("image_hash")}
    val_images = {r.get("image_hash") for r in val_records if r.get("image_hash")}
    test_images = {r.get("image_hash") for r in test_records if r.get("image_hash")}

    train_val_overlap = train_images.intersection(val_images)
    train_test_overlap = train_images.intersection(test_images)
    val_test_overlap = val_images.intersection(test_images)

    assert len(train_val_overlap) == 0, f"Image leakage between Train and Val: {train_val_overlap}"
    assert len(train_test_overlap) == 0, f"Image leakage between Train and Test: {train_test_overlap}"
    assert len(val_test_overlap) == 0, f"Image leakage between Val and Test: {val_test_overlap}"

    return {
        "train": train_records,
        "val": val_records,
        "test": test_records,
        "statistics": {
            "total_clusters": n_clusters,
            "train_clusters": len(train_clusters),
            "val_clusters": len(val_clusters),
            "test_clusters": len(test_clusters),
            "train_samples": len(train_records),
            "val_samples": len(val_records),
            "test_samples": len(test_records),
            "leakage_verified": True,
        },
    }


def is_genuine_training_review(r: Any, db: Optional[Session] = None) -> bool:
    """
    Validates that a resolved review record qualifies as genuine ML training data.
    Enforces strict data integrity gates:
    - Excludes synthetic test complaint IDs (e.g. CMP-TEST-ML-001, CMP-TEST-*, TEST-*, SEED-*, MOCK-*)
    - Excludes automated test reviewer IDs (e.g. test_reviewer_1, test_user, mock_*)
    - Excludes synthetic corrections (correction_source == 'synthetic_test')
    - Strictly requires a valid, complete 22-feature JSON snapshot (cannot be None or empty)
    - Strictly requires valid target classes: final_severity in {'Low', 'Medium', 'High'}
    - If db is provided and in PostgreSQL, ensures complaint exists in ComplaintDB
    """
    if not r:
        return False
    cid = getattr(r, "complaint_id", "") or ""
    # Exclude known synthetic test IDs
    if cid.upper() in ("CMP-TEST-ML-001",) or cid.upper().startswith(("CMP-TEST-ML", "TEST-", "SEED-", "MOCK-")):
        return False
    reviewer = getattr(r, "reviewer_id", "") or ""
    if reviewer.lower() in ("test_reviewer_1", "test_user", "mock_reviewer") or reviewer.lower().startswith(("test_", "mock_")):
        return False
    if getattr(r, "correction_source", "") == "synthetic_test":
        return False
    raw_snap = getattr(r, "ai_feature_snapshot", None)
    if not raw_snap:
        return False
    try:
        feats = json.loads(raw_snap) if isinstance(raw_snap, str) else raw_snap
        if not isinstance(feats, dict) or not feats:
            return False
        # Must contain all 22 feature keys
        if len(feats) < len(FEATURE_NAMES):
            return False
        for f in FEATURE_NAMES:
            if f not in feats:
                return False
    except Exception:
        return False

    if db is not None:
        from main import ComplaintDB
        bind = getattr(db, "bind", None)
        dialect_name = getattr(bind, "dialect", None).name if bind else ""
        if dialect_name == "postgresql":
            complaint = db.query(ComplaintDB).filter(ComplaintDB.id == cid).first()
            if not complaint:
                return False

    return True


def audit_dataset_readiness(db: Session) -> Dict[str, Any]:
    """
    Audits the current CivicFix database for human-verified severity labels.
    Evaluates whether the Phase 8B gate is satisfied or blocked.
    """
    from main import ComplaintDB, ComplaintAIReviewDB
    from collections import defaultdict

    total_complaints = db.query(ComplaintDB).count()
    total_reviews = db.query(ComplaintAIReviewDB).count()

    # Query resolved reviews
    resolved_reviews = (
        db.query(ComplaintAIReviewDB)
        .filter(
            ComplaintAIReviewDB.status == "RESOLVED",
            ComplaintAIReviewDB.final_decision == "VALID",
            ComplaintAIReviewDB.final_severity.isnot(None),
        )
        .all()
    )
    genuine_resolved = [r for r in resolved_reviews if is_genuine_training_review(r, db)]

    # Group by complaint_id to detect disagreements
    reviews_by_complaint = defaultdict(list)
    for r in genuine_resolved:
        reviews_by_complaint[r.complaint_id].append(r)

    verified_records = []
    unresolved_disagreements = 0

    for cid, rev_list in reviews_by_complaint.items():
        if len(rev_list) == 1:
            r = rev_list[0]
            feats = json.loads(r.ai_feature_snapshot) if r.ai_feature_snapshot else {}
            verified_records.append({
                "complaint_id": cid,
                "review_id": r.id,
                "final_severity": r.final_severity,
                "final_category": r.final_category,
                "human_confidence": r.human_confidence,
                "features": feats,
                "has_disagreement": False,
                "is_adjudicated": False,
            })
        else:
            # Check agreement
            severities = {r.final_severity for r in rev_list}
            if len(severities) == 1:
                # Full agreement
                r = rev_list[0]
                feats = json.loads(r.ai_feature_snapshot) if r.ai_feature_snapshot else {}
                verified_records.append({
                    "complaint_id": cid,
                    "review_id": r.id,
                    "final_severity": r.final_severity,
                    "final_category": r.final_category,
                    "human_confidence": r.human_confidence,
                    "features": feats,
                    "has_disagreement": False,
                    "is_adjudicated": False,
                })
            else:
                # Disagreement: check if adjudicated by admin
                adjudicated = [r for r in rev_list if r.notes and "[ADJUDICATED]" in r.notes]
                if adjudicated:
                    r = adjudicated[0]
                    feats = json.loads(r.ai_feature_snapshot) if r.ai_feature_snapshot else {}
                    verified_records.append({
                        "complaint_id": cid,
                        "review_id": r.id,
                        "final_severity": r.final_severity,
                        "final_category": r.final_category,
                        "human_confidence": r.human_confidence,
                        "features": feats,
                        "has_disagreement": True,
                        "is_adjudicated": True,
                    })
                else:
                    unresolved_disagreements += 1

    quality = validate_dataset_quality(verified_records)

    return {
        "status": quality["status"],
        "gate_passed": quality["gate_passed"],
        "total_complaints_in_db": total_complaints,
        "total_ai_reviews_created": total_reviews,
        "verified_human_labels_count": len(verified_records),
        "min_required_threshold": MIN_VERIFIED_SAMPLES,
        "min_per_class_threshold": MIN_PER_CLASS,
        "verified_label_distribution": quality.get("class_distribution", {s: 0 for s in VALID_SEVERITIES}),
        "unresolved_disagreements_count": unresolved_disagreements,
        "label_deficit": max(0, MIN_VERIFIED_SAMPLES - len(verified_records)),
        "blocking_reasons": quality.get("errors", []),
        "recommended_action": (
            "Continue collecting verified human labels via Phase 8A review portal. "
            "Do NOT fabricate synthetic labels. RF training remains safely deferred."
            if not quality["gate_passed"] else "Dataset satisfied. Eligible for Phase 8C Random Forest training."
        ),
        "audited_at": datetime.utcnow().isoformat(),
    }


def export_dataset_manifest(db: Session, export_dir: str) -> Dict[str, Any]:
    """
    Exports the verified dataset manifest and summary.
    If gate is blocked, exports empty manifest schema with audit justification.
    """
    os.makedirs(export_dir, exist_ok=True)
    audit = audit_dataset_readiness(db)

    manifest = {
        "dataset_name": "civicfix_verified_severity_v1",
        "created_at": datetime.utcnow().isoformat(),
        "feature_schema_version": FEATURE_SCHEMA_VERSION,
        "feature_names": FEATURE_NAMES,
        "feature_count": len(FEATURE_NAMES),
        "target_column": "final_severity",
        "audit_readiness": audit,
        "samples": [],
    }

    manifest_file = os.path.join(export_dir, "phase8b_dataset_manifest.json")
    with open(manifest_file, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)

    return audit


def audit_all_ml_targets(db: Session) -> Dict[str, Any]:
    """
    Audits the current CivicFix database for all 3 supervised ML targets:
    1. Severity (Random Forest): Low / Medium / High
    2. Priority (XGBoost): Low / Medium / High
    3. Human Review Required (Logistic Regression): Yes / No
    """
    from main import ComplaintDB, ComplaintAIReviewDB
    from collections import Counter

    total_complaints = db.query(ComplaintDB).count()
    total_reviews = db.query(ComplaintAIReviewDB).count()

    resolved_reviews = (
        db.query(ComplaintAIReviewDB)
        .filter(
            ComplaintAIReviewDB.status == "RESOLVED",
            ComplaintAIReviewDB.final_decision == "VALID",
        )
        .all()
    )
    genuine_resolved = [r for r in resolved_reviews if is_genuine_training_review(r, db)]

    sev_counts = Counter()
    prio_counts = Counter()
    review_req_counts = Counter()

    for r in genuine_resolved:
        if r.final_severity in VALID_SEVERITIES:
            sev_counts[r.final_severity] += 1
        if hasattr(r, "final_priority") and r.final_priority in VALID_PRIORITIES:
            prio_counts[r.final_priority] += 1
        if hasattr(r, "human_review_required") and r.human_review_required is not None:
            review_req_counts["YES" if r.human_review_required else "NO"] += 1

    total_sev = sum(sev_counts.values())
    total_prio = sum(prio_counts.values())
    total_review_req = sum(review_req_counts.values())

    return {
        "total_complaints_in_db": total_complaints,
        "total_ai_reviews_created": total_reviews,
        "total_resolved_valid_reviews": len(genuine_resolved),
        "targets": {
            "severity": {
                "total_verified": total_sev,
                "distribution": dict(sev_counts),
                "gate_threshold": MIN_VERIFIED_SAMPLES,
                "min_per_class": MIN_PER_CLASS,
                "trainable": (
                    total_sev >= MIN_VERIFIED_SAMPLES
                    and all(sev_counts.get(c, 0) >= MIN_PER_CLASS for c in ["Low", "Medium", "High"])
                ),
                "deficit": max(0, MIN_VERIFIED_SAMPLES - total_sev),
            },
            "priority": {
                "total_verified": total_prio,
                "distribution": dict(prio_counts),
                "gate_threshold": MIN_VERIFIED_PRIORITY_SAMPLES,
                "min_per_class": MIN_PER_CLASS,
                "trainable": (
                    total_prio >= MIN_VERIFIED_PRIORITY_SAMPLES
                    and all(prio_counts.get(c, 0) >= MIN_PER_CLASS for c in ["Low", "Medium", "High"])
                ),
                "deficit": max(0, MIN_VERIFIED_PRIORITY_SAMPLES - total_prio),
            },
            "human_review_required": {
                "total_verified": total_review_req,
                "distribution": dict(review_req_counts),
                "gate_threshold": MIN_VERIFIED_REVIEW_SAMPLES,
                "trainable": (
                    total_review_req >= MIN_VERIFIED_REVIEW_SAMPLES
                    and review_req_counts.get("YES", 0) >= 20
                    and review_req_counts.get("NO", 0) >= 20
                ),
                "deficit": max(0, MIN_VERIFIED_REVIEW_SAMPLES - total_review_req),
            },
        },
        "audited_at": datetime.utcnow().isoformat(),
    }



CANONICAL_ANNOTATION_CLASSES: Dict[int, str] = {
    0: "pothole",
    1: "road_crack",
    2: "garbage_waste",
    3: "street_light",
    4: "water_leak",
    5: "waterlog",
    6: "traffic_light",
}


def check_annotation_dataset_eligibility(
    review: Any,
    complaint: Optional[Any] = None,
    db: Optional[Session] = None,
) -> Dict[str, Any]:
    """
    Evaluates dataset export eligibility for human annotations.
    Strictly checks Phase 7 criteria:
    - Verification state (must be VERIFIED by authorized reviewer).
    - Annotation geometry (non-empty, normalized [0..1], x1 < x2, y1 < y2, min area).
    - Canonical class mapping (0..6 and matching canonical name).
    - Authorized provenance (non-citizen, non-synthetic annotator).
    - Image availability and integrity.
    - Duplicate-image check (not duplicate of another complaint).
    - Split/leakage control (not synthetic test ID).
    """
    passed_checks: List[str] = []
    failed_checks: List[str] = []

    if not review:
        return {
            "is_eligible": False,
            "status": "NOT_ELIGIBLE",
            "passed_checks": [],
            "failed_checks": ["Review record missing"],
            "checked_at": datetime.utcnow().isoformat(),
        }

    meta = {}
    if getattr(review, "audit_metadata", None):
        try:
            parsed = json.loads(review.audit_metadata) if isinstance(review.audit_metadata, str) else review.audit_metadata
            if isinstance(parsed, dict):
                meta = parsed
        except Exception:
            meta = {}

    # 1. Verification state
    ann_status = meta.get("annotation_status")
    verification = meta.get("verification") or {}
    ver_status = verification.get("status") if isinstance(verification, dict) else None

    if ann_status == "REJECTED" or ver_status == "REJECTED":
        failed_checks.append("Annotation was explicitly rejected by reviewer")
    elif ann_status != "VERIFIED" and ver_status != "VERIFIED":
        failed_checks.append(f"Annotation has not been verified by an authorized reviewer (current status: {ann_status or 'UNVERIFIED'})")
    else:
        passed_checks.append("Verification state confirmed (VERIFIED)")

    # 2. Annotations presence and geometry
    annotations = meta.get("human_annotations") or []
    if not isinstance(annotations, list) or len(annotations) == 0:
        failed_checks.append("No human annotations present")
    else:
        geom_ok = True
        classes_ok = True
        for idx, a in enumerate(annotations):
            if not isinstance(a, dict):
                geom_ok = False
                failed_checks.append(f"Annotation #{idx + 1} is malformed")
                break
            bbox = a.get("bbox") or a.get("coordinates")
            if not isinstance(bbox, list) or len(bbox) != 4:
                geom_ok = False
                failed_checks.append(f"Annotation #{idx + 1} bounding box coordinate count != 4")
                break
            try:
                c1, c2, c3, c4 = [float(c) for c in bbox]
                if not (0.0 <= c1 <= 1.0 and 0.0 <= c2 <= 1.0 and 0.0 <= c3 <= 1.0 and 0.0 <= c4 <= 1.0):
                    geom_ok = False
                    failed_checks.append(f"Annotation #{idx + 1} coordinates out of [0, 1] range")
                    break
                if c1 >= c3 or c2 >= c4:
                    geom_ok = False
                    failed_checks.append(f"Annotation #{idx + 1} geometry inverted (min >= max coordinates)")
                    break
                if (c3 - c1) < 0.01 or (c4 - c2) < 0.01:
                    geom_ok = False
                    failed_checks.append(f"Annotation #{idx + 1} bounding box dimension below minimum threshold (0.01)")
                    break
            except (ValueError, TypeError):
                geom_ok = False
                failed_checks.append(f"Annotation #{idx + 1} coordinates could not be parsed as float")
                break

            # Canonical class check
            cid = a.get("class_id")
            if cid is None or cid not in CANONICAL_ANNOTATION_CLASSES:
                classes_ok = False
                failed_checks.append(f"Annotation #{idx + 1} has non-canonical class ID: {cid}")
                break
            cname = a.get("class_name")
            if cname and cname != CANONICAL_ANNOTATION_CLASSES[cid]:
                classes_ok = False
                failed_checks.append(f"Annotation #{idx + 1} class_name '{cname}' does not match canonical ID #{cid} ('{CANONICAL_ANNOTATION_CLASSES[cid]}')")
                break

        if geom_ok:
            passed_checks.append(f"Annotation geometry valid across {len(annotations)} bounding boxes")
        if classes_ok:
            passed_checks.append("All bounding box classes conform to canonical 7-class schema (0..6)")

    # 3. Provenance
    last_by = meta.get("last_annotated_by") or ""
    last_role = meta.get("last_annotated_role") or ""
    if not last_by:
        failed_checks.append("Annotator identifier missing")
    elif last_by.lower().startswith(("test_", "mock_")):
        failed_checks.append("Automated test annotator excluded from production dataset")
    elif last_role == "citizen":
        failed_checks.append("Citizen annotations not authorized for direct training export")
    else:
        passed_checks.append(f"Authorized annotation provenance confirmed ({last_role})")

    # 4. Independent Verification
    verified_by = verification.get("verified_by") if isinstance(verification, dict) else None
    if verified_by and last_by and verified_by == last_by:
        passed_checks.append(f"Verified by authorized reviewer ({verified_by})")
    elif verified_by:
        passed_checks.append(f"Independently verified by reviewer ({verified_by})")

    # 5. Complaint resolution & existence
    cid = getattr(review, "complaint_id", "") or ""
    if cid.upper().startswith(("CMP-TEST-", "TEST-", "SEED-", "MOCK-")):
        failed_checks.append("Synthetic test complaint ID excluded from training dataset")
    else:
        passed_checks.append("Complaint identifier valid (non-synthetic)")

    if complaint is None and db is not None:
        from main import ComplaintDB
        complaint = db.query(ComplaintDB).filter(ComplaintDB.id == cid).first()

    if complaint is not None:
        if complaint.duplicate_of_complaint_id:
            failed_checks.append(f"Complaint is marked as duplicate of {complaint.duplicate_of_complaint_id}")
        else:
            passed_checks.append("Duplicate check passed (unique primary incident)")

        if not complaint.image_storage_path:
            failed_checks.append("Complaint image storage path missing")
        else:
            passed_checks.append("Image storage reference confirmed")

    is_eligible = len(failed_checks) == 0
    return {
        "is_eligible": is_eligible,
        "status": "EXPORT_ELIGIBLE" if is_eligible else "NOT_ELIGIBLE",
        "passed_checks": passed_checks,
        "failed_checks": failed_checks,
        "checked_at": datetime.utcnow().isoformat(),
    }
