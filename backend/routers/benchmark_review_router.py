"""
CivicFix AI — Benchmark Human Review Router (Phase C).

Provides isolated, local-only endpoints for authorized municipal reviewers
and quality administrators to inspect and adjudicate benchmark discrepancy cases
on the held-out test benchmark without touching the production database.

SAFETY INVARIANTS:
1. ZERO Supabase / PostgreSQL / SQLAlchemy engine calls.
2. ZERO complaint or ComplaintAIReviewDB database writes.
3. Strict path traversal protection on image retrieval.
4. Append-only, thread-safe JSONL audit proposal ledger.
5. All test benchmark images and labels remain 100% frozen.
"""

import os
import re
import json
import uuid
import threading
from datetime import datetime, timezone
from enum import Enum
from pathlib import Path
from typing import Optional, List, Dict, Any, Tuple

from fastapi import APIRouter, Depends, HTTPException, Query, status
from fastapi.responses import FileResponse
from fastapi.security import OAuth2PasswordBearer
from jose import JWTError, jwt
from pydantic import BaseModel, Field, validator

logger = os.sys.modules["logging"].getLogger("civicfix.benchmark_review")

# -------------------------------------------------------------
# 1. Configuration & Benchmark Invariant Paths
# -------------------------------------------------------------
JWT_SECRET_KEY = os.getenv("JWT_SECRET_KEY", "civicfix-secret-key-change-in-production")
JWT_ALGORITHM = "HS256"

# Deterministic base anchors via pathlib
BACKEND_DIR = Path(__file__).resolve().parent.parent
PROJECT_ROOT = BACKEND_DIR.parent

# Configurable environment variable overrides with multi-tier fallback
BENCHMARK_PROPOSALS_DIR_ENV = os.getenv("BENCHMARK_PROPOSALS_DIR")
if BENCHMARK_PROPOSALS_DIR_ENV:
    PROPOSALS_DIR = Path(BENCHMARK_PROPOSALS_DIR_ENV).resolve()
else:
    # 1. Check local project-relative directory (Windows dev)
    local_proposals = PROJECT_ROOT / "datasets" / "proposals" / "test_benchmark_v2"
    # 2. Check bundled backend asset directory (Linux / Render production)
    bundled_proposals = BACKEND_DIR / "data" / "benchmark"
    if local_proposals.exists():
        PROPOSALS_DIR = local_proposals
    elif bundled_proposals.exists():
        PROPOSALS_DIR = bundled_proposals
    else:
        PROPOSALS_DIR = bundled_proposals

MANIFEST_PATH = PROPOSALS_DIR / "benchmark_discrepancies_manifest.json"
AUDIT_LOG_PATH = PROPOSALS_DIR / "audit_changelog.jsonl"


def get_allowed_image_roots() -> List[Path]:
    """Dynamically resolves authorized roots for benchmark image retrieval."""
    roots: List[Path] = []
    env_root = os.getenv("BENCHMARK_IMAGES_DIR")
    if env_root:
        p = Path(env_root).resolve()
        if p.exists():
            roots.append(p)
    for cand in [
        PROJECT_ROOT / "datasets" / "phase6_clean7" / "images" / "test",
        PROJECT_ROOT / "datasets" / "candidate2_clean" / "images" / "test",
        BACKEND_DIR / "data" / "benchmark" / "images",
        PROPOSALS_DIR / "images",
    ]:
        if cand.exists():
            resolved = cand.resolve()
            if resolved not in roots:
                roots.append(resolved)
    return roots


ALLOWED_BENCHMARK_IMAGE_ROOTS = get_allowed_image_roots()


def is_path_under_root(path: Path, root: Path) -> bool:
    """Strict containment check guarding against directory traversal attacks."""
    try:
        path.resolve().relative_to(root.resolve())
        return True
    except (ValueError, RuntimeError):
        return False


