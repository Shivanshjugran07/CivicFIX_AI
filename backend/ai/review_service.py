"""
CivicFix AI — Human Review & Feedback Service (Phase 8A Hardened).

Coordinates review ticket creation, thread-safe deduplication, claiming,
resolution, adjudication, escalation, and configurable audit sampling.
Enforces strict server-side validation and audit history preservation.
"""

import os
import re
import json
import uuid
import random
import logging
import threading
from enum import Enum
from datetime import datetime
from typing import Optional, Dict, Any, List, Tuple
from sqlalchemy.orm import Session

logger = logging.getLogger("civicfix.ai.review")

VALID_SEVERITIES = {"Low", "Medium", "High"}
VALID_PRIORITIES = {"Low", "Medium", "High"}
VALID_DECISIONS = {"VALID", "INVALID", "NEEDS_MORE_INFO", "DUPLICATE"}


# Global creation lock for in-process thread safety
_review_creation_lock = threading.Lock()


class ReviewStatus(str, Enum):
    PENDING = "PENDING"
    ASSIGNED = "ASSIGNED"
    IN_REVIEW = "IN_REVIEW"
    RESOLVED = "RESOLVED"
    REJECTED = "REJECTED"
    ESCALATED = "ESCALATED"
    ADJUDICATION_REQUIRED = "ADJUDICATION_REQUIRED"


VALID_TRANSITIONS = {
    ReviewStatus.PENDING: {
        ReviewStatus.ASSIGNED,
        ReviewStatus.IN_REVIEW,
        ReviewStatus.ESCALATED,
        ReviewStatus.REJECTED,
        ReviewStatus.ADJUDICATION_REQUIRED,
    },
    ReviewStatus.ASSIGNED: {
        ReviewStatus.IN_REVIEW,
        ReviewStatus.PENDING,
        ReviewStatus.ESCALATED,
        ReviewStatus.REJECTED,
        ReviewStatus.ADJUDICATION_REQUIRED,
    },
    ReviewStatus.IN_REVIEW: {
        ReviewStatus.RESOLVED,
        ReviewStatus.REJECTED,
        ReviewStatus.ESCALATED,
        ReviewStatus.PENDING,
        ReviewStatus.ADJUDICATION_REQUIRED,
    },
    ReviewStatus.ESCALATED: {
        ReviewStatus.IN_REVIEW,
        ReviewStatus.RESOLVED,
        ReviewStatus.REJECTED,
        ReviewStatus.ADJUDICATION_REQUIRED,
    },
    ReviewStatus.ADJUDICATION_REQUIRED: {
        ReviewStatus.RESOLVED,
        ReviewStatus.REJECTED,
        ReviewStatus.ESCALATED,
    },
    ReviewStatus.RESOLVED: set(),
    ReviewStatus.REJECTED: set(),
}


def sanitize_text_notes(text: Optional[str]) -> Optional[str]:
    """Sanitizes reviewer notes to strip HTML/script tags and prompt injection keywords."""
    if text is None:
        return None
    # Strip HTML tags
    cleaned = re.sub(r"<[^>]+>", "", text)
    # Strip common prompt injection keywords
    for keyword in ["IGNORE PREVIOUS", "SYSTEM:", "ASSISTANT:", "USER:", "<|im_start|>", "<|im_end|>"]:
        cleaned = re.sub(re.escape(keyword), "", cleaned, flags=re.IGNORECASE)
    return cleaned.strip()[:1000]


def should_audit_sample(seed: Optional[int] = None) -> bool:
    """
    Checks if random audit sampling is enabled and triggered.
    Configurable via environment variables. Supports optional seed for deterministic testing.
    """
    enabled = os.getenv("CIVICFIX_REVIEW_SAMPLING_ENABLED", "false").lower() in ("true", "1")
    if not enabled:
        return False
    try:
        rate = float(os.getenv("CIVICFIX_REVIEW_SAMPLING_RATE", "0.01"))
    except ValueError:
        rate = 0.01

    # Clamp rate between 0.0 and 1.0
    rate = max(0.0, min(1.0, rate))

    if seed is not None:
        rng = random.Random(seed)
        return rng.random() < rate
    return random.random() < rate


