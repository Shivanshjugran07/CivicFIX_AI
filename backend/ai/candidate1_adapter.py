import os
import io
import time
import hashlib
import logging
import threading
import asyncio
from typing import Optional, List, Dict, Any

from fastapi import APIRouter, UploadFile, File, Form, HTTPException, status, Query
from pydantic import BaseModel, Field
from PIL import Image, ImageOps, UnidentifiedImageError
from ultralytics import YOLO
import torch

logger = logging.getLogger("civicfix.ai.candidate1")

def _resolve_candidate1_model_path() -> str:
    env_path = os.getenv("CANDIDATE1_MODEL_PATH")
    if env_path and os.path.exists(env_path):
        return os.path.abspath(env_path)

    # 1. Check inside backend/ (e.g. Docker container /app/ or local backend/)
    path_in_backend = os.path.abspath(
        os.path.join(os.path.dirname(__file__), "..", "civicfix_phase6_yolov8n_candidate1_best.pt")
    )
    if os.path.exists(path_in_backend):
        return path_in_backend

    # 2. Check repo root (local dev: CivicFix/civicfix_phase6_yolov8n_candidate1_best.pt)
    path_in_root = os.path.abspath(
        os.path.join(os.path.dirname(__file__), "..", "..", "civicfix_phase6_yolov8n_candidate1_best.pt")
    )
    if os.path.exists(path_in_root):
        return path_in_root

    return path_in_backend


DEFAULT_MODEL_PATH = _resolve_candidate1_model_path()



class MalformedImageError(Exception):
    """Raised when an uploaded image is empty, corrupt, or cannot be decoded."""
    pass


class DetectionItem(BaseModel):
    class_id: int
    class_name: str
    confidence: float
    bbox_xyxy: List[float] = Field(..., description="[x1, y1, x2, y2] in pixel coordinates")
    bbox_normalized: List[float] = Field(..., description="[x1, y1, x2, y2] normalized to 0.0-1.0")


class TimingsMs(BaseModel):
    preprocess_ms: float
    inference_ms: float
    postprocess_ms: float
    total_ms: float


class Candidate1DetectionResponse(BaseModel):
    model_name: str = "civicfix_phase6_yolov8n_candidate1"
    model_version: str = "phase6b_candidate1"
    detected: bool
    primary_class: str
    confidence: float
    class_id: Optional[int] = None
    total_detections: int
    detections: List[DetectionItem]
    image_size: Dict[str, int]
    timings: TimingsMs


class Candidate1ModelInfo(BaseModel):
    model_path: str
    md5: str
    num_classes: int
    class_names: Dict[int, str]
    num_parameters: int
    device: str


