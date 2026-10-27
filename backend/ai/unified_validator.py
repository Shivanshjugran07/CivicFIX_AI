"""
CivicFix Unified Validation Pipeline (Phase 7F).

Integrates:
- Phase 7C: Candidate 1 YOLOv8n + deterministic category validation.
- Phase 7E: Multimodal language reasoning for "Other Civic Issue" & ambiguous cases.

Enforces:
1. Decision Hierarchy:
   - CASE A: "Other Civic Issue" -> routes directly to language reasoning (LLM = 1 call).
   - CASE B: Concrete category + Strong YOLO match (>= 0.40) -> VALID (LLM = 0 calls).
   - CASE C: Concrete category + Strong YOLO mismatch (>= 0.40) -> CATEGORY_MISMATCH (LLM = 0 calls).
   - CASE D: Concrete category + No qualifying detection (< 0.40) -> routes to language reasoning (LLM <= 1 call).
   - CASE E: Invalid / unparseable image -> INVALID_IMAGE (LLM = 0 calls).
   - CASE F: Internal error -> ERROR (needs_human_review = True).
2. LLM Authority Rule: LLM can never overturn a strong YOLO match or mismatch.
3. Severity Boundary: Phase 7D remains BLOCKED; severity_available = False; no fake ML severity.
4. LLM Call Audit: Strictly audits and returns llm_call_count (0 or 1).
"""

import io
import os
import sys
import time
import logging
from enum import Enum
from typing import Optional, List, Dict, Any

from PIL import Image, ImageOps
from pydantic import BaseModel, Field

# Ensure backend directory is in sys.path
backend_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if backend_dir not in sys.path:
    sys.path.insert(0, backend_dir)

from ai.category_mapping import (
    DEFAULT_VALIDATION_THRESHOLD,
    CANONICAL_APP_CATEGORIES,
    YOLO_CLASS_ID_TO_APP_CATEGORY,
    normalize_app_category,
)
from ai.candidate1_adapter import (
    Candidate1InferenceService,
    MalformedImageError,
    Candidate1DetectionResponse,
)
from ai.validation_service import (
    DetectionDetail,
    ValidationDecisionState,
    validate_civic_image,
)
from ai.language_reasoner import (
    CivicFixLanguageReasoner,
    ReasoningDecisionState,
    CivicReasoningResult,
)
from ai.language_provider import (
    BaseLanguageProvider,
    MockLanguageProvider,
)

logger = logging.getLogger("civicfix.ai.unified_validator")


class UnifiedDecisionState(str, Enum):
    VALID = "VALID"
    CATEGORY_MISMATCH = "CATEGORY_MISMATCH"
    NO_DETECTION = "NO_DETECTION"
    AMBIGUOUS = "AMBIGUOUS"
    OTHER_CIVIC_ISSUE = "OTHER_CIVIC_ISSUE"
    INVALID_IMAGE = "INVALID_IMAGE"
    ERROR = "ERROR"


class UnifiedValidationResult(BaseModel):
    """
    Authoritative, single server-side response from the Unified Validation Pipeline.
    """
    valid: bool
    decision: UnifiedDecisionState
    selected_category: str
    normalized_selected_category: str
    detected_categories: List[str] = []
    best_detection: Optional[DetectionDetail] = None
    all_detections: List[DetectionDetail] = []
    confidence: float = Field(..., ge=0.0, le=1.0)
    reason: str
    reasoning_used: bool = False
    llm_call_count: int = 0
    model: str = "civicfix_yolov8n_candidate1"
    needs_human_review: bool = False
    visual_evidence_observed: bool = False
    textual_evidence_observed: bool = False
    severity: str = "Not analyzed"
    road_damage_score: int = 0
    severity_available: bool = False  # Phase 7D remains blocked awaiting ground truth
    timings: Dict[str, float] = {}


