"""
CivicFix AI — Human Review & Feedback Router (Phase 8A Hardened).

Provides authenticated endpoints for municipal staff, quality assurance reviewers,
and administrators to triage, claim, inspect, resolve, escalate, and adjudicate
AI review tickets with strict server-side RBAC and contract validation.
"""

import os
import json
import uuid
from datetime import datetime
from typing import Optional, List, Dict, Any
from pydantic import BaseModel, Field, validator, root_validator
from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session
review_router = APIRouter(prefix="/reviews", tags=["AI Reviews"])
import main


CANONICAL_ANNOTATION_CLASSES: Dict[int, str] = {
    0: "pothole",
    1: "road_crack",
    2: "garbage_waste",
    3: "street_light",
    4: "water_leak",
    5: "waterlog",
    6: "traffic_light",
}


class AnnotationBoxItem(BaseModel):
    id: Optional[str] = Field(None, description="Stable unique annotation identifier")
    class_id: int = Field(..., ge=0, le=6, description="Canonical class ID (0..6)")

    @root_validator(pre=True)
    def map_aliases(cls, values):
        if not isinstance(values, dict):
            return values
        if "class_id" not in values and "canonical_class_id" in values:
            values["class_id"] = values["canonical_class_id"]
        if "bbox" not in values and "coordinates" in values:
            values["bbox"] = values["coordinates"]
        return values
    class_name: Optional[str] = Field(None, description="Canonical class name")
    bbox: List[float] = Field(..., min_items=4, max_items=4, description="Normalized coordinates [x1, y1, x2, y2]")
    confidence: Optional[float] = Field(None, ge=0.0, le=1.0)
    source: Optional[str] = Field("human", description="Source: 'human' or 'ai'")
    status: Optional[str] = Field(None, description="Annotation status: DRAFT, SAVED, PENDING_VERIFICATION, VERIFIED, REJECTED, EXPORT_ELIGIBLE")
    created_at: Optional[str] = None

    @validator("bbox")
    def validate_bbox_bounds(cls, v):
        x1, y1, x2, y2 = v
        if not (0.0 <= x1 <= 1.0 and 0.0 <= y1 <= 1.0 and 0.0 <= x2 <= 1.0 and 0.0 <= y2 <= 1.0):
            raise ValueError("All bounding box coordinates must be normalized between 0.0 and 1.0")
        if x1 >= x2:
            raise ValueError(f"Invalid bbox: x1 ({x1}) must be strictly less than x2 ({x2})")
        if y1 >= y2:
            raise ValueError(f"Invalid bbox: y1 ({y1}) must be strictly less than y2 ({y2})")
        return [round(float(coord), 4) for coord in v]

    @validator("class_name", always=True)
    def set_canonical_class_name(cls, v, values):
        class_id = values.get("class_id")
        if class_id is not None and class_id in CANONICAL_ANNOTATION_CLASSES:
            return CANONICAL_ANNOTATION_CLASSES[class_id]
        return v


class SaveAnnotationsRequest(BaseModel):
    annotations: List[AnnotationBoxItem] = Field(default_factory=list)
    notes: Optional[str] = Field(None, max_length=1000)
    status: Optional[str] = Field(None, description="Optional target status, e.g. PENDING_VERIFICATION or SAVED")


class VerifyAnnotationsRequest(BaseModel):
    action: str = Field(..., description="'APPROVE' or 'REJECT'")
    rejection_reason: Optional[str] = Field(None, max_length=1000, description="Mandatory when action is REJECT")
    notes: Optional[str] = Field(None, max_length=1000)


class MobileLabelRequest(BaseModel):
    complaint_id: str = Field(..., min_length=3, max_length=100, description="Target complaint ID")
    final_severity: str = Field(..., description="Human ground-truth severity: Low, Medium, High")
    final_priority: str = Field(..., description="Human ground-truth priority: Low, Medium, High")
    human_review_required: bool = Field(..., description="Whether this report genuinely required human review")
    notes: Optional[str] = Field(None, max_length=1000, description="Optional reviewer notes / rationale")


def require_reviewer_user(
    current_user: Any = Depends(main.get_current_user),
) -> Any:
    """
    Enforces server-side authentication and role-based access control.
    Strictly forbids citizen access (HTTP 403) and unauthenticated requests (HTTP 401).
    Permitted roles: admin, municipality, reviewer.
    """
    if not current_user:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication credentials required to access the AI review queue.",
            headers={"WWW-Authenticate": "Bearer"},
        )
    role = getattr(current_user, "role", "citizen")
    if role not in {"admin", "municipality", "reviewer"}:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=f"Access denied: role '{role}' is not authorized to access municipal review workflows.",
        )
    return current_user


class ReviewResolutionRequest(BaseModel):
    is_valid: bool = Field(..., description="Whether this report represents a genuine civic defect")
    final_category: Optional[str] = Field(None, description="Human verified civic category (required if is_valid=True)")
    final_severity: Optional[str] = Field(None, description="Human verified severity: Low, Medium, High (required if is_valid=True)")
    final_priority: Optional[str] = Field(None, description="Human verified priority: Low, Medium, High")
    human_review_required: Optional[bool] = Field(None, description="Whether this complaint genuinely required human review (True/False)")
    road_damage_score: Optional[float] = Field(None, ge=0.0, le=100.0, description="Optional verified road damage severity score (0-100)")
    human_confidence: Optional[float] = Field(1.0, ge=0.0, le=1.0)
    notes: Optional[str] = Field(None, max_length=1000, description="Reviewer notes / rationale")
    reason: Optional[str] = Field(None, max_length=500, description="Explanation required if defect is marked invalid")
    outcome: Optional[str] = Field(None, max_length=200)
    final_decision: Optional[str] = Field(None)


class ReviewEscalationRequest(BaseModel):
    reason: str = Field(..., min_length=3, max_length=300, description="Escalation reason")
    notes: Optional[str] = Field(None, max_length=1000)


class ReviewAdjudicationRequest(BaseModel):
    final_category: str = Field(..., description="Authoritative category selected by administrator")
    final_severity: str = Field(..., description="Authoritative severity selected by administrator")
    final_priority: Optional[str] = Field(None, description="Authoritative priority: Low, Medium, High")
    notes: str = Field(..., min_length=5, max_length=1000, description="Arbitration notes and justification")