class Candidate1InferenceService:
    """
    Isolated inference adapter for Phase 6B Candidate 1 YOLOv8n model.
    Encapsulates thread-safe model execution, robust image sanitization,
    EXIF orientation correction, high-resolution stage timings, and
    structured output formatting.
    """

    _instance: Optional["Candidate1InferenceService"] = None
    _lock = threading.Lock()

    def __init__(self, model_path: str = DEFAULT_MODEL_PATH, device: Optional[str] = None):
        self.model_path = os.path.abspath(model_path)
        if not os.path.exists(self.model_path):
            raise FileNotFoundError(f"Candidate 1 model checkpoint not found at: {self.model_path}")

        # Compute and cache MD5
        with open(self.model_path, "rb") as f:
            self.md5 = hashlib.md5(f.read()).hexdigest()

        # Determine target execution device
        if device is None:
            self.device = "cuda:0" if torch.cuda.is_available() else "cpu"
        else:
            self.device = device

        t_load_start = time.perf_counter()
        self.model = YOLO(self.model_path)
        self.load_duration_ms = round((time.perf_counter() - t_load_start) * 1000.0, 2)

        # Cache class names and parameter count
        self.class_names: Dict[int, str] = {
            int(k): str(v) for k, v in self.model.names.items()
        }
        self.num_classes = len(self.class_names)
        
        # Calculate parameter count
        total_params = 0
        if hasattr(self.model, "model") and self.model.model is not None:
            total_params = sum(p.numel() for p in self.model.model.parameters())
        self.num_parameters = total_params

        self._infer_lock = threading.Lock()
        logger.info(
            "Candidate1InferenceService initialized [MD5=%s, Classes=%d, Device=%s, Load=%.2fms]",
            self.md5,
            self.num_classes,
            self.device,
            self.load_duration_ms,
        )

    @classmethod
    def get_instance(
        cls, model_path: str = DEFAULT_MODEL_PATH, device: Optional[str] = None
    ) -> "Candidate1InferenceService":
        if cls._instance is None:
            with cls._lock:
                if cls._instance is None:
                    cls._instance = cls(model_path=model_path, device=device)
        return cls._instance

    @classmethod
    def reset_instance(cls) -> None:
        with cls._lock:
            cls._instance = None

    def get_info(self) -> Candidate1ModelInfo:
        return Candidate1ModelInfo(
            model_path=self.model_path,
            md5=self.md5,
            num_classes=self.num_classes,
            class_names=self.class_names,
            num_parameters=self.num_parameters,
            device=self.device,
        )

    def predict_bytes(
        self,
        image_bytes: bytes,
        conf_threshold: float = 0.25,
        target_device: Optional[str] = None,
    ) -> Candidate1DetectionResponse:
        """
        Execute full end-to-end inference lifecycle with high-resolution stage timing.
        """
        if not image_bytes or len(image_bytes) == 0:
            raise MalformedImageError("Uploaded image file is empty (0 bytes).")

        t_total_start = time.perf_counter()

        # ---------------- Stage 1: Preprocessing ----------------
        t_pre_start = time.perf_counter()
        try:
            pil_img = Image.open(io.BytesIO(image_bytes))
            # Handle orientation EXIF metadata
            transposed = ImageOps.exif_transpose(pil_img)
            if transposed is not None:
                pil_img = transposed
            pil_img = pil_img.convert("RGB")
            img_w, img_h = pil_img.size
            if img_w <= 0 or img_h <= 0:
                raise MalformedImageError("Image dimensions are invalid (0x0).")
        except (UnidentifiedImageError, OSError, ValueError) as exc:
            raise MalformedImageError(f"Failed to decode image: {str(exc)}") from exc

        t_pre_end = time.perf_counter()
        preprocess_ms = (t_pre_end - t_pre_start) * 1000.0

        # ---------------- Stage 2: Inference ----------------
        infer_device = target_device or self.device
        t_inf_start = time.perf_counter()
        with self._infer_lock:
            with torch.inference_mode():
                results = self.model.predict(
                    pil_img,
                    imgsz=640,
                    conf=conf_threshold,
                    device=infer_device,
                    verbose=False,
                    max_det=20,
                )
        t_inf_end = time.perf_counter()

        inference_ms = (t_inf_end - t_inf_start) * 1000.0

        # ---------------- Stage 3: Postprocessing ----------------
        t_post_start = time.perf_counter()
        raw_result = results[0]
        detections: List[DetectionItem] = []

        if raw_result.boxes is not None and len(raw_result.boxes) > 0:
            for box in raw_result.boxes:
                c_id = int(box.cls[0].item())
                c_name = self.class_names.get(c_id, f"class_{c_id}")
                c_conf = float(box.conf[0].item())
                x1, y1, x2, y2 = [float(v) for v in box.xyxy[0].tolist()]

                # Normalized coordinates
                norm_box = [
                    round(max(0.0, min(1.0, x1 / img_w)), 4),
                    round(max(0.0, min(1.0, y1 / img_h)), 4),
                    round(max(0.0, min(1.0, x2 / img_w)), 4),
                    round(max(0.0, min(1.0, y2 / img_h)), 4),
                ]
                pixel_box = [round(x1, 1), round(y1, 1), round(x2, 1), round(y2, 1)]

                detections.append(
                    DetectionItem(
                        class_id=c_id,
                        class_name=c_name,
                        confidence=round(c_conf, 4),
                        bbox_xyxy=pixel_box,
                        bbox_normalized=norm_box,
                    )
                )

        # Sort detections by confidence descending
        detections.sort(key=lambda d: d.confidence, reverse=True)

        if detections:
            primary = detections[0]
            detected = True
            primary_class = primary.class_name
            primary_conf = primary.confidence
            primary_id: Optional[int] = primary.class_id
        else:
            detected = False
            primary_class = "No issue detected"
            primary_conf = 0.0
            primary_id = None

        t_post_end = time.perf_counter()
        postprocess_ms = (t_post_end - t_post_start) * 1000.0
        total_ms = (t_post_end - t_total_start) * 1000.0

        timings = TimingsMs(
            preprocess_ms=round(preprocess_ms, 2),
            inference_ms=round(inference_ms, 2),
            postprocess_ms=round(postprocess_ms, 2),
            total_ms=round(total_ms, 2),
        )

        return Candidate1DetectionResponse(
            model_name="civicfix_phase6_yolov8n_candidate1",
            model_version="phase6b_candidate1",
            detected=detected,
            primary_class=primary_class,
            confidence=primary_conf,
            class_id=primary_id,
            total_detections=len(detections),
            detections=detections,
            image_size={"width": img_w, "height": img_h},
            timings=timings,
        )