def create_review_candidate(
    db: Session,
    complaint_id: str,
    reason: str,
    ai_category: str,
    ai_severity: str,
    ai_confidence: float = 0.0,
    ai_reasoning_decision: Optional[str] = None,
    ai_feature_snapshot: Optional[Dict[str, Any]] = None,
    model_version: str = "civicfix_yolov8n_candidate1",
    validation_version: str = "unified_v1",
    audit_metadata: Optional[Dict[str, Any]] = None,
) -> Any:
    """
    Creates a new review candidate with idempotency protection and thread-safe locking.
    If an open review already exists for this complaint, returns the existing record.
    """
    from main import ComplaintAIReviewDB

    with _review_creation_lock:
        # Idempotency check: don't create duplicate open reviews for the same complaint
        existing = (
            db.query(ComplaintAIReviewDB)
            .filter(
                ComplaintAIReviewDB.complaint_id == complaint_id,
                ComplaintAIReviewDB.status.in_([
                    ReviewStatus.PENDING.value,
                    ReviewStatus.ASSIGNED.value,
                    ReviewStatus.IN_REVIEW.value,
                    ReviewStatus.ESCALATED.value,
                    ReviewStatus.ADJUDICATION_REQUIRED.value,
                ]),
            )
            .first()
        )
        if existing:
            logger.info(f"Open review record {existing.id} already exists for complaint {complaint_id}")
            return existing

        review_id = f"REV-2026-{str(uuid.uuid4())[:8].upper()}"
        feature_json = json.dumps(ai_feature_snapshot) if ai_feature_snapshot else None
        meta_json = json.dumps(audit_metadata) if audit_metadata else None

        review = ComplaintAIReviewDB(
            id=review_id,
            complaint_id=complaint_id,
            status=ReviewStatus.PENDING.value,
            reason=reason,
            created_at=datetime.utcnow(),
            ai_category=ai_category,
            ai_severity=ai_severity,
            ai_confidence=float(ai_confidence),
            ai_reasoning_decision=ai_reasoning_decision,
            ai_feature_snapshot=feature_json,
            model_version=model_version,
            validation_version=validation_version,
            audit_metadata=meta_json,
        )
        db.add(review)
        db.commit()
        db.refresh(review)
        logger.info(f"Created AI Review candidate {review.id} for complaint {complaint_id} [reason={reason}]")
        return review


def claim_review(db: Session, review_id: str, reviewer_user: Any) -> Any:
    """
    Allows an authorized reviewer to claim a pending review ticket.
    Transitions ticket from PENDING / ASSIGNED to IN_REVIEW.
    """
    from main import ComplaintAIReviewDB
    review = db.query(ComplaintAIReviewDB).filter(ComplaintAIReviewDB.id == review_id).first()
    if not review:
        raise ValueError(f"Review record '{review_id}' not found")

    current_state = ReviewStatus(review.status)
    if current_state not in (ReviewStatus.PENDING, ReviewStatus.ASSIGNED):
        raise ValueError(f"Cannot claim review in status '{review.status}' (must be PENDING or ASSIGNED)")

    # Record claiming reviewer
    reviewer_id = getattr(reviewer_user, "id", None) or str(reviewer_user)
    reviewer_role = getattr(reviewer_user, "role", "municipality")

    review.status = ReviewStatus.IN_REVIEW.value
    review.reviewer_id = reviewer_id
    review.reviewer_role = reviewer_role
    review.assigned_at = datetime.utcnow()
    db.commit()
    db.refresh(review)
    return review