def _candidate1_confidence(r: Any) -> Optional[float]:
    """Return confidence only when a model-derived review value is available."""
    if r is None:
        return None

    metadata = getattr(r, "audit_metadata", None)
    if isinstance(metadata, str):
        try:
            metadata = json.loads(metadata)
        except (TypeError, ValueError):
            metadata = None
    if isinstance(metadata, dict):
        confidence_is_marked_available = metadata.get("candidate1_confidence_available")
        if confidence_is_marked_available is False:
            return None
        if confidence_is_marked_available is None and (
            getattr(r, "reason", None) == "MOBILE_VERIFICATION"
            and metadata.get("source") == "mobile_app"
        ):
            # Older mobile-label placeholders predate the provenance marker.
            return None

    if getattr(r, "ai_category", None) == "Other Civic Issue":
        return None

    confidence = getattr(r, "ai_confidence", None)
    return float(confidence) if confidence is not None else None


def _build_image_url(image_storage_path: Optional[str], complaint_id: Optional[str] = None) -> Optional[str]:
    if image_storage_path and image_storage_path.startswith("http"):
        return image_storage_path

    # If an image reference exists or local file is available, return the authenticated backend endpoint
    if complaint_id or image_storage_path:
        target_id = complaint_id if complaint_id else os.path.splitext(os.path.basename(image_storage_path))[0]
        if image_storage_path:
            return f"/complaints/{target_id}/image"
        if complaint_id:
            for ext in [".jpg", ".png", ".jpeg"]:
                if os.path.isfile(os.path.join(main.COMPLAINT_IMAGES_DIR, f"{complaint_id}{ext}")):
                    return f"/complaints/{complaint_id}/image"
    return None


def _serialize_review(r: Any, complaint: Optional[Any] = None) -> Dict[str, Any]:
    citizen_desc = None
    if getattr(r, "audit_metadata", None):
        try:
            meta = json.loads(r.audit_metadata) if isinstance(r.audit_metadata, str) else r.audit_metadata
            if isinstance(meta, dict):
                citizen_desc = meta.get("user_description")
        except Exception:
            pass

    complaint_data = None
    image_url = None
    if complaint:
        image_url = _build_image_url(complaint.image_storage_path, complaint.id)
        complaint_data = {
            "id": complaint.id,
            "category": complaint.category,
            "severity": complaint.severity,
            "status": complaint.status,
            "location": complaint.location,
            "latitude": complaint.latitude,
            "longitude": complaint.longitude,
            "road_damage_score": complaint.road_damage_score or 0,
            "reported_at": complaint.reported_at.isoformat() if complaint.reported_at else None,
            "image_storage_path": complaint.image_storage_path,
            "image_url": image_url,
        }

    return {
        "id": r.id,
        "complaint_id": r.complaint_id,
        "status": r.status,
        "reason": r.reason,
        "created_at": r.created_at.isoformat() if r.created_at else None,
        "assigned_at": r.assigned_at.isoformat() if r.assigned_at else None,
        "reviewed_at": r.reviewed_at.isoformat() if r.reviewed_at else None,
        "reviewer_id": r.reviewer_id,
        "reviewer_role": r.reviewer_role,
        "ai_category": r.ai_category,
        "final_category": r.final_category,
        "ai_severity": r.ai_severity,
        "final_severity": r.final_severity,
        "final_priority": getattr(r, "final_priority", None),
        "human_review_required": getattr(r, "human_review_required", None),
        "ai_confidence": _candidate1_confidence(r),
        "human_confidence": r.human_confidence,
        "ai_reasoning_decision": r.ai_reasoning_decision,
        "final_decision": r.final_decision,
        "model_version": r.model_version,
        "notes": r.notes,
        "outcome": r.outcome,
        "citizen_description": citizen_desc,
        # Real enriched complaint context fields
        "image_url": image_url,
        "location": complaint.location if complaint else None,
        "complaint_category": complaint.category if complaint else None,
        "complaint_status": complaint.status if complaint else None,
        "reported_at": complaint.reported_at.isoformat() if (complaint and complaint.reported_at) else None,
        "complaint": complaint_data,
    }