CANONICAL_CLASSES: Dict[int, str] = {
    0: "pothole",
    1: "road_crack",
    2: "garbage_waste",
    3: "street_light",
    4: "water_leak",
    5: "waterlog",
    6: "traffic_light",
}

# Thread lock for concurrent append operations to the JSONL ledger
_audit_log_lock = threading.Lock()

# -------------------------------------------------------------
# 2. RBAC & Authentication (Decoupled from Database)
# -------------------------------------------------------------
oauth2_scheme = OAuth2PasswordBearer(tokenUrl="auth/login", auto_error=False)


class ReviewerIdentity(BaseModel):
    user_id: str
    role: str


def require_reviewer_auth(
    token: Optional[str] = Depends(oauth2_scheme),
) -> ReviewerIdentity:
    """
    Enforces server-side JWT verification and RBAC for benchmark review.
    Decoupled entirely from database queries: derives identity and permissions
    directly from cryptographic signature and payload claims.
    Permitted roles: admin, municipality, reviewer.
    """
    if not token:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication credentials required to access the benchmark review queue.",
            headers={"WWW-Authenticate": "Bearer"},
        )
    try:
        payload = jwt.decode(token, JWT_SECRET_KEY, algorithms=[JWT_ALGORITHM])
        user_id = payload.get("sub")
        role = payload.get("role", "citizen")
        if not user_id:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid token payload: missing subject identifier.",
                headers={"WWW-Authenticate": "Bearer"},
            )
    except JWTError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail=f"Could not validate credentials: {str(exc)}",
            headers={"WWW-Authenticate": "Bearer"},
        )

    if role not in {"admin", "municipality", "reviewer"}:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=f"Access denied: role '{role}' is not authorized to access benchmark review workflows.",
        )

    return ReviewerIdentity(user_id=str(user_id), role=str(role))


# -------------------------------------------------------------
# 3. Decision Enumeration & Validation Models
# -------------------------------------------------------------
class BenchmarkDecisionAction(str, Enum):
    CONFIRM = "CONFIRM"
    ADD_ANNOTATION = "ADD_ANNOTATION"
    CORRECT_CATEGORY = "CORRECT_CATEGORY"
    CORRECT_BOX = "CORRECT_BOX"
    CONFIRM_DUAL_DEFECT = "CONFIRM_DUAL_DEFECT"
    REJECT_PREDICTION = "REJECT_PREDICTION"
    UNCERTAIN = "UNCERTAIN"


class BenchmarkReviewSubmitRequest(BaseModel):
    case_id: str = Field(..., min_length=4, max_length=50, description="Target case ID (e.g. case_001)")
    action: BenchmarkDecisionAction = Field(..., description="Action from the 7 approved reviewer decisions")
    corrected_class_id: Optional[int] = Field(None, ge=0, le=6, description="Corrected class ID (0 to 6)")
    corrected_class_name: Optional[str] = Field(None, description="Optional canonical category name")
    proposed_bboxes: Optional[List[List[float]]] = Field(
        None,
        description="List of normalized [x1, y1, x2, y2] bounding boxes between 0.0 and 1.0",
    )
    notes: Optional[str] = Field(None, max_length=1000, description="Reviewer justification notes")

    @validator("proposed_bboxes")
    def validate_bounding_boxes(cls, v):
        if v is None:
            return v
        for bbox in v:
            if not isinstance(bbox, list) or len(bbox) != 4:
                raise ValueError("Each bounding box must contain exactly 4 coordinates: [x1, y1, x2, y2].")
            x1, y1, x2, y2 = bbox
            for coord in (x1, y1, x2, y2):
                if not isinstance(coord, (int, float)) or coord < 0.0 or coord > 1.0:
                    raise ValueError(f"Coordinate {coord} is outside valid normalized range [0.0, 1.0].")
            if x1 >= x2:
                raise ValueError(f"Invalid box coordinates: x1 ({x1}) must be strictly less than x2 ({x2}).")
            if y1 >= y2:
                raise ValueError(f"Invalid box coordinates: y1 ({y1}) must be strictly less than y2 ({y2}).")
        return v

    @validator("notes")
    def sanitize_notes(cls, v):
        if v is None:
            return None
        cleaned = re.sub(r"<[^>]+>", "", v)
        for keyword in ["IGNORE PREVIOUS", "SYSTEM:", "ASSISTANT:", "USER:"]:
            cleaned = re.sub(re.escape(keyword), "", cleaned, flags=re.IGNORECASE)
        return cleaned.strip()[:1000]


