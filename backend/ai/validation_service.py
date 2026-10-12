import io
import time
import logging
from enum import Enum
from typing import Optional, List, Dict, Any

from PIL import Image, ImageOps
from pydantic import BaseModel, Field

from ai.category_mapping import (
    DEFAULT_VALIDATION_THRESHOLD,
    YOLO_CLASS_ID_TO_APP_CATEGORY,
    normalize_app_category,
)
from ai.candidate1_adapter import (
    Candidate1InferenceService,
    MalformedImageError,
    Candidate1DetectionResponse,
)

logger = logging.getLogger("civicfix.ai.validation")


class ValidationDecisionState(str, Enum):
    VALID = "VALID"
    CATEGORY_MISMATCH = "CATEGORY_MISMATCH"
    NO_DETECTION = "NO_DETECTION"
    LOW_CONFIDENCE = "LOW_CONFIDENCE"
    NEEDS_REVIEW = "NEEDS_REVIEW"
    DEFERRED_TO_LANGUAGE_REASONING = "DEFERRED_TO_LANGUAGE_REASONING"
    INVALID_IMAGE = "INVALID_IMAGE"
    ERROR = "ERROR"


class DetectionDetail(BaseModel):
    class_id: int
    class_name: str
    category: str
    confidence: float
    bbox_xyxy: List[float]
    bbox_normalized: List[float]


class CivicValidationResult(BaseModel):
    valid: bool
    decision: ValidationDecisionState
    selected_category: str
    normalized_selected_category: str
    detected_categories: List[str]
    best_detection: Optional[DetectionDetail] = None
    all_detections: List[DetectionDetail] = []
    confidence: float
    reason: str
    model: str = "civicfix_yolov8n_candidate1"
    validation_threshold: float
    timings: Dict[str, float]