@review_router.get("")
def list_reviews(
    status: Optional[str] = Query(None, description="Filter by ReviewStatus"),
    category: Optional[str] = Query(None, description="Filter by AI category"),
    limit: int = Query(50, ge=1, le=100, description="Pagination page limit (max 100)"),
    offset: int = Query(0, ge=0, description="Pagination offset"),
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    from main import ComplaintAIReviewDB, ComplaintDB
    query = db.query(ComplaintAIReviewDB)
    if status:
        query = query.filter(ComplaintAIReviewDB.status == status)
    if category:
        query = query.filter(ComplaintAIReviewDB.ai_category == category)
    total = query.count()
    # Deterministic sorting on created_at DESC, id DESC
    items = query.order_by(ComplaintAIReviewDB.created_at.desc(), ComplaintAIReviewDB.id.desc()).offset(offset).limit(limit).all()

    complaint_ids = [r.complaint_id for r in items if r.complaint_id]
    complaints = db.query(ComplaintDB).filter(ComplaintDB.id.in_(complaint_ids)).all() if complaint_ids else []
    complaint_map = {c.id: c for c in complaints}

    return {
        "total": total,
        "limit": limit,
        "offset": offset,
        "reviews": [_serialize_review(r, complaint=complaint_map.get(r.complaint_id)) for r in items],
    }


@review_router.get("/queue")
def list_reviews_queue(
    status: Optional[str] = Query(None),
    category: Optional[str] = Query(None),
    limit: int = Query(50, ge=1, le=100),
    offset: int = Query(0, ge=0),
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    return list_reviews(status=status, category=category, limit=limit, offset=offset, current_user=current_user, db=db)


@review_router.get("/stats")
@review_router.get("/stats/summary")
def get_review_stats(
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    from main import ComplaintAIReviewDB
    from sqlalchemy import func
    counts = db.query(ComplaintAIReviewDB.status, func.count(ComplaintAIReviewDB.id)).group_by(ComplaintAIReviewDB.status).all()
    stats_dict = {s: c for s, c in counts}
    return {
        "total_reviews": sum(stats_dict.values()),
        "by_status": stats_dict,
        "pending": stats_dict.get("PENDING", 0),
        "assigned": stats_dict.get("ASSIGNED", 0),
        "in_review": stats_dict.get("IN_REVIEW", 0),
        "resolved": stats_dict.get("RESOLVED", 0),
        "rejected": stats_dict.get("REJECTED", 0),
        "escalated": stats_dict.get("ESCALATED", 0),
        "adjudication_required": stats_dict.get("ADJUDICATION_REQUIRED", 0),
    }


@review_router.post("/mobile-label")
def submit_mobile_label(
    payload: MobileLabelRequest,
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    """
    Submits human ground-truth ML labels (Severity, Priority, Human Review Required)
    directly from the CivicFix mobile app with strict server-side RBAC, validation,
    duplicate submission protection, and genuine training dataset record registration.
    """
    from main import ComplaintDB, ComplaintAIReviewDB
    from ai.review_service import resolve_review, create_review_candidate, sanitize_text_notes, VALID_SEVERITIES, VALID_PRIORITIES
    from ai.dataset_pipeline import extract_feature_vector, is_genuine_training_review, FEATURE_NAMES

    # 1. Target Label Validations
    sev_clean = payload.final_severity.strip()
    if sev_clean not in VALID_SEVERITIES:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=f"Invalid final_severity '{payload.final_severity}'. Must be one of {sorted(VALID_SEVERITIES)}.",
        )

    prio_clean = payload.final_priority.strip()
    if prio_clean not in VALID_PRIORITIES:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=f"Invalid final_priority '{payload.final_priority}'. Must be one of {sorted(VALID_PRIORITIES)}.",
        )

    # 2. Complaint Existence Check
    complaint = db.query(ComplaintDB).filter(ComplaintDB.id == payload.complaint_id).first()
    if not complaint:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Complaint '{payload.complaint_id}' not found in database.",
        )

    # 3. Existing Review Record & Duplicate Label Protection
    existing_review = (
        db.query(ComplaintAIReviewDB)
        .filter(ComplaintAIReviewDB.complaint_id == payload.complaint_id)
        .first()
    )

    if existing_review and existing_review.status == "RESOLVED" and existing_review.final_severity is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Complaint '{payload.complaint_id}' has already been verified and labeled by a reviewer.",
        )

    # 4. If no review record exists, create one with 22-feature snapshot
    if not existing_review:
        feat_dict = extract_feature_vector(
            detections=[],
            complaint_dict={
                "description": "",
                "road_damage_score": float(complaint.road_damage_score or 0.0),
                "corroboration_count": complaint.corroboration_count or 0,
                "category_match": True,
            },
            reported_at=complaint.reported_at or datetime.utcnow(),
        )
        existing_review = create_review_candidate(
            db=db,
            complaint_id=complaint.id,
            reason="MOBILE_VERIFICATION",
            ai_category=complaint.category,
            ai_severity=complaint.severity or "Medium",
            ai_confidence=0.0,
            ai_reasoning_decision="VALIDATED",
            ai_feature_snapshot=feat_dict,
            audit_metadata={
                "source": "mobile_app",
                "candidate1_confidence_available": False,
            },
        )
    elif not existing_review.ai_feature_snapshot:
        feat_dict = extract_feature_vector(
            detections=[],
            complaint_dict={
                "description": "",
                "road_damage_score": float(complaint.road_damage_score or 0.0),
                "corroboration_count": complaint.corroboration_count or 0,
                "category_match": True,
            },
            reported_at=complaint.reported_at or datetime.utcnow(),
        )
        existing_review.ai_feature_snapshot = json.dumps(feat_dict)
        db.commit()
        db.refresh(existing_review)

    # 5. Resolve review and record human ground-truth labels
    resolved = resolve_review(
        db=db,
        review_id=existing_review.id,
        reviewer_user=current_user,
        is_valid=True,
        final_category=complaint.category,
        final_severity=sev_clean,
        final_priority=prio_clean,
        human_review_required=payload.human_review_required,
        notes=payload.notes,
        outcome="Verified via Mobile App",
    )
    resolved.correction_source = "mobile_app_verification"
    db.commit()
    db.refresh(resolved)

    # 6. Verify genuine training record qualification
    is_genuine = is_genuine_training_review(resolved, db)

    return {
        "status": "success",
        "message": "ML ground-truth label recorded successfully.",
        "complaint_id": payload.complaint_id,
        "review_id": resolved.id,
        "final_severity": resolved.final_severity,
        "final_priority": resolved.final_priority,
        "human_review_required": resolved.human_review_required,
        "is_genuine_training_record": is_genuine,
        "reviewed_at": resolved.reviewed_at.isoformat() if resolved.reviewed_at else None,
    }


def _compute_ml_data_summary(review: Any, complaint: Optional[Any], db: Optional[Session] = None) -> Dict[str, Any]:
    from ai.dataset_pipeline import check_annotation_dataset_eligibility

    meta = {}
    if getattr(review, "audit_metadata", None):
        try:
            parsed = json.loads(review.audit_metadata) if isinstance(review.audit_metadata, str) else review.audit_metadata
            if isinstance(parsed, dict):
                meta = parsed
        except Exception:
            meta = {}

    human_annotations = meta.get("human_annotations") or []
    count = len(human_annotations)
    ann_status = meta.get("annotation_status")
    verification = meta.get("verification") or {}
    ver_status = verification.get("status") if isinstance(verification, dict) else None

    verified_count = 0
    pending_count = 0
    rejected_count = 0

    if count == 0:
        lifecycle_status = "NO_ANNOTATIONS"
    elif ann_status == "REJECTED" or ver_status == "REJECTED":
        lifecycle_status = "REJECTED"
        rejected_count = count
    elif ann_status in ("VERIFIED", "EXPORT_ELIGIBLE") or ver_status == "VERIFIED":
        verified_count = count
        lifecycle_status = "VERIFIED"
    else:
        pending_count = count
        lifecycle_status = "PENDING_VERIFICATION" if ann_status != "SAVED" else "SAVED"

    eligibility = check_annotation_dataset_eligibility(review, complaint, db)
    if lifecycle_status == "VERIFIED" and eligibility.get("is_eligible"):
        lifecycle_status = "EXPORT_ELIGIBLE"

    return {
        "status": lifecycle_status.replace("_", " "),
        "human_annotation_count": count,
        "verified_annotation_count": verified_count,
        "pending_annotation_count": pending_count,
        "rejected_annotation_count": rejected_count,
        "lifecycle_status": lifecycle_status,
        "dataset_eligibility_status": eligibility.get("status", "NOT_ELIGIBLE"),
        "is_eligible": eligibility.get("is_eligible", False),
        "missing_prerequisites": eligibility.get("failed_checks", []),
        "passed_checks": eligibility.get("passed_checks", []),
        "last_annotated_at": meta.get("last_annotated_at"),
        "last_annotated_by": meta.get("last_annotated_by"),
        "last_verifier": verification.get("verified_by") if isinstance(verification, dict) else None,
        "last_verified_at": verification.get("verified_at") if isinstance(verification, dict) else None,
        "rejection_reason": verification.get("rejection_reason") if isinstance(verification, dict) else None,
    }