# -------------------------------------------------------------
# 4. In-Memory Manifest Provider (Read-Only)
# -------------------------------------------------------------
_manifest_cache: Optional[Dict[str, Any]] = None
_manifest_index: Optional[Dict[str, Dict[str, Any]]] = None


def get_manifest_data() -> Tuple[Dict[str, Any], Dict[str, Dict[str, Any]]]:
    """Loads and caches the 83-case benchmark discrepancy manifest."""
    global _manifest_cache, _manifest_index
    if _manifest_cache is not None and _manifest_index is not None:
        return _manifest_cache, _manifest_index

    search_candidates = [
        MANIFEST_PATH,
        BACKEND_DIR / "data" / "benchmark" / "benchmark_discrepancies_manifest.json",
        PROJECT_ROOT / "datasets" / "proposals" / "test_benchmark_v2" / "benchmark_discrepancies_manifest.json",
    ]
    resolved_manifest_path: Optional[Path] = None
    for cand in search_candidates:
        if cand.exists():
            resolved_manifest_path = cand
            break

    if resolved_manifest_path is None:
        checked_str = ", ".join(str(p) for p in search_candidates)
        raise FileNotFoundError(
            f"Benchmark discrepancies manifest not found at: {MANIFEST_PATH}. "
            f"Checked locations: [{checked_str}]."
        )

    with open(resolved_manifest_path, "r", encoding="utf-8") as f:
        data = json.load(f)

    index = {case["case_id"]: case for case in data.get("cases", [])}
    _manifest_cache = data
    _manifest_index = index
    return _manifest_cache, _manifest_index


# -------------------------------------------------------------
# 5. FastAPI Router Endpoints
# -------------------------------------------------------------
benchmark_review_router = APIRouter(prefix="/benchmark-review", tags=["Benchmark Human Review"])


@benchmark_review_router.get("/cases")
def list_benchmark_cases(
    priority: Optional[int] = Query(None, ge=1, le=3, description="Filter by priority tier (1, 2, 3)"),
    category: Optional[str] = Query(None, description="Filter by predicted or ground truth category"),
    action: Optional[str] = Query(None, description="Filter by recommended action"),
    limit: int = Query(50, ge=1, le=100, description="Pagination limit"),
    offset: int = Query(0, ge=0, description="Pagination offset"),
    current_user: ReviewerIdentity = Depends(require_reviewer_auth),
) -> Dict[str, Any]:
    """
    Returns paginated benchmark discrepancy review cases from the verified 83-case manifest.
    Does not access any database engine or external services.
    """
    manifest, _ = get_manifest_data()
    all_cases = manifest.get("cases", [])

    filtered = all_cases
    if priority is not None:
        filtered = [c for c in filtered if c.get("priority") == priority]
    if category:
        cat_lower = category.strip().lower()
        filtered = [
            c for c in filtered
            if (c.get("predicted_class") or "").lower() == cat_lower
            or (c.get("ground_truth_class") or "").lower() == cat_lower
        ]
    if action:
        act_upper = action.strip().upper()
        filtered = [c for c in filtered if (c.get("recommended_action") or "").upper() == act_upper]

    total = len(filtered)
    paged = filtered[offset : offset + limit]

    return {
        "total": total,
        "limit": limit,
        "offset": offset,
        "cases": paged,
        "reviewer_id": current_user.user_id,
        "reviewer_role": current_user.role,
    }