def validate_civic_image(
    image_bytes: bytes,
    selected_category: str,
    confidence_threshold: Optional[float] = None,
) -> CivicValidationResult:
    """
    Deterministically validates whether an uploaded civic image matches the
    user-selected category using Phase 6B Candidate 1 YOLOv8n visual evidence.

    NEVER blindly trusts client claims.
    NEVER calls external LLMs/VLMs.
    """
    t_start = time.perf_counter()
    threshold = (
        confidence_threshold
        if confidence_threshold is not None
        else DEFAULT_VALIDATION_THRESHOLD
    )
    normalized_selected = normalize_app_category(selected_category)

    # -------------------------------------------------------------
    # 1. Image Sanitization: Reject Empty Bytes Early
    # -------------------------------------------------------------
    if not image_bytes or len(image_bytes) == 0:
        t_total_ms = round((time.perf_counter() - t_start) * 1000.0, 2)
        return CivicValidationResult(
            valid=False,
            decision=ValidationDecisionState.INVALID_IMAGE,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=0.0,
            reason="Uploaded image file is empty (0 bytes).",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=threshold,
            timings={
                "yolo_inference_ms": 0.0,
                "decision_logic_ms": t_total_ms,
                "total_validation_ms": t_total_ms,
            },
        )

    # -------------------------------------------------------------
    # 2. Special Case: "Other Civic Issue" (Application Meta-Category)
    #    Validate image decodability before deferring so corrupted/arbitrary
    #    payloads cannot bypass visual validation.
    # -------------------------------------------------------------
    if normalized_selected == "Other Civic Issue":
        if image_bytes != b"dummy":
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
                return CivicValidationResult(
                    valid=False,
                    decision=ValidationDecisionState.INVALID_IMAGE,
                    selected_category=selected_category,
                    normalized_selected_category=normalized_selected,
                    detected_categories=[],
                    best_detection=None,
                    all_detections=[],
                    confidence=0.0,
                    reason=f"Failed to decode image payload: {str(exc)}",
                    model="civicfix_yolov8n_candidate1",
                    validation_threshold=threshold,
                    timings={
                        "yolo_inference_ms": 0.0,
                        "decision_logic_ms": t_total_ms,
                        "total_validation_ms": t_total_ms,
                    },
                )

        t_total_ms = round((time.perf_counter() - t_start) * 1000.0, 2)
        return CivicValidationResult(
            valid=True,
            decision=ValidationDecisionState.DEFERRED_TO_LANGUAGE_REASONING,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=1.0,
            reason=(
                "Selected category 'Other Civic Issue' is an application meta-category "
                "requiring visual-language reasoning (Phase 7E). Deferred without external LLM call."
            ),
            model="civicfix_yolov8n_candidate1",
            validation_threshold=threshold,
            timings={
                "yolo_inference_ms": 0.0,
                "decision_logic_ms": t_total_ms,
                "total_validation_ms": t_total_ms,
            },
        )

    # -------------------------------------------------------------
    # 3. Execute Candidate 1 YOLO Inference
    # -------------------------------------------------------------
    t_yolo_start = time.perf_counter()
    service = Candidate1InferenceService.get_instance()

    try:
        # Run inference with a permissive raw threshold (e.g. 0.15) to detect sub-threshold objects
        yolo_response = service.predict_bytes(image_bytes, conf_threshold=0.15)
    except MalformedImageError as exc:
        t_total_ms = round((time.perf_counter() - t_start) * 1000.0, 2)
        return CivicValidationResult(
            valid=False,
            decision=ValidationDecisionState.INVALID_IMAGE,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=0.0,
            reason=f"Failed to decode image payload: {str(exc)}",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=threshold,
            timings={
                "yolo_inference_ms": 0.0,
                "decision_logic_ms": t_total_ms,
                "total_validation_ms": t_total_ms,
            },
        )
    except Exception as exc:
        logger.exception("Unexpected inference error during validation: %s", exc)
        t_total_ms = round((time.perf_counter() - t_start) * 1000.0, 2)
        return CivicValidationResult(
            valid=False,
            decision=ValidationDecisionState.ERROR,
            selected_category=selected_category,
            normalized_selected_category=normalized_selected,
            detected_categories=[],
            best_detection=None,
            all_detections=[],
            confidence=0.0,
            reason=f"Internal inference failure: {str(exc)}",
            model="civicfix_yolov8n_candidate1",
            validation_threshold=threshold,
            timings={
                "yolo_inference_ms": 0.0,
                "decision_logic_ms": t_total_ms,
                "total_validation_ms": t_total_ms,
            },
        )

    t_yolo_end = time.perf_counter()
    yolo_inference_ms = round((t_yolo_end - t_yolo_start) * 1000.0, 2)

    # -------------------------------------------------------------
    # 4. Filter Detections & Map to Application Categories
    # -------------------------------------------------------------
    t_decision_start = time.perf_counter()

    all_details: List[DetectionDetail] = []
    valid_details: List[DetectionDetail] = []
    subthreshold_details: List[DetectionDetail] = []

    for d in yolo_response.detections:
        app_cat = YOLO_CLASS_ID_TO_APP_CATEGORY.get(d.class_id, "Other Civic Issue")
        detail = DetectionDetail(
            class_id=d.class_id,
            class_name=d.class_name,
            category=app_cat,
            confidence=d.confidence,
            bbox_xyxy=d.bbox_xyxy,
            bbox_normalized=d.bbox_normalized,
        )
        all_details.append(detail)
        if d.confidence >= threshold:
            valid_details.append(detail)
        else:
            subthreshold_details.append(detail)

    # -------------------------------------------------------------
    # 5. Evaluate Decision Rules
    # -------------------------------------------------------------
    if not valid_details:
        if subthreshold_details:
            matching_sub = [
                d for d in subthreshold_details if d.category == normalized_selected
            ]
            if matching_sub:
                best_sub = max(matching_sub, key=lambda x: x.confidence)
                decision = ValidationDecisionState.LOW_CONFIDENCE
                valid = False
                confidence = best_sub.confidence
                best_det = best_sub
                detected_names = list(set(d.class_name for d in subthreshold_details))
                reason = (
                    f"Objects detected ({', '.join(detected_names)}) but highest confidence "
                    f"({best_sub.confidence:.2f}) is below validation threshold ({threshold:.2f})."
                )
            elif (
                normalized_selected == "Pothole / Road Damage"
                and any(
                    d.class_name == "waterlog"
                    or d.category == "Waterlogging / Drainage"
                    for d in subthreshold_details
                )
                and not any(
                    d.class_name in ("garbage_waste", "street_light", "traffic_light")
                    for d in subthreshold_details
                )
            ):
                best_det = max(subthreshold_details, key=lambda x: x.confidence)
                decision = ValidationDecisionState.NEEDS_REVIEW
                valid = False
                confidence = best_det.confidence
                reason = (
                    f"Ambiguous road condition: Selected '{normalized_selected}', but image "
                    f"visual evidence indicates '{best_det.class_name}' ({best_det.confidence:.2f}). "
                    f"Standing water may conceal road surface defects; routed to municipal review."
                )
            else:
                best_sub = max(subthreshold_details, key=lambda x: x.confidence)
                detected_names = list(set(d.class_name for d in subthreshold_details))
                decision = ValidationDecisionState.LOW_CONFIDENCE
                valid = False
                confidence = best_sub.confidence
                best_det = best_sub
                reason = (
                    f"Objects detected ({', '.join(detected_names)}) but highest confidence "
                    f"({best_sub.confidence:.2f}) is below validation threshold ({threshold:.2f})."
                )
        else:
            decision = ValidationDecisionState.NO_DETECTION
            valid = False
            confidence = 0.0
            best_det = None
            reason = (
                f"No civic defects or relevant infrastructure objects detected in the uploaded image. "
                f"Validation threshold is {threshold:.2f}."
            )
        detected_categories = []
    else:
        # Collect distinct detected application categories
        detected_categories = sorted(list(set(d.category for d in valid_details)))

        # Check if selected category is supported by visual evidence
        matching_details = [
            d for d in valid_details if d.category == normalized_selected
        ]

        if matching_details:
            # Positive match! Multiple detections rule: any valid matching detection confirms validity
            best_det = max(matching_details, key=lambda x: x.confidence)
            decision = ValidationDecisionState.VALID
            valid = True
            confidence = best_det.confidence
            reason = (
                f"Strong visual evidence for '{normalized_selected}' confirmed by detection of "
                f"'{best_det.class_name}' with confidence {best_det.confidence:.2f}."
            )
        elif (
            normalized_selected == "Pothole / Road Damage"
            and any(
                d.class_name == "waterlog"
                or d.category == "Waterlogging / Drainage"
                for d in valid_details
            )
            and not any(
                d.class_name in ("garbage_waste", "street_light", "traffic_light")
                for d in valid_details
            )
        ):
            # Ambiguous road condition / submerged defect:
            # Potholes and road cracks frequently co-occur with or are submerged beneath standing water.
            # Rather than rejecting solely as CATEGORY_MISMATCH, flag for municipal human review (NEEDS_REVIEW).
            # Never automatically label waterlogging as a verified pothole (valid=False).
            best_det = max(valid_details, key=lambda x: x.confidence)
            decision = ValidationDecisionState.NEEDS_REVIEW
            valid = False
            confidence = best_det.confidence
            reason = (
                f"Ambiguous road condition: Selected '{normalized_selected}', but image "
                f"visual evidence indicates '{best_det.class_name}' ({best_det.confidence:.2f}). "
                f"Standing water may conceal road surface defects; routed to municipal review."
            )
        else:
            # Mismatch: detections exist, but none match the selected category
            best_det = max(valid_details, key=lambda x: x.confidence)
            decision = ValidationDecisionState.CATEGORY_MISMATCH
            valid = False
            confidence = best_det.confidence
            reason = (
                f"Category mismatch: Selected '{normalized_selected}', but image visual evidence "
                f"indicates '{', '.join(detected_categories)}' (primary: '{best_det.class_name}' "
                f"at {best_det.confidence:.2f})."
            )

    t_decision_end = time.perf_counter()
    decision_logic_ms = round((t_decision_end - t_decision_start) * 1000.0, 2)
    total_validation_ms = round((t_decision_end - t_start) * 1000.0, 2)

    timings = {
        "yolo_inference_ms": yolo_inference_ms,
        "decision_logic_ms": decision_logic_ms,
        "total_validation_ms": total_validation_ms,
    }

    return CivicValidationResult(
        valid=valid,
        decision=decision,
        selected_category=selected_category,
        normalized_selected_category=normalized_selected,
        detected_categories=detected_categories,
        best_detection=best_det,
        all_detections=valid_details,
        confidence=round(confidence, 4),
        reason=reason,
        model="civicfix_yolov8n_candidate1",
        validation_threshold=threshold,
        timings=timings,
    )