@review_router.get("/complaint/{complaint_id}")
def get_complaint_review_info(
    complaint_id: str,
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    """
    Fetches complaint context, YOLO AI analysis, and current human review/label status
    for the in-app ML Verification screen.
    """
    from main import ComplaintDB, ComplaintAIReviewDB

    complaint = db.query(ComplaintDB).filter(ComplaintDB.id == complaint_id).first()
    if not complaint:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Complaint '{complaint_id}' not found.",
        )

    review = (
        db.query(ComplaintAIReviewDB)
        .filter(ComplaintAIReviewDB.complaint_id == complaint_id)
        .first()
    )

    if not review:
        try:
            from ai.review_service import create_review_candidate
            review = create_review_candidate(
                db=db,
                complaint_id=complaint.id,
                reason="SUPERVISION_REVIEW",
                ai_category=complaint.category,
                ai_severity=complaint.severity or "Medium",
                ai_confidence=0.0,
                ai_reasoning_decision="SUPERVISION_INSPECTION",
                audit_metadata={"user_description": ""},
            )
            if review:
                db.commit()
                db.refresh(review)
        except Exception:
            db.rollback()

    citizen_desc = None
    meta = None
    if review and review.audit_metadata:
        try:
            meta = json.loads(review.audit_metadata) if isinstance(review.audit_metadata, str) else review.audit_metadata
            if isinstance(meta, dict):
                citizen_desc = meta.get("user_description")
        except Exception:
            pass

    is_labeled = (review.status == "RESOLVED" and review.final_severity is not None) if review else False

    image_url = _build_image_url(complaint.image_storage_path, complaint.id)

    dept_name = None
    if complaint.assigned_department_id:
        from main import DepartmentDB
        d = db.query(DepartmentDB).filter(DepartmentDB.id == complaint.assigned_department_id).first()
        dept_name = d.name if d else None

    officer_name = None
    if complaint.assigned_officer_id:
        from main import OfficerDB
        o = db.query(OfficerDB).filter(OfficerDB.id == complaint.assigned_officer_id).first()
        officer_name = o.name if o else None

    return {
        "complaint_id": complaint.id,
        "assigned_department_id": complaint.assigned_department_id,
        "assigned_department_name": dept_name,
        "assigned_officer_id": complaint.assigned_officer_id,
        "assigned_officer_name": officer_name,
        "category": complaint.category,
        "status": complaint.status,
        "location": complaint.location,
        "latitude": complaint.latitude,
        "longitude": complaint.longitude,
        "road_damage_score": complaint.road_damage_score or 0,
        "duplicate_of_complaint_id": complaint.duplicate_of_complaint_id,
        "corroboration_count": complaint.corroboration_count or 0,
        "reported_at": complaint.reported_at.isoformat() if complaint.reported_at else None,
        "image_storage_path": complaint.image_storage_path,
        "image_url": image_url,
        "citizen_description": citizen_desc,
        "review_id": review.id if review else None,
        "ai_analysis": {
            "detected_category": review.ai_category if review else complaint.category,
            "ai_confidence": _candidate1_confidence(review),
            "ai_decision": review.ai_reasoning_decision if review else "VALIDATED",
            "ai_reason": review.reason if review else "Visual validation confirmed",
            "ai_severity": review.ai_severity if review else (complaint.severity or "Medium"),
        },
        "existing_label": {
            "is_labeled": is_labeled,
            "final_severity": review.final_severity if review else None,
            "final_priority": getattr(review, "final_priority", None) if review else None,
            "human_review_required": getattr(review, "human_review_required", None) if review else None,
            "notes": review.notes if review else None,
            "reviewed_at": review.reviewed_at.isoformat() if (review and review.reviewed_at) else None,
        },
        "human_annotations": meta.get("human_annotations", []) if (meta and isinstance(meta, dict)) else [],
        "predicted_boxes": meta.get("predicted_boxes", []) if (meta and isinstance(meta, dict)) else [],
        "ml_data_summary": _compute_ml_data_summary(review, complaint, db),
    }


@review_router.get("/complaint/{complaint_id}/annotations")
@review_router.get("/{review_id}/annotations")
def get_complaint_annotations(
    complaint_id: str = None,
    review_id: str = None,
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    """
    Fetches human ground-truth annotations, lifecycle status, verification audit,
    and canonical class metadata for a complaint image.
    Supports either complaint_id or review_id in URL path for maximum client compatibility.
    Strictly protected by reviewer/admin RBAC.
    """
    from main import ComplaintDB, ComplaintAIReviewDB

    target_id = complaint_id or review_id
    complaint = db.query(ComplaintDB).filter(ComplaintDB.id == target_id).first()
    review = None

    if not complaint:
        # Check if the identifier is a review_id
        review = (
            db.query(ComplaintAIReviewDB)
            .filter(ComplaintAIReviewDB.id == target_id)
            .first()
        )
        if review:
            complaint = db.query(ComplaintDB).filter(ComplaintDB.id == review.complaint_id).first()

    if not complaint:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Complaint or review record '{target_id}' not found.",
        )

    if not review:
        review = (
            db.query(ComplaintAIReviewDB)
            .filter(ComplaintAIReviewDB.complaint_id == complaint.id)
            .first()
        )

    human_annotations = []
    predicted_boxes = []
    last_annotated_at = None
    last_annotated_by = None
    meta = {}

    if review and review.audit_metadata:
        try:
            parsed = json.loads(review.audit_metadata) if isinstance(review.audit_metadata, str) else review.audit_metadata
            if isinstance(parsed, dict):
                meta = parsed
                human_annotations = meta.get("human_annotations", [])
                predicted_boxes = meta.get("predicted_boxes", [])
                last_annotated_at = meta.get("last_annotated_at")
                last_annotated_by = meta.get("last_annotated_by")
        except Exception:
            pass

    summary = _compute_ml_data_summary(review, complaint, db)

    return {
        "complaint_id": complaint.id,
        "review_id": review.id if review else None,
        "annotations": human_annotations,
        "human_annotations": human_annotations,
        "predicted_boxes": predicted_boxes,
        "count": len(human_annotations),
        "status": summary["lifecycle_status"],
        "verification": meta.get("verification"),
        "dataset_eligibility": {
            "status": summary["dataset_eligibility_status"],
            "is_eligible": summary["is_eligible"],
            "missing_prerequisites": summary["missing_prerequisites"],
            "passed_checks": summary["passed_checks"],
        },
        "ml_data_summary": summary,
        "annotation_history": meta.get("annotation_history", []),
        "last_annotated_at": last_annotated_at,
        "last_annotated_by": last_annotated_by,
        "canonical_classes": CANONICAL_ANNOTATION_CLASSES,
    }


