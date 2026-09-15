"""
CivicFix Multimodal Language Reasoner Service.

Enforces:
1. Decision hierarchy: Strong YOLO evidence (>= 0.40 match or mismatch) short-circuits
   immediately, bypassing LLM invocations entirely (latency < 1ms, 0 API cost).
2. Ambiguous routing: "Other Civic Issue", NO_DETECTION, and LOW_CONFIDENCE cases
   are routed to the language provider.
3. Strict schema validation (Pydantic CivicReasoningResult).
4. Prompt injection defense and safe failure handling.
5. Zero database side effects.
"""

import time
import logging
from enum import Enum
from typing import Optional, Dict, Any, List

from pydantic import BaseModel, Field, field_validator

from ai.category_mapping import (
    CANONICAL_APP_CATEGORIES,
    normalize_app_category,
)
from ai.validation_service import (
    CivicValidationResult,
    ValidationDecisionState,
)
from ai.language_provider import (
    BaseLanguageProvider,
    LanguageProviderError,
    MockLanguageProvider,
    LocalQwenProvider,
)

logger = logging.getLogger("civicfix.ai.language_reasoner")


class ReasoningDecisionState(str, Enum):
    VALID = "VALID"
    INVALID = "INVALID"
    AMBIGUOUS = "AMBIGUOUS"
    OTHER_CIVIC_ISSUE = "OTHER_CIVIC_ISSUE"
    NEEDS_HUMAN_REVIEW = "NEEDS_HUMAN_REVIEW"
    ERROR = "ERROR"


VALID_SUGGESTED_CATEGORIES = set(CANONICAL_APP_CATEGORIES + ["Unclear / Unsupported"])


class CivicReasoningResult(BaseModel):
    """
    Strict, structured outcome of multimodal language reasoning.
    No free-form prose allowed.
    """
    civic_relevant: bool
    decision: ReasoningDecisionState
    selected_category: str
    suggested_category: str
    confidence: float = Field(..., ge=0.0, le=1.0)
    reason: str
    needs_human_review: bool
    visual_evidence_observed: bool
    textual_evidence_observed: bool
    bypassed_due_to_strong_yolo: bool = False
    provider_used: str = "none"
    latency_ms: float = 0.0
    yolo_evidence_summary: Optional[str] = None
    llm_call_count: int = 0


