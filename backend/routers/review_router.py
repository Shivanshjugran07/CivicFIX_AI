"""
CivicFix AI — Human Review & Feedback Router (Phase 8A Hardened).

Provides authenticated endpoints for municipal staff, quality assurance reviewers,
and administrators to triage, claim, inspect, resolve, escalate, and adjudicate
AI review tickets with strict server-side RBAC and contract validation.
"""

from typing import Optional, List, Dict, Any
from pydantic import BaseModel, Field
from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session
import main

review_router = APIRouter(prefix="/reviews", tags=["AI Reviews"])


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


@review_router.get("/{review_id}")
def get_review(
    review_id: str,
    current_user: Any = Depends(require_reviewer_user),
    db: Session = Depends(main.get_db),
):
    from main import ComplaintAIReviewDB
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