@review_router.post("/complaint/{complaint_id}/annotations")
@review_router.post("/{review_id}/annotations")
def save_complaint_annotations(
    payload: SaveAnnotationsRequest,
    complaint_id: str = None,
    review_id: str = None,
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    """
    Saves human ground-truth bounding box annotations for a complaint image.
    Supports either complaint_id or review_id in URL path for maximum client compatibility.
    Strictly validated against canonical class mapping (0..6) and normalized coordinates.
    Persisted safely within audit_metadata without mutating complaint lifecycle status or DB schema.
    Maintains stable IDs and versioned audit history.
    """
    from main import ComplaintDB, ComplaintAIReviewDB
    from ai.review_service import create_review_candidate

    target_id = complaint_id or review_id
    complaint = db.query(ComplaintDB).filter(ComplaintDB.id == target_id).first()
    review = None

    if not complaint:
        # Check if target_id is actually a review_id
        review = (
            db.query(ComplaintAIReviewDB)
            .filter(ComplaintAIReviewDB.id == target_id)
            .first()
        )
        if review:
            complaint = db.query(ComplaintDB).filter(ComplaintDB.id == review.complaint_id).first()

    if not complaint:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Complaint or review record '{target_id}' not found.",
        )

    if not review:
        review = (
            db.query(ComplaintAIReviewDB)
            .filter(ComplaintAIReviewDB.complaint_id == complaint.id)
            .first()
        )

    if not review:
        try:
            review = create_review_candidate(
                db=db,
                complaint_id=complaint.id,
                reason="ANNOTATION_SUBMISSION",
                ai_category=complaint.category,
                ai_severity=complaint.severity or "Medium",
                ai_confidence=0.0,
                ai_reasoning_decision="HUMAN_ANNOTATION_INIT",
                audit_metadata={},
            )
            if review:
                db.commit()
                db.refresh(review)
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Failed to initialize review record: {e}",
            )

    # Parse and update audit metadata
    meta = {}
    if review.audit_metadata:
        try:
            parsed = json.loads(review.audit_metadata) if isinstance(review.audit_metadata, str) else review.audit_metadata
            if isinstance(parsed, dict):
                meta = parsed
        except Exception:
            meta = {}

    reviewer_id = getattr(current_user, "id", None) or str(current_user)
    reviewer_role = getattr(current_user, "role", "reviewer")
    now_iso = datetime.utcnow().isoformat()
    ann_status = payload.status or "PENDING_VERIFICATION"

    serialized_annotations = []
    for a in payload.annotations:
        item = (a.model_dump() if hasattr(a, "model_dump") else a.dict())
        if not item.get("id"):
            item["id"] = f"ann_{uuid.uuid4().hex[:12]}"
        item["source"] = "human"
        item["status"] = ann_status
        if not item.get("created_at"):
            item["created_at"] = now_iso
        serialized_annotations.append(item)

    # Preserve audit history before overwriting
    if meta.get("human_annotations") and len(meta.get("human_annotations")) > 0:
        history = meta.get("annotation_history", [])
        if not isinstance(history, list):
            history = []
        history.append({
            "version": len(history) + 1,
            "saved_at": meta.get("last_annotated_at", now_iso),
            "saved_by": meta.get("last_annotated_by"),
            "role": meta.get("last_annotated_role"),
            "count": meta.get("annotation_count", len(meta["human_annotations"])),
            "annotations": meta["human_annotations"],
            "notes": meta.get("annotation_notes"),
            "status": meta.get("annotation_status"),
        })
        meta["annotation_history"] = history

    meta["human_annotations"] = serialized_annotations
    meta["last_annotated_by"] = reviewer_id
    meta["last_annotated_role"] = reviewer_role
    meta["last_annotated_at"] = now_iso
    meta["annotation_count"] = len(serialized_annotations)
    meta["annotation_status"] = ann_status
    if payload.notes:
        meta["annotation_notes"] = payload.notes

    # Clear previous verification when re-saving annotations
    if "verification" in meta:
        meta["previous_verification"] = meta.pop("verification")

    review.audit_metadata = json.dumps(meta)
    db.commit()
    db.refresh(review)

    summary = _compute_ml_data_summary(review, complaint, db)

    return {
        "status": "success",
        "complaint_id": complaint.id,
        "review_id": review.id,
        "annotations": serialized_annotations,
        "annotated_by": reviewer_id,
        "saved_at": now_iso,
        "count": len(serialized_annotations),
        "annotation_status": ann_status,
        "ml_data_summary": summary,
        "history_count": len(meta.get("annotation_history", [])),
    }


@review_router.post("/complaint/{complaint_id}/verify-annotations")
@review_router.post("/{review_id}/verify-annotations")
def verify_complaint_annotations(
    payload: VerifyAnnotationsRequest,
    complaint_id: str = None,
    review_id: str = None,
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    """
    Enables authorized supervisors/admins to approve or reject saved human annotations.
    Strictly requires a rejection reason on REJECT.
    Updates lifecycle status and re-runs dataset eligibility without modifying complaint lifecycle.
    """
    from main import ComplaintDB, ComplaintAIReviewDB
    from ai.dataset_pipeline import check_annotation_dataset_eligibility

    target_id = complaint_id or review_id
    complaint = db.query(ComplaintDB).filter(ComplaintDB.id == target_id).first()
    review = None

    if not complaint:
        review = db.query(ComplaintAIReviewDB).filter(ComplaintAIReviewDB.id == target_id).first()
        if review:
            complaint = db.query(ComplaintDB).filter(ComplaintDB.id == review.complaint_id).first()

    if not complaint:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Complaint or review record '{target_id}' not found.",
        )

    if not review:
        review = db.query(ComplaintAIReviewDB).filter(ComplaintAIReviewDB.complaint_id == complaint.id).first()

    if not review:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"No review record exists for complaint '{complaint.id}'. Save annotations first.",
        )

    meta = {}
    if review.audit_metadata:
        try:
            parsed = json.loads(review.audit_metadata) if isinstance(review.audit_metadata, str) else review.audit_metadata
            if isinstance(parsed, dict):
                meta = parsed
        except Exception:
            meta = {}

    human_annotations = meta.get("human_annotations") or []
    if not human_annotations:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Cannot verify empty annotations. Save at least one bounding box first.",
        )

    action = payload.action.strip().upper()
    reviewer_id = getattr(current_user, "id", None) or str(current_user)
    reviewer_role = getattr(current_user, "role", "reviewer")
    now_iso = datetime.utcnow().isoformat()

    if action == "REJECT":
        if not payload.rejection_reason or not payload.rejection_reason.strip():
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="A valid rejection reason is mandatory when rejecting annotations.",
            )
        new_status = "REJECTED"
        ver_record = {
            "status": "REJECTED",
            "verified_by": reviewer_id,
            "verifier_role": reviewer_role,
            "verified_at": now_iso,
            "rejection_reason": payload.rejection_reason.strip(),
            "notes": payload.notes,
        }
        for box in human_annotations:
            box["status"] = "REJECTED"

    elif action == "APPROVE":
        new_status = "VERIFIED"
        ver_record = {
            "status": "VERIFIED",
            "verified_by": reviewer_id,
            "verifier_role": reviewer_role,
            "verified_at": now_iso,
            "rejection_reason": None,
            "notes": payload.notes,
        }
        for box in human_annotations:
            box["status"] = "VERIFIED"

    else:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=f"Invalid verification action '{payload.action}'. Expected 'APPROVE' or 'REJECT'.",
        )

    meta["annotation_status"] = new_status
    meta["verification"] = ver_record
    meta["human_annotations"] = human_annotations

    ver_history = meta.get("verification_history", [])
    if not isinstance(ver_history, list):
        ver_history = []
    ver_history.append(ver_record)
    meta["verification_history"] = ver_history

    review.audit_metadata = json.dumps(meta)
    eligibility = check_annotation_dataset_eligibility(review, complaint, db)
    meta["dataset_eligibility"] = eligibility
    if action == "APPROVE" and eligibility.get("is_eligible"):
        meta["annotation_status"] = "EXPORT_ELIGIBLE"
        for box in human_annotations:
            box["status"] = "EXPORT_ELIGIBLE"

    review.audit_metadata = json.dumps(meta)
    db.commit()
    db.refresh(review)

    summary = _compute_ml_data_summary(review, complaint, db)

    return {
        "status": "success",
        "action": action,
        "complaint_id": complaint.id,
        "review_id": review.id,
        "annotation_status": meta["annotation_status"],
        "verification": ver_record,
        "dataset_eligibility": eligibility,
        "ml_data_summary": summary,
        "annotations": human_annotations,
    }