class CivicFixLanguageReasoner:
    """
    High-level reasoning service coordinating computer vision evidence
    with multimodal language reasoning.
    """

    def __init__(
        self,
        provider: Optional[BaseLanguageProvider] = None,
        yolo_threshold: float = 0.40,
        timeout_sec: float = 3.5,
    ):
        self.provider = provider if provider is not None else LocalQwenProvider()
        self.yolo_threshold = yolo_threshold
        self.timeout_sec = min(timeout_sec, 3.5)

    def reason(
        self,
        image_bytes: Optional[bytes],
        selected_category: str,
        user_text: Optional[str] = None,
        yolo_result: Optional[CivicValidationResult] = None,
    ) -> CivicReasoningResult:
        """
        Executes hierarchical reasoning:
        1. Evaluates Candidate 1 YOLO evidence.
        2. Short-circuits immediately if strong match or strong mismatch.
        3. Calls language provider for 'Other Civic Issue' and ambiguous cases.
        4. Validates and returns strict CivicReasoningResult.
        """
        t_start = time.perf_counter()
        normalized_selected = normalize_app_category(selected_category)
        has_user_text = bool(user_text and user_text.strip())

        # -------------------------------------------------------------
        # 1. Strong YOLO Match Short-Circuit (Section 9)
        # -------------------------------------------------------------
        if (
            yolo_result is not None
            and yolo_result.decision == ValidationDecisionState.VALID
            and yolo_result.confidence >= self.yolo_threshold
        ):
            logger.info(
                "Short-circuiting language reasoning: strong YOLO match for '%s' (conf=%.2f)",
                normalized_selected,
                yolo_result.confidence,
            )
            return CivicReasoningResult(
                civic_relevant=True,
                decision=ReasoningDecisionState.VALID,
                selected_category=selected_category,
                suggested_category=yolo_result.normalized_selected_category,
                confidence=round(yolo_result.confidence, 3),
                reason=yolo_result.reason,
                needs_human_review=False,
                visual_evidence_observed=True,
                textual_evidence_observed=has_user_text,
                bypassed_due_to_strong_yolo=True,
                provider_used="none_short_circuit",
                latency_ms=round((time.perf_counter() - t_start) * 1000.0, 2),
                yolo_evidence_summary=(
                    f"Strong YOLO match ({yolo_result.best_detection.class_name if yolo_result.best_detection else 'detected'} "
                    f"conf={yolo_result.confidence:.2f})"
                ),
            )

        # -------------------------------------------------------------
        # 2. Strong YOLO Mismatch Short-Circuit (Section 10)
        # -------------------------------------------------------------
        if (
            yolo_result is not None
            and yolo_result.decision == ValidationDecisionState.CATEGORY_MISMATCH
            and yolo_result.confidence >= self.yolo_threshold
        ):
            suggested = (
                yolo_result.detected_categories[0]
                if yolo_result.detected_categories
                else "Unclear / Unsupported"
            )
            logger.info(
                "Short-circuiting language reasoning: authoritative YOLO mismatch for '%s' (detected='%s', conf=%.2f)",
                normalized_selected,
                suggested,
                yolo_result.confidence,
            )
            return CivicReasoningResult(
                civic_relevant=True,
                decision=ReasoningDecisionState.INVALID,
                selected_category=selected_category,
                suggested_category=suggested,
                confidence=round(yolo_result.confidence, 3),
                reason=yolo_result.reason,
                needs_human_review=False,
                visual_evidence_observed=True,
                textual_evidence_observed=has_user_text,
                bypassed_due_to_strong_yolo=True,
                provider_used="none_short_circuit",
                latency_ms=round((time.perf_counter() - t_start) * 1000.0, 2),
                yolo_evidence_summary=(
                    f"Authoritative YOLO mismatch (detected={suggested} conf={yolo_result.confidence:.2f})"
                ),
            )

        # -------------------------------------------------------------
        # 3. Formulate Detector Context for Language Provider
        # -------------------------------------------------------------
        if yolo_result is not None:
            if yolo_result.decision == ValidationDecisionState.DEFERRED_TO_LANGUAGE_REASONING:
                yolo_summary = "Category is 'Other Civic Issue'. Concrete YOLO detector has no direct class."
            elif yolo_result.decision == ValidationDecisionState.NO_DETECTION:
                yolo_summary = f"No concrete objects detected by YOLOv8n at threshold {self.yolo_threshold:.2f}."
            elif yolo_result.decision == ValidationDecisionState.LOW_CONFIDENCE:
                sub_names = [d.class_name for d in yolo_result.all_detections]
                yolo_summary = f"Weak detections ({', '.join(sub_names)}) below validation threshold {self.yolo_threshold:.2f}."
            else:
                yolo_summary = f"YOLO result: {yolo_result.decision.value}, conf={yolo_result.confidence:.2f}."
        else:
            yolo_summary = "No prior computer vision evaluation was run."

        # -------------------------------------------------------------
        # 4. Invoke Language Reasoning Provider
        # -------------------------------------------------------------
        t_provider_start = time.perf_counter()
        provider_name = type(self.provider).__name__

        try:
            raw_response = self.provider.generate_reasoning(
                image_bytes=image_bytes,
                selected_category=normalized_selected,
                user_text=user_text,
                yolo_summary=yolo_summary,
                timeout_sec=self.timeout_sec,
            )
            t_provider_end = time.perf_counter()
            elapsed_ms = round((t_provider_end - t_provider_start) * 1000.0, 2)

            return self._sanitize_and_build_result(
                raw_response=raw_response,
                selected_category=selected_category,
                normalized_selected=normalized_selected,
                has_user_text=has_user_text,
                provider_used=provider_name,
                latency_ms=elapsed_ms,
                yolo_summary=yolo_summary,
            )

        except LanguageProviderError as exc:
            elapsed_ms = round((time.perf_counter() - t_provider_start) * 1000.0, 2)
            logger.warning("Language provider error (%s): %s", provider_name, exc.message)
            # If LocalQwenProvider is blocked/unavailable, return safe NEEDS_HUMAN_REVIEW
            if isinstance(self.provider, LocalQwenProvider) and not self.provider.is_available():
                decision = ReasoningDecisionState.NEEDS_HUMAN_REVIEW
            else:
                decision = ReasoningDecisionState.ERROR

            suggested = (
                normalized_selected
                if normalized_selected in VALID_SUGGESTED_CATEGORIES and normalized_selected != "Unclear / Unsupported"
                else ("Other Civic Issue" if normalized_selected == "Other Civic Issue" else "Unclear / Unsupported")
            )
            return CivicReasoningResult(
                civic_relevant=normalized_selected == "Other Civic Issue",
                decision=decision,
                selected_category=selected_category,
                suggested_category=suggested,
                confidence=0.0,
                reason=f"Language reasoning unavailable or failed: {exc.message}",
                needs_human_review=True,
                visual_evidence_observed=False,
                textual_evidence_observed=has_user_text,
                bypassed_due_to_strong_yolo=False,
                provider_used=provider_name,
                latency_ms=elapsed_ms,
                yolo_evidence_summary=yolo_summary,
            )
        except Exception as exc:
            elapsed_ms = round((time.perf_counter() - t_provider_start) * 1000.0, 2)
            logger.exception("Unexpected exception in language reasoning: %s", exc)
            return CivicReasoningResult(
                civic_relevant=False,
                decision=ReasoningDecisionState.ERROR,
                selected_category=selected_category,
                suggested_category="Unclear / Unsupported",
                confidence=0.0,
                reason=f"Internal reasoning error: {type(exc).__name__}: {str(exc)}",
                needs_human_review=True,
                visual_evidence_observed=False,
                textual_evidence_observed=has_user_text,
                bypassed_due_to_strong_yolo=False,
                provider_used=provider_name,
                latency_ms=elapsed_ms,
                yolo_evidence_summary=yolo_summary,
            )

    def _sanitize_and_build_result(
        self,
        raw_response: Dict[str, Any],
        selected_category: str,
        normalized_selected: str,
        has_user_text: bool,
        provider_used: str,
        latency_ms: float,
        yolo_summary: str,
    ) -> CivicReasoningResult:
        """
        Guards against malformed provider output, missing keys, or arbitrary decision strings.
        """
        # 1. Civic Relevant
        civic_relevant = bool(raw_response.get("civic_relevant", False))

        # 2. Decision State Validation
        raw_decision = str(raw_response.get("decision", "")).strip().upper()
        if raw_decision in ReasoningDecisionState.__members__:
            decision = ReasoningDecisionState[raw_decision]
        else:
            logger.warning("Provider returned invalid decision state '%s'; defaulting to AMBIGUOUS", raw_decision)
            decision = ReasoningDecisionState.AMBIGUOUS

        # 3. Suggested Category Validation
        raw_suggested = str(raw_response.get("suggested_category", "")).strip()
        matched_cat = None
        for allowed in VALID_SUGGESTED_CATEGORIES:
            if allowed.lower() == raw_suggested.lower():
                matched_cat = allowed
                break
        suggested_category = matched_cat or "Other Civic Issue" if civic_relevant else "Unclear / Unsupported"

        # 4. Confidence Validation
        try:
            confidence = float(raw_response.get("confidence", 0.5))
            confidence = max(0.0, min(1.0, confidence))
        except (ValueError, TypeError):
            confidence = 0.5

        # 5. Reason Validation
        reason = str(raw_response.get("reason", "")).strip()
        if not reason:
            reason = f"Language model classified issue as {decision.value}."

        # 6. Flags
        if decision in [
            ReasoningDecisionState.AMBIGUOUS,
            ReasoningDecisionState.NEEDS_HUMAN_REVIEW,
            ReasoningDecisionState.ERROR,
        ]:
            needs_human_review = True
        else:
            needs_human_review = bool(raw_response.get("needs_human_review", False))
        visual_evidence_observed = bool(raw_response.get("visual_evidence_observed", False))
        textual_evidence_observed = bool(raw_response.get("textual_evidence_observed", has_user_text))

        return CivicReasoningResult(
            civic_relevant=civic_relevant,
            decision=decision,
            selected_category=selected_category,
            suggested_category=suggested_category,
            confidence=round(confidence, 3),
            reason=reason,
            needs_human_review=needs_human_review,
            visual_evidence_observed=visual_evidence_observed,
            textual_evidence_observed=textual_evidence_observed,
            bypassed_due_to_strong_yolo=False,
            provider_used=provider_used,
            latency_ms=latency_ms,
            yolo_evidence_summary=yolo_summary,
            llm_call_count=1,
        )