def _calculate_provisional_bounded_severity(
    normalized_category: str,
    confidence: float,
    detections: List[DetectionDetail],
) -> tuple[str, int]:
    """
    Calculates provisional bounded server-side severity and score based on
    validated visual evidence. Replaces arbitrary client claims without
    fabricating uncalibrated ML models (Phase 7D boundary).
    """
    is_road = normalized_category == "Pothole / Road Damage"
    score = int(round(confidence * 100))
    score = max(0, min(100, score)) if is_road else 0

    if not detections or confidence < 0.30:
        return "Low", (max(10, min(35, score)) if is_road else 0)

    if confidence >= 0.75:
        severity = "High"
    elif confidence >= 0.50:
        severity = "Medium"
    else:
        severity = "Low"

    return severity, score


def validate_civic_report(
    image_bytes: Optional[bytes],
    selected_category: str,
    user_text: Optional[str] = None,
    metadata: Optional[Dict[str, Any]] = None,
    confidence_threshold: Optional[float] = None,
    provider: Optional[BaseLanguageProvider] = None,
    user_description: Optional[str] = None,
) -> UnifiedValidationResult:
    """
    Authoritative unified entry point executing the complete CivicFix validation hierarchy.
    """
    t_start = time.perf_counter()
    if user_text is None and user_description is not None:
        user_text = user_description
    threshold = (
        confidence_threshold
        if confidence_threshold is not None
        else DEFAULT_VALIDATION_THRESHOLD
    )
    normalized_selected = normalize_app_category(selected_category)
    has_user_text = bool(user_text and user_text.strip())

    timings: Dict[str, float] = {
        "decode_ms": 0.0,
        "yolo_ms": 0.0,
        "decision_ms": 0.0,
        "reasoning_ms": 0.0,
        "total_ms": 0.0,
    }

    # =========================================================================
    # CASE E: Invalid Image Sanitization
    # =========================================================================
    if not image_bytes or len(image_bytes) == 0:
        t_total_ms = round((time.perf_counter() - t_start) * 1000.0, 2)
        timings["total_ms"] = t_total_ms
        return UnifiedValidationResult(
            valid=False,
            decision=UnifiedDecisionState.INVALID_IMAGE,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=0.0,
            reason="Uploaded image file is empty (0 bytes).",
            reasoning_used=False,
            llm_call_count=0,
            model="none",
            needs_human_review=False,
            visual_evidence_observed=False,
            textual_evidence_observed=has_user_text,
            severity="Not analyzed",
            road_damage_score=0,
            severity_available=False,
            timings=timings,
        )

    # Verify image decodability before proceeding to any category routing
    try:
        raw_image = Image.open(io.BytesIO(image_bytes))
        transposed = ImageOps.exif_transpose(raw_image)
        if transposed is not None:
            raw_image = transposed
        decoded_image = raw_image.convert("RGB")
        img_w, img_h = decoded_image.size
        if img_w <= 0 or img_h <= 0:
            raise ValueError("Image dimensions are invalid (0x0).")
    except Exception as exc:
        t_total_ms = round((time.perf_counter() - t_start) * 1000.0, 2)
        timings["total_ms"] = t_total_ms
        return UnifiedValidationResult(
            valid=False,
            decision=UnifiedDecisionState.INVALID_IMAGE,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=0.0,
            reason=f"Failed to decode image payload: {str(exc)}",
            reasoning_used=False,
            llm_call_count=0,
            model="none",
            needs_human_review=False,
            visual_evidence_observed=False,
            textual_evidence_observed=has_user_text,
            severity="Not analyzed",
            road_damage_score=0,
            severity_available=False,
            timings=timings,
        )

    # =========================================================================
    # CASE A: "Other Civic Issue" (Application Meta-Category)
    # =========================================================================
    if normalized_selected == "Other Civic Issue":
        logger.info("Category is 'Other Civic Issue': routing directly to language reasoning.")
        t_reason_start = time.perf_counter()
        reasoner = CivicFixLanguageReasoner(provider=provider, yolo_threshold=threshold)

        reasoning_res: CivicReasoningResult = reasoner.reason(
            image_bytes=image_bytes,
            selected_category=selected_category,
            user_text=user_text,
            yolo_result=None,
        )
        t_reason_end = time.perf_counter()
        timings["reasoning_ms"] = round((t_reason_end - t_reason_start) * 1000.0, 2)
        timings["total_ms"] = round((t_reason_end - t_start) * 1000.0, 2)

        is_valid = (
            reasoning_res.decision in [
                ReasoningDecisionState.VALID,
                ReasoningDecisionState.OTHER_CIVIC_ISSUE,
            ]
            and reasoning_res.civic_relevant
        )

        decision = (
            UnifiedDecisionState.VALID
            if is_valid
            else (
                UnifiedDecisionState.AMBIGUOUS
                if reasoning_res.decision in [ReasoningDecisionState.AMBIGUOUS, ReasoningDecisionState.NEEDS_HUMAN_REVIEW]
                else (
                    UnifiedDecisionState.ERROR
                    if reasoning_res.decision == ReasoningDecisionState.ERROR
                    else UnifiedDecisionState.CATEGORY_MISMATCH
                )
            )
        )

        reasoning_calls = getattr(reasoning_res, "llm_call_count", 1)
        reasoning_used = reasoning_calls > 0

        return UnifiedValidationResult(
            valid=is_valid,
            decision=decision,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=[reasoning_res.suggested_category] if is_valid else [],
            best_detection=None,
            all_detections=[],
            confidence=reasoning_res.confidence,
            reason=reasoning_res.reason,
            reasoning_used=reasoning_used,
            llm_call_count=reasoning_calls,
            model=f"candidate1+{reasoning_res.provider_used}",
            needs_human_review=reasoning_res.needs_human_review,
            visual_evidence_observed=reasoning_res.visual_evidence_observed,
            textual_evidence_observed=reasoning_res.textual_evidence_observed,
            severity="Medium" if is_valid else "Not analyzed",
            road_damage_score=int(round(reasoning_res.confidence * 100)) if (is_valid and normalized_selected == "Pothole / Road Damage") else 0,
            severity_available=False,
            timings=timings,
        )

    # =========================================================================
    # Step 2: Concrete Category -> Execute Candidate 1 YOLO Visual Inference
    # =========================================================================
    t_yolo_start = time.perf_counter()
    try:
        yolo_result = validate_civic_image(
            image_bytes=image_bytes,
            selected_category=selected_category,
            confidence_threshold=threshold,
        )
    except Exception as exc:
        logger.exception("Unexpected exception in Candidate 1 visual validation: %s", exc)
        timings["total_ms"] = round((time.perf_counter() - t_start) * 1000.0, 2)
        return UnifiedValidationResult(
            valid=False,
            decision=UnifiedDecisionState.ERROR,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=[],
            confidence=0.0,
            reason=f"Computer vision subsystem error: {str(exc)}",
            reasoning_used=False,
            llm_call_count=0,
            model="civicfix_yolov8n_candidate1",
            needs_human_review=True,
            visual_evidence_observed=False,
            textual_evidence_observed=has_user_text,
            severity="Not analyzed",
            road_damage_score=0,
            severity_available=False,
            timings=timings,
        )

    t_yolo_end = time.perf_counter()
    timings["yolo_ms"] = yolo_result.timings.get("yolo_inference_ms", round((t_yolo_end - t_yolo_start) * 1000.0, 2))
    timings["decision_ms"] = yolo_result.timings.get("decision_logic_ms", 0.0)

    # Handle image decode corruption reported by YOLO
    if yolo_result.decision == ValidationDecisionState.INVALID_IMAGE:
        timings["total_ms"] = round((time.perf_counter() - t_start) * 1000.0, 2)
        return UnifiedValidationResult(
            valid=False,
            decision=UnifiedDecisionState.INVALID_IMAGE,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=0.0,
            reason=yolo_result.reason,
            reasoning_used=False,
            llm_call_count=0,
            model="civicfix_yolov8n_candidate1",
            needs_human_review=False,
            visual_evidence_observed=False,
            textual_evidence_observed=has_user_text,
            severity="Not analyzed",
            road_damage_score=0,
            severity_available=False,
            timings=timings,
        )

    # =========================================================================
    # CASE B: Concrete Category + Strong YOLO Match (Fast-Path, 0 LLM Calls)
    # =========================================================================
    if yolo_result.decision == ValidationDecisionState.VALID and yolo_result.confidence >= threshold:
        timings["total_ms"] = round((time.perf_counter() - t_start) * 1000.0, 2)
        sev, score = _calculate_provisional_bounded_severity(
            normalized_selected, yolo_result.confidence, yolo_result.all_detections
        )
        return UnifiedValidationResult(
            valid=True,
            decision=UnifiedDecisionState.VALID,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=yolo_result.detected_categories,
            best_detection=yolo_result.best_detection,
            all_detections=yolo_result.all_detections,
            confidence=yolo_result.confidence,
            reason=yolo_result.reason,
            reasoning_used=False,
            llm_call_count=0,  # FAST PATH: LLM MUST NOT BE CALLED
            model="civicfix_yolov8n_candidate1",
            needs_human_review=False,
            visual_evidence_observed=True,
            textual_evidence_observed=has_user_text,
            severity=sev,
            road_damage_score=score,
            severity_available=False,
            timings=timings,
        )

    # =========================================================================
    # CASE C: Concrete Category + Strong YOLO Mismatch (0 LLM Calls, Authoritative)
    # =========================================================================
    if yolo_result.decision == ValidationDecisionState.CATEGORY_MISMATCH and yolo_result.confidence >= threshold:
        timings["total_ms"] = round((time.perf_counter() - t_start) * 1000.0, 2)
        return UnifiedValidationResult(
            valid=False,
            decision=UnifiedDecisionState.CATEGORY_MISMATCH,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=yolo_result.detected_categories,
            best_detection=yolo_result.best_detection,
            all_detections=yolo_result.all_detections,
            confidence=yolo_result.confidence,
            reason=yolo_result.reason,
            reasoning_used=False,
            llm_call_count=0,  # AUTHORITATIVE: LLM CANNOT OVERTURN MISMATCH
            model="civicfix_yolov8n_candidate1",
            needs_human_review=False,
            visual_evidence_observed=True,
            textual_evidence_observed=has_user_text,
            severity="Not analyzed",
            road_damage_score=0,
            severity_available=False,
            timings=timings,
        )

    # =========================================================================
    # CASE D: Concrete Category + No Qualifying Detection (< 0.40 or NO_DETECTION)
    # Secondary route to Phase 7E language reasoning (LLM <= 1 bounded call)
    # =========================================================================
    logger.info(
        "Candidate 1 yielded no qualifying detection for '%s' (decision=%s, conf=%.2f); routing to language reasoner.",
        normalized_selected,
        yolo_result.decision.value,
        yolo_result.confidence,
    )
    t_reason_start = time.perf_counter()
    reasoner = CivicFixLanguageReasoner(provider=provider, yolo_threshold=threshold)

    reasoning_res = reasoner.reason(
        image_bytes=image_bytes,
        selected_category=selected_category,
        user_text=user_text,
        yolo_result=yolo_result,
    )
    t_reason_end = time.perf_counter()
    timings["reasoning_ms"] = round((t_reason_end - t_reason_start) * 1000.0, 2)
    timings["total_ms"] = round((time.perf_counter() - t_start) * 1000.0, 2)

    reasoning_calls = getattr(reasoning_res, "llm_call_count", 1)
    reasoning_used = reasoning_calls > 0

    # Evaluate reasoner output strictly
    if reasoning_res.decision == ReasoningDecisionState.VALID and reasoning_res.civic_relevant:
        # Accepted through supportive reasoning
        sev, score = _calculate_provisional_bounded_severity(
            normalized_selected, reasoning_res.confidence, []
        )
        return UnifiedValidationResult(
            valid=True,
            decision=UnifiedDecisionState.VALID,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=[normalized_selected],
            best_detection=None,
            all_detections=[],
            confidence=reasoning_res.confidence,
            reason=f"Visual evidence was sub-threshold, but verified via multimodal reasoning: {reasoning_res.reason}",
            reasoning_used=reasoning_used,
            llm_call_count=reasoning_calls,
            model=f"candidate1+{reasoning_res.provider_used}",
            needs_human_review=reasoning_res.needs_human_review,
            visual_evidence_observed=reasoning_res.visual_evidence_observed,
            textual_evidence_observed=reasoning_res.textual_evidence_observed,
            severity=sev,
            road_damage_score=score,
            severity_available=False,
            timings=timings,
        )
    elif reasoning_res.decision in [ReasoningDecisionState.AMBIGUOUS, ReasoningDecisionState.NEEDS_HUMAN_REVIEW]:
        # If the reasoning explicitly determined no civic relevance and no visual/textual evidence was observed,
        # it is not an ambiguous civic issue but a verified non-civic image -> reject strictly.
        if (
            not reasoning_res.civic_relevant
            and not reasoning_res.visual_evidence_observed
            and not reasoning_res.textual_evidence_observed
        ):
            return UnifiedValidationResult(
                valid=False,
                decision=UnifiedDecisionState.CATEGORY_MISMATCH,
                selected_category=selected_category,
                normalized_selected_category=normalized_selected,
                detected_categories=[],
                best_detection=None,
                all_detections=[],
                confidence=reasoning_res.confidence,
                reason=f"No civic defect verified: {reasoning_res.reason}",
                reasoning_used=reasoning_used,
                llm_call_count=reasoning_calls,
                model=f"candidate1+{reasoning_res.provider_used}",
                needs_human_review=False,
                visual_evidence_observed=False,
                textual_evidence_observed=False,
                severity="Not analyzed",
                road_damage_score=0,
                severity_available=False,
                timings=timings,
            )

        return UnifiedValidationResult(
            valid=False,
            decision=UnifiedDecisionState.AMBIGUOUS,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=reasoning_res.confidence,
            reason=f"Ambiguous report / needs review: {reasoning_res.reason}",
            reasoning_used=reasoning_used,
            llm_call_count=reasoning_calls,
            model=f"candidate1+{reasoning_res.provider_used}",
            needs_human_review=True,
            visual_evidence_observed=reasoning_res.visual_evidence_observed,
            textual_evidence_observed=reasoning_res.textual_evidence_observed,
            severity="Not analyzed",
            road_damage_score=0,
            severity_available=False,
            timings=timings,
        )
    elif reasoning_res.decision == ReasoningDecisionState.ERROR:
        return UnifiedValidationResult(
            valid=False,
            decision=UnifiedDecisionState.ERROR,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=0.0,
            reason=f"Reasoning failure: {reasoning_res.reason}",
            reasoning_used=reasoning_used,
            llm_call_count=reasoning_calls,
            model=f"candidate1+{reasoning_res.provider_used}",
            needs_human_review=True,
            visual_evidence_observed=False,
            textual_evidence_observed=has_user_text,
            severity="Not analyzed",
            road_damage_score=0,
            severity_available=False,
            timings=timings,
        )
    else:
        # Rejected (INVALID / Non-civic)
        return UnifiedValidationResult(
            valid=False,
            decision=UnifiedDecisionState.NO_DETECTION,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=0.0,
            reason=f"No visual evidence detected, and reasoning rejected report: {reasoning_res.reason}",
            reasoning_used=reasoning_used,
            llm_call_count=reasoning_calls,
            model=f"candidate1+{reasoning_res.provider_used}",
            needs_human_review=False,
            visual_evidence_observed=reasoning_res.visual_evidence_observed,
            textual_evidence_observed=reasoning_res.textual_evidence_observed,
            severity="Not analyzed",
            road_damage_score=0,
            severity_available=False,
            timings=timings,
        )