@review_router.get("/annotations/pending")
def get_pending_verification_annotations(
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    """
    Returns complaints that have human annotations awaiting supervisor/admin verification.
    Filters on annotation_status in ('PENDING_VERIFICATION', 'SAVED') with count > 0.
    """
    from main import ComplaintDB, ComplaintAIReviewDB

    reviews = db.query(ComplaintAIReviewDB).all()
    complaints = db.query(ComplaintDB).all()
    complaints_by_id = {c.id: c for c in complaints}

    pending_items = []
    for r in reviews:
        if not r.audit_metadata:
            continue
        try:
            meta = json.loads(r.audit_metadata) if isinstance(r.audit_metadata, str) else r.audit_metadata
            if not isinstance(meta, dict):
                continue
        except Exception:
            continue

        human_ann = meta.get("human_annotations") or []
        if not human_ann:
            continue

        ann_status = meta.get("annotation_status") or "PENDING_VERIFICATION"
        if ann_status not in ("PENDING_VERIFICATION", "SAVED"):
            continue

        c = complaints_by_id.get(r.complaint_id)
        if not c:
            continue

        image_url = _build_image_url(c.image_storage_path, c.id)
        summary = _compute_ml_data_summary(r, c, db)

        pending_items.append({
            "complaint_id": c.id,
            "review_id": r.id,
            "category": c.category,
            "complaint_status": c.status,
            "annotation_status": ann_status,
            "annotation_count": len(human_ann),
            "annotations": human_ann,
            "predicted_boxes": meta.get("predicted_boxes", []),
            "last_annotated_at": meta.get("last_annotated_at"),
            "last_annotated_by": meta.get("last_annotated_by"),
            "image_url": image_url,
            "ml_data_summary": summary,
        })

    return {
        "status": "success",
        "total_pending": len(pending_items),
        "pending_annotations": pending_items,
    }


@review_router.get("/ml-readiness")
def get_ml_readiness(
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    """Authoritative ML dataset readiness audit across all 3 supervised models."""
    from ai.dataset_pipeline import audit_all_ml_targets
    return audit_all_ml_targets(db)


@review_router.get("/officer/summary")
def get_officer_summary(
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    """
    Authoritative summary metrics for the CivicFix Municipal Command Center.
    Aggregates real complaint states, attention flags, and genuine ML dataset readiness.
    """
    from main import ComplaintDB, ComplaintAIReviewDB
    from ai.dataset_pipeline import audit_all_ml_targets

    complaints = db.query(ComplaintDB).all()
    total_complaints = len(complaints)
    in_progress = sum(1 for c in complaints if c.status == "In Progress")
    resolved = sum(1 for c in complaints if c.status == "Resolved")

    reviews = db.query(ComplaintAIReviewDB).all()
    review_by_complaint = {r.complaint_id: r for r in reviews}

    pending_review = sum(
        1 for c in complaints
        if c.status in ("Submitted", "Pending") or (review_by_complaint.get(c.id) and review_by_complaint[c.id].status != "RESOLVED")
    )

    needs_human_review = sum(
        1 for r in reviews
        if r.human_review_required is True
        or (r.status != "RESOLVED" and getattr(r, "reason", "") in ("LOW_CONFIDENCE", "CATEGORY_MISMATCH", "UNIFIED_UNCERTAIN", "MOBILE_VERIFICATION"))
    )

    high_priority = sum(
        1 for c in complaints
        if (review_by_complaint.get(c.id) and getattr(review_by_complaint[c.id], "final_priority", None) == "High")
        or c.severity == "High"
    )

    high_severity = sum(
        1 for c in complaints
        if (review_by_complaint.get(c.id) and getattr(review_by_complaint[c.id], "final_severity", None) == "High")
        or c.severity == "High"
    )

    ai_validation_issues = sum(
        1 for r in reviews
        if r.ai_reasoning_decision in ("REJECTED", "MISMATCH", "FLAGGED", "UNCERTAIN")
        or "MISMATCH" in (r.reason or "")
    )

    ml_audit = audit_all_ml_targets(db)
    sev_target = ml_audit["targets"]["severity"]
    prio_target = ml_audit["targets"]["priority"]
    review_target = ml_audit["targets"]["human_review_required"]

    algorithms = [
        {
            "id": "candidate1_yolo",
            "name": "Candidate1 YOLOv8n",
            "role": "Detection and civic category validation",
            "target": "Detection and civic category validation",
            "output": "Defect Bounding Boxes, Canonical Category",
            "status": "ACTIVE / PRODUCTION",
            "is_active": True,
            "readiness_text": "Production Active (100% Invariant MD5)",
            "progress_percent": 100.0,
        },
        {
            "id": "random_forest",
            "name": "Random Forest",
            "role": "Final Severity (Low / Medium / High)",
            "target": "Final Severity",
            "output": "Severity: Low / Medium / High",
            "status": "TRAINED" if sev_target["trainable"] else "TRAINING GATED",
            "is_active": sev_target["trainable"],
            "readiness_text": f"{sev_target['total_verified']} / {sev_target['gate_threshold']} verified labels",
            "progress_percent": round(min(100.0, (sev_target["total_verified"] / sev_target["gate_threshold"]) * 100.0), 1),
            "verified_count": sev_target["total_verified"],
            "required_count": sev_target["gate_threshold"],
        },
        {
            "id": "xgboost",
            "name": "XGBoost",
            "role": "Municipal Priority (Low / Medium / High, Risk score 0–100)",
            "target": "Municipal Priority & Continuous Risk (0–100)",
            "output": "Priority: Low / Medium / High | Risk: 0–100",
            "status": "TRAINED" if prio_target["trainable"] else "TRAINING GATED",
            "is_active": prio_target["trainable"],
            "readiness_text": f"{prio_target['total_verified']} / {prio_target['gate_threshold']} verified labels",
            "progress_percent": round(min(100.0, (prio_target["total_verified"] / prio_target["gate_threshold"]) * 100.0), 1),
            "verified_count": prio_target["total_verified"],
            "required_count": prio_target["gate_threshold"],
        },
        {
            "id": "logistic_regression",
            "name": "Logistic Regression",
            "role": "Human Review Required (Yes / No, calibrated probability)",
            "target": "Human Review Required",
            "output": "Human Review: Yes / No (Calibrated Prob)",
            "status": "TRAINED" if review_target["trainable"] else "TRAINING GATED",
            "is_active": review_target["trainable"],
            "readiness_text": f"{review_target['total_verified']} / {review_target['gate_threshold']} verified labels",
            "progress_percent": round(min(100.0, (review_target["total_verified"] / review_target["gate_threshold"]) * 100.0), 1),
            "verified_count": review_target["total_verified"],
            "required_count": review_target["gate_threshold"],
        },
    ]

    return {
        "overview": {
            "total_complaints": total_complaints,
            "pending_review": pending_review,
            "in_progress": in_progress,
            "resolved": resolved,
        },
        "attention": {
            "needs_human_review": needs_human_review,
            "high_priority": high_priority,
            "high_severity": high_severity,
            "ai_validation_issues": ai_validation_issues,
        },
        "dataset_readiness": {
            "severity_labels": sev_target["total_verified"],
            "severity_gate": sev_target["gate_threshold"],
            "priority_labels": prio_target["total_verified"],
            "priority_gate": prio_target["gate_threshold"],
            "human_review_labels": review_target["total_verified"],
            "human_review_gate": review_target["gate_threshold"],
            "training_readiness_status": (
                "READY FOR RETRAINING"
                if (sev_target["trainable"] and prio_target["trainable"] and review_target["trainable"])
                else "COLLECTING VERIFIED LABELS"
            ),
        },
        "algorithms": algorithms,
    }


@review_router.get("/officer/complaints")
def list_officer_complaints(
    search: Optional[str] = Query(None, description="Search by ID, category, description, location"),
    filter: Optional[str] = Query("all", description="Filter key"),
    category: Optional[str] = Query(None, description="Category filter"),
    queue_type: Optional[str] = Query("all", description="'all' or 'ml_review'"),
    limit: int = Query(50, ge=1, le=100),
    offset: int = Query(0, ge=0),
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    """
    Enriched complaints queue for municipal officers with full search, filtering,
    and priority ordering for the ML Review Queue.
    """
    from main import ComplaintDB, ComplaintAIReviewDB, DepartmentDB, OfficerDB

    complaints = db.query(ComplaintDB).all()
    reviews = db.query(ComplaintAIReviewDB).all()
    departments = {d.id: d.name for d in db.query(DepartmentDB).all()}
    officers = {o.id: o.name for o in db.query(OfficerDB).all()}
    review_by_complaint = {r.complaint_id: r for r in reviews}

    enriched = []
    for c in complaints:
        r = review_by_complaint.get(c.id)

        citizen_desc = None
        if r and r.audit_metadata:
            try:
                meta = json.loads(r.audit_metadata) if isinstance(r.audit_metadata, str) else r.audit_metadata
                if isinstance(meta, dict):
                    citizen_desc = meta.get("user_description")
            except Exception:
                pass

        is_labeled = (r.status == "RESOLVED" and r.final_severity is not None) if r else False
        effective_priority = getattr(r, "final_priority", None) if r else None
        effective_human_review = getattr(r, "human_review_required", None) if r else None
        ai_decision = r.ai_reasoning_decision if r else "VALIDATED"
        ai_confidence = _candidate1_confidence(r)

        image_url = _build_image_url(c.image_storage_path, c.id)

        enriched.append({
            "id": c.id,
            "category": c.category,
            "severity": (r.final_severity if (r and r.final_severity) else c.severity) or "Medium",
            "priority": effective_priority or "Medium",
            "status": c.status,
            "location": c.location,
            "latitude": c.latitude,
            "longitude": c.longitude,
            "road_damage_score": c.road_damage_score or 0,
            "reported_at": c.reported_at.isoformat() if c.reported_at else None,
            "duplicate_of_complaint_id": c.duplicate_of_complaint_id,
            "corroboration_count": c.corroboration_count or 0,
            "image_storage_path": c.image_storage_path,
            "image_url": image_url,
            "citizen_description": citizen_desc,
            "ai_validation_status": ai_decision,
            "ai_confidence": ai_confidence,
            "ai_reason": r.reason if r else "Candidate1 YOLO verification",
            "human_review_required": effective_human_review,
            "is_labeled": is_labeled,
            "review_id": r.id if r else None,
            "review_status": r.status if r else "UNREVIEWED",
            "review_notes": r.notes if r else None,
            "assigned_department_id": c.assigned_department_id,
            "assigned_department_name": departments.get(c.assigned_department_id) if c.assigned_department_id else None,
            "assigned_officer_id": c.assigned_officer_id,
            "assigned_officer_name": officers.get(c.assigned_officer_id) if c.assigned_officer_id else None,
            "_created_dt": c.reported_at or datetime.min,
        })

    # 1. Apply Search
    if search and search.strip():
        q = search.strip().lower()
        enriched = [
            c for c in enriched
            if q in c["id"].lower()
            or q in c["category"].lower()
            or q in c["location"].lower()
            or (c["citizen_description"] and q in c["citizen_description"].lower())
        ]

    # 2. Apply Category filter
    if category and category.lower() != "all":
        enriched = [c for c in enriched if c["category"].lower() == category.lower()]

    # 3. Apply Filter
    flt = (filter or "all").lower().replace(" ", "_")
    if flt in ("pending_review", "pending", "pending_municipal_review"):
        enriched = [c for c in enriched if c["status"] in ("Submitted", "Pending") or not c["is_labeled"]]
    elif flt == "in_progress":
        enriched = [c for c in enriched if c["status"].lower() == "in progress"]
    elif flt == "resolved":
        enriched = [c for c in enriched if c["status"].lower() == "resolved"]
    elif flt == "high_priority":
        enriched = [c for c in enriched if c["priority"].lower() == "high"]
    elif flt == "high_severity":
        enriched = [c for c in enriched if c["severity"].lower() == "high"]
    elif flt == "human_review_required":
        enriched = [c for c in enriched if c["human_review_required"] is True or not c["is_labeled"]]
    elif flt in ("ai_validated", "verified"):
        enriched = [c for c in enriched if c["ai_validation_status"] in ("VALIDATED", "VALID")]

    # 4. Sorting
    if queue_type == "ml_review":
        def ml_sort_key(item):
            unreviewed_rank = 0 if not item["is_labeled"] else 1
            hr_rank = 0 if item["human_review_required"] is True else 1
            prio_rank = 0 if item["priority"].lower() == "high" else (1 if item["priority"].lower() == "medium" else 2)
            sev_rank = 0 if item["severity"].lower() == "high" else (1 if item["severity"].lower() == "medium" else 2)
            time_val = item["_created_dt"].timestamp()
            return (unreviewed_rank, hr_rank, prio_rank, sev_rank, time_val)

        enriched.sort(key=ml_sort_key)
    else:
        enriched.sort(key=lambda c: c["_created_dt"], reverse=True)

    total = len(enriched)
    paginated = enriched[offset:offset + limit]

    for item in paginated:
        item.pop("_created_dt", None)

    return {
        "total": total,
        "limit": limit,
        "offset": offset,
        "complaints": paginated,
    }


@review_router.get("/{review_id}")
def get_review(
    review_id: str,
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    from main import ComplaintAIReviewDB, ComplaintDB
    if review_id in {"mobile-label"}:
        raise HTTPException(
            status_code=status.HTTP_405_METHOD_NOT_ALLOWED,
            detail="Method Not Allowed: /reviews/mobile-label requires POST",
            headers={"Allow": "POST"},
        )
    r = db.query(ComplaintAIReviewDB).filter(ComplaintAIReviewDB.id == review_id).first()
    if not r:
        raise HTTPException(status_code=404, detail=f"Review ticket '{review_id}' not found")
    complaint = db.query(ComplaintDB).filter(ComplaintDB.id == r.complaint_id).first()
    return _serialize_review(r, complaint=complaint)


@review_router.post("/{review_id}/claim")
def claim_review_endpoint(
    review_id: str,
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    from ai.review_service import claim_review
    from main import ComplaintDB
    try:
        updated = claim_review(db, review_id, current_user)
        complaint = db.query(ComplaintDB).filter(ComplaintDB.id == updated.complaint_id).first()
        return _serialize_review(updated, complaint=complaint)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc))


@review_router.post("/{review_id}/resolve")
def resolve_review_endpoint(
    review_id: str,
    payload: ReviewResolutionRequest,
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    from ai.review_service import resolve_review
    from main import ComplaintDB
    try:
        updated = resolve_review(
            db=db,
            review_id=review_id,
            reviewer_user=current_user,
            is_valid=payload.is_valid,
            final_category=payload.final_category,
            final_severity=payload.final_severity,
            road_damage_score=payload.road_damage_score,
            human_confidence=payload.human_confidence,
            notes=payload.notes,
            reason=payload.reason,
            outcome=payload.outcome,
            final_decision=payload.final_decision,
            final_priority=payload.final_priority,
            human_review_required=payload.human_review_required,
        )
        complaint = db.query(ComplaintDB).filter(ComplaintDB.id == updated.complaint_id).first()
        return _serialize_review(updated, complaint=complaint)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc))


@review_router.post("/{review_id}/escalate")
def escalate_review_endpoint(
    review_id: str,
    payload: ReviewEscalationRequest,
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    from ai.review_service import escalate_review
    from main import ComplaintDB
    try:
        updated = escalate_review(
            db=db,
            review_id=review_id,
            reviewer_user=current_user,
            reason=payload.reason,
            notes=payload.notes,
        )
        complaint = db.query(ComplaintDB).filter(ComplaintDB.id == updated.complaint_id).first()
        return _serialize_review(updated, complaint=complaint)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc))


@review_router.post("/{review_id}/adjudicate")
def adjudicate_review_endpoint(
    review_id: str,
    payload: ReviewAdjudicationRequest,
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    from ai.review_service import adjudicate_review
    from main import ComplaintDB
    if getattr(current_user, "role", None) != "admin":
        raise HTTPException(status_code=403, detail="Only an administrator can perform multi-annotator adjudication.")
    try:
        updated = adjudicate_review(
            db=db,
            review_id=review_id,
            admin_user=current_user,
            final_category=payload.final_category,
            final_severity=payload.final_severity,
            notes=payload.notes,
        )
        if payload.final_priority:
            updated.final_priority = payload.final_priority
            db.commit()
            db.refresh(updated)
        complaint = db.query(ComplaintDB).filter(ComplaintDB.id == updated.complaint_id).first()
        return _serialize_review(updated, complaint=complaint)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc))


@review_router.get("/export/ml-dataset")
def export_ml_dataset(
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    """
    Exports verified human labels and pre-computed inference feature snapshots
    for offline training of Random Forest, XGBoost, and Logistic Regression.
    """
    import json
    from main import ComplaintAIReviewDB
    from ai.dataset_pipeline import is_genuine_training_review

    reviews = (
        db.query(ComplaintAIReviewDB)
        .filter(
            ComplaintAIReviewDB.status == "RESOLVED",
            ComplaintAIReviewDB.final_decision == "VALID",
        )
        .all()
    )

    records = []
    for r in reviews:
        if not is_genuine_training_review(r, db):
            continue
        feats = json.loads(r.ai_feature_snapshot) if r.ai_feature_snapshot else {}
        records.append({
            "complaint_id": r.complaint_id,
            "review_id": r.id,
            "final_category": r.final_category,
            "final_severity": r.final_severity,
            "final_priority": r.final_priority,
            "human_review_required": r.human_review_required,
            "features": feats,
            "reviewed_at": r.reviewed_at.isoformat() if r.reviewed_at else None,
            "reviewer_id": r.reviewer_id,
        })

    return {
        "status": "success",
        "total_verified_records": len(records),
        "records": records,
    }