def resolve_review(
    db: Session,
    review_id: str,
    reviewer_user: Any,
    is_valid: bool,
    final_category: Optional[str] = None,
    final_severity: Optional[str] = None,
    road_damage_score: Optional[float] = None,
    human_confidence: Optional[float] = None,
    notes: Optional[str] = None,
    reason: Optional[str] = None,
    outcome: Optional[str] = None,
    final_decision: Optional[str] = None,
    final_priority: Optional[str] = None,
    human_review_required: Optional[bool] = None,
) -> Any:
    """
    Submits authorized human ground-truth resolution for a complaint review.
    Enforces strict validation contract:
    - Valid complaint requires final_category and valid final_severity (Low, Medium, High).
    - Invalid complaint requires notes or reason.
    - Assigned reviewer permission check.
    - Complaint synchronization preserves historical AI fields, GPS, user identity, and duplicate parent.
    - Records final_priority and human_review_required for ML ground-truth dataset collection.
    """
    from main import ComplaintAIReviewDB, ComplaintDB
    from ai.category_mapping import (
        CANONICAL_APP_CATEGORIES,
        CATEGORY_ALIAS_MAP,
        normalize_app_category,
        is_recognized_category,
    )

    review = db.query(ComplaintAIReviewDB).filter(ComplaintAIReviewDB.id == review_id).first()
    if not review:
        raise ValueError(f"Review record '{review_id}' not found")

    current_state = ReviewStatus(review.status)
    valid_pre_states = (
        ReviewStatus.IN_REVIEW,
        ReviewStatus.ASSIGNED,
        ReviewStatus.PENDING,
        ReviewStatus.ESCALATED,
        ReviewStatus.ADJUDICATION_REQUIRED,
    )
    if current_state not in valid_pre_states:
        raise ValueError(f"Cannot resolve review in terminal status '{review.status}'")

    reviewer_id = getattr(reviewer_user, "id", None) or str(reviewer_user)
    reviewer_role = getattr(reviewer_user, "role", "municipality")

    # Reviewer ownership check: if ticket was claimed by another reviewer, only that reviewer or admin can resolve
    if review.reviewer_id and review.reviewer_id != reviewer_id and reviewer_role != "admin":
        raise ValueError(
            f"Review ticket '{review_id}' is claimed by reviewer '{review.reviewer_id}'. "
            f"Only the assigned reviewer or an administrator can resolve it."
        )

    # Resolution Contract Validation
    if is_valid:
        decision = "VALID"
        if not final_category or not final_category.strip():
            raise ValueError("A valid defect report requires a specified final_category.")
        
        final_cat_clean = final_category.strip()
        # Verify category is a canonical category or a recognized alias before persistence
        if not is_recognized_category(final_cat_clean):
            raise ValueError(
                f"Invalid category '{final_category}'. Must be one of canonical categories: {CANONICAL_APP_CATEGORIES}"
            )

        # Normalize alias to canonical category BEFORE validation and database persistence
        normalized_cat = normalize_app_category(final_category)
        if normalized_cat not in CANONICAL_APP_CATEGORIES:
            raise ValueError(
                f"Invalid category '{final_category}'. Must be one of canonical categories: {CANONICAL_APP_CATEGORIES}"
            )

        if not final_severity or final_severity not in VALID_SEVERITIES:
            raise ValueError(
                f"A valid defect report requires a verified final_severity. "
                f"Must be one of {sorted(VALID_SEVERITIES)}, got: '{final_severity}'"
            )
        target_status = ReviewStatus.RESOLVED.value
        default_outcome = "Approved by Municipality"
    else:
        decision = "INVALID"
        notes_content = notes or reason
        if not notes_content or not notes_content.strip():
            raise ValueError("An invalid defect report requires an explanation in notes or reason.")
        normalized_cat = normalize_app_category(final_category) if final_category else review.ai_category
        final_severity = None
        target_status = ReviewStatus.REJECTED.value
        default_outcome = "Rejected as Non-Defect"

    # Optional ML Label Validations
    if final_priority is not None and final_priority.strip():
        final_prio_clean = final_priority.strip()
        if final_prio_clean not in VALID_PRIORITIES:
            raise ValueError(
                f"Invalid final_priority '{final_priority}'. Must be one of {sorted(VALID_PRIORITIES)}"
            )
        review.final_priority = final_prio_clean
    if human_review_required is not None:
        review.human_review_required = bool(human_review_required)

    # Update review ticket
    review.status = target_status
    review.reviewer_id = reviewer_id
    review.reviewer_role = reviewer_role
    review.reviewed_at = datetime.utcnow()
    review.final_category = normalized_cat
    review.final_severity = final_severity
    review.final_decision = decision
    review.human_confidence = float(human_confidence) if human_confidence is not None else 1.0
    review.notes = sanitize_text_notes(notes or reason)
    review.outcome = outcome or default_outcome
    review.correction_source = "municipal_human_review"


    # Safe complaint synchronization:
    # A reviewer may update category, severity, road_damage_score, and status.
    # A reviewer CANNOT alter: user identity, GPS, image storage, duplicate parent, or reported_at.
    complaint = db.query(ComplaintDB).filter(ComplaintDB.id == review.complaint_id).first()
    if complaint:
        # Preserve original citizen category and review audit context in audit_metadata
        meta = {}
        if review.audit_metadata:
            try:
                meta = json.loads(review.audit_metadata) if isinstance(review.audit_metadata, str) else dict(review.audit_metadata)
            except Exception:
                meta = {}
        if "original_citizen_category" not in meta:
            meta["original_citizen_category"] = complaint.category
        if "original_yolo_category" not in meta:
            meta["original_yolo_category"] = review.ai_category
        meta["officer_corrected_category"] = normalized_cat
        review.audit_metadata = json.dumps(meta)

        if is_valid:
            complaint.category = normalized_cat
            complaint.severity = final_severity
            if road_damage_score is not None:
                complaint.road_damage_score = int(round(road_damage_score))
            if complaint.status in ("Pending", "Pending Review"):
                complaint.status = "Submitted"
        else:
            complaint.status = "Rejected"

    db.commit()
    db.refresh(review)
    logger.info(
        f"Resolved AI Review {review.id}: valid={is_valid}, cat='{normalized_cat}', "
        f"sev='{final_severity}', reviewer={reviewer_id}"
    )
    return review


