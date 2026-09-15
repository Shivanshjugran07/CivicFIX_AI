"""
Isolated internal reasoning endpoint for CivicFix (Phase 7E).
Provides POST /ai/internal/reason for testing multimodal language reasoning
without client-side side effects or database persistence.
"""

import asyncio
import logging
from typing import Optional

from fastapi import APIRouter, UploadFile, File, Form, HTTPException, status

from ai.validation_service import validate_civic_image
from ai.language_reasoner import (
    CivicFixLanguageReasoner,
    CivicReasoningResult,
)

logger = logging.getLogger("civicfix.ai.reasoning_router")

reasoning_router = APIRouter(prefix="/ai/internal", tags=["Internal CivicFix AI Reasoning"])


@reasoning_router.post("/reason", response_model=CivicReasoningResult)
async def reason_internal(
    file: Optional[UploadFile] = File(None, description="Optional image file for multimodal reasoning"),
    selected_category: str = Form(..., description="User-selected civic category"),
    user_text: Optional[str] = Form(None, description="Optional user-provided text description"),
    run_yolo: bool = Form(True, description="Whether to execute Candidate 1 YOLO prior to reasoning"),
):
    """
    Isolated testing endpoint for Phase 7E multimodal language reasoning.
    1. Evaluates Candidate 1 YOLO evidence if run_yolo is True and an image is uploaded.
    2. Short-circuits immediately if strong YOLO match or mismatch.
    3. Invokes CivicFixLanguageReasoner for ambiguous cases, 'Other Civic Issue', or text reasoning.
    4. Returns strictly structured JSON adhering to the CivicReasoningResult schema.
    """
    image_bytes = None
    if file:
        image_bytes = await file.read()
        if len(image_bytes) == 0:
            image_bytes = None

    yolo_result = None
    if run_yolo and image_bytes:
        try:
            yolo_result = await asyncio.to_thread(
                validate_civic_image,
                image_bytes=image_bytes,
                selected_category=selected_category,
            )
        except Exception as exc:
            logger.warning("YOLO execution failed prior to reasoning: %s", exc)
            yolo_result = None

    reasoner = CivicFixLanguageReasoner()
    try:
        result = await asyncio.to_thread(
            reasoner.reason,
            image_bytes=image_bytes,
            selected_category=selected_category,
            user_text=user_text,
            yolo_result=yolo_result,
        )
        return result
    except Exception as exc:
        logger.exception("Reasoning execution error: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Internal reasoning failure: {str(exc)}",
        ) from exc


@reasoning_router.post("/unified-validate")
async def unified_validate_internal(
    file: UploadFile = File(..., description="Image file to validate"),
    selected_category: str = Form(..., description="User-selected civic category"),
    user_text: Optional[str] = Form(None, description="Optional user description"),
):
    """
    Isolated internal unified validation endpoint (Phase 7F).
    Executes the complete hierarchical server-side validation pipeline:
    Candidate 1 YOLO (primary fast-path) + Language Reasoning (secondary ambiguous path).
    """
    from ai.unified_validator import validate_civic_report, UnifiedValidationResult

    image_bytes = await file.read()
    try:
        result = await asyncio.to_thread(
            validate_civic_report,
            image_bytes=image_bytes,
            selected_category=selected_category,
            user_text=user_text,
        )
        return result
    except Exception as exc:
        logger.exception("Unified validation execution error: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Unified validation failure: {str(exc)}",
        ) from exc