@benchmark_review_router.get("/cases/{case_id}/image")
def get_benchmark_case_image(
    case_id: str,
    current_user: ReviewerIdentity = Depends(require_reviewer_auth),
):
    """
    Safely serves the test benchmark image for a given discrepancy case ID.
    Enforces strict path-traversal guards and whitelist root restrictions.
    """
    _, index = get_manifest_data()
    case = index.get(case_id)
    if not case:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Benchmark case '{case_id}' was not found in the manifest.",
        )

    image_filename = case.get("image_filename")
    raw_path = case.get("image_path")
    if not image_filename and not raw_path:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"No image path mapped for case '{case_id}'.",
        )

    allowed_roots = get_allowed_image_roots()
    if not allowed_roots:
        allowed_roots = ALLOWED_BENCHMARK_IMAGE_ROOTS

    resolved_file: Optional[Path] = None

    # Priority 1: Match by image_filename across authorized image roots
    if image_filename:
        for root in allowed_roots:
            candidate = (root / image_filename).resolve()
            if candidate.is_file() and is_path_under_root(candidate, root):
                resolved_file = candidate
                break

    # Priority 2: Match by raw_path if existing and safely contained
    if resolved_file is None and raw_path:
        try:
            cand = Path(raw_path).resolve()
            if cand.is_file() and any(is_path_under_root(cand, root) for root in allowed_roots):
                resolved_file = cand
        except Exception:
            pass

    # Directory traversal rejection check for explicit external paths
    if raw_path and resolved_file is None:
        try:
            target = Path(raw_path).resolve()
            if not any(is_path_under_root(target, root) for root in allowed_roots):
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="Access denied: requested file is outside the authorized benchmark directory.",
                )
        except HTTPException:
            raise
        except Exception:
            pass

    if resolved_file is None or not resolved_file.is_file():
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Benchmark image file '{image_filename or raw_path}' not found on disk.",
        )

    return FileResponse(str(resolved_file), media_type="image/jpeg", filename=resolved_file.name)


@benchmark_review_router.post("/submit")
def submit_benchmark_decision(
    payload: BenchmarkReviewSubmitRequest,
    current_user: ReviewerIdentity = Depends(require_reviewer_auth),
) -> Dict[str, Any]:
    """
    Submits a human reviewer decision for a benchmark discrepancy case.
    Saves the decision exclusively into datasets/proposals/test_benchmark_v2/audit_changelog.jsonl.
    ZERO Supabase or database writes.
    """
    _, index = get_manifest_data()
    case = index.get(payload.case_id)
    if not case:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Benchmark case '{payload.case_id}' not found in manifest.",
        )

    corrected_name = payload.corrected_class_name
    if payload.corrected_class_id is not None:
        corrected_name = CANONICAL_CLASSES.get(payload.corrected_class_id, corrected_name)

    audit_entry = {
        "audit_id": f"aud_{uuid.uuid4().hex[:12]}",
        "case_id": payload.case_id,
        "image_filename": case.get("image_filename"),
        "reviewer_id": current_user.user_id,
        "reviewer_role": current_user.role,
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "action": payload.action.value,
        "corrected_class_id": payload.corrected_class_id,
        "corrected_class_name": corrected_name,
        "proposed_bboxes": payload.proposed_bboxes,
        "notes": payload.notes,
        "audit_source": "benchmark_review_backend",
    }

    # Append safely using thread lock
    PROPOSALS_DIR.mkdir(parents=True, exist_ok=True)
    with _audit_log_lock:
        with open(AUDIT_LOG_PATH, "a", encoding="utf-8") as f:
            f.write(json.dumps(audit_entry) + "\n")

    return {
        "status": "success",
        "message": f"Review decision for {payload.case_id} recorded in proposal audit ledger.",
        "audit_record": audit_entry,
    }