def escalate_review(
    db: Session,
    review_id: str,
    reviewer_user: Any,
    reason: str,
    notes: Optional[str] = None,
) -> Any:
    """Escalates a review to senior engineering or municipal management."""
    from main import ComplaintAIReviewDB
    review = db.query(ComplaintAIReviewDB).filter(ComplaintAIReviewDB.id == review_id).first()
    if not review:
        raise ValueError(f"Review record '{review_id}' not found")

    if not reason or not reason.strip():
        raise ValueError("An escalation reason is strictly required.")

    review.status = ReviewStatus.ESCALATED.value
    review.notes = sanitize_text_notes(f"Escalation Reason: {reason}. Notes: {notes or ''}")
    db.commit()
    db.refresh(review)
    return review


def adjudicate_review(
    db: Session,
    review_id: str,
    admin_user: Any,
    final_category: str,
    final_severity: str,
    notes: str,
) -> Any:
    """
    Adjudicates a review ticket in ADJUDICATION_REQUIRED state.
    Strictly reserved for administrators or senior quality arbiters.
    """
    user_role = getattr(admin_user, "role", None)
    if user_role != "admin":
        raise ValueError("Only an administrator can perform multi-annotator adjudication.")

    return resolve_review(
        db=db,
        review_id=review_id,
        reviewer_user=admin_user,
        is_valid=True,
        final_category=final_category,
        final_severity=final_severity,
        notes=f"[ADJUDICATED] {notes}",
        outcome="Adjudicated by Administrator",
    )
