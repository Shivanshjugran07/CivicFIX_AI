"""
CivicFix AI — Human Review & Feedback Router (Phase 8A Hardened).

Provides authenticated endpoints for municipal staff, quality assurance reviewers,
and administrators to triage, claim, inspect, resolve, escalate, and adjudicate
AI review tickets with strict server-side RBAC and contract validation.
"""

import json
from datetime import datetime
from typing import Optional, List, Dict, Any
from pydantic import BaseModel, Field
from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session
review_router = APIRouter(prefix="/reviews", tags=["AI Reviews"])
import main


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


def _serialize_review(r: Any) -> Dict[str, Any]:
    citizen_desc = None
    if getattr(r, "audit_metadata", None):
        try:
            meta = json.loads(r.audit_metadata) if isinstance(r.audit_metadata, str) else r.audit_metadata
            if isinstance(meta, dict):
                citizen_desc = meta.get("user_description")
        except Exception:
            pass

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
        "ai_confidence": r.ai_confidence,
        "human_confidence": r.human_confidence,
        "ai_reasoning_decision": r.ai_reasoning_decision,
        "final_decision": r.final_decision,
        "model_version": r.model_version,
        "notes": r.notes,
        "outcome": r.outcome,
        "citizen_description": citizen_desc,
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
    from main import ComplaintAIReviewDB
    query = db.query(ComplaintAIReviewDB)
    if status:
        query = query.filter(ComplaintAIReviewDB.status == status)
    if category:
        query = query.filter(ComplaintAIReviewDB.ai_category == category)
    total = query.count()
    # Deterministic sorting on created_at DESC, id DESC
    items = query.order_by(ComplaintAIReviewDB.created_at.desc(), ComplaintAIReviewDB.id.desc()).offset(offset).limit(limit).all()
    return {
        "total": total,
        "limit": limit,
        "offset": offset,
        "reviews": [_serialize_review(r) for r in items],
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
            ai_confidence=0.85,
            ai_reasoning_decision="VALIDATED",
            ai_feature_snapshot=feat_dict,
            audit_metadata={"source": "mobile_app"},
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

    citizen_desc = None
    if review and review.audit_metadata:
        try:
            meta = json.loads(review.audit_metadata) if isinstance(review.audit_metadata, str) else review.audit_metadata
            if isinstance(meta, dict):
                citizen_desc = meta.get("user_description")
        except Exception:
            pass

    is_labeled = (review.status == "RESOLVED" and review.final_severity is not None) if review else False

    return {
        "complaint_id": complaint.id,
        "category": complaint.category,
        "location": complaint.location,
        "latitude": complaint.latitude,
        "longitude": complaint.longitude,
        "reported_at": complaint.reported_at.isoformat() if complaint.reported_at else None,
        "image_storage_path": complaint.image_storage_path,
        "citizen_description": citizen_desc,
        "review_id": review.id if review else None,
        "ai_analysis": {
            "detected_category": review.ai_category if review else complaint.category,
            "ai_confidence": review.ai_confidence if review else 0.85,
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
    }


@review_router.get("/{review_id}")
def get_review(
    review_id: str,
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    from main import ComplaintAIReviewDB
    if review_id in {"mobile-label"}:
        raise HTTPException(
            status_code=status.HTTP_405_METHOD_NOT_ALLOWED,
            detail="Method Not Allowed: /reviews/mobile-label requires POST",
            headers={"Allow": "POST"},
        )
    r = db.query(ComplaintAIReviewDB).filter(ComplaintAIReviewDB.id == review_id).first()
    if not r:
        raise HTTPException(status_code=404, detail=f"Review ticket '{review_id}' not found")
    return _serialize_review(r)


@review_router.post("/{review_id}/claim")
def claim_review_endpoint(
    review_id: str,
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    from ai.review_service import claim_review
    try:
        updated = claim_review(db, review_id, current_user)
        return _serialize_review(updated)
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
        return _serialize_review(updated)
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
    try:
        updated = escalate_review(
            db=db,
            review_id=review_id,
            reviewer_user=current_user,
            reason=payload.reason,
            notes=payload.notes,
        )
        return _serialize_review(updated)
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
        return _serialize_review(updated)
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