# ---------------- Isolated API Router ----------------
internal_ai_router = APIRouter(
    prefix="/ai/internal/candidate1",
    tags=["Internal AI Candidate 1 (Phase 7B Isolated)"],
)


@internal_ai_router.get("/info", response_model=Candidate1ModelInfo)
async def get_candidate1_info() -> Candidate1ModelInfo:
    """Return checkpoint metadata and loaded class catalog for Candidate 1."""
    service = Candidate1InferenceService.get_instance()
    return service.get_info()


@internal_ai_router.post("/detect", response_model=Candidate1DetectionResponse)
async def detect_candidate1(
    file: UploadFile = File(..., description="Image file to analyze"),
    conf: float = Query(0.25, ge=0.01, le=1.0, description="Confidence threshold"),
) -> Candidate1DetectionResponse:
    """
    Isolated internal inference endpoint running Phase 6B Candidate 1 YOLOv8n.
    Returns 7-class detections, bounding boxes, primary class, and millisecond timings.
    """
    image_bytes = await file.read()
    if not image_bytes or len(image_bytes) == 0:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Uploaded image file is empty.",
        )

    service = Candidate1InferenceService.get_instance()

    try:
        response = await asyncio.to_thread(
            service.predict_bytes,
            image_bytes=image_bytes,
            conf_threshold=conf,
        )
        return response
    except MalformedImageError as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Malformed image: {str(exc)}",
        ) from exc
    except Exception as exc:
        logger.exception("Inference error in candidate1 /detect: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"AI inference failed: {str(exc)}",
        ) from exc


@internal_ai_router.post("/validate")
async def validate_candidate1(
    file: UploadFile = File(..., description="Image file to validate"),
    selected_category: str = Form(..., description="User-selected civic category"),
    conf: Optional[float] = Query(None, ge=0.01, le=1.0, description="Optional custom confidence threshold"),
):
    """
    Isolated internal validation endpoint (Phase 7C).
    Validates whether the uploaded image matches the selected civic category
    using deterministic YOLO Candidate 1 visual evidence without external LLMs.
    """
    image_bytes = await file.read()
    from ai.validation_service import validate_civic_image
    return await asyncio.to_thread(
        validate_civic_image,
        image_bytes=image_bytes,
        selected_category=selected_category,
        confidence_threshold=conf,
    )

