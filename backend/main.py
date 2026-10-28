import os
import re
import time
import uuid
import random
import secrets
import math
import logging
import base64
import hashlib
import json
import threading
from contextlib import asynccontextmanager
import asyncio
from datetime import datetime, timedelta
from typing import Optional, Dict, Any, List

def _configure_torch_runtime():
    """Configures CPU thread limits safely on first import of torch."""
    try:
        import torch
        torch.set_num_threads(1)
        torch.set_num_interop_threads(1)
    except Exception:
        pass


from collections import defaultdict
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException, UploadFile, File, Form, Depends, status, BackgroundTasks, Header
from fastapi.responses import FileResponse, RedirectResponse
from fastapi.middleware.cors import CORSMiddleware
from fastapi.security import OAuth2PasswordBearer
from pydantic import BaseModel
from sqlalchemy import Column, String, Float, Integer, Boolean, DateTime, Text, create_engine, text, func
from sqlalchemy.orm import declarative_base, sessionmaker, Session
from ai.category_mapping import normalize_app_category
from civic_scoring import (
    evaluate_route_recommendations,
    extract_night_safety_insights,
    extract_route_waterlogging_intelligence,
    extract_corridor_waterlogging_insights,
    is_eligible_complaint_status,
    is_valid_coordinate,
)
from weather_service import (
    fetch_weather_forecast,
    is_valid_weather_coordinate,
)
from city_places_service import (
    fetch_nearby_city_places,
    is_valid_place_coordinate,
    CITY_PLACE_CATEGORIES,
    CITY_PLACES_DISCLAIMER,
)
from PIL import Image, ImageOps
import imagehash
import io
import requests

from passlib.context import CryptContext
from jose import JWTError, jwt

import firebase_admin
from firebase_admin import auth as firebase_auth, credentials, messaging

# ---------------- Load environment variables ----------------
_backend_env_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".env")
load_dotenv(dotenv_path=_backend_env_path, override=False)
load_dotenv()
logging.basicConfig(level=os.getenv("LOG_LEVEL", "INFO").upper())
logger = logging.getLogger("civicfix")

DATABASE_URL = os.getenv("DATABASE_URL")
JWT_SECRET_KEY = os.getenv("JWT_SECRET_KEY")
RESEND_API_KEY = os.getenv("RESEND_API_KEY")
RESEND_FROM_EMAIL = (
    os.getenv("RESEND_FROM_EMAIL", "CivicFix AI <onboarding@resend.dev>").strip()
    or "CivicFix AI <onboarding@resend.dev>"
)
APP_ENV = os.getenv("APP_ENV", "development").strip().lower() or "development"
INITIAL_ADMIN_EMAIL = os.getenv("INITIAL_ADMIN_EMAIL", "").strip().lower()
SUPABASE_URL = os.getenv("SUPABASE_URL", "").strip().rstrip("/")
SUPABASE_SERVICE_ROLE_KEY = os.getenv("SUPABASE_SERVICE_ROLE_KEY", "").strip()
SUPABASE_STORAGE_BUCKET = (
    os.getenv("SUPABASE_STORAGE_BUCKET", "complaint-images").strip() or "complaint-images"
)
COMPLAINT_IMAGES_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data", "complaint_images")
os.makedirs(COMPLAINT_IMAGES_DIR, exist_ok=True)
SEED_DEMO_DATA = os.getenv("SEED_DEMO_DATA", "false").lower() == "true"
from ai.rollout_manager import rollout_manager, ShadowRecord, RolloutState
CIVICFIX_UNIFIED_VALIDATION_ENABLED = rollout_manager.is_unified_validation_enabled()

if not RESEND_API_KEY:
    logger.warning("RESEND_API_KEY is not configured. Email OTP delivery will fail until configured.")

if SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY and SUPABASE_STORAGE_BUCKET:
    logger.info(
        "[CONFIG] Supabase Storage configured (bucket=%s, env=%s)",
        SUPABASE_STORAGE_BUCKET,
        APP_ENV,
    )
elif APP_ENV != "development":
    logger.error(
        "[CONFIG] Supabase Storage is NOT fully configured in %s environment "
        "(url_present=%s, key_present=%s, bucket=%s). "
        "Complaint image uploads will fail until SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are set.",
        APP_ENV,
        bool(SUPABASE_URL),
        bool(SUPABASE_SERVICE_ROLE_KEY),
        SUPABASE_STORAGE_BUCKET,
    )
else:
    logger.warning(
        "[CONFIG] Supabase Storage is not configured (url_present=%s, key_present=%s). "
        "Using local disk storage (%s) for development only.",
        bool(SUPABASE_URL),
        bool(SUPABASE_SERVICE_ROLE_KEY),
        COMPLAINT_IMAGES_DIR,
    )

if not DATABASE_URL:
    raise RuntimeError(
        "DATABASE_URL not found. Make sure you created a .env file in the "
        "backend folder with a Supabase connection string, e.g. "
        "DATABASE_URL=postgresql://postgres:<password>@db.<project-ref>.supabase.co:5432/postgres"
    )

if not JWT_SECRET_KEY:
    raise RuntimeError(
        "JWT_SECRET_KEY not found. Add a line to your .env file like: "
        "JWT_SECRET_KEY=some-long-random-string-here"
    )

JWT_ALGORITHM = "HS256"
ACCESS_TOKEN_EXPIRE_MINUTES = 60 * 24 * 7  # token stays valid for 7 days

# Supabase provides standard PostgreSQL URLs. Keep compatibility with legacy
# postgres:// URLs while explicitly selecting psycopg2 for SQLAlchemy.
if DATABASE_URL.startswith("postgres://"):
    DATABASE_URL = DATABASE_URL.replace("postgres://", "postgresql+psycopg2://", 1)
elif DATABASE_URL.startswith("postgresql://"):
    DATABASE_URL = DATABASE_URL.replace("postgresql://", "postgresql+psycopg2://", 1)

cors_origins_raw = os.getenv("CORS_ORIGINS", "").strip()
if cors_origins_raw:
    CORS_ORIGINS = [origin.strip() for origin in cors_origins_raw.split(",") if origin.strip()]
elif APP_ENV == "development":
    CORS_ORIGINS = ["http://localhost:3000", "http://localhost:5173", "http://127.0.0.1:5173"]
else:
    raise RuntimeError("CORS_ORIGINS must be set in production")

# ---------------- Database setup ----------------
engine = create_engine(
    DATABASE_URL,
    pool_pre_ping=True,
    pool_recycle=int(os.getenv("DB_POOL_RECYCLE", "300")),
    pool_size=int(os.getenv("DB_POOL_SIZE", "5")),
    max_overflow=int(os.getenv("DB_MAX_OVERFLOW", "5")),
)
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
Base = declarative_base()


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


# ---------------- Database tables (models) ----------------
class ComplaintDB(Base):
    __tablename__ = "complaints"

    id = Column(String, primary_key=True, index=True)
    category = Column(String, nullable=False)
    severity = Column(String, default="Medium")
    status = Column(String, default="Submitted", index=True)
    location = Column(String, nullable=False)
    latitude = Column(Float, nullable=False)
    longitude = Column(Float, nullable=False)
    road_damage_score = Column(Integer, default=0)
    image_hash = Column(String, nullable=True)
    image_storage_path = Column(String, nullable=True)
    duplicate_of_complaint_id = Column(String, nullable=True, index=True)
    corroboration_count = Column(Integer, default=0, nullable=False)
    assigned_department_id = Column(String, nullable=True)
    assigned_officer_id = Column(String, nullable=True)
    reporter_user_id = Column(String, nullable=True, index=True)
    reported_at = Column(DateTime, default=datetime.utcnow, index=True)


class NotificationDB(Base):
    __tablename__ = "notifications"

    id = Column(String, primary_key=True, index=True)
    user_id = Column(String, nullable=False, index=True)
    complaint_id = Column(String, nullable=False)
    message = Column(String, nullable=False)
    is_read = Column(Boolean, default=False)
    created_at = Column(DateTime, default=datetime.utcnow)


class DepartmentDB(Base):
    __tablename__ = "departments"

    id = Column(String, primary_key=True, index=True)
    name = Column(String, unique=True, nullable=False)


class OfficerDB(Base):
    __tablename__ = "officers"

    id = Column(String, primary_key=True, index=True)
    name = Column(String, nullable=False)
    phone = Column(String, nullable=True)
    department_id = Column(String, nullable=False)
    assigned_categories = Column(Text, nullable=True)
    user_id = Column(String, nullable=True)
    is_active = Column(Boolean, default=True)


class UserDB(Base):
    __tablename__ = "users"

    id = Column(String, primary_key=True, index=True)
    name = Column(String, nullable=False)
    email = Column(String, unique=True, index=True, nullable=False)
    hashed_password = Column(String, nullable=False)
    is_verified = Column(Boolean, default=False)
    otp_code = Column(String, nullable=True)
    otp_expires_at = Column(DateTime, nullable=True)
    fcm_token = Column(String, nullable=True)
    role = Column(String, nullable=False, default="citizen")
    department_id = Column(String, nullable=True)
    is_active = Column(Boolean, default=True)
    password_reset_otp_hash = Column(String, nullable=True)
    password_reset_otp_expires_at = Column(DateTime, nullable=True)
    password_reset_token_hash = Column(String, nullable=True)
    password_reset_token_expires_at = Column(DateTime, nullable=True)
    created_at = Column(DateTime, default=datetime.utcnow)


class AuditLogDB(Base):
    __tablename__ = "audit_logs"

    id = Column(String, primary_key=True, index=True)
    action = Column(String, nullable=False, index=True)
    actor_id = Column(String, nullable=False, index=True)
    actor_email = Column(String, nullable=True)
    target_id = Column(String, nullable=True, index=True)
    target_type = Column(String, nullable=True)
    details = Column(Text, nullable=True)
    created_at = Column(DateTime, default=datetime.utcnow, nullable=False)


class ComplaintAIReviewDB(Base):
    __tablename__ = "complaint_ai_reviews"

    id = Column(String, primary_key=True, index=True)
    complaint_id = Column(String, index=True, nullable=False)
    status = Column(String, default="PENDING", index=True, nullable=False)
    reason = Column(String, nullable=False)
    created_at = Column(DateTime, default=datetime.utcnow, nullable=False)
    assigned_at = Column(DateTime, nullable=True)
    reviewed_at = Column(DateTime, nullable=True)
    reviewer_id = Column(String, nullable=True, index=True)
    reviewer_role = Column(String, nullable=True)
    ai_category = Column(String, nullable=False)
    final_category = Column(String, nullable=True)
    ai_severity = Column(String, nullable=False)
    final_severity = Column(String, nullable=True)
    final_priority = Column(String, nullable=True)
    human_review_required = Column(Boolean, nullable=True)
    ai_confidence = Column(Float, default=0.0)
    human_confidence = Column(Float, nullable=True)
    ai_reasoning_decision = Column(String, nullable=True)
    final_decision = Column(String, nullable=True)
    ai_feature_snapshot = Column(Text, nullable=True)
    model_version = Column(String, default="civicfix_yolov8n_candidate1")
    validation_version = Column(String, default="unified_v1")
    notes = Column(Text, nullable=True)
    outcome = Column(String, nullable=True)
    correction_source = Column(String, nullable=True)
    audit_metadata = Column(Text, nullable=True)



# ---------------- Password hashing & JWT helpers ----------------
pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")
oauth2_scheme = OAuth2PasswordBearer(tokenUrl="auth/login", auto_error=False)


def hash_password(password: str) -> str:
    return pwd_context.hash(password)


def verify_password(plain_password: str, hashed_password: str) -> bool:
    return pwd_context.verify(plain_password, hashed_password)


def create_access_token(data: dict) -> str:
    to_encode = data.copy()
    expire = datetime.utcnow() + timedelta(minutes=ACCESS_TOKEN_EXPIRE_MINUTES)
    to_encode.update({"exp": expire})
    return jwt.encode(to_encode, JWT_SECRET_KEY, algorithm=JWT_ALGORITHM)


def generate_otp() -> str:
    return f"{random.randint(0, 999999):06d}"


def generate_secure_otp() -> str:
    """Cryptographically secure six-digit OTP for password resets."""
    return f"{secrets.randbelow(1_000_000):06d}"


def send_resend_email(to_email: str, subject: str, body: str):
    """Send an email through Resend's HTTPS API."""
    if not RESEND_API_KEY:
        logger.error("Email delivery skipped: RESEND_API_KEY is not configured")
        raise RuntimeError("RESEND_API_KEY is not configured")

    try:
        response = requests.post(
            "https://api.resend.com/emails",
            headers={
                "Authorization": f"Bearer {RESEND_API_KEY}",
                "Content-Type": "application/json",
            },
            json={
                "from": RESEND_FROM_EMAIL,
                "to": [to_email],
                "subject": subject,
                "text": body,
            },
            timeout=15,
        )
    except requests.RequestException as exc:
        logger.error("Resend email request failed: %s", exc)
        raise RuntimeError("Email delivery service is unavailable") from exc

    if not response.ok:
        try:
            error_details = response.json()
        except ValueError:
            error_details = response.text

        logger.error(
            "Resend email failed: status=%s response=%s",
            response.status_code,
            error_details,
        )
        raise RuntimeError(
            f"Email delivery failed with status {response.status_code}"
        )


def send_otp_email(to_email: str, otp_code: str):
    subject = "Your CivicFix AI Verification Code"
    body = (
        f"Hi,\n\n"
        f"Your CivicFix AI verification code is: {otp_code}\n\n"
        f"This code will expire in 10 minutes. If you did not request this, "
        f"you can safely ignore this email.\n\n"
        f"- CivicFix AI Team"
    )
    try:
        send_resend_email(to_email, subject, body)
        logger.info("Verification OTP email dispatched successfully.")
    except Exception as exc:
        logger.error("Verification OTP email dispatch failed: %s", exc)
        raise


def send_password_reset_otp_email(to_email: str, otp_code: str):
    """Send a password-reset OTP through Resend's HTTPS API."""
    subject = "Your CivicFix AI Password Reset Code"
    body = (
        "Hi,\n\n"
        f"Your CivicFix AI password reset code is: {otp_code}\n\n"
        "This code expires in 10 minutes. If you did not request a password "
        "reset, you can safely ignore this email.\n\n"
        "- CivicFix AI Team"
    )
    try:
        send_resend_email(to_email, subject, body)
        logger.info("Password reset OTP email dispatched successfully.")
    except Exception as exc:
        logger.error("Password reset OTP email dispatch failed: %s", exc)
        raise


def get_current_user(
    token: Optional[str] = Depends(oauth2_scheme), db: Session = Depends(get_db)
) -> UserDB:
    credentials_exception = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Could not validate credentials",
        headers={"WWW-Authenticate": "Bearer"},
    )
    if token is None:
        raise credentials_exception
    try:
        payload = jwt.decode(token, JWT_SECRET_KEY, algorithms=[JWT_ALGORITHM])
        user_id: str = payload.get("sub")
        if user_id is None:
            raise credentials_exception
    except JWTError:
        raise credentials_exception

    user = db.query(UserDB).filter(UserDB.id == user_id).first()
    if user is None:
        raise credentials_exception
    return user


def get_current_user_optional(
    token: Optional[str] = Depends(oauth2_scheme), db: Session = Depends(get_db)
) -> Optional[UserDB]:
    """Same as get_current_user, but returns None instead of raising when
    there's no (or an invalid) token — for endpoints usable by guests too."""
    if token is None:
        return None
    try:
        payload = jwt.decode(token, JWT_SECRET_KEY, algorithms=[JWT_ALGORITHM])
        user_id: str = payload.get("sub")
        if user_id is None:
            return None
    except JWTError:
        return None
    return db.query(UserDB).filter(UserDB.id == user_id).first()


def require_municipality_user(current_user: UserDB = Depends(get_current_user)) -> UserDB:
    """Require a municipality staff member, reviewer, or administrator for mutations."""
    if current_user.role not in {"admin", "municipality", "reviewer"}:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Municipality access required")
    return current_user


def require_admin_user(current_user: UserDB = Depends(get_current_user)) -> UserDB:
    """Require an administrator for administrative mutations."""
    if current_user.role != "admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Administrator access required to perform this action.",
        )
    return current_user


def create_notification(db: Session, user_id: str, complaint_id: str, message: str):
    """Creates an in-app notification for a user, if they're a real
    (logged-in) reporter. Guests never have a user_id, so nothing happens.
    Also sends a real push notification if the user has a registered
    device (fcm_token)."""
    if not user_id:
        return
    notif = NotificationDB(
        id=str(uuid.uuid4()),
        user_id=user_id,
        complaint_id=complaint_id,
        message=message,
        is_read=False,
        created_at=datetime.utcnow(),
    )
    db.add(notif)
    db.commit()

    user = db.query(UserDB).filter(UserDB.id == user_id).first()
    if user and user.fcm_token:
        send_push_notification(
            fcm_token=user.fcm_token,
            title="CivicFix AI Update",
            body=message,
            data={
                "notification_id": str(notif.id),
                "complaint_id": str(complaint_id or ""),
            },
        )


# ---------------- Duplicate detection helpers ----------------
def haversine_distance_meters(lat1, lon1, lat2, lon2) -> float:
    """Straight-line distance between two GPS points, in meters."""
    R = 6371000  # Earth's radius in meters
    phi1, phi2 = math.radians(lat1), math.radians(lat2)
    d_phi = math.radians(lat2 - lat1)
    d_lambda = math.radians(lon2 - lon1)
    a = (
        math.sin(d_phi / 2) ** 2
        + math.cos(phi1) * math.cos(phi2) * math.sin(d_lambda / 2) ** 2
    )
    c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))
    return R * c


def normalize_category_name(cat: Optional[str]) -> str:
    """
    Normalizes category variations to a canonical string using the authoritative
    ai.category_mapping.normalize_app_category implementation.
    Preserves backward compatibility for all callers.
    """
    return normalize_app_category(cat)


# In-memory tracking for corroborator user IDs and retry tokens (process-lifetime safety)
_corroborator_user_cache: Dict[str, set] = defaultdict(set)
_submission_retry_cache: Dict[str, set] = defaultdict(set)


def should_increment_corroboration(
    existing: ComplaintDB,
    current_user: Optional[UserDB],
    new_hash: Any,
    latitude: float,
    longitude: float,
    submission_token: Optional[str] = None,
) -> bool:
    """
    Determines whether a duplicate complaint submission represents an independent
    citizen report that should increment corroboration_count, or a repeated request /
    retry from the same reporter that should not.
    """
    complaint_id = existing.id

    # 1. Idempotency Key / Request ID check
    if submission_token:
        if submission_token in _submission_retry_cache[complaint_id]:
            logger.info("Duplicate submission identified as retry via submission token: %s", submission_token)
            return False
        _submission_retry_cache[complaint_id].add(submission_token)

    # 2. Authenticated reporter comparison
    if current_user and existing.reporter_user_id:
        if str(current_user.id) == str(existing.reporter_user_id):
            # Same reporter resubmitting or retrying their own complaint
            logger.info("Duplicate submission from original reporter %s; corroboration not incremented", current_user.id)
            return False

        # Different authenticated reporter
        if str(current_user.id) in _corroborator_user_cache[complaint_id]:
            # This user already corroborated this complaint
            logger.info("Reporter %s already corroborated complaint %s; retry detected", current_user.id, complaint_id)
            return False

        # Independent citizen corroborating for the first time
        _corroborator_user_cache[complaint_id].add(str(current_user.id))
        return True

    # 3. Authenticated user corroborating an anonymous complaint
    if current_user and existing.reporter_user_id is None:
        if str(current_user.id) in _corroborator_user_cache[complaint_id]:
            return False
        _corroborator_user_cache[complaint_id].add(str(current_user.id))
        return True

    # 4. Anonymous user against a known reporter's complaint
    if current_user is None and existing.reporter_user_id is not None:
        # Missing reporter identity: cannot assume this is a different citizen
        logger.info("Anonymous duplicate submission for complaint %s with known author; corroboration not incremented", complaint_id)
        return False

    # 5. Both submissions are unauthenticated (legacy guest flow)
    # Distinguish first duplicate from repeated retries using visual/spatial fingerprint
    fingerprint = f"{str(new_hash)}_{round(latitude, 4)}_{round(longitude, 4)}"
    if fingerprint in _submission_retry_cache[complaint_id]:
        logger.info("Anonymous duplicate identified as retry via visual/spatial fingerprint")
        return False

    _submission_retry_cache[complaint_id].add(fingerprint)
    return True


DUPLICATE_DISTANCE_METERS = 100  # how close two reports must be
DUPLICATE_HASH_MAX_DIFFERENCE = 12  # how similar the images must be (lower = stricter)


def find_duplicate_candidate(
    db: Session,
    new_hash: Any,
    category: str,
    latitude: float,
    longitude: float,
) -> Optional[Dict[str, Any]]:
    """
    Finds credible potential duplicate or recurring complaints.
    A complaint is considered a duplicate candidate ONLY IF:
      1. Category matches (via normalize_category_name).
      2. Distance is within DUPLICATE_DISTANCE_METERS (100m).
      3. Image perceptual hash difference is within DUPLICATE_HASH_MAX_DIFFERENCE (<= 12).

    Location alone is NEVER used to declare a duplicate.
    Rejected complaints are strictly excluded from candidates.
    Resolved complaints are evaluated as recurring issues (is_resolved=True, is_potential_duplicate=False).
    Active complaints (Submitted, Pending, In Progress) are evaluated as potential duplicates (is_potential_duplicate=True).

    If multiple candidates qualify, active complaints are prioritized over resolved,
    followed by shortest distance, then lowest hash difference.
    """
    normalized_category = normalize_category_name(category)

    # Exclude Rejected complaints from duplicate candidates
    candidates = (
        db.query(ComplaintDB)
        .filter(ComplaintDB.status != "Rejected")
        .filter(ComplaintDB.image_hash.isnot(None))
        .all()
    )

    matches = []
    for existing in candidates:
        if normalize_category_name(existing.category) != normalized_category:
            continue

        distance = haversine_distance_meters(
            latitude, longitude, existing.latitude, existing.longitude
        )
        if distance > DUPLICATE_DISTANCE_METERS:
            continue

        try:
            existing_hash = imagehash.hex_to_hash(existing.image_hash)
            hash_difference = int(new_hash - existing_hash)
        except Exception:
            continue

        if hash_difference <= DUPLICATE_HASH_MAX_DIFFERENCE:
            is_resolved = (existing.status == "Resolved")
            matches.append({
                "complaint": existing,
                "distance": round(distance, 1),
                "hash_difference": hash_difference,
                "is_resolved": is_resolved,
                "is_potential_duplicate": not is_resolved,
            })

    if not matches:
        return None

    # Prioritize active candidates first, then closest distance, then smallest hash diff
    matches.sort(key=lambda m: (1 if m["is_resolved"] else 0, m["distance"], m["hash_difference"]))
    best = matches[0]
    return {
        "complaint": best["complaint"],
        "distance_meters": best["distance"],
        "hash_difference": int(best["hash_difference"]),
        "is_resolved": best["is_resolved"],
        "is_potential_duplicate": best["is_potential_duplicate"],
    }


# ---------------- Road proximity validation ----------------

ROAD_VALIDATION_RADIUS_METERS = 100
ROAD_VALIDATION_MAX_DISTANCE_METERS = 75

# ---------------- Nearby roads (OSRM only) ----------------
# Road candidates (name, coordinates) come from OSRM — the same
# Render-compatible service already used by /validate-road-location —
# sampled at the center point plus 4 cardinal directions (N/E/S/W) at
# NEARBY_ROADS_RADIUS_METERS, instead of relying on a single /nearest
# call (which mostly returns clustered points along one road).
# Overpass, Mapbox, public Nominatim, and LocationIQ were all evaluated
# and rejected: Overpass is blocked from Render, Mapbox requires a
# billing card, public Nominatim's usage policy forbids the directional
# "grid" query pattern this feature needs, and LocationIQ's road
# classification/name data is too sparse for the residential/gali roads
# this app actually needs to cover (small-town OSM tagging gaps) to be
# worth the extra external calls. road_type is therefore kept as an
# honest generic "road" rather than a fabricated classification.
NEARBY_ROADS_RADIUS_METERS = 300
NEARBY_ROADS_MAX_RESULTS = 5  # STEP 4: was 8 — too many near-duplicate
                               # candidates ("Unnamed road" x 4-5) confused
                               # users. Capped to the 5 nearest genuinely
                               # distinct candidates after STEP 5 dedup.

# NAMING INVESTIGATION — RESOLVED, REVERTED TO 5-CALL DESIGN.
# Two attempts were made to fix "Unnamed road" results:
#   1. Raised per-point `number` (5->10, 3->6) on the original 4-bearing
#      grid — did not help.
#   2. Widened the grid to 8 bearings (9 OSRM calls total) — NOT proven
#      necessary before being tested against ground truth.
# Direct verification against OSRM itself for a real tested location
# (30.289913, 78.1067287) settled this: querying OSRM's /nearest
# directly with number=10 returned 10 waypoints, and EVERY one had
# name:"" — at distances of ~1.5m up to ~49m, i.e. well within the
# original 300m radius and found by the CENTER sample alone, with no
# extra bearings needed. The underlying OSM data genuinely has no name
# tagged on the nearest ways at this location — this is a real-world OSM
# coverage gap, not a bug in our extraction, dedup, or sampling grid.
# Since the actual bottleneck is missing OSM data (which no amount of
# additional OSRM sampling can fix — the data isn't there to find),
# the 8-direction/9-call experiment bought no naming benefit and only
# cost extra requests/latency. Reverted to the lightweight, original
# 5-call design: 1 center + 4 cardinal directions (N/E/S/W).
NEARBY_ROADS_CENTER_SAMPLE_COUNT = 5
NEARBY_ROADS_DIRECTIONAL_SAMPLE_COUNT = 3
NEARBY_ROADS_BEARINGS = (0, 90, 180, 270)  # N, E, S, W

# STEP 5: how close two UNNAMED candidates must be to EACH OTHER (not to
# the user) before they're treated as the same physical road/segment.
# OSRM /nearest often returns several waypoints that all snap to the same
# short residential segment, just a few meters apart — that's noise, not
# distinct roads. 15m is deliberately small relative to:
#   - the 300m sampling radius these candidates come from
#   - typical real-world separation between two distinct residential
#     roads/galis or two sides of an intersection
# so it merges repeated samples of one segment without merging genuinely
# separate parallel or intersecting roads. Named roads are unaffected —
# they still dedupe by name only, regardless of distance (unchanged).
UNNAMED_ROAD_MERGE_RADIUS_METERS = 15.0

# ---------------- STEP 7: Nearby-place context for unnamed roads ----------------
# Vision: when an official OSRM road name isn't available, describe the
# road by its genuine spatial relationship to a real, recognizable nearby
# place ("Road near Graphic Era") instead of leaving a bare "Unnamed
# road" — but NEVER fabricate the relationship. A single Geoapify Places
# query (not one call per road, not one per category) fetches real named
# places around the user's GPS point; matching to a specific road
# candidate is then done entirely in-memory using real distances.
GEOAPIFY_PLACES_URL = "https://api.geoapify.com/v2/places"
GEOAPIFY_TIMEOUT_SECONDS = 6
NEARBY_PLACES_SEARCH_RADIUS_METERS = 400  # slightly wider than the 300m
                                            # road radius so a landmark
                                            # just outside 300m can still
                                            # be considered for a road
                                            # candidate that is itself
                                            # within 300m of the user
MAX_PLACE_DISTANCE_FOR_ROAD_LABEL_METERS = 120  # how close a place must
                                                  # be to THIS SPECIFIC
                                                  # road candidate's own
                                                  # coordinate (not the
                                                  # user's GPS point)
                                                  # before it counts as a
                                                  # genuine match —
                                                  # deliberately tight so
                                                  # a famous-but-far
                                                  # landmark is never used
                                                  # just because it's
                                                  # well known
NEARBY_PLACES_MAX_RESULTS = 8  # cap on place markers returned/shown

# Verified Geoapify categories -> (category label, priority).
# Only real, explicitly named places matching these categories are considered.
# Priority is used only as a tie-break when a road is equidistant between categories.
_GEOAPIFY_CATEGORY_PRIORITY = {
    "education.university": ("university", 1),
    "education.college": ("university", 1),
    "healthcare.hospital": ("hospital", 2),
    "education.school": ("school", 3),
    "public_transport.bus": ("transport", 4),
    "public_transport.train": ("transport", 4),
    "commercial.marketplace": ("market", 5),
    "commercial.shopping_mall": ("mall", 6),
    "service.vehicle.fuel": ("fuel", 7),
    "catering.restaurant": ("restaurant", 8),
    "catering.fast_food": ("restaurant", 8),
}

GEOAPIFY_CATEGORIES_PARAM = ",".join(_GEOAPIFY_CATEGORY_PRIORITY.keys())


def fetch_nearby_named_places(latitude: float, longitude: float):
    """
    ONE batched Geoapify Places API query for real, named, recognizable places around
    the user's GPS point — used only to give unnamed roads honest spatial
    context ("Road near X"), never to invent a name. Returns [] (not an
    exception) on ANY failure — missing API key, network error, timeout, malformed
    response — so a data-source problem here can never break
    /nearby-roads or force a fabricated label; the feature simply no-ops
    back to "Unnamed road".
    """
    api_key = os.getenv("GEOAPIFY_API_KEY")
    if not api_key:
        logger.warning(
            "Nearby-places Geoapify lookup skipped: GEOAPIFY_API_KEY environment "
            "variable is not set — feature will no-op"
        )
        return []

    params = {
        "categories": GEOAPIFY_CATEGORIES_PARAM,
        "filter": f"circle:{longitude},{latitude},{NEARBY_PLACES_SEARCH_RADIUS_METERS}",
        "limit": 20,
        "apiKey": api_key,
    }

    try:
        response = requests.get(
            GEOAPIFY_PLACES_URL,
            params=params,
            timeout=GEOAPIFY_TIMEOUT_SECONDS,
            headers={"User-Agent": "CivicFix/1.0 civic-reporting-app"},
        )
        if response.status_code != 200:
            logger.warning(
                "Nearby-places Geoapify query failed: HTTP %s — feature will no-op (roads keep "
                "existing name/Unnamed-road behavior)",
                response.status_code,
            )
            return []
        data = response.json()
    except requests.Timeout:
        logger.warning(
            "Nearby-places Geoapify query failed at stage=timeout — feature will no-op"
        )
        return []
    except requests.RequestException as exc:
        logger.warning(
            "Nearby-places Geoapify query failed at stage=request (%s) — feature will no-op",
            type(exc).__name__,
        )
        return []
    except ValueError:
        logger.warning(
            "Nearby-places Geoapify query failed at stage=json_parse — feature will no-op"
        )
        return []

    features = data.get("features") or []
    places = []
    for feat in features:
        props = feat.get("properties") or {}
        name = (props.get("name") or "").strip()
        if not name:
            continue

        place_categories = props.get("categories") or []
        if isinstance(place_categories, str):
            place_categories = [place_categories]

        category = None
        priority = 99
        for cat in place_categories:
            if cat in _GEOAPIFY_CATEGORY_PRIORITY:
                cat_label, cat_prio = _GEOAPIFY_CATEGORY_PRIORITY[cat]
                if cat_prio < priority:
                    category = cat_label
                    priority = cat_prio

        if category is None:
            continue

        place_lat = props.get("lat")
        place_lon = props.get("lon")
        if place_lat is None or place_lon is None:
            geom = feat.get("geometry") or {}
            coords = geom.get("coordinates")
            if coords and len(coords) >= 2:
                place_lon, place_lat = coords[0], coords[1]

        if place_lat is None or place_lon is None:
            continue

        try:
            place_lat_f = float(place_lat)
            place_lon_f = float(place_lon)
        except (ValueError, TypeError):
            continue

        distance = haversine_distance_meters(latitude, longitude, place_lat_f, place_lon_f)
        places.append({
            "name": name,
            "category": category,
            "priority": priority,
            "latitude": place_lat_f,
            "longitude": place_lon_f,
            "distance_meters": round(distance, 1),
        })

    logger.warning(
        "Nearby-places Geoapify diagnostic: status=%s raw_features_count=%s parsed_places_count=%s",
        response.status_code,
        len(features),
        len(places),
    )

    # Dedup by name (a place can appear with slightly different categories/features)
    # — keep the closest copy.
    deduped_by_name = {}
    for place in places:
        key = place["name"].lower()
        existing = deduped_by_name.get(key)
        if existing is None or place["distance_meters"] < existing["distance_meters"]:
            deduped_by_name[key] = place

    result = sorted(deduped_by_name.values(), key=lambda p: p["distance_meters"])
    return result[:NEARBY_PLACES_MAX_RESULTS]


def find_nearest_place_for_road(road_latitude, road_longitude, places):
    """
    For ONE specific road candidate, finds the closest real named place
    from `places` that is within MAX_PLACE_DISTANCE_FOR_ROAD_LABEL_METERS
    of THAT ROAD'S own coordinate (not the user's GPS point). This is
    what makes the association geographically genuine rather than "this
    place is famous nearby somewhere, so use it for every road". Returns
    None if nothing qualifies — the caller must then fall back to
    "Unnamed road", never fabricate one.
    """
    best = None
    best_distance = None
    for place in places:
        distance = haversine_distance_meters(
            road_latitude, road_longitude, place["latitude"], place["longitude"]
        )
        if distance > MAX_PLACE_DISTANCE_FOR_ROAD_LABEL_METERS:
            continue
        if best is None or distance < best_distance:
            best = place
            best_distance = distance
    return best


def destination_point(lat: float, lon: float, bearing_degrees: float, distance_meters: float):
    """Given a start point, bearing, and distance, compute the resulting
    lat/lon — used to sample a handful of points around the user's GPS
    location for OSRM road lookups."""
    R = 6371000.0
    lat1 = math.radians(lat)
    lon1 = math.radians(lon)
    brng = math.radians(bearing_degrees)
    d_by_r = distance_meters / R

    lat2 = math.asin(
        math.sin(lat1) * math.cos(d_by_r)
        + math.cos(lat1) * math.sin(d_by_r) * math.cos(brng)
    )
    lon2 = lon1 + math.atan2(
        math.sin(brng) * math.sin(d_by_r) * math.cos(lat1),
        math.cos(d_by_r) - math.sin(lat1) * math.sin(lat2),
    )
    return math.degrees(lat2), math.degrees(lon2)


def osrm_nearest_waypoints(lat: float, lon: float, number: int):
    """Call OSRM /nearest for a single sample point. Returns a list of
    waypoints on success, or None if the call itself failed (network/
    timeout) — as opposed to an empty list, which means OSRM answered
    but found nothing."""
    osrm_url = f"https://router.project-osrm.org/nearest/v1/driving/{lon},{lat}"
    try:
        response = requests.get(
            osrm_url,
            params={"number": number},
            timeout=6,
            headers={"User-Agent": "CivicFix/1.0 civic-reporting-app"},
        )
        response.raise_for_status()
        data = response.json()
    except requests.RequestException as exc:
        logger.warning("Nearby-roads OSRM sample call failed: %s", exc)
        return None

    if data.get("code") != "Ok":
        return []

    return data.get("waypoints") or []

# Real drivable/public-road highway types.
# Footpaths, cycleways, paths, tracks, etc. are intentionally excluded.
ROAD_HIGHWAY_REGEX = (
    "motorway|trunk|primary|secondary|tertiary|"
    "unclassified|residential|living_street|service|"
    "motorway_link|trunk_link|primary_link|"
    "secondary_link|tertiary_link"
)


def point_to_segment_distance_meters(
    point_lat: float,
    point_lon: float,
    a_lat: float,
    a_lon: float,
    b_lat: float,
    b_lon: float,
) -> float:
    """
    Approximate shortest distance from a GPS point to a road segment.
    Accurate enough for a 50 m road-proximity check.
    """

    lat_scale = 111_320.0
    lon_scale = 111_320.0 * math.cos(math.radians(point_lat))

    px = 0.0
    py = 0.0

    ax = (a_lon - point_lon) * lon_scale
    ay = (a_lat - point_lat) * lat_scale

    bx = (b_lon - point_lon) * lon_scale
    by = (b_lat - point_lat) * lat_scale

    dx = bx - ax
    dy = by - ay

    segment_length_sq = dx * dx + dy * dy

    if segment_length_sq == 0:
        return math.sqrt(ax * ax + ay * ay)

    t = -(ax * dx + ay * dy) / segment_length_sq
    t = max(0.0, min(1.0, t))

    closest_x = ax + t * dx
    closest_y = ay + t * dy

    return math.sqrt(
        closest_x * closest_x +
        closest_y * closest_y
    )


def find_nearest_road(latitude: float, longitude: float) -> dict:
    """
    Find the nearest drivable/public road using OSRM.

    Returns:
        {
            "near_road": bool,
            "distance_meters": float | None,
            "road_name": str | None
        }
    """

    osrm_url = (
        "https://router.project-osrm.org/"
        f"nearest/v1/driving/{longitude},{latitude}"
    )

    try:
        response = requests.get(
            osrm_url,
            params={
                "number": 1,
            },
            timeout=6,
            headers={
                "User-Agent": "CivicFix/1.0 civic-reporting-app",
            },
        )

        response.raise_for_status()
        data = response.json()

    except requests.RequestException as exc:
        logger.warning(
            "Road validation service unavailable: %s",
            exc,
        )
        raise RuntimeError(
            "Road location verification is temporarily unavailable. "
            "Please try again."
        ) from exc

    if data.get("code") != "Ok":
        logger.warning(
            "OSRM road lookup returned code: %s",
            data.get("code"),
        )
        return {
            "near_road": False,
            "distance_meters": None,
            "road_name": None,
        }

    waypoints = data.get("waypoints") or []

    if not waypoints:
        return {
            "near_road": False,
            "distance_meters": None,
            "road_name": None,
        }

    nearest = waypoints[0]

    distance = nearest.get("distance")
    road_name = nearest.get("name")

    if distance is None:
        return {
            "near_road": False,
            "distance_meters": None,
            "road_name": road_name,
        }

    distance = float(distance)

    return {
        "near_road": distance <= ROAD_VALIDATION_MAX_DISTANCE_METERS,
        "distance_meters": distance,
        "road_name": road_name or "nearby road",
    }

# ---------------- Firebase Admin SDK (for real push notifications) ----------------
FIREBASE_CRED_PATH = os.getenv(
    "FIREBASE_CREDENTIALS_PATH",
    os.path.join(os.path.dirname(__file__), "firebase-service-account.json"),
)
firebase_app = None


def initialize_firebase_admin():
    """Initialize Firebase Admin once at startup, failing closed if unavailable."""
    global firebase_app
    if firebase_app is not None:
        return firebase_app
    if not os.path.isfile(FIREBASE_CRED_PATH):
        raise RuntimeError(
            "Firebase Admin credentials file was not found at "
            "FIREBASE_CREDENTIALS_PATH."
        )
    try:
        cred = credentials.Certificate(FIREBASE_CRED_PATH)
        try:
            firebase_app = firebase_admin.get_app()
        except ValueError:
            firebase_app = firebase_admin.initialize_app(cred)
    except Exception as exc:
        raise RuntimeError(
            "Firebase Admin initialization failed "
            f"({type(exc).__name__}). Check FIREBASE_CREDENTIALS_PATH."
        ) from exc
    logger.info("[STARTUP] Firebase initialization complete (credentials loaded)")
    return firebase_app


def send_push_notification(fcm_token: Optional[str], title: str, body: str, data: Optional[dict] = None):
    """Sends a real push notification to a device via Firebase Cloud
    Messaging with AndroidConfig for custom sound 'stay_interstellar' and channel
    'civicfix_custom_alerts_v3'. Silently does nothing if Firebase isn't configured
    or the user has no token."""
    if not firebase_app or not fcm_token:
        return
    try:
        android_config = messaging.AndroidConfig(
            priority="high",
            notification=messaging.AndroidNotification(
                channel_id="civicfix_custom_alerts_v3",
                sound="stay_interstellar",
                default_sound=False,
            ),
        )
        str_data = {
            "title": str(title),
            "body": str(body),
            "channel_id": "civicfix_custom_alerts_v3",
            "sound": "stay_interstellar",
            **({str(k): str(v) for k, v in data.items()} if data else {}),
        }
        message = messaging.Message(
            notification=messaging.Notification(title=title, body=body),
            android=android_config,
            data=str_data,
            token=fcm_token,
        )
        response = messaging.send(message)
        logger.info(
            "FCM push notification sent successfully: message_id=%s, channel=%s, sound=%s, token_prefix=%s...",
            response,
            "civicfix_custom_alerts_v3",
            "stay_interstellar",
            fcm_token[:8] if len(fcm_token) >= 8 else "short",
        )
    except Exception as e:
        # Don't let a push failure break the API request — just log it.
        logger.warning("Push notification failed for token_prefix=%s...: %s (%s)", fcm_token[:8] if len(fcm_token) >= 8 else "short", type(e).__name__, e)


def _infer_image_media_type(filename_or_path: Optional[str], content_type: Optional[str] = None) -> str:
    """Resolve an accurate image MIME type without falling back to generic octet-stream."""
    if content_type:
        ct_clean = content_type.split(";")[0].strip().lower()
        if ct_clean.startswith("image/"):
            return ct_clean
    ext = os.path.splitext(filename_or_path or "")[1].lower()
    if ext == ".png":
        return "image/png"
    if ext == ".webp":
        return "image/webp"
    if ext in (".heic", ".heif"):
        return "image/heic"
    return "image/jpeg"


def store_complaint_image(image_bytes: bytes, filename: str, content_type: Optional[str]) -> Optional[str]:
    """
    Persist an uploaded image to private Supabase Storage (when configured or in production)
    and to local disk cache. Fails closed with RuntimeError if required remote storage fails
    or if production storage configuration is missing.
    """
    if not image_bytes:
        raise ValueError("Cannot persist empty image payload")

    raw_base = os.path.basename(filename or "image.jpg").strip() or "image.jpg"
    safe_name = re.sub(r"[^A-Za-z0-9._-]", "_", raw_base)
    if not os.path.splitext(safe_name)[1]:
        safe_name = f"{safe_name}.jpg"
    date_path = datetime.utcnow().strftime("%Y/%m/%d")
    unique_name = f"{uuid.uuid4()}-{safe_name}"
    object_path = f"complaints/{date_path}/{unique_name}"
    resolved_content_type = _infer_image_media_type(safe_name, content_type)

    supabase_configured = bool(SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY and SUPABASE_STORAGE_BUCKET)
    remote_required = supabase_configured or (APP_ENV != "development")
    if APP_ENV != "development" and not supabase_configured:
        raise RuntimeError(
            "Failed to persist citizen visual evidence: Supabase Storage configuration "
            "(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, SUPABASE_STORAGE_BUCKET) is required in production."
        )

    local_persisted = False
    local_dir = os.path.join(COMPLAINT_IMAGES_DIR, date_path)
    os.makedirs(local_dir, exist_ok=True)
    local_file_path = os.path.join(local_dir, unique_name)
    try:
        with open(local_file_path, "wb") as f:
            f.write(image_bytes)
        local_persisted = True
    except Exception as exc:
        logger.error("Local complaint image write failed for '%s': %s", local_file_path, exc)

    remote_persisted = False
    remote_error_detail = None
    if supabase_configured:
        try:
            response = requests.post(
                f"{SUPABASE_URL}/storage/v1/object/{SUPABASE_STORAGE_BUCKET}/{object_path}",
                data=image_bytes,
                headers={
                    "Authorization": f"Bearer {SUPABASE_SERVICE_ROLE_KEY}",
                    "apikey": SUPABASE_SERVICE_ROLE_KEY,
                    "Content-Type": resolved_content_type,
                    "x-upsert": "false",
                },
                timeout=15,
            )
            if not response.ok:
                remote_error_detail = f"HTTP {response.status_code}: {(response.text or '')[:200]}"
                response.raise_for_status()
            remote_persisted = True
        except Exception as exc:
            if not remote_error_detail:
                remote_error_detail = f"{type(exc).__name__}: {exc}"
            logger.error(
                "Supabase Storage upload failed for bucket='%s' object='%s': %s",
                SUPABASE_STORAGE_BUCKET,
                object_path,
                remote_error_detail,
            )

    if remote_required and not remote_persisted:
        if local_persisted and os.path.isfile(local_file_path):
            try:
                os.remove(local_file_path)
            except OSError:
                pass
        raise RuntimeError(
            "Failed to persist citizen visual evidence to Supabase Storage "
            f"(bucket='{SUPABASE_STORAGE_BUCKET}', path='{object_path}'): "
            f"{remote_error_detail or 'remote upload did not succeed'}"
        )

    if not local_persisted and not remote_persisted:
        raise RuntimeError(
            "Failed to persist citizen visual evidence: local disk write and remote storage upload both failed."
        )

    return object_path


def fetch_supabase_storage_object(object_path: str) -> Optional[tuple[bytes, str]]:
    """
    Safely retrieves an authentic image object from private Supabase Storage using service-role credentials.
    Returns (bytes, content_type) if found, None if genuinely missing (404 / NoSuchKey) or unconfigured,
    and raises HTTPException(503) on temporary storage/network/auth errors.
    """
    if not SUPABASE_URL or not SUPABASE_SERVICE_ROLE_KEY or not SUPABASE_STORAGE_BUCKET or not object_path:
        return None
    clean_path = object_path.lstrip("/")
    url = f"{SUPABASE_URL}/storage/v1/object/{SUPABASE_STORAGE_BUCKET}/{clean_path}"
    try:
        resp = requests.get(
            url,
            headers={
                "Authorization": f"Bearer {SUPABASE_SERVICE_ROLE_KEY}",
                "apikey": SUPABASE_SERVICE_ROLE_KEY,
            },
            timeout=15,
        )
    except requests.RequestException as exc:
        logger.warning(
            "Supabase Storage network/timeout error for bucket='%s' object='%s': %s",
            SUPABASE_STORAGE_BUCKET,
            clean_path,
            type(exc).__name__,
        )
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Temporary storage service error while retrieving complaint image.",
        ) from exc

    if resp.status_code == 200 and resp.content:
        content_type = _infer_image_media_type(clean_path, resp.headers.get("content-type"))
        return resp.content, content_type

    body_text = (resp.text or "").lower()
    if resp.status_code == 404 or (
        resp.status_code == 400
        and any(
            marker in body_text
            for marker in ("not_found", "nosuchkey", "object not found", '"statuscode":"404"', '"statuscode": "404"')
        )
        and "bucket not found" not in body_text
    ):
        return None

    logger.error(
        "Supabase Storage error for bucket='%s' object='%s': status=%s body=%s",
        SUPABASE_STORAGE_BUCKET,
        clean_path,
        resp.status_code,
        (resp.text or "")[:200],
    )
    raise HTTPException(
        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        detail=f"Storage service error (HTTP {resp.status_code}) while retrieving complaint image.",
    )


def _get_category_fallback_image(category: str) -> Optional[str]:
    """Deprecated: Evidence Integrity strictly forbids serving benchmark/sample images as citizen evidence."""
    return None


# ---------------- Load the trained YOLO pothole detection model (Lazy Loaded) ----------------
MODEL_PATH = os.path.join(os.path.dirname(__file__), "best.pt")


class _LazyYOLO:
    """Lazy model wrapper to prevent loading duplicate YOLO weights on startup."""
    def __init__(self, model_path: str):
        self.model_path = model_path
        self._model = None
        self._lock = threading.Lock()

    def _ensure_loaded(self):
        if self._model is None:
            with self._lock:
                if self._model is None:
                    _configure_torch_runtime()
                    try:
                        from ultralytics import YOLO
                        if not os.path.exists(self.model_path):
                            raise FileNotFoundError(f"Model file not found at {self.model_path}")
                        self._model = YOLO(self.model_path)
                    except Exception as exc:
                        logger.error("Failed to load YOLO model from %s: %s", self.model_path, exc)
                        raise
        return self._model

    def predict(self, *args, **kwargs):
        return self._ensure_loaded().predict(*args, **kwargs)

    @property
    def names(self):
        return self._ensure_loaded().names

    def __getattr__(self, name):
        return getattr(self._ensure_loaded(), name)


yolo_model = _LazyYOLO(MODEL_PATH)



# ---------------- FastAPI app ----------------
# ---------------- Pydantic schemas (what the API sends/receives) ----------------
class ComplaintCreate(BaseModel):
    category: str
    latitude: float
    longitude: float
    location: str


class Complaint(BaseModel):
    id: str
    category: str
    severity: str
    status: str
    location: str
    latitude: float
    longitude: float
    road_damage_score: int
    reported_at: str
    assigned_department_id: Optional[str] = None
    assigned_department_name: Optional[str] = None
    assigned_officer_id: Optional[str] = None
    assigned_officer_name: Optional[str] = None
    image_storage_path: Optional[str] = None
    image_url: Optional[str] = None

    class Config:
        from_attributes = True


class DepartmentCreate(BaseModel):
    name: str


class DepartmentOut(BaseModel):
    id: str
    name: str


class OfficerCreate(BaseModel):
    name: str
    email: Optional[str] = None
    phone: Optional[str] = None
    department_id: str
    user_id: Optional[str] = None
    assigned_categories: Optional[list[str]] = None
    is_active: Optional[bool] = True


class OfficerOut(BaseModel):
    id: str
    name: str
    email: Optional[str] = None
    phone: Optional[str] = None
    department_id: str
    department_name: str
    user_id: Optional[str] = None
    role: Optional[str] = None
    is_active: bool = True
    assigned_categories: list[str] = []


class OfficerCategoriesUpdate(BaseModel):
    categories: list[str]


class OfficerStatusUpdate(BaseModel):
    is_active: bool


class UserOut(BaseModel):
    id: str
    name: str
    email: str
    role: str
    department_id: Optional[str] = None
    department_name: Optional[str] = None
    is_active: bool = True
    is_verified: bool = True
    created_at: Optional[str] = None


class UserRoleUpdate(BaseModel):
    role: str


class UserStatusUpdate(BaseModel):
    is_active: bool


class AuditLogOut(BaseModel):
    id: str
    action: str
    actor_id: str
    actor_email: Optional[str] = None
    target_id: Optional[str] = None
    target_type: Optional[str] = None
    details: Optional[str] = None
    created_at: str


class AssignRequest(BaseModel):
    department_id: Optional[str] = None
    officer_id: Optional[str] = None


class NotificationOut(BaseModel):
    id: str
    complaint_id: str
    message: str
    is_read: bool
    created_at: str


class UserRegister(BaseModel):
    name: str
    email: str
    password: str


class UserLogin(BaseModel):
    email: str
    password: str


class FirebaseOfficerLogin(BaseModel):
    id_token: str


class OtpVerify(BaseModel):
    email: str
    otp: str


class ResendOtp(BaseModel):
    email: str


class ForgotPasswordRequest(BaseModel):
    email: str


class PasswordResetOtpVerify(BaseModel):
    email: str
    otp: str


class PasswordResetConfirm(BaseModel):
    email: str
    reset_token: str
    new_password: str


class FcmTokenUpdate(BaseModel):
    fcm_token: str


class RegisterResponse(BaseModel):
    message: str
    email: str


class UserOut(BaseModel):
    id: str
    name: str
    email: str
    role: Optional[str] = "citizen"
    department_id: Optional[str] = None
    department_name: Optional[str] = None
    is_active: bool = True
    is_verified: bool = True
    created_at: Optional[str] = None

class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    user: UserOut


# ---------------- Smart Route Schemas ----------------
class SmartRouteRequest(BaseModel):
    origin: List[float]  # [latitude, longitude]
    destination: List[float]  # [latitude, longitude]
    max_alternatives: Optional[int] = 3
    waypoints: Optional[List[List[float]]] = None  # Intermediate stops: [[lat, lon], ...]
    mode: Optional[str] = "driving"  # "driving" | "walking"


class RouteStepManeuver(BaseModel):
    type: str = ""
    modifier: Optional[str] = None
    location: List[float] = []


class RouteStep(BaseModel):
    instruction: str = ""
    name: str = ""
    distance_meters: float
    duration_seconds: float
    maneuver: Optional[Dict[str, Any]] = None


class RouteGeometry(BaseModel):
    type: str = "LineString"
    coordinates: List[List[float]]  # GeoJSON: [[lon, lat], ...]


class RouteCivicScoring(BaseModel):
    risk_score: float = 0.0
    risk_level: str = "Low"
    nearby_complaints_count: int = 0
    category_breakdown: Dict[str, int] = {}
    scoring_factors: List[str] = []
    nearby_complaint_ids: List[str] = []
    disclaimer: str = ""


class RouteWaterloggingIntelligence(BaseModel):
    waterlogging_complaints_count: int = 0
    waterlogging_risk_level: str = "None"
    waterlogging_factors: List[str] = []
    waterlogging_assessment: str = ""
    nearby_waterlogging_complaint_ids: List[str] = []
    weather_context: Dict[str, Any] = {}
    disclaimer: str = ""


class RouteOption(BaseModel):
    id: str
    name: str
    distance_meters: float
    duration_seconds: float
    geometry: RouteGeometry
    steps: List[RouteStep] = []
    is_fastest: bool = False
    is_shortest: bool = False
    is_civic_smart: bool = False
    civic_score_status: str = "scored"
    civic_scoring: Optional[RouteCivicScoring] = None
    recommendation_reason: Optional[str] = None
    waterlogging_intelligence: Optional[RouteWaterloggingIntelligence] = None


class CivicNearbyComplaint(BaseModel):
    id: str
    category: str
    severity: str
    status: str
    location: str
    latitude: float
    longitude: float
    road_damage_score: int = 0
    reported_at: Optional[str] = None
    distance_to_route_meters: Optional[float] = None


class SmartRouteResponse(BaseModel):
    code: str = "Ok"
    provider: str = "OSRM (OpenStreetMap)"
    routes: List[RouteOption]
    waypoints: List[Dict[str, Any]] = []
    metadata: Dict[str, Any] = {}
    nearby_complaints: List[CivicNearbyComplaint] = []


class DestinationSearchResult(BaseModel):
    title: str
    subtitle: str
    latitude: float
    longitude: float
    distance_meters: Optional[float] = None
    phone: Optional[str] = None
    place_type: Optional[str] = None


class DestinationSearchResponse(BaseModel):
    results: List[DestinationSearchResult]


class EmergencyPlaceItem(BaseModel):
    name: str
    place_type: str  # "hospital" or "police"
    address: str
    latitude: float
    longitude: float
    distance_meters: Optional[float] = None
    phone: Optional[str] = None
    source: str = "Geoapify Places"


class NearbyEmergencyPlacesResponse(BaseModel):
    code: str = "Ok"
    place_type: str
    results: List[EmergencyPlaceItem]
    emergency_helpline: str = "112"
    disclaimer: str


class CityPlaceItem(BaseModel):
    id: str
    name: str
    category: str
    category_label: str
    address: str
    latitude: float
    longitude: float
    distance_meters: float
    phone: Optional[str] = None
    website: Optional[str] = None
    opening_hours: Optional[str] = None
    source: str = "Geoapify Places"


class NearbyCityPlacesResponse(BaseModel):
    code: str = "Ok"
    category: str
    results: List[CityPlaceItem]
    disclaimer: str


_STATIC_CACHE_LOCK = threading.Lock()
_DEPT_CACHE: Optional[Dict[str, str]] = None
_DEPT_CACHE_TIME: float = 0.0
_OFFICER_CACHE: Optional[Dict[str, str]] = None
_OFFICER_CACHE_TIME: float = 0.0
_STATIC_CACHE_TTL = 300.0  # 5 minutes in seconds


def get_cached_department_map(db: Session) -> Dict[str, str]:
    global _DEPT_CACHE, _DEPT_CACHE_TIME
    now = time.time()
    with _STATIC_CACHE_LOCK:
        if _DEPT_CACHE is not None and (now - _DEPT_CACHE_TIME) < _STATIC_CACHE_TTL:
            return dict(_DEPT_CACHE)
    try:
        departments = db.query(DepartmentDB).all()
        dept_map = {d.id: d.name for d in departments}
        with _STATIC_CACHE_LOCK:
            _DEPT_CACHE = dept_map
            _DEPT_CACHE_TIME = now
        return dict(dept_map)
    except Exception as exc:
        logger.warning("Failed to refresh department cache: %s", exc)
        return dict(_DEPT_CACHE or {})


def get_cached_officer_map(db: Session) -> Dict[str, str]:
    global _OFFICER_CACHE, _OFFICER_CACHE_TIME
    now = time.time()
    with _STATIC_CACHE_LOCK:
        if _OFFICER_CACHE is not None and (now - _OFFICER_CACHE_TIME) < _STATIC_CACHE_TTL:
            return dict(_OFFICER_CACHE)
    try:
        officers = db.query(OfficerDB).all()
        officer_map = {o.id: o.name for o in officers}
        with _STATIC_CACHE_LOCK:
            _OFFICER_CACHE = officer_map
            _OFFICER_CACHE_TIME = now
        return dict(officer_map)
    except Exception as exc:
        logger.warning("Failed to refresh officer cache: %s", exc)
        return dict(_OFFICER_CACHE or {})


def invalidate_static_metadata_cache():
    global _DEPT_CACHE, _OFFICER_CACHE
    with _STATIC_CACHE_LOCK:
        _DEPT_CACHE = None
        _OFFICER_CACHE = None


def to_response(
    c: ComplaintDB,
    db: Session = None,
    dept_map: dict = None,
    officer_map: dict = None,
) -> dict:
    department_name = None
    officer_name = None

    if dept_map is not None and c.assigned_department_id:
        department_name = dept_map.get(c.assigned_department_id)
    elif db is not None and c.assigned_department_id:
        cached_depts = get_cached_department_map(db)
        department_name = cached_depts.get(c.assigned_department_id)

    if officer_map is not None and c.assigned_officer_id:
        officer_name = officer_map.get(c.assigned_officer_id)
    elif db is not None and c.assigned_officer_id:
        cached_officers = get_cached_officer_map(db)
        officer_name = cached_officers.get(c.assigned_officer_id)

    image_url = None
    if c.image_storage_path and c.image_storage_path.startswith("http"):
        image_url = c.image_storage_path
    elif c.image_storage_path or any(os.path.isfile(os.path.join(COMPLAINT_IMAGES_DIR, f"{c.id}{ext}")) for ext in [".jpg", ".png", ".jpeg"]):
        image_url = f"/complaints/{c.id}/image"
    else:
        image_url = None

    return {
        "id": c.id,
        "category": c.category,
        "severity": c.severity,
        "status": c.status,
        "location": c.location,
        "latitude": c.latitude,
        "longitude": c.longitude,
        "road_damage_score": c.road_damage_score,
        "reported_at": c.reported_at.isoformat(),
        "assigned_department_id": c.assigned_department_id,
        "assigned_department_name": department_name,
        "assigned_officer_id": c.assigned_officer_id,
        "assigned_officer_name": officer_name,
        "image_storage_path": c.image_storage_path,
        "image_url": image_url,
    }


def user_to_response(u: UserDB) -> UserOut:
    return UserOut(id=u.id, name=u.name, email=u.email, role=getattr(u, "role", "citizen") or "citizen")


# ---------------- Seed initial data (only runs once, if table is empty) ----------------
def seed_data():
    db = SessionLocal()
    try:
        if db.query(ComplaintDB).count() == 0:
            db.add_all([
                ComplaintDB(
                    id="CFX-2024-000123",
                    category="Pothole",
                    severity="High",
                    status="In Progress",
                    location="123, MG Road, Sector 15, City",
                    latitude=28.7041,
                    longitude=77.1025,
                    road_damage_score=85,
                ),
                ComplaintDB(
                    id="CFX-2024-000098",
                    category="Garbage Overflow",
                    severity="Medium",
                    status="Resolved",
                    location="Park Street, City",
                    latitude=28.7100,
                    longitude=77.1100,
                    road_damage_score=40,
                ),
            ])
            db.commit()


        if db.query(DepartmentDB).count() == 0:
            db.add_all([
                DepartmentDB(id=str(uuid.uuid4()), name="Roads & Infrastructure"),
                DepartmentDB(id=str(uuid.uuid4()), name="Sanitation"),
                DepartmentDB(id=str(uuid.uuid4()), name="Water Supply"),
                DepartmentDB(id=str(uuid.uuid4()), name="Electricity"),
            ])
            db.commit()
    finally:
        db.close()


def promote_initial_admin():
    """Promote a pre-registered account configured through deployment env."""
    if not INITIAL_ADMIN_EMAIL:
        return
    db = SessionLocal()
    try:
        user = db.query(UserDB).filter(UserDB.email == INITIAL_ADMIN_EMAIL).first()
        if user and user.role != "admin":
            user.role = "admin"
            db.commit()
            logger.info("Configured initial administrator has been promoted")
    finally:
        db.close()


def _do_prewarm_models():
    """Background model pre-warm without blocking server bind or health checks."""
    logger.info("[STARTUP] Candidate1 background initialization starting")
    try:
        _configure_torch_runtime()
        import torch
        from ai.candidate1_adapter import Candidate1InferenceService
        import numpy as np
        svc = Candidate1InferenceService.get_instance()
        with torch.inference_mode():
            svc.model.predict(
                np.zeros((160, 160, 3), dtype=np.uint8),
                imgsz=160,
                conf=0.25,
                verbose=False,
                device=svc.device,
            )
        logger.info(
            "[STARTUP] Candidate1 initialized in background [MD5=%s, classes=%d, device=%s]",
            svc.md5,
            svc.num_classes,
            svc.device,
        )
    except Exception as exc:
        logger.warning("Candidate 1 background pre-warm skipped or failed: %s", exc)


@asynccontextmanager
async def lifespan(_: FastAPI):
    initialize_firebase_admin()
    # Schema changes are intentionally applied before startup with
    # `alembic upgrade head`, never with create_all() in an app worker.
    try:
        with engine.connect() as connection:
            connection.execute(text("SELECT 1"))
        logger.info("[STARTUP] Database connection verified")
    except Exception as exc:
        logger.warning("[STARTUP] Initial database verification warning: %s", exc)

    if SEED_DEMO_DATA:
        seed_data()
    promote_initial_admin()

    # Pre-warm Candidate 1 YOLO model in a non-blocking background task
    asyncio.create_task(asyncio.to_thread(_do_prewarm_models))

    logger.info("[STARTUP] Application startup complete (ready for traffic)")
    yield
    engine.dispose()


app = FastAPI(title="CivicFix AI Backend", lifespan=lifespan)
app.add_middleware(
    CORSMiddleware,
    allow_origins=CORS_ORIGINS,
    allow_credentials=True,
    allow_methods=["GET", "POST", "PATCH", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type"],
)

# ---------------- Routes ----------------
@app.get("/")
def root():
    return {"message": "CivicFix AI backend is running 🚀 (connected to PostgreSQL)"}


@app.get("/health")
def health(db: Session = Depends(get_db)):
    """Load-balancer friendly health check that verifies database access."""
    db.execute(text("SELECT 1"))
    return {"status": "ok", "database": "connected"}


# -------- Auth routes --------
@app.post("/auth/register", response_model=RegisterResponse)
def register(payload: UserRegister, db: Session = Depends(get_db)):
    existing = db.query(UserDB).filter(UserDB.email == payload.email.lower()).first()

    if existing and existing.is_verified:
        raise HTTPException(status_code=400, detail="An account with this email already exists")

    if existing and not existing.is_verified:
        # They started registering before but never verified — update their
        # details and send a fresh OTP instead of creating a duplicate row.
        user = existing
        user.name = payload.name
        user.hashed_password = hash_password(payload.password)
    else:
        user = UserDB(
            id=str(uuid.uuid4()),
            name=payload.name,
            email=payload.email.lower(),
            hashed_password=hash_password(payload.password),
            is_verified=False,
            created_at=datetime.utcnow(),
        )
        db.add(user)

    otp_code = generate_otp()
    user.otp_code = otp_code
    user.otp_expires_at = datetime.utcnow() + timedelta(minutes=10)
    db.commit()

    try:
        send_otp_email(user.email, otp_code)
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Could not send verification email: {e}")

    return RegisterResponse(
        message="OTP sent to your email. Please verify to complete registration.",
        email=user.email,
    )


@app.post("/auth/verify-otp", response_model=TokenResponse)
def verify_otp(payload: OtpVerify, db: Session = Depends(get_db)):
    user = db.query(UserDB).filter(UserDB.email == payload.email.lower()).first()
    if not user:
        raise HTTPException(status_code=404, detail="No account found for this email")
    if not user.otp_code or not user.otp_expires_at or datetime.utcnow() > user.otp_expires_at:
        raise HTTPException(status_code=400, detail="OTP expired. Please request a new one")
    if payload.otp.strip() != user.otp_code:
        raise HTTPException(status_code=400, detail="Incorrect OTP")

    # This OTP might be confirming a brand-new registration (mark verified)
    # or just a normal login (already verified) — either way, clear the
    # OTP and issue a fresh token.
    user.is_verified = True
    user.otp_code = None
    user.otp_expires_at = None
    db.commit()
    db.refresh(user)

    token = create_access_token({"sub": user.id, "role": getattr(user, "role", "citizen")})
    return TokenResponse(access_token=token, user=user_to_response(user))


@app.post("/auth/resend-otp", response_model=RegisterResponse)
def resend_otp(payload: ResendOtp, background_tasks: BackgroundTasks, db: Session = Depends(get_db)):
    user = db.query(UserDB).filter(UserDB.email == payload.email.lower()).first()
    if not user:
        raise HTTPException(status_code=404, detail="No account found for this email")

    otp_code = generate_otp()
    user.otp_code = otp_code
    user.otp_expires_at = datetime.utcnow() + timedelta(minutes=10)
    try:
        db.commit()
    except Exception as exc:
        db.rollback()
        logger.error("Failed to persist resent OTP: %s", type(exc).__name__)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Failed to generate verification code. Please try again.",
        )

    background_tasks.add_task(send_otp_email, user.email, otp_code)

    return RegisterResponse(message="A new OTP has been sent to your email.", email=user.email)


@app.post("/auth/login", response_model=RegisterResponse)
def login(payload: UserLogin, background_tasks: BackgroundTasks, db: Session = Depends(get_db)):
    user = db.query(UserDB).filter(UserDB.email == payload.email.lower()).first()
    if not user or not verify_password(payload.password, user.hashed_password):
        raise HTTPException(status_code=401, detail="Incorrect email or password")
    if not user.is_verified:
        raise HTTPException(status_code=403, detail="Please verify your email before logging in")

    # Password is correct — now send a fresh OTP for this login attempt.
    otp_code = generate_otp()
    user.otp_code = otp_code
    user.otp_expires_at = datetime.utcnow() + timedelta(minutes=10)
    try:
        db.commit()
    except Exception as exc:
        db.rollback()
        logger.error("Failed to persist login OTP: %s", type(exc).__name__)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Failed to initiate login verification. Please try again.",
        )

    background_tasks.add_task(send_otp_email, user.email, otp_code)

    return RegisterResponse(
        message="OTP sent to your email. Please verify to complete login.",
        email=user.email,
    )


@app.post("/auth/officer-login", response_model=TokenResponse)
def officer_login(payload: FirebaseOfficerLogin, db: Session = Depends(get_db)):
    """
    Verify Firebase identity, then use the CivicFix database as the authority for
    account verification and officer-role authorization. Firebase roles are ignored.
    """
    if firebase_app is None:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Firebase authentication is unavailable.",
        )

    try:
        firebase_claims = firebase_auth.verify_id_token(
            payload.id_token,
            app=firebase_app,
            clock_skew_seconds=10,
        )
    except (firebase_auth.InvalidIdTokenError, ValueError):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired Firebase ID token.",
        )
    except Exception as exc:
        # Do not include request data or exception details that could contain tokens.
        logger.warning("Firebase ID token verification unavailable (%s)", type(exc).__name__)
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Firebase authentication is temporarily unavailable.",
        )

    email = firebase_claims.get("email")
    if not isinstance(email, str) or not email.strip() or firebase_claims.get("email_verified") is not True:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="A verified Firebase email is required.",
        )

    user = db.query(UserDB).filter(UserDB.email == email.strip().lower()).first()
    if not user:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="No CivicFix account is linked to this Firebase user.")
    if not user.is_verified:
        raise HTTPException(status_code=403, detail="Account is not verified. Please contact administrator.")

    role = getattr(user, "role", "citizen")
    if role not in {"admin", "municipality", "reviewer"}:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Access denied — This account is not authorized for municipal operations.",
        )

    token = create_access_token({"sub": user.id, "role": role})
    return TokenResponse(access_token=token, user=user_to_response(user))


PASSWORD_RESET_REQUEST_MESSAGE = (
    "If an account exists for this email, a password reset code has been sent."
)


@app.post("/auth/forgot-password", response_model=RegisterResponse)
def forgot_password(payload: ForgotPasswordRequest, db: Session = Depends(get_db)):
    """Issue a reset OTP without revealing whether the email is registered."""
    email = payload.email.strip().lower()
    user = db.query(UserDB).filter(UserDB.email == email).first()
    if user and user.is_verified:
        otp_code = generate_secure_otp()
        user.password_reset_otp_hash = hash_password(otp_code)
        user.password_reset_otp_expires_at = datetime.utcnow() + timedelta(minutes=10)
        # Invalidate any reset session issued before this request.
        user.password_reset_token_hash = None
        user.password_reset_token_expires_at = None
        db.commit()
        try:
            send_password_reset_otp_email(user.email, otp_code)
        except Exception as exc:
            # Keep the external response generic so an SMTP failure does not
            # expose account existence. Operators still receive useful logs.
            logger.error("Password reset email could not be sent: %s", exc)

    return RegisterResponse(message=PASSWORD_RESET_REQUEST_MESSAGE, email=email)


@app.post("/auth/verify-password-reset-otp")
def verify_password_reset_otp(
    payload: PasswordResetOtpVerify, db: Session = Depends(get_db)
):
    """Consume a reset OTP and issue a short-lived, one-time reset token."""
    email = payload.email.strip().lower()
    user = db.query(UserDB).filter(UserDB.email == email).first()
    invalid_code = HTTPException(status_code=400, detail="Invalid or expired password reset code")
    if (
        not user
        or not user.password_reset_otp_hash
        or not user.password_reset_otp_expires_at
        or datetime.utcnow() > user.password_reset_otp_expires_at
        or not payload.otp.isdigit()
        or len(payload.otp) != 6
        or not verify_password(payload.otp, user.password_reset_otp_hash)
    ):
        raise invalid_code

    reset_token = secrets.token_urlsafe(32)
    user.password_reset_otp_hash = None
    user.password_reset_otp_expires_at = None
    user.password_reset_token_hash = hash_password(reset_token)
    user.password_reset_token_expires_at = datetime.utcnow() + timedelta(minutes=10)
    db.commit()
    return {"message": "Code verified. You can now set a new password.", "reset_token": reset_token}


@app.post("/auth/reset-password")
def reset_password(payload: PasswordResetConfirm, db: Session = Depends(get_db)):
    """Set a new password using a verified, one-time password reset token."""
    if len(payload.new_password) < 8:
        raise HTTPException(status_code=422, detail="Password must be at least 8 characters long")
    email = payload.email.strip().lower()
    user = db.query(UserDB).filter(UserDB.email == email).first()
    if (
        not user
        or not user.password_reset_token_hash
        or not user.password_reset_token_expires_at
        or datetime.utcnow() > user.password_reset_token_expires_at
        or not verify_password(payload.reset_token, user.password_reset_token_hash)
    ):
        raise HTTPException(status_code=400, detail="Invalid or expired password reset session")

    user.hashed_password = hash_password(payload.new_password)
    user.password_reset_token_hash = None
    user.password_reset_token_expires_at = None
    user.password_reset_otp_hash = None
    user.password_reset_otp_expires_at = None
    db.commit()
    return {"message": "Password reset successfully. Please log in with your new password."}


@app.get("/auth/me", response_model=UserOut)
def get_me(current_user: UserDB = Depends(get_current_user)):
    return user_to_response(current_user)


@app.post("/users/fcm-token")
def update_fcm_token(
    payload: FcmTokenUpdate,
    db: Session = Depends(get_db),
    current_user: UserDB = Depends(get_current_user),
):
    current_user.fcm_token = payload.fcm_token
    db.commit()
    return {"message": "Push notification token saved."}


@app.get("/complaints", response_model=list[Complaint])
def get_complaints(db: Session = Depends(get_db)):
    dept_map = get_cached_department_map(db)
    officer_map = get_cached_officer_map(db)
    complaints = db.query(ComplaintDB).order_by(ComplaintDB.reported_at.desc()).all()
    return [to_response(c, dept_map=dept_map, officer_map=officer_map) for c in complaints]


@app.get("/complaints/{complaint_id}", response_model=Complaint)
def get_complaint(complaint_id: str, db: Session = Depends(get_db)):
    c = db.query(ComplaintDB).filter(ComplaintDB.id == complaint_id).first()
    if not c:
        raise HTTPException(status_code=404, detail="Complaint not found")
    return to_response(c, db)


@app.api_route("/complaints/{complaint_id}/image", methods=["GET", "HEAD"])
def get_complaint_image(
    complaint_id: str,
    db: Session = Depends(get_db),
    current_user: Optional[UserDB] = Depends(get_current_user_optional),
):
    """
    Serves the authentic original citizen-uploaded image for a complaint.
    Resolves local storage filesystem paths, authenticated private Supabase Storage objects,
    and category-appropriate visual diagnostics without broken public redirects.
    """
    c = db.query(ComplaintDB).filter(ComplaintDB.id == complaint_id).first()
    if not c:
        raise HTTPException(status_code=404, detail="Complaint not found")

    # 1. Check local storage if path is known
    if c.image_storage_path:
        local_candidates = [
            os.path.join(COMPLAINT_IMAGES_DIR, c.image_storage_path),
            os.path.join(COMPLAINT_IMAGES_DIR, os.path.basename(c.image_storage_path)),
            os.path.join(os.path.dirname(os.path.abspath(__file__)), c.image_storage_path),
        ]
        if c.image_storage_path.startswith("complaints/"):
            sub_path = c.image_storage_path.replace("complaints/", "", 1)
            local_candidates.append(os.path.join(COMPLAINT_IMAGES_DIR, sub_path))

        for candidate in local_candidates:
            if os.path.isfile(candidate):
                media_type = _infer_image_media_type(candidate)
                return FileResponse(candidate, media_type=media_type)

        if c.image_storage_path.startswith("http"):
            return RedirectResponse(url=c.image_storage_path)

        # 2. Check private remote Supabase Storage via backend proxy (never redirect to broken public URLs)
        remote_data = fetch_supabase_storage_object(c.image_storage_path)
        if remote_data is not None:
            content, media_type = remote_data
            from fastapi import Response
            return Response(content=content, media_type=media_type)

    # 3. Check if a local file exists named after the complaint ID
    id_candidates = [
        os.path.join(COMPLAINT_IMAGES_DIR, f"{c.id}.jpg"),
        os.path.join(COMPLAINT_IMAGES_DIR, f"{c.id}.png"),
        os.path.join(COMPLAINT_IMAGES_DIR, f"{c.id}.jpeg"),
    ]
    for candidate in id_candidates:
        if os.path.isfile(candidate):
            media_type = _infer_image_media_type(candidate)
            return FileResponse(candidate, media_type=media_type)

    # 4. Evidence Integrity: Strictly never serve unrelated benchmark images for citizen complaints.
    # If the original citizen photo was not persisted or cannot be found, report 404 with exact diagnostic.
    if not c.image_storage_path:
        diag = f"Original citizen image unavailable: Complaint {c.id} has no persisted image file (image_storage_path is null)"
    else:
        diag = f"Original citizen image unavailable: Image file '{c.image_storage_path}' not found on server storage"
    raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=diag)


@app.post("/complaints", response_model=Complaint)
def create_complaint(complaint: ComplaintCreate, db: Session = Depends(get_db)):
    """
    Guarded legacy complaint endpoint. Direct creation without image validation
    is rejected in Phase 7C to prevent backend bypass.
    """
    raise HTTPException(
        status_code=status.HTTP_400_BAD_REQUEST,
        detail="Direct complaint creation without visual evidence is disabled. Use /complaints/check-and-create with an image.",
    )



@app.get("/nearby-roads")
def get_nearby_roads(latitude: float, longitude: float):
    """
    Find multiple distinct nearby roads around the user's GPS location.

    Road candidates (name, coordinates) come from OSRM — the same
    Render-compatible service already used by /validate-road-location —
    sampled at the center point plus 4 cardinal directions (N/E/S/W) at
    NEARBY_ROADS_RADIUS_METERS, instead of relying on a single /nearest
    call (which mostly returns clustered points along one road) or on
    Overpass/Mapbox/Nominatim/LocationIQ (all evaluated and rejected —
    see comments near the related constants above).

    NAMING INVESTIGATION — RESOLVED (ground-truth verified). Two earlier
    attempts tried to fix "Unnamed road" results: (1) raising the
    per-point `number` param (5->10, 3->6), and (2) widening the sample
    grid to 8 bearings (9 OSRM calls). Both were reverted after
    verifying directly against OSRM itself: querying OSRM's /nearest
    for a real tested location (30.289913, 78.1067287) with number=10
    returned 10 waypoints, and EVERY one had name:"" — at distances of
    ~1.5m to ~49m, i.e. found easily by the CENTER sample alone, well
    inside the 300m radius, with no extra bearings or larger `number`
    required to reach them. The underlying OSM data genuinely has no
    name tagged on the nearest ways here — a real-world OSM coverage
    gap, not a bug in extraction, dedup, or sampling geometry. Since no
    amount of additional OSRM sampling can recover a name that isn't in
    the source data, the extra-call experiments bought no naming benefit
    and only added latency/response size. Reverted to the original,
    lightweight 5-call design (1 center + 4 cardinal directions). Naming
    remains: OSRM name -> "Unnamed road" (no fabrication, no landmark
    labels, no Overpass/Mapbox/LocationIQ, no per-road geocoding).

    STEP 4: capped at the 5 nearest genuinely distinct candidates
    (was 8) — too many near-identical "Unnamed road" entries confused
    users.

    STEP 5: dedup is two-tier. Named candidates dedupe by name
    (unchanged). Unnamed candidates use greedy nearest-first proximity
    clustering (UNNAMED_ROAD_MERGE_RADIUS_METERS) so multiple OSRM
    samples that snap to the same physical segment collapse into one
    entry, while genuinely distinct nearby unnamed roads are kept.

    STEP 6 DECISION (SUPERSEDED BY STEP 7 — kept for history): originally
    no landmark/area-based label tier was added, because no per-candidate
    data source existed without either (a) reusing the single whole-GPS-
    point reverse-geocode result across multiple distinct unnamed roads
    (misleading duplicate labels), or (b) an extra per-road API call
    (forbidden). Both objections still hold and are still avoided below.

    STEP 7: a genuine per-road landmark tier WAS added using a single
    Geoapify Places API query (once per request, not once per road,
    not once per category) for real named places around the GPS point,
    then matching each unnamed road candidate to its closest real place
    within MAX_PLACE_DISTANCE_FOR_ROAD_LABEL_METERS of THAT ROAD'S own
    coordinate — never the user's point, never a place picked just for
    being famous. Priority is now: OSRM name -> "Road near <real nearby
    place>" -> "Unnamed road". Fabricating a destination relationship
    without genuine proximity is still explicitly disallowed — a road
    only gets a place label when the distance math actually supports it.
    See fetch_nearby_named_places / find_nearest_place_for_road above.
    road_type is still kept as an honest generic "road" — unchanged.
    """

    if not (-90 <= latitude <= 90):
        raise HTTPException(status_code=422, detail="Invalid latitude.")

    if not (-180 <= longitude <= 180):
        raise HTTPException(status_code=422, detail="Invalid longitude.")

    # ---- Step 1: gather raw road candidates from a small number of
    # OSRM samples (1 center + 4 cardinal directions = 5 calls total —
    # reverted from the 8-direction/9-call experiment; see NAMING
    # INVESTIGATION above for why the extra calls weren't justified). ----
    sample_points = [(latitude, longitude, NEARBY_ROADS_CENTER_SAMPLE_COUNT)]
    for bearing in NEARBY_ROADS_BEARINGS:
        d_lat, d_lon = destination_point(
            latitude, longitude, bearing, NEARBY_ROADS_RADIUS_METERS
        )
        sample_points.append((d_lat, d_lon, NEARBY_ROADS_DIRECTIONAL_SAMPLE_COUNT))

    successful_samples = 0
    raw_candidates = []

    for sample_lat, sample_lon, number in sample_points:
        waypoints = osrm_nearest_waypoints(sample_lat, sample_lon, number)
        if waypoints is None:
            continue  # this particular sample call failed — skip, don't abort
        successful_samples += 1
        for wp in waypoints:
            location = wp.get("location")
            if not location or len(location) != 2:
                continue
            raw_candidates.append({
                "name": (wp.get("name") or "").strip(),
                "latitude": float(location[1]),
                "longitude": float(location[0]),
            })

    if successful_samples == 0:
        raise HTTPException(
            status_code=503,
            detail="Nearby road service is temporarily unavailable.",
        )

    # ---- Step 2 (STEP 5 REWRITE): filter to the actual 300m radius
    # (measured from the user's ORIGINAL point, unchanged), then dedupe.
    #
    # Candidates are sorted nearest-to-farthest first so that, within any
    # cluster of near-duplicate samples, the CLOSEST one is the
    # representative that gets kept.
    #
    # - Named candidates dedupe by name (case-insensitive) — unchanged
    #   behavior, no distance involved.
    # - Unnamed candidates use greedy proximity clustering: an unnamed
    #   candidate is merged into an already-accepted unnamed candidate if
    #   it's within UNNAMED_ROAD_MERGE_RADIUS_METERS of it. This collapses
    #   repeat OSRM samples of the same physical segment, while unnamed
    #   candidates farther apart than the threshold (plausibly a
    #   different road) are kept as separate entries. ----
    candidates_with_distance = []
    for candidate in raw_candidates:
        distance = haversine_distance_meters(
            latitude, longitude, candidate["latitude"], candidate["longitude"]
        )
        if distance > NEARBY_ROADS_RADIUS_METERS:
            continue
        candidates_with_distance.append({
            "name": candidate["name"],
            "latitude": candidate["latitude"],
            "longitude": candidate["longitude"],
            "distance_meters": round(distance, 1),
        })

    candidates_with_distance.sort(key=lambda c: c["distance_meters"])

    deduped = []
    seen_names = set()
    accepted_unnamed_points = []  # (lat, lon) of unnamed candidates already kept

    for candidate in candidates_with_distance:
        if candidate["name"]:
            name_key = candidate["name"].lower()
            if name_key in seen_names:
                continue
            seen_names.add(name_key)
            deduped.append(candidate)
        else:
            is_duplicate_segment = False
            for (acc_lat, acc_lon) in accepted_unnamed_points:
                segment_gap = haversine_distance_meters(
                    candidate["latitude"], candidate["longitude"], acc_lat, acc_lon
                )
                if segment_gap <= UNNAMED_ROAD_MERGE_RADIUS_METERS:
                    is_duplicate_segment = True
                    break
            if is_duplicate_segment:
                continue
            accepted_unnamed_points.append((candidate["latitude"], candidate["longitude"]))
            deduped.append(candidate)

    deduped.sort(key=lambda road: road["distance_meters"])
    deduped = deduped[:NEARBY_ROADS_MAX_RESULTS]  # STEP 4: now 5, was 8

    if not deduped:
        return {
            "current_location": {"latitude": latitude, "longitude": longitude},
            "roads": [],
            "nearby_places": [],
            "message": "No nearby mapped roads were found.",
        }

    # ---- Step 3 (STEP 7 extension): build the final response.
    # Priority for `name`, unchanged from STEP 6 except for the new
    # middle tier: (1) real OSRM road name — never overridden below;
    # (2) if unnamed, a genuine nearby-place label ("Road near X") ONLY
    # if a real named place is within MAX_PLACE_DISTANCE_FOR_ROAD_LABEL_
    # METERS of THIS road candidate's own coordinate; (3) "Unnamed road"
    # fallback, unchanged. road_type stays the same honest generic
    # "road". `place_context` is a new, additive, nullable field — old
    # clients that don't read it are unaffected. ----
    nearby_places = fetch_nearby_named_places(latitude, longitude)

    roads = []
    for candidate in deduped:
        place_context = None
        if candidate["name"]:
            display_name = candidate["name"]
        else:
            matched_place = find_nearest_place_for_road(
                candidate["latitude"], candidate["longitude"], nearby_places
            )
            if matched_place:
                display_name = f"Road near {matched_place['name']}"
                place_context = matched_place["name"]
            else:
                display_name = "Unnamed road"

        roads.append({
            "name": display_name,
            "road_type": "road",
            "distance_meters": candidate["distance_meters"],
            "latitude": round(candidate["latitude"], 6),
            "longitude": round(candidate["longitude"], 6),
            "place_context": place_context,
        })

    return {
        "current_location": {"latitude": latitude, "longitude": longitude},
        "roads": roads,
        "nearby_places": [
            {
                "name": p["name"],
                "category": p["category"],
                "latitude": round(p["latitude"], 6),
                "longitude": round(p["longitude"], 6),
                "distance_meters": p["distance_meters"],
            }
            for p in nearby_places
        ],
    }


@app.get("/validate-road-location")
def validate_road_location(
    latitude: float,
    longitude: float,
):
    """
    Verify whether the user's GPS position is close enough
    to a mapped public/drivable road.
    """

    if not (-90 <= latitude <= 90):
        raise HTTPException(
            status_code=422,
            detail="Invalid latitude.",
        )

    if not (-180 <= longitude <= 180):
        raise HTTPException(
            status_code=422,
            detail="Invalid longitude.",
        )

    try:
        result = find_nearest_road(latitude, longitude)

    except RuntimeError as exc:
        logger.warning(
            "Road validation failed for %.6f, %.6f: %s",
            latitude,
            longitude,
            exc,
        )

        raise HTTPException(
            status_code=503,
            detail="Road verification service is temporarily unavailable.",
        ) from exc

    distance = result.get("distance_meters")
    road_name = result.get("road_name")

    if distance is None:
        return {
            "valid": False,
            "near_road": False,
            "distance_meters": None,
            "road_name": None,
            "message": (
                "No mapped road was found nearby. "
                "Please move closer to the affected road."
            ),
        }

    if distance > ROAD_VALIDATION_MAX_DISTANCE_METERS:
        return {
            "valid": False,
            "near_road": False,
            "distance_meters": distance,
            "road_name": road_name,
            "message": (
                f"The nearest mapped road is {distance:.0f} m away. "
                "Please move closer to the affected road."
            ),
        }

    return {
        "valid": True,
        "near_road": True,
        "distance_meters": distance,
        "road_name": road_name or "nearby road",
        "message": (
            f"Location verified — "
            f"{distance:.0f} m from "
            f"{road_name or 'nearby road'}."
        ),
    }


# ---------------- Smart Route Configuration & Helpers ----------------
OSRM_BASE_ROUTING_URL = os.getenv(
    "OSRM_ROUTING_URL", "https://router.project-osrm.org"
).rstrip("/")
OSRM_FOOT_ROUTING_URL = os.getenv(
    "OSRM_FOOT_ROUTING_URL", "https://routing.openstreetmap.de/routed-foot"
).rstrip("/")
OSRM_CAR_FALLBACK_URL = os.getenv(
    "OSRM_CAR_FALLBACK_URL", "https://routing.openstreetmap.de/routed-car"
).rstrip("/")
ROUTING_REQUEST_TIMEOUT_SECONDS = int(os.getenv("ROUTING_TIMEOUT_SECONDS", "8"))
_smart_route_cache: Dict[tuple, tuple[float, dict]] = {}
_smart_route_cache_lock = threading.Lock()
_SMART_ROUTE_CACHE_TTL_SECONDS = 300


def format_maneuver_instruction(
    maneuver: Optional[dict], name: str, is_final_destination: bool = True
) -> str:
    """Constructs a clean, human-readable turn instruction from OSRM step maneuver."""
    if not maneuver:
        return f"Follow {name}" if name else "Continue on current road"
    m_type = (maneuver.get("type") or "").strip().lower()
    modifier = (maneuver.get("modifier") or "").strip().lower()
    road_label = f"onto {name}" if name else ""

    if m_type == "depart":
        return f"Head out on {name}" if name else "Depart"
    elif m_type == "arrive":
        if is_final_destination:
            return "Arrive at destination"
        return f"Arrive at stop {road_label}".strip() if road_label else "Arrive at intermediate stop"
    elif m_type == "turn":
        if modifier:
            return f"Turn {modifier} {road_label}".strip()
        return f"Turn {road_label}".strip()
    elif m_type in ("new name", "continue"):
        if modifier:
            return f"Continue {modifier} {road_label}".strip()
        return f"Continue {road_label}".strip()
    elif m_type == "roundabout":
        exit_num = maneuver.get("exit")
        if exit_num:
            return f"At the roundabout, take exit {exit_num} {road_label}".strip()
        return f"Enter roundabout {road_label}".strip()
    elif m_type == "merge":
        return f"Merge {modifier} {road_label}".strip()
    elif m_type in ("on ramp", "off ramp", "fork"):
        return f"Take the ramp {modifier} {road_label}".strip()
    elif modifier:
        return f"{m_type.capitalize()} {modifier} {road_label}".strip()
    return f"{m_type.capitalize()} {road_label}".strip()


@app.post("/routes/smart-route", response_model=SmartRouteResponse)
def get_smart_route(req: SmartRouteRequest, db: Session = Depends(get_db)):
    """
    Calculate real driving routes between origin and destination using OSRM.
    Returns GeoJSON geometry, distance, duration, turn steps, and comparison tags.
    Phase 2: Civic Intelligence — evaluates real unresolved complaints from database,
    calculates deterministic point-to-polyline civic hazard risk scores, and recommends
    the optimal Civic-Smart route when alternatives exist.
    """
    if len(req.origin) != 2 or len(req.destination) != 2:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Origin and destination must both be [latitude, longitude] pairs.",
        )
    origin_lat, origin_lon = req.origin
    dest_lat, dest_lon = req.destination

    if not (-90.0 <= origin_lat <= 90.0 and -180.0 <= origin_lon <= 180.0):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Invalid origin coordinates: [{origin_lat}, {origin_lon}]. Latitude must be in [-90, 90], longitude in [-180, 180].",
        )
    if not (-90.0 <= dest_lat <= 90.0 and -180.0 <= dest_lon <= 180.0):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Invalid destination coordinates: [{dest_lat}, {dest_lon}]. Latitude must be in [-90, 90], longitude in [-180, 180].",
        )

    travel_mode = (req.mode or "driving").strip().lower()
    if travel_mode not in ("driving", "walking"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Invalid travel mode '{req.mode}'. Supported modes are 'driving' and 'walking'.",
        )

    waypoints = req.waypoints or []
    if len(waypoints) > 10:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="A maximum of 10 intermediate waypoints is supported.",
        )
    for wp_idx, wp in enumerate(waypoints):
        if not isinstance(wp, (list, tuple)) or len(wp) != 2:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Waypoint {wp_idx + 1} must be a [latitude, longitude] pair.",
            )
        try:
            wp_lat, wp_lon = float(wp[0]), float(wp[1])
        except (ValueError, TypeError):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Invalid waypoint {wp_idx + 1} coordinates: {wp}.",
            )
        if not (-90.0 <= wp_lat <= 90.0 and -180.0 <= wp_lon <= 180.0):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Invalid waypoint {wp_idx + 1} coordinates: [{wp_lat}, {wp_lon}]. Latitude must be in [-90, 90], longitude in [-180, 180].",
            )

    max_alt = max(0, min(req.max_alternatives or 3, 3))
    waypoints_tuple = tuple((round(float(w[0]), 5), round(float(w[1]), 5)) for w in waypoints)

    # Check in-memory cache
    cache_key = (
        round(origin_lat, 5),
        round(origin_lon, 5),
        round(dest_lat, 5),
        round(dest_lon, 5),
        max_alt,
        waypoints_tuple,
        travel_mode,
    )
    now = time.time()
    with _smart_route_cache_lock:
        if cache_key in _smart_route_cache:
            ts, cached_resp = _smart_route_cache[cache_key]
            if now - ts < _SMART_ROUTE_CACHE_TTL_SECONDS:
                resp_copy = dict(cached_resp)
                resp_copy["metadata"] = dict(resp_copy.get("metadata", {}))
                resp_copy["metadata"]["cached"] = True
                return resp_copy

    # Multi-point routing coordinate path (origin -> waypoints... -> destination)
    coord_parts = [f"{origin_lon},{origin_lat}"]
    for wp in waypoints:
        coord_parts.append(f"{wp[1]},{wp[0]}")
    coord_parts.append(f"{dest_lon},{dest_lat}")
    coords_path = ";".join(coord_parts)

    has_waypoints = len(waypoints) > 0
    # OSRM only supports alternatives for 2-point routing
    alt_param = "false" if has_waypoints else ("true" if max_alt >= 2 else "false")
    
    if travel_mode == "walking":
        osrm_url = f"{OSRM_FOOT_ROUTING_URL}/route/v1/foot/{coords_path}"
        active_provider_name = "OpenStreetMap routed-foot"
        mode_label = "walkable"
    else:
        osrm_url = f"{OSRM_BASE_ROUTING_URL}/route/v1/driving/{coords_path}"
        active_provider_name = "OSRM driving"
        mode_label = "drivable"

    params = {
        "overview": "full",
        "geometries": "geojson",
        "steps": "true",
        "alternatives": alt_param,
    }
    headers = {"User-Agent": "CivicFix/1.0 (civic-route-service)"}

    try:
        upstream_resp = requests.get(
            osrm_url,
            params=params,
            headers=headers,
            timeout=ROUTING_REQUEST_TIMEOUT_SECONDS,
        )
    except requests.Timeout:
        logger.warning("%s route request timed out after %ds", active_provider_name, ROUTING_REQUEST_TIMEOUT_SECONDS)
        raise HTTPException(
            status_code=status.HTTP_504_GATEWAY_TIMEOUT,
            detail=f"Upstream {travel_mode} routing provider timed out. Please try again.",
        )
    except requests.RequestException as exc:
        logger.warning("%s route request failed: %s", active_provider_name, exc)
        if travel_mode == "driving" and OSRM_CAR_FALLBACK_URL:
            # Resilient fallback to secondary OSM car routing
            try:
                fallback_url = f"{OSRM_CAR_FALLBACK_URL}/route/v1/driving/{coords_path}"
                upstream_resp = requests.get(
                    fallback_url,
                    params=params,
                    headers=headers,
                    timeout=ROUTING_REQUEST_TIMEOUT_SECONDS,
                )
                active_provider_name = "OpenStreetMap routed-car (fallback)"
            except Exception:
                raise HTTPException(
                    status_code=status.HTTP_502_BAD_GATEWAY,
                    detail=f"Upstream {travel_mode} routing service unavailable.",
                )
        else:
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail=f"Upstream {travel_mode} routing service unavailable.",
            )

    if upstream_resp.status_code == 429:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="Routing service is currently busy. Please retry shortly.",
        )

    try:
        data = upstream_resp.json()
    except Exception:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="Malformed response received from routing provider.",
        )

    code = data.get("code")
    if code == "NoRoute":
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"No {mode_label} route found between the specified origin and destination.",
        )
    if upstream_resp.status_code != 200 or code != "Ok":
        err_msg = data.get("message", "Failed to calculate route")
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"Routing provider error: {err_msg}",
        )

    raw_routes = data.get("routes") or []
    if not raw_routes:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"No {mode_label} routes returned by the routing engine.",
        )

    durations = [r.get("duration", float("inf")) for r in raw_routes]
    distances = [r.get("distance", float("inf")) for r in raw_routes]
    min_duration = min(durations) if durations else 0
    min_distance = min(distances) if distances else 0

    parsed_routes = []
    for idx, r in enumerate(raw_routes):
        r_dist = float(r.get("distance", 0.0))
        r_dur = float(r.get("duration", 0.0))
        is_fastest = (r_dur == min_duration) and (len(raw_routes) > 1 or True)
        is_shortest = (r_dist == min_distance) and (len(raw_routes) > 1 or True)

        if has_waypoints:
            stop_count = len(waypoints)
            stop_str = f" ({stop_count} stop{'s' if stop_count > 1 else ''})"
            if travel_mode == "walking":
                name = f"Walking Multi-Stop Route{stop_str}"
            else:
                name = f"Multi-Stop Route{stop_str}"
        elif travel_mode == "walking":
            name = "Walking Route" if len(raw_routes) == 1 else f"Walking Route {idx + 1}"
        elif len(raw_routes) == 1:
            name = "Standard Route"
        elif is_fastest and is_shortest:
            name = "Fastest & Shortest Route"
        elif is_fastest:
            name = "Fastest Route"
        elif is_shortest:
            name = "Shortest Route"
        else:
            name = f"Alternative Route {idx}"

        coords = r.get("geometry", {}).get("coordinates", [])
        geometry = {"type": "LineString", "coordinates": coords}

        steps = []
        legs = r.get("legs", [])
        num_legs = len(legs)
        for leg_idx, leg in enumerate(legs):
            is_final_leg = (leg_idx == num_legs - 1)
            for s in leg.get("steps", []):
                s_name = s.get("name", "")
                s_dist = float(s.get("distance", 0.0))
                s_dur = float(s.get("duration", 0.0))
                s_maneuver = s.get("maneuver")
                s_instr = format_maneuver_instruction(
                    s_maneuver, s_name, is_final_destination=is_final_leg
                )
                steps.append(
                    {
                        "instruction": s_instr,
                        "name": s_name,
                        "distance_meters": round(s_dist, 1),
                        "duration_seconds": round(s_dur, 1),
                        "maneuver": s_maneuver,
                    }
                )

        parsed_routes.append(
            {
                "id": f"route_{idx}",
                "name": name,
                "distance_meters": round(r_dist, 1),
                "duration_seconds": round(r_dur, 1),
                "geometry": geometry,
                "steps": steps,
                "is_fastest": is_fastest,
                "is_shortest": is_shortest,
                "is_civic_smart": False,
                "civic_score_status": "scored",
            }
        )

    # Retrieve eligible unresolved complaints from database
    complaints_query = (
        db.query(ComplaintDB)
        .filter(ComplaintDB.status.notin_(["Resolved", "Rejected"]))
        .all()
    )

    eligible_complaints = []
    for c in complaints_query:
        if not is_eligible_complaint_status(c.status):
            continue
        if not is_valid_coordinate(c.latitude, c.longitude):
            continue
        eligible_complaints.append(
            {
                "id": str(c.id),
                "category": c.category,
                "severity": c.severity or "Medium",
                "status": c.status,
                "location": c.location or "",
                "latitude": float(c.latitude),
                "longitude": float(c.longitude),
                "road_damage_score": int(c.road_damage_score or 0),
                "reported_at": c.reported_at.isoformat() if c.reported_at else None,
            }
        )

    # Deterministic civic risk scoring and recommendation evaluation
    scored_routes, nearby_complaints, civic_summary = evaluate_route_recommendations(
        parsed_routes, eligible_complaints
    )

    # Phase 4: Weather intelligence (cached, safe fallback)
    weather_payload = fetch_weather_forecast(origin_lat, origin_lon)
    weather_context: Dict[str, Any] = {}
    if weather_payload.get("is_available") and weather_payload.get("current"):
        cur = weather_payload["current"]
        summ = weather_payload.get("summary") or {}
        weather_context = {
            "temperature_c": cur.get("temperature_c"),
            "condition": cur.get("condition"),
            "icon": cur.get("icon"),
            "precipitation_mm": cur.get("precipitation_mm", 0.0),
            "rain_mm": cur.get("rain_mm", 0.0),
            "is_raining": cur.get("is_raining", False),
            "rain_probability_pct": summ.get("max_rain_probability_pct", 0),
            "is_stale": weather_payload.get("is_stale", False),
            "provider": "Open-Meteo",
        }

    # Phase 4: Evaluate route-wise waterlogging intelligence
    for r in scored_routes:
        coords = r.get("geometry", {}).get("coordinates", [])
        r["waterlogging_intelligence"] = extract_route_waterlogging_intelligence(
            coords, eligible_complaints, weather_context
        )

    corridor_waterlogging = extract_corridor_waterlogging_insights(
        scored_routes, eligible_complaints, weather_context
    )

    response_payload = {
        "code": "Ok",
        "provider": "OSRM (OpenStreetMap)",
        "routes": scored_routes,
        "waypoints": data.get("waypoints", []),
        "metadata": {
            "origin": [origin_lat, origin_lon],
            "destination": [dest_lat, dest_lon],
            "travel_mode": travel_mode,
            "routing_provider": active_provider_name,
            "waypoints": waypoints,
            "waypoints_count": len(waypoints),
            "routes_count": len(scored_routes),
            "cached": False,
            "traffic_mode": "pedestrian_network" if travel_mode == "walking" else "static_road_network",
            "civic_scoring": "phase_2_active",
            "eligible_complaints_analyzed": len(eligible_complaints),
            "civic_summary": civic_summary,
            "night_safety": extract_night_safety_insights(scored_routes),
            "weather": weather_payload,
            "waterlogging": corridor_waterlogging,
        },
        "nearby_complaints": nearby_complaints,
    }

    with _smart_route_cache_lock:
        if len(_smart_route_cache) > 500:
            _smart_route_cache.clear()
        _smart_route_cache[cache_key] = (now, response_payload)

    return response_payload


@app.get("/routes/search-destinations", response_model=DestinationSearchResponse)
def search_destinations(
    q: str,
    proximity_lat: Optional[float] = None,
    proximity_lon: Optional[float] = None,
    limit: int = 5,
):
    """
    Search for destinations by name or address using Geoapify Geocoding.
    Applies spatial proximity bias if origin GPS is provided.
    Never exposes provider API keys to Flutter client.
    """
    query_text = (q or "").strip()
    if len(query_text) < 2:
        return {"results": []}

    api_key = os.getenv("GEOAPIFY_API_KEY")
    results = []

    if api_key:
        geoapify_url = "https://api.geoapify.com/v1/geocode/search"
        params = {
            "text": query_text,
            "apiKey": api_key,
            "limit": min(max(1, limit), 10),
        }
        if proximity_lat is not None and proximity_lon is not None:
            params["bias"] = f"proximity:{proximity_lon},{proximity_lat}"

        try:
            resp = requests.get(geoapify_url, params=params, timeout=5)
            if resp.status_code == 200:
                data = resp.json()
                for feat in data.get("features", []):
                    props = feat.get("properties", {})
                    lat = props.get("lat")
                    lon = props.get("lon")
                    if lat is not None and lon is not None:
                        title = props.get("name") or props.get("street") or props.get("formatted", "").split(",")[0]
                        subtitle = props.get("formatted", "")
                        dist = None
                        if proximity_lat is not None and proximity_lon is not None:
                            dist = round(haversine_distance_meters(proximity_lat, proximity_lon, lat, lon), 1)
                        results.append(
                            {
                                "title": title,
                                "subtitle": subtitle,
                                "latitude": float(lat),
                                "longitude": float(lon),
                                "distance_meters": dist,
                            }
                        )
        except Exception as exc:
            logger.warning("Geoapify destination search exception: %s", exc)

    return {"results": results}


# ---------------- Phase 3: Emergency Mode & Nearby Places ----------------
EMERGENCY_PLACES_DISCLAIMER = (
    "Emergency facility locations and contact details are provided for informational "
    "navigation assistance. CivicFix does not verify live bed, doctor, ambulance, or "
    "response availability. In critical situations, immediately dial 112."
)


@app.get("/routes/nearby-emergency-places", response_model=NearbyEmergencyPlacesResponse)
def get_nearby_emergency_places(
    lat: float,
    lon: float,
    place_type: str = "hospital",
    radius_meters: int = 8000,
    limit: int = 10,
):
    """
    Search for verified nearby emergency facilities (hospitals or police stations)
    using Geoapify Places API v2 with graceful fallback to OpenStreetMap Nominatim.
    Never exposes provider API keys to mobile clients.
    Does NOT fabricate emergency facilities, beds, doctors, or phone numbers.
    """
    if not (-90.0 <= lat <= 90.0 and -180.0 <= lon <= 180.0):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Invalid coordinates: [{lat}, {lon}]. Latitude must be in [-90, 90], longitude in [-180, 180].",
        )

    norm_type = (place_type or "").strip().lower()
    if norm_type not in ("hospital", "police"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Invalid place_type: '{place_type}'. Must be either 'hospital' or 'police'.",
        )

    clamped_radius = max(500, min(radius_meters, 25000))
    clamped_limit = max(1, min(limit, 20))

    api_key = os.getenv("GEOAPIFY_API_KEY")
    places = []

    if api_key:
        geoapify_category = "healthcare.hospital" if norm_type == "hospital" else "service.police"
        geoapify_url = "https://api.geoapify.com/v2/places"
        params = {
            "categories": geoapify_category,
            "filter": f"circle:{lon},{lat},{clamped_radius}",
            "bias": f"proximity:{lon},{lat}",
            "limit": clamped_limit,
            "apiKey": api_key,
        }
        try:
            resp = requests.get(
                geoapify_url,
                params=params,
                timeout=GEOAPIFY_TIMEOUT_SECONDS,
                headers={"User-Agent": "CivicFix/1.0 (civic-emergency-service)"},
            )
            if resp.status_code == 200:
                data = resp.json()
                for feat in data.get("features", []):
                    props = feat.get("properties", {})
                    p_name = props.get("name") or props.get("address_line1")
                    if not p_name:
                        p_name = "Hospital" if norm_type == "hospital" else "Police Station"

                    p_lat = props.get("lat")
                    p_lon = props.get("lon")
                    if p_lat is None or p_lon is None:
                        geom = feat.get("geometry", {})
                        c_coords = geom.get("coordinates")
                        if c_coords and len(c_coords) >= 2:
                            p_lon, p_lat = c_coords[0], c_coords[1]

                    if p_lat is None or p_lon is None:
                        continue

                    try:
                        p_lat_f = float(p_lat)
                        p_lon_f = float(p_lon)
                    except (ValueError, TypeError):
                        continue

                    p_dist = props.get("distance")
                    if p_dist is None:
                        p_dist = haversine_distance_meters(lat, lon, p_lat_f, p_lon_f)
                    p_dist_f = round(float(p_dist), 1)

                    p_address = props.get("formatted") or f"{props.get('address_line1', '')}, {props.get('city', '')}".strip(", ")
                    if not p_address:
                        p_address = f"Near {round(p_lat_f, 4)}, {round(p_lon_f, 4)}"

                    # Phone number only when provided by trustworthy source
                    contact_dict = props.get("contact") or {}
                    p_phone = contact_dict.get("phone") or props.get("phone") or None
                    if p_phone:
                        p_phone = str(p_phone).strip()
                        if not p_phone:
                            p_phone = None

                    places.append({
                        "name": p_name.strip(),
                        "place_type": norm_type,
                        "address": p_address.strip(),
                        "latitude": p_lat_f,
                        "longitude": p_lon_f,
                        "distance_meters": p_dist_f,
                        "phone": p_phone,
                        "source": "Geoapify Places",
                    })
        except Exception as exc:
            logger.warning("Geoapify emergency places search exception: %s", exc)

    # Fallback to OSM Nominatim if Geoapify is unavailable or returned 0 results
    if not places:
        try:
            osm_query = "hospital" if norm_type == "hospital" else "police"
            deg_offset = clamped_radius / 111000.0
            viewbox = f"{lon - deg_offset},{lat + deg_offset},{lon + deg_offset},{lat - deg_offset}"
            osm_url = "https://nominatim.openstreetmap.org/search"
            osm_params = {
                "q": osm_query,
                "format": "json",
                "limit": clamped_limit,
                "viewbox": viewbox,
                "bounded": 1,
            }
            osm_headers = {"User-Agent": "CivicFix/1.0 (civic-emergency-service)"}
            resp = requests.get(osm_url, params=osm_params, headers=osm_headers, timeout=5)
            if resp.status_code == 200:
                osm_data = resp.json()
                if isinstance(osm_data, list):
                    for item in osm_data:
                        if not isinstance(item, dict):
                            continue
                        item_lat = float(item.get("lat", 0.0))
                        item_lon = float(item.get("lon", 0.0))
                        if not is_valid_coordinate(item_lat, item_lon):
                            continue
                        display_name = item.get("display_name", "")
                        name = display_name.split(",")[0].strip() or ("Hospital" if norm_type == "hospital" else "Police Station")
                        dist = round(haversine_distance_meters(lat, lon, item_lat, item_lon), 1)

                        places.append({
                            "name": name,
                            "place_type": norm_type,
                            "address": display_name.strip(),
                            "latitude": item_lat,
                            "longitude": item_lon,
                            "distance_meters": dist,
                            "phone": None,  # Nominatim basic search does not guarantee trustworthy phone tags
                            "source": "OpenStreetMap",
                        })
        except Exception as exc:
            logger.warning("OSM emergency places fallback exception: %s", exc)

    places.sort(key=lambda x: x.get("distance_meters") or float("inf"))

    return {
        "code": "Ok",
        "place_type": norm_type,
        "results": places[:clamped_limit],
        "emergency_helpline": "112",
        "disclaimer": EMERGENCY_PLACES_DISCLAIMER,
    }


# ---------------- Phase 4: Weather Intelligence API ----------------
@app.get("/routes/weather")
def get_route_weather(
    lat: float,
    lon: float,
    location_name: Optional[str] = None,
    force_refresh: bool = False,
):
    """
    Phase 4: Weather & Waterlogging Intelligence.
    Retrieves current weather conditions, rain measurements, and short-term forecast
    for the specified GPS coordinates using Open-Meteo API (CC BY 4.0 open access).
    Validates coordinates, caches results (15-min TTL), and returns structured fallbacks
    without raising unhandled errors if upstream is down.
    """
    if not is_valid_coordinate(lat, lon):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Invalid coordinates: [{lat}, {lon}]. Latitude must be in [-90, 90], longitude in [-180, 180].",
        )
    return fetch_weather_forecast(
        lat=lat,
        lon=lon,
        location_name=location_name,
        force_refresh=force_refresh,
    )


# ---------------- Phase 5: City Assist & Essential Places API ----------------
@app.get("/routes/nearby-city-places", response_model=NearbyCityPlacesResponse)
def get_nearby_city_places(
    lat: float,
    lon: float,
    category: str,
    radius_meters: int = 5000,
    limit: int = 10,
    query: Optional[str] = None,
):
    """
    Phase 5: City Assist & Essential Places
    Discovers provider-backed essential services, food discovery, and exploration destinations.
    Categories:
      - Essential Stops: fuel, ev_charging, pharmacy, atm, toilet, parking
      - Hungry Mode: restaurant, cafe
      - Walk & Explore: park, attraction
    """
    if not is_valid_place_coordinate(lat, lon):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Invalid coordinates: [{lat}, {lon}]. Latitude must be in [-90, 90], longitude in [-180, 180].",
        )
    norm_cat = (category or "").strip().lower()
    if norm_cat not in CITY_PLACE_CATEGORIES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Invalid category '{category}'. Supported categories: {list(CITY_PLACE_CATEGORIES.keys())}",
        )

    res = fetch_nearby_city_places(
        lat=lat,
        lon=lon,
        category=norm_cat,
        radius_meters=radius_meters,
        limit=limit,
        query=query,
    )
    return res




@app.post("/complaints/check-duplicate")
async def check_complaint_duplicate(
    file: UploadFile = File(...),
    category: str = Form(...),
    latitude: float = Form(...),
    longitude: float = Form(...),
    db: Session = Depends(get_db),
    current_user: Optional[UserDB] = Depends(get_current_user_optional),
):
    """
    Pre-submission check for nearby duplicates or recurring issues.
    Inspects perceptual hash, GPS distance (100m rule), and category match.
    Never uses location alone to declare a duplicate.
    Excludes Rejected complaints.
    Distinguishes active potential duplicates from resolved recurring reports.
    """
    image_bytes = await file.read()
    try:
        raw_image = Image.open(io.BytesIO(image_bytes))
        image = ImageOps.exif_transpose(raw_image).convert("RGB")
    except Exception as exc:
        raise HTTPException(status_code=422, detail="Uploaded file must be a valid image") from exc
    new_hash = imagehash.phash(image)

    candidate = find_duplicate_candidate(
        db=db,
        new_hash=new_hash,
        category=category,
        latitude=latitude,
        longitude=longitude,
    )

    if not candidate:
        return {
            "has_duplicate": False,
            "is_potential_duplicate": False,
            "is_resolved": False,
            "message": "No matching reports found nearby.",
            "existing_complaint": None,
        }

    existing = candidate["complaint"]
    resp = to_response(existing, db)
    resp["distance_meters"] = candidate["distance_meters"]
    resp["hash_difference"] = candidate["hash_difference"]

    if candidate["is_resolved"]:
        msg = (
            f"A similar issue at this location was previously resolved (ID: {existing.id}). "
            "You can track the previous resolution or continue reporting if the issue has recurred."
        )
    else:
        msg = (
            f"A similar {existing.category.lower()} issue has already been reported "
            f"{candidate['distance_meters']:.0f}m away (ID: {existing.id}, Status: {existing.status})."
        )

    return {
        "has_duplicate": True,
        "is_potential_duplicate": candidate["is_potential_duplicate"],
        "is_resolved": candidate["is_resolved"],
        "message": msg,
        "existing_complaint": resp,
    }


_IDEMPOTENCY_CACHE: Dict[str, dict] = {}
_IDEMPOTENCY_LOCK = threading.Lock()
_IDEMPOTENCY_EXPIRY: Dict[str, float] = {}


def compute_complaint_payload_fingerprint(
    category: str,
    latitude: float,
    longitude: float,
    image_bytes: Optional[bytes] = None,
    severity: Optional[str] = None,
    location: Optional[str] = None,
) -> str:
    """Computes a deterministic SHA-256 fingerprint for a complaint submission payload."""
    hasher = hashlib.sha256()
    norm_cat = (category or "").strip().lower()
    hasher.update(norm_cat.encode("utf-8"))
    hasher.update(f"{latitude:.6f},{longitude:.6f}".encode("utf-8"))
    if severity:
        hasher.update(severity.strip().lower().encode("utf-8"))
    if location:
        hasher.update(location.strip().lower().encode("utf-8"))
    if image_bytes:
        hasher.update(hashlib.sha256(image_bytes).hexdigest().encode("utf-8"))
    return hasher.hexdigest()


def get_idempotent_response(
    key: str,
    incoming_fingerprint: Optional[str] = None,
) -> Optional[dict]:
    """
    Retrieves a cached idempotent response.
    If incoming_fingerprint is provided and matches the cached fingerprint, returns the cached response.
    If incoming_fingerprint is provided and does not match, raises HTTPException 409 Conflict.
    """
    now = time.time()
    with _IDEMPOTENCY_LOCK:
        if key in _IDEMPOTENCY_CACHE:
            if now < _IDEMPOTENCY_EXPIRY.get(key, 0):
                entry = _IDEMPOTENCY_CACHE[key]
                if isinstance(entry, dict) and "response" in entry:
                    cached_fingerprint = entry.get("fingerprint")
                    if incoming_fingerprint is not None and cached_fingerprint is not None:
                        if incoming_fingerprint != cached_fingerprint:
                            logger.warning(
                                "Idempotency conflict for key %s: payload fingerprint mismatch",
                                key,
                            )
                            raise HTTPException(
                                status_code=status.HTTP_409_CONFLICT,
                                detail="Idempotency key was reused with a conflicting request payload.",
                            )
                    return entry["response"]
                return entry
            else:
                _IDEMPOTENCY_CACHE.pop(key, None)
                _IDEMPOTENCY_EXPIRY.pop(key, None)
    return None


def set_idempotent_response(
    key: str,
    response_data: dict,
    fingerprint: Optional[str] = None,
    ttl_seconds: float = 600.0,
):
    now = time.time()
    with _IDEMPOTENCY_LOCK:
        if len(_IDEMPOTENCY_CACHE) > 500:
            expired = [k for k, exp in _IDEMPOTENCY_EXPIRY.items() if now >= exp]
            for k in expired:
                _IDEMPOTENCY_CACHE.pop(k, None)
                _IDEMPOTENCY_EXPIRY.pop(k, None)
            if len(_IDEMPOTENCY_CACHE) > 500:
                oldest = min(_IDEMPOTENCY_EXPIRY, key=_IDEMPOTENCY_EXPIRY.get)
                _IDEMPOTENCY_CACHE.pop(oldest, None)
                _IDEMPOTENCY_EXPIRY.pop(oldest, None)
        _IDEMPOTENCY_CACHE[key] = {
            "response": response_data,
            "fingerprint": fingerprint,
        }
        _IDEMPOTENCY_EXPIRY[key] = now + ttl_seconds


@app.post("/complaints/check-and-create")
async def check_and_create_complaint(
    file: UploadFile = File(...),
    category: str = Form(...),
    severity: str = Form(...),
    road_damage_score: int = Form(...),
    latitude: float = Form(...),
    longitude: float = Form(...),
    location: str = Form(...),
    user_description: Optional[str] = Form(None),
    confirm_different_issue: bool = Form(False),
    db: Session = Depends(get_db),
    current_user: Optional[UserDB] = Depends(get_current_user_optional),
    idempotency_key: Optional[str] = Header(None, alias="Idempotency-Key"),
    x_request_id: Optional[str] = Header(None, alias="X-Request-ID"),
):
    """
    Creates a complaint, but first checks whether this looks like a
    duplicate of an existing, still-open report: same category, GPS
    location within DUPLICATE_DISTANCE_METERS, and a visually similar
    photo (perceptual hash difference below DUPLICATE_HASH_MAX_DIFFERENCE).

    If a duplicate is found, no new row is created — the existing
    complaint is returned instead, along with "duplicate": true.
    """
    submission_token = (idempotency_key or x_request_id or "").strip()
    idempotency_cache_key = None
    payload_fingerprint = None
    image_bytes = await file.read()
    if submission_token:
        user_scope = str(current_user.id) if current_user else "anon"
        idempotency_cache_key = f"{user_scope}:{submission_token}"
        payload_fingerprint = compute_complaint_payload_fingerprint(
            category=category,
            latitude=latitude,
            longitude=longitude,
            image_bytes=image_bytes,
            severity=severity,
            location=location,
        )
        cached_result = get_idempotent_response(
            idempotency_cache_key,
            incoming_fingerprint=payload_fingerprint,
        )
        if cached_result is not None:
            logger.info("Idempotent complaint submission re-served for key: %s", idempotency_cache_key)
            return cached_result
    # ------------------------------------------------------------
    # FINAL ROAD LOCATION SAFETY CHECK
    # ------------------------------------------------------------
    try:
        road_check = find_nearest_road(latitude, longitude)
    except RuntimeError as exc:
        raise HTTPException(
            status_code=503,
            detail=str(exc),
        ) from exc

    if not road_check["near_road"]:
        distance_text = (
            f"{road_check['distance_meters']:.0f} m"
            if road_check["distance_meters"] is not None
            else "more than 60 m"
        )

        raise HTTPException(
            status_code=422,
            detail=(
                "Complaint location is not close enough to a mapped road. "
                f"Current distance: {distance_text}. "
                "Please move closer to the affected road and try again."
            ),
        )
    try:
        raw_image = Image.open(io.BytesIO(image_bytes))
        image = ImageOps.exif_transpose(raw_image).convert("RGB")
    except Exception as exc:
        raise HTTPException(status_code=422, detail="Uploaded file must be a valid image") from exc
    new_hash = imagehash.phash(image)

    candidate = find_duplicate_candidate(
        db=db,
        new_hash=new_hash,
        category=category,
        latitude=latitude,
        longitude=longitude,
    )

    if candidate and candidate["is_potential_duplicate"] and not confirm_different_issue:
        existing = candidate["complaint"]
        # Distinguish retries / self-submissions from genuine independent citizen reports
        submission_token = idempotency_key or x_request_id
        if should_increment_corroboration(
            existing=existing,
            current_user=current_user,
            new_hash=new_hash,
            latitude=latitude,
            longitude=longitude,
            submission_token=submission_token,
        ):
            existing.corroboration_count = (existing.corroboration_count or 0) + 1
            db.commit()
            db.refresh(existing)

        resp = {
            "duplicate": True,
            "message": "This issue appears to already be reported nearby.",
            "complaint": to_response(existing, db),
        }
        if idempotency_cache_key:
            set_idempotent_response(
                idempotency_cache_key,
                resp,
                fingerprint=payload_fingerprint,
            )
        return resp


    # ------------------------------------------------------------
    # PHASE 7G/7H/7I: ROLLOUT / CANARY / SHADOW VALIDATION ROUTER
    # ------------------------------------------------------------
    request_id = f"{file.filename or 'image'}_{str(new_hash)[:8]}_{int(time.time() * 1000)}"
    route_to_unified = rollout_manager.should_route_to_unified(request_id)

    is_needs_review = False
    if route_to_unified:
        from ai.unified_validator import validate_civic_report, UnifiedDecisionState
        val_result = await asyncio.to_thread(
            validate_civic_report,
            image_bytes=image_bytes,
            selected_category=category,
            user_description=user_description,
        )
        if not val_result.valid:
            if val_result.decision in (UnifiedDecisionState.AMBIGUOUS, UnifiedDecisionState.NO_DETECTION):
                is_needs_review = True
                canonical_category = val_result.normalized_selected_category
                authoritative_severity = "Low"
                authoritative_damage_score = 20
            else:
                raise HTTPException(
                    status_code=422,
                    detail=f"Visual verification failed ({val_result.decision.value}): {val_result.reason}",
                )
        else:
            canonical_category = val_result.normalized_selected_category
            authoritative_severity = val_result.severity
            authoritative_damage_score = min(val_result.road_damage_score, max(20, road_damage_score)) if val_result.road_damage_score > 0 else 0
    else:
        # ------------------------------------------------------------
        # PHASE 7C: SERVER-SIDE AI VISUAL VALIDATION ENFORCEMENT (LEGACY)
        # ------------------------------------------------------------
        from ai.validation_service import validate_civic_image, ValidationDecisionState

        legacy_start = time.perf_counter()
        val_result = await asyncio.to_thread(
            validate_civic_image,
            image_bytes=image_bytes,
            selected_category=category,
        )
        legacy_latency_ms = (time.perf_counter() - legacy_start) * 1000.0

        # Run non-blocking shadow evaluation if shadow mode is enabled
        if rollout_manager.is_shadow_enabled():
            def _run_shadow_worker():
                try:
                    from ai.unified_validator import validate_civic_report
                    u_start = time.perf_counter()
                    u_result = validate_civic_report(
                        image_bytes=image_bytes,
                        selected_category=category,
                        user_text=user_description,
                    )
                    u_latency_ms = (time.perf_counter() - u_start) * 1000.0
                    agreement = (val_result.valid == u_result.valid)
                    disagreement_reason = None
                    if not agreement:
                        disagreement_reason = f"Legacy valid={val_result.valid} ({val_result.decision.value}) vs Unified valid={u_result.valid} ({u_result.decision.value})"
                    rec = ShadowRecord(
                        timestamp=time.time(),
                        request_id=request_id,
                        selected_category=category,
                        legacy_valid=val_result.valid,
                        legacy_decision=val_result.decision.value,
                        legacy_detected_categories=val_result.detected_categories,
                        unified_valid=u_result.valid,
                        unified_decision=u_result.decision.value,
                        unified_detected_categories=u_result.detected_categories,
                        agreement=agreement,
                        disagreement_reason=disagreement_reason,
                        llm_used=u_result.reasoning_used,
                        llm_decision=u_result.decision.value if u_result.reasoning_used else None,
                        legacy_latency_ms=round(legacy_latency_ms, 2),
                        unified_latency_ms=round(u_latency_ms, 2),
                    )
                    rollout_manager.record_shadow(rec)
                except Exception as shadow_err:
                    logger.warning(f"Shadow evaluation encountered an error: {shadow_err}")

            import threading
            t = threading.Thread(target=_run_shadow_worker, daemon=True)
            t.start()

        if val_result.decision == ValidationDecisionState.INVALID_IMAGE:
            raise HTTPException(
                status_code=422,
                detail=f"Uploaded file must be a valid image: {val_result.reason}",
            )

        if val_result.decision == ValidationDecisionState.CATEGORY_MISMATCH:
            raise HTTPException(
                status_code=422,
                detail=(
                    f"Visual verification failed: Image does not match selected category '{category}'. "
                    f"Detected: {', '.join(val_result.detected_categories)}. {val_result.reason}"
                ),
            )

        if val_result.decision in (
            ValidationDecisionState.NO_DETECTION,
            ValidationDecisionState.LOW_CONFIDENCE,
            ValidationDecisionState.NEEDS_REVIEW,
        ):
            is_needs_review = True
            canonical_category = val_result.normalized_selected_category
            authoritative_severity = "Low"
            if val_result.best_detection is not None:
                authoritative_damage_score = int(min(100, max(20, round(val_result.best_detection.confidence * 100))))
            else:
                authoritative_damage_score = 20
        else:
            # Server-authoritative category canonicalization
            canonical_category = val_result.normalized_selected_category

            # Server-authoritative severity and road damage score validation/bounding
            # (Prevents direct API clients from claiming arbitrary severity / road_damage_score)
            if val_result.best_detection is not None:
                detection_conf = val_result.best_detection.confidence
                # Provisional server-side damage score based on model confidence
                server_calculated_score = int(min(100, max(20, round(detection_conf * 100))))
                # Client-claimed score cannot arbitrarily exceed server-grounded score
                authoritative_damage_score = min(server_calculated_score, max(20, road_damage_score))

                # Authoritative severity derived from score
                if authoritative_damage_score > 75:
                    authoritative_severity = "High"
                elif authoritative_damage_score > 50:
                    authoritative_severity = "Medium"
                else:
                    authoritative_severity = "Low"
            else:
                # For DEFERRED_TO_LANGUAGE_REASONING (Other Civic Issue)
                authoritative_damage_score = 0
                authoritative_severity = (
                    severity if severity in ["Low", "Medium", "High"] else "Not analyzed"
                )

    # No duplicate found — create a fresh complaint
    new_id = f"CFX-2026-{str(uuid.uuid4())[:6].upper()}"
    try:
        image_storage_path = store_complaint_image(image_bytes, file.filename or "image.jpg", file.content_type)
        if not image_storage_path:
            raise RuntimeError("store_complaint_image returned empty storage path")
    except Exception as exc:
        logger.exception("Image persistence failure during complaint creation: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Image persistence failure: Visual evidence could not be stored ({str(exc)}). Complaint creation aborted.",
        ) from exc

    complaint_status = "Pending" if is_needs_review else "Submitted"
    new_complaint = ComplaintDB(
        id=new_id,
        category=canonical_category,
        severity=authoritative_severity,
        status=complaint_status,
        location=location,
        latitude=latitude,
        longitude=longitude,
        road_damage_score=authoritative_damage_score,
        image_hash=str(new_hash),
        image_storage_path=image_storage_path,
        corroboration_count=0,
        reporter_user_id=current_user.id if current_user else None,
        reported_at=datetime.utcnow(),
    )

    try:
        db.add(new_complaint)
        # Phase 8A: Create review record with feature snapshot for every validated complaint
        from ai.review_service import create_review_candidate, should_audit_sample
        from ai.dataset_pipeline import extract_feature_vector
        needs_review = getattr(val_result, "needs_human_review", False) or is_needs_review
        dec_val = getattr(val_result.decision, "value", str(val_result.decision)) if hasattr(val_result, "decision") else ""
        is_ambiguous = (dec_val == "AMBIGUOUS") or is_needs_review
        is_sampled = should_audit_sample()
        review_reason = (
            "AMBIGUOUS_VISION" if is_needs_review
            else ("NEEDS_HUMAN_REVIEW" if needs_review
                  else ("AMBIGUOUS_VISION" if is_ambiguous
                        else ("AUDIT_SAMPLE" if is_sampled
                              else "VALIDATED_SUBMISSION")))
        )
        dets_list = getattr(val_result, "all_detections", None) or getattr(val_result, "detections", None) or []
        predicted_boxes = [
            {
                "class_id": d.class_id,
                "class_name": d.class_name,
                "confidence": round(d.confidence, 4),
                "bbox": d.bbox_normalized,
            }
            for d in dets_list
            if hasattr(d, "bbox_normalized") and d.bbox_normalized
        ]
        candidate1_detection = getattr(val_result, "best_detection", None)
        candidate1_confidence = getattr(candidate1_detection, "confidence", None)
        feat_dict = extract_feature_vector(
            detections=dets_list,
            complaint_dict={
                "description": user_description or "",
                "road_damage_score": authoritative_damage_score,
                "corroboration_count": 0,
                "category_match": not is_needs_review and getattr(val_result, "category_matches", True),
            },
            reported_at=new_complaint.reported_at,
        )
        review_candidate = create_review_candidate(
            db=db,
            complaint_id=new_complaint.id,
            reason=review_reason,
            ai_category=canonical_category,
            ai_severity=authoritative_severity,
            # Unified validation may carry reasoning confidence when no
            # Candidate1 detection exists. Store only a Candidate1 detection
            # score in the Candidate1 confidence field.
            ai_confidence=candidate1_confidence if candidate1_confidence is not None else 0.0,
            ai_reasoning_decision="AMBIGUOUS_VISION" if is_needs_review else (dec_val or "VALIDATED"),
            ai_feature_snapshot=feat_dict,
            audit_metadata={
                "user_description": user_description or "",
                "candidate1_confidence_available": candidate1_confidence is not None,
                "needs_human_review": is_needs_review,
                "predicted_boxes": predicted_boxes,
            },
        )
        if is_needs_review and not review_candidate:
            raise RuntimeError("Failed to create review ticket for pending complaint.")
        db.commit()
        db.refresh(new_complaint)

        if new_complaint.reporter_user_id:
            try:
                create_notification(
                    db,
                    user_id=new_complaint.reporter_user_id,
                    complaint_id=new_complaint.id,
                    message=f"Your complaint #{new_complaint.id} ({new_complaint.category}) has been submitted successfully.",
                )
            except Exception as notif_err:
                logger.warning("Failed to create submission notification: %s", notif_err)
    except Exception as exc:
        db.rollback()
        logger.exception(
            "Atomic persistence failure during complaint creation (orphaned_image_storage_path='%s'): %s",
            image_storage_path,
            exc,
        )
        if isinstance(exc, HTTPException):
            raise exc
        raise HTTPException(
            status_code=500,
            detail=f"Failed to submit complaint cleanly: {str(exc)}",
        ) from exc

    resp = {
        "duplicate": False,
        "message": "Complaint created.",
        "complaint": to_response(new_complaint, db),
    }
    if idempotency_cache_key:
        set_idempotent_response(
            idempotency_cache_key,
            resp,
            fingerprint=payload_fingerprint,
        )
    return resp


@app.patch("/complaints/{complaint_id}/status")
def update_status(
    complaint_id: str,
    status: str,
    db: Session = Depends(get_db),
    _: UserDB = Depends(require_municipality_user),
):
    c = db.query(ComplaintDB).filter(ComplaintDB.id == complaint_id).first()
    if not c:
        raise HTTPException(status_code=404, detail="Complaint not found")
    allowed_transitions = {
        "Submitted": {"In Progress", "Resolved", "Rejected"},
        "Pending": {"Submitted", "In Progress", "Resolved", "Rejected"},
        "Pending Review": {"Submitted", "In Progress", "Resolved", "Rejected"},
        "In Progress": {"Resolved", "Rejected"},
        "Resolved": set(),
        "Rejected": set(),
    }
    if status not in allowed_transitions:
        raise HTTPException(status_code=422, detail="Invalid complaint status")
    if status == c.status:
        return to_response(c, db)
    if status not in allowed_transitions.get(c.status, set()):
        raise HTTPException(
            status_code=409,
            detail=f"Cannot transition complaint from '{c.status}' to '{status}'",
        )
    c.status = status
    db.commit()
    db.refresh(c)

    if c.reporter_user_id:
        create_notification(
            db,
            user_id=c.reporter_user_id,
            complaint_id=c.id,
            message=f"Your complaint {c.id} ({c.category}) is now '{status}'.",
        )

    return to_response(c, db)


@app.get("/stats")
def get_stats(db: Session = Depends(get_db)):
    status_counts = (
        db.query(ComplaintDB.status, func.count(ComplaintDB.id))
        .group_by(ComplaintDB.status)
        .all()
    )
    counts = {st: cnt for st, cnt in status_counts if st is not None}
    total = sum(counts.values())
    in_progress = counts.get("In Progress", 0)
    resolved = counts.get("Resolved", 0)
    pending = counts.get("Submitted", 0) + counts.get("Pending", 0)
    return {
        "total": total,
        "in_progress": in_progress,
        "resolved": resolved,
        "pending": pending,
    }


# -------- Admin routes: Departments, Officers, Assignment --------
@app.get("/admin/departments", response_model=list[DepartmentOut])
def list_departments(db: Session = Depends(get_db), _: UserDB = Depends(require_municipality_user)):
    departments = db.query(DepartmentDB).all()
    return [DepartmentOut(id=d.id, name=d.name) for d in departments]


@app.post("/admin/departments", response_model=DepartmentOut)
def create_department(
    payload: DepartmentCreate,
    db: Session = Depends(get_db),
    _: UserDB = Depends(require_municipality_user),
):
    existing = db.query(DepartmentDB).filter(DepartmentDB.name == payload.name).first()
    if existing:
        raise HTTPException(status_code=400, detail="A department with this name already exists")
    dept = DepartmentDB(id=str(uuid.uuid4()), name=payload.name)
    db.add(dept)
    db.commit()
    db.refresh(dept)
    invalidate_static_metadata_cache()
    return DepartmentOut(id=dept.id, name=dept.name)


def log_audit_event(
    db: Session,
    action: str,
    actor_id: str,
    actor_email: Optional[str] = None,
    target_id: Optional[str] = None,
    target_type: Optional[str] = None,
    details: Optional[Any] = None,
) -> AuditLogDB:
    details_str = json.dumps(details) if isinstance(details, (dict, list)) else (str(details) if details else None)
    log_entry = AuditLogDB(
        id=str(uuid.uuid4()),
        action=action,
        actor_id=actor_id,
        actor_email=actor_email,
        target_id=target_id,
        target_type=target_type,
        details=details_str,
        created_at=datetime.utcnow(),
    )
    db.add(log_entry)
    return log_entry


@app.get("/admin/officers", response_model=list[OfficerOut])
def list_officers(db: Session = Depends(get_db), _: UserDB = Depends(require_municipality_user)):
    officers = db.query(OfficerDB).all()
    result = []
    for o in officers:
        dept = db.query(DepartmentDB).filter(DepartmentDB.id == o.department_id).first()
        linked_user = db.query(UserDB).filter(UserDB.id == o.user_id).first() if o.user_id else None

        assigned_cats = []
        if o.assigned_categories:
            try:
                assigned_cats = json.loads(o.assigned_categories)
                if not isinstance(assigned_cats, list):
                    assigned_cats = [o.assigned_categories]
            except Exception:
                assigned_cats = [c.strip() for c in o.assigned_categories.split(",") if c.strip()]

        result.append(OfficerOut(
            id=o.id,
            name=o.name,
            email=linked_user.email if linked_user else None,
            phone=o.phone,
            department_id=o.department_id,
            department_name=dept.name if dept else "Unknown",
            user_id=o.user_id,
            role=linked_user.role if linked_user else ("municipality" if o.is_active is not False else None),
            is_active=bool(o.is_active is not False),
            assigned_categories=assigned_cats,
        ))
    return result


@app.post("/admin/officers", response_model=OfficerOut, status_code=status.HTTP_201_CREATED)
def create_officer(
    payload: OfficerCreate,
    db: Session = Depends(get_db),
    current_user: UserDB = Depends(require_admin_user),
):
    name = (payload.name or "").strip()
    if not name:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Officer full name is required.",
        )

    dept = db.query(DepartmentDB).filter(DepartmentDB.id == payload.department_id).first()
    if not dept:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Department not found.",
        )

    email = (payload.email or "").strip().lower()
    user_id = payload.user_id
    linked_user = None

    if email:
        email_pattern = r"^[^@\s]+@[^@\s]+\.[^@\s]+$"
        if not re.match(email_pattern, email):
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="A valid email address is required.",
            )

        existing_user = db.query(UserDB).filter(UserDB.email == email).first()
        if existing_user:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="An account with this email is already registered.",
            )

        temp_secret = secrets.token_urlsafe(24)
        linked_user = UserDB(
            id=str(uuid.uuid4()),
            name=name,
            email=email,
            hashed_password=hash_password(temp_secret),
            role="municipality",
            department_id=dept.id,
            is_verified=True,
            is_active=True if payload.is_active is None else payload.is_active,
            created_at=datetime.utcnow(),
        )
        db.add(linked_user)
        db.flush()
        user_id = linked_user.id
    elif user_id:
        linked_user = db.query(UserDB).filter(UserDB.id == user_id).first()
        if not linked_user:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Specified user not found.",
            )
        if linked_user.role not in {"admin", "municipality"}:
            linked_user.role = "municipality"
        if not linked_user.department_id:
            linked_user.department_id = dept.id
        email = linked_user.email
    else:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Officer email address is required.",
        )

    if user_id:
        existing_officer = db.query(OfficerDB).filter(OfficerDB.user_id == user_id).first()
        if existing_officer:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="An officer record is already linked to this user account.",
            )

    valid_categories = []
    if payload.assigned_categories:
        for cat in payload.assigned_categories:
            if isinstance(cat, str) and cat.strip():
                normalized = normalize_app_category(cat)
                if normalized not in valid_categories:
                    valid_categories.append(normalized)

    assigned_cats_json = json.dumps(valid_categories) if valid_categories else None
    officer = OfficerDB(
        id=str(uuid.uuid4()),
        name=name,
        phone=payload.phone.strip() if payload.phone and payload.phone.strip() else None,
        department_id=dept.id,
        user_id=user_id,
        assigned_categories=assigned_cats_json,
        is_active=True if payload.is_active is None else payload.is_active,
    )
    db.add(officer)
    log_audit_event(
        db=db,
        action="OFFICER_CREATE",
        actor_id=current_user.id,
        actor_email=current_user.email,
        target_id=officer.id,
        target_type="OFFICER",
        details={
            "name": officer.name,
            "email": email,
            "phone": officer.phone,
            "department_id": officer.department_id,
            "department_name": dept.name,
            "categories": valid_categories,
            "is_active": officer.is_active,
        },
    )
    db.commit()
    db.refresh(officer)
    invalidate_static_metadata_cache()
    return OfficerOut(
        id=officer.id,
        name=officer.name,
        email=email,
        phone=officer.phone,
        department_id=officer.department_id,
        department_name=dept.name,
        user_id=officer.user_id,
        role="municipality",
        is_active=bool(officer.is_active is not False),
        assigned_categories=valid_categories,
    )


@app.patch("/admin/officers/{officer_id}/categories", response_model=OfficerOut)
def update_officer_categories(
    officer_id: str,
    payload: OfficerCategoriesUpdate,
    db: Session = Depends(get_db),
    current_user: UserDB = Depends(require_municipality_user),
):
    officer = db.query(OfficerDB).filter(OfficerDB.id == officer_id).first()
    if not officer:
        raise HTTPException(status_code=404, detail="Officer not found")

    valid_categories = []
    for cat in payload.categories:
        normalized = normalize_app_category(cat)
        valid_categories.append(normalized)

    prev_categories = []
    if officer.assigned_categories:
        try:
            prev_categories = json.loads(officer.assigned_categories)
        except Exception:
            prev_categories = [officer.assigned_categories]

    officer.assigned_categories = json.dumps(valid_categories)
    log_audit_event(
        db=db,
        action="CATEGORY_PERMISSION_UPDATE",
        actor_id=current_user.id,
        actor_email=current_user.email,
        target_id=officer.id,
        target_type="OFFICER",
        details={"previous": prev_categories, "updated": valid_categories},
    )
    db.commit()
    db.refresh(officer)
    invalidate_static_metadata_cache()

    dept = db.query(DepartmentDB).filter(DepartmentDB.id == officer.department_id).first()
    linked_user = db.query(UserDB).filter(UserDB.id == officer.user_id).first() if officer.user_id else None

    return OfficerOut(
        id=officer.id,
        name=officer.name,
        phone=officer.phone,
        department_id=officer.department_id,
        department_name=dept.name if dept else "Unknown",
        user_id=officer.user_id,
        role=linked_user.role if linked_user else ("municipality" if officer.is_active is not False else None),
        is_active=bool(officer.is_active is not False),
        assigned_categories=valid_categories,
    )


@app.patch("/admin/officers/{officer_id}/status", response_model=OfficerOut)
def update_officer_status(
    officer_id: str,
    payload: OfficerStatusUpdate,
    db: Session = Depends(get_db),
    current_user: UserDB = Depends(require_municipality_user),
):
    officer = db.query(OfficerDB).filter(OfficerDB.id == officer_id).first()
    if not officer:
        raise HTTPException(status_code=404, detail="Officer not found")

    prev_status = bool(officer.is_active is not False)
    officer.is_active = payload.is_active
    log_audit_event(
        db=db,
        action="OFFICER_STATUS_CHANGE",
        actor_id=current_user.id,
        actor_email=current_user.email,
        target_id=officer.id,
        target_type="OFFICER",
        details={"previous_status": prev_status, "new_status": payload.is_active},
    )
    db.commit()
    db.refresh(officer)
    invalidate_static_metadata_cache()

    dept = db.query(DepartmentDB).filter(DepartmentDB.id == officer.department_id).first()
    linked_user = db.query(UserDB).filter(UserDB.id == officer.user_id).first() if officer.user_id else None
    assigned_cats = []
    if officer.assigned_categories:
        try:
            assigned_cats = json.loads(officer.assigned_categories)
        except Exception:
            pass

    return OfficerOut(
        id=officer.id,
        name=officer.name,
        phone=officer.phone,
        department_id=officer.department_id,
        department_name=dept.name if dept else "Unknown",
        user_id=officer.user_id,
        role=linked_user.role if linked_user else ("municipality" if officer.is_active is not False else None),
        is_active=bool(officer.is_active is not False),
        assigned_categories=assigned_cats,
    )


@app.get("/admin/users", response_model=list[UserOut])
def list_users(db: Session = Depends(get_db), _: UserDB = Depends(require_municipality_user)):
    users = db.query(UserDB).all()
    departments = {d.id: d.name for d in db.query(DepartmentDB).all()}
    result = []
    for u in users:
        dept_name = departments.get(u.department_id) if u.department_id else None
        result.append(UserOut(
            id=u.id,
            name=u.name,
            email=u.email,
            role=u.role,
            department_id=u.department_id,
            department_name=dept_name,
            is_active=bool(u.is_active is not False),
            is_verified=bool(u.is_verified),
            created_at=u.created_at.isoformat() if u.created_at else None,
        ))
    return result


@app.patch("/admin/users/{user_id}/role", response_model=UserOut)
def update_user_role(
    user_id: str,
    payload: UserRoleUpdate,
    db: Session = Depends(get_db),
    current_user: UserDB = Depends(require_municipality_user),
):
    user = db.query(UserDB).filter(UserDB.id == user_id).first()
    if not user:
        raise HTTPException(status_code=404, detail="User not found")

    target_role = payload.role.strip().lower()
    allowed_roles = {"admin", "municipality", "reviewer", "citizen"}
    if target_role not in allowed_roles:
        raise HTTPException(
            status_code=400,
            detail=f"Invalid role '{payload.role}'. Must be one of: {', '.join(sorted(allowed_roles))}",
        )

    prev_role = user.role
    user.role = target_role
    log_audit_event(
        db=db,
        action="ROLE_CHANGE",
        actor_id=current_user.id,
        actor_email=current_user.email,
        target_id=user.id,
        target_type="USER",
        details={"previous_role": prev_role, "new_role": target_role},
    )
    db.commit()
    db.refresh(user)

    dept = db.query(DepartmentDB).filter(DepartmentDB.id == user.department_id).first() if user.department_id else None
    return UserOut(
        id=user.id,
        name=user.name,
        email=user.email,
        role=user.role,
        department_id=user.department_id,
        department_name=dept.name if dept else None,
        is_active=bool(user.is_active is not False),
        is_verified=bool(user.is_verified),
        created_at=user.created_at.isoformat() if user.created_at else None,
    )


@app.patch("/admin/users/{user_id}/status", response_model=UserOut)
def update_user_status(
    user_id: str,
    payload: UserStatusUpdate,
    db: Session = Depends(get_db),
    current_user: UserDB = Depends(require_municipality_user),
):
    user = db.query(UserDB).filter(UserDB.id == user_id).first()
    if not user:
        raise HTTPException(status_code=404, detail="User not found")

    prev_status = bool(user.is_active is not False)
    user.is_active = payload.is_active
    log_audit_event(
        db=db,
        action="USER_STATUS_CHANGE",
        actor_id=current_user.id,
        actor_email=current_user.email,
        target_id=user.id,
        target_type="USER",
        details={"previous_status": prev_status, "new_status": payload.is_active},
    )
    db.commit()
    db.refresh(user)

    dept = db.query(DepartmentDB).filter(DepartmentDB.id == user.department_id).first() if user.department_id else None
    return UserOut(
        id=user.id,
        name=user.name,
        email=user.email,
        role=user.role,
        department_id=user.department_id,
        department_name=dept.name if dept else None,
        is_active=bool(user.is_active is not False),
        is_verified=bool(user.is_verified),
        created_at=user.created_at.isoformat() if user.created_at else None,
    )


@app.get("/admin/audit-logs", response_model=list[AuditLogOut])
def get_audit_logs(
    limit: int = 100,
    db: Session = Depends(get_db),
    _: UserDB = Depends(require_municipality_user),
):
    logs = db.query(AuditLogDB).order_by(AuditLogDB.created_at.desc()).limit(limit).all()
    return [
        AuditLogOut(
            id=log.id,
            action=log.action,
            actor_id=log.actor_id,
            actor_email=log.actor_email,
            target_id=log.target_id,
            target_type=log.target_type,
            details=log.details,
            created_at=log.created_at.isoformat(),
        )
        for log in logs
    ]


@app.patch("/complaints/{complaint_id}/assign", response_model=Complaint)
def assign_complaint(
    complaint_id: str,
    payload: AssignRequest,
    db: Session = Depends(get_db),
    current_user: UserDB = Depends(require_municipality_user),
):
    c = db.query(ComplaintDB).filter(ComplaintDB.id == complaint_id).first()
    if not c:
        raise HTTPException(status_code=404, detail="Complaint not found")

    assigned_dept_name = None
    assigned_officer_name = None
    prev_officer_id = c.assigned_officer_id
    prev_dept_id = c.assigned_department_id

    if payload.department_id is not None:
        dept = db.query(DepartmentDB).filter(DepartmentDB.id == payload.department_id).first()
        if not dept:
            raise HTTPException(status_code=404, detail="Department not found")
        c.assigned_department_id = payload.department_id
        assigned_dept_name = dept.name

    if payload.officer_id is not None:
        officer = db.query(OfficerDB).filter(OfficerDB.id == payload.officer_id).first()
        if not officer:
            raise HTTPException(status_code=404, detail="Officer not found")

        # Check active status
        if officer.is_active is False:
            raise HTTPException(status_code=422, detail=f"Officer '{officer.name}' is deactivated and cannot be assigned.")

        # Check category permissions
        if officer.assigned_categories:
            try:
                allowed_cats = json.loads(officer.assigned_categories)
                if isinstance(allowed_cats, list) and len(allowed_cats) > 0:
                    norm_complaint_cat = normalize_app_category(c.category)
                    norm_allowed_cats = [normalize_app_category(cat) for cat in allowed_cats]
                    if norm_complaint_cat not in norm_allowed_cats:
                        raise HTTPException(
                            status_code=422,
                            detail=f"Officer '{officer.name}' does not have permission for category '{c.category}'.",
                        )
            except HTTPException:
                raise
            except Exception:
                pass

        c.assigned_officer_id = payload.officer_id
        assigned_officer_name = officer.name
        # An officer always belongs to one department. Reject contradictory
        # assignment payloads, and infer the department when only an officer
        # was supplied by an older dashboard client.
        if payload.department_id and officer.department_id != payload.department_id:
            raise HTTPException(status_code=422, detail="Officer does not belong to selected department")
        if not payload.department_id:
            c.assigned_department_id = officer.department_id
            officer_dept = db.query(DepartmentDB).filter(DepartmentDB.id == officer.department_id).first()
            assigned_dept_name = officer_dept.name if officer_dept else None

    # Assigning someone naturally moves a fresh complaint into progress
    status_changed_to_in_progress = c.status == "Submitted"
    if status_changed_to_in_progress:
        c.status = "In Progress"

    # Log audit event
    assignment_action = "COMPLAINT_REASSIGNMENT" if prev_officer_id else "COMPLAINT_ASSIGNMENT"
    log_audit_event(
        db=db,
        action=assignment_action,
        actor_id=current_user.id,
        actor_email=current_user.email,
        target_id=c.id,
        target_type="COMPLAINT",
        details={
            "complaint_id": c.id,
            "category": c.category,
            "previous_officer_id": prev_officer_id,
            "new_officer_id": c.assigned_officer_id,
            "previous_department_id": prev_dept_id,
            "new_department_id": c.assigned_department_id,
            "status": c.status,
        },
    )

    db.commit()
    db.refresh(c)

    if c.reporter_user_id:
        who = assigned_officer_name or assigned_dept_name
        if who:
            create_notification(
                db,
                user_id=c.reporter_user_id,
                complaint_id=c.id,
                message=f"Your complaint {c.id} ({c.category}) has been assigned to {who}.",
            )
        elif status_changed_to_in_progress:
            create_notification(
                db,
                user_id=c.reporter_user_id,
                complaint_id=c.id,
                message=f"Your complaint {c.id} ({c.category}) is now 'In Progress'.",
            )

    if officer and officer.user_id:
        create_notification(
            db,
            user_id=officer.user_id,
            complaint_id=c.id,
            message=f"New assignment: Complaint #{c.id} ({c.category}) at {c.location} has been assigned to you.",
        )

    return to_response(c, db)



# -------- Notification routes --------
@app.get("/notifications", response_model=list[NotificationOut])
def get_notifications(
    db: Session = Depends(get_db),
    current_user: UserDB = Depends(get_current_user),
):
    notifs = (
        db.query(NotificationDB)
        .filter(NotificationDB.user_id == current_user.id)
        .order_by(NotificationDB.created_at.desc())
        .all()
    )
    return [
        NotificationOut(
            id=n.id,
            complaint_id=n.complaint_id,
            message=n.message,
            is_read=n.is_read,
            created_at=n.created_at.isoformat(),
        )
        for n in notifs
    ]


@app.get("/notifications/unread-count")
def get_unread_notification_count(
    db: Session = Depends(get_db),
    current_user: UserDB = Depends(get_current_user),
):
    count = (
        db.query(NotificationDB)
        .filter(NotificationDB.user_id == current_user.id, NotificationDB.is_read == False)  # noqa: E712
        .count()
    )
    return {"unread_count": count}


@app.patch("/notifications/{notification_id}/read")
def mark_notification_read(
    notification_id: str,
    db: Session = Depends(get_db),
    current_user: UserDB = Depends(get_current_user),
):
    n = (
        db.query(NotificationDB)
        .filter(NotificationDB.id == notification_id, NotificationDB.user_id == current_user.id)
        .first()
    )
    if not n:
        raise HTTPException(status_code=404, detail="Notification not found")
    n.is_read = True
    db.commit()
    return {"message": "Marked as read"}


@app.patch("/notifications/mark-all-read")
def mark_all_notifications_read(
    db: Session = Depends(get_db),
    current_user: UserDB = Depends(get_current_user),
):
    db.query(NotificationDB).filter(
        NotificationDB.user_id == current_user.id, NotificationDB.is_read == False  # noqa: E712
    ).update({"is_read": True})
    db.commit()
    return {"message": "All notifications marked as read"}


@app.post("/detect")
async def detect_pothole(file: UploadFile = File(...)):
    """
    Real AI detection endpoint.
    Takes an uploaded image, runs it through the trained YOLO model,
    and returns the detected category, confidence, and a simple
    road damage score derived from the detection.
    """
    image_bytes = await file.read()

    logger.info("YOLO START")
    t_yolo = time.time()

    def _infer():
        image = Image.open(io.BytesIO(image_bytes)).convert("RGB")
        w, h = image.size
        res = yolo_model.predict(image, conf=0.45, verbose=False)
        return res[0], w, h

    result, img_w, img_h = await asyncio.to_thread(_infer)
    logger.info("YOLO END: %.3f sec", time.time() - t_yolo)

    if len(result.boxes) == 0:
        return {
            "detected": False,
            "category": "No issue detected",
            "confidence": 0.0,
            "severity": "None",
            "road_damage_score": 0,
        }

    # Take the highest-confidence box for the displayed category/confidence,
    # but calculate the damage score from ALL detected potholes — a road with
    # many small potholes should score just as severe as one with a single
    # big one, not get diluted down to "Medium".
    best_box = max(result.boxes, key=lambda b: float(b.conf[0]))
    confidence = float(best_box.conf[0])
    class_id = int(best_box.cls[0])
    class_name = yolo_model.names[class_id]

    pothole_count = len(result.boxes)
    safe_area = max(float(img_w * img_h), 1.0)

    total_area_ratio = 0.0
    confidence_sum = 0.0
    for box in result.boxes:
        x1, y1, x2, y2 = box.xyxy[0].tolist()
        total_area_ratio += ((x2 - x1) * (y2 - y1)) / safe_area
        confidence_sum += float(box.conf[0])
    avg_confidence = confidence_sum / pothole_count

    # ------------------------------------------------------------
    # ROAD DAMAGE SCORE
    # ------------------------------------------------------------
    # Score is based on three factors:
    #
    # 1. Damage area  -> 50%
    # 2. Pothole count -> 25%
    # 3. AI confidence -> 25%
    #
    # Final score is kept in the 20-100 range.
    #
    # Severity:
    # 20-50  -> Low
    # 51-75  -> Medium
    # 76-100 -> High
    # ------------------------------------------------------------

    # 1. DAMAGE AREA SCORE — 50%
    #
    # total_area_ratio represents the combined area of detected
    # potholes relative to the complete image.
    #
    # Small visible damage should remain low, while large damaged
    # regions should contribute strongly.
    area_score = min(total_area_ratio / 0.20, 1.0) * 50

    # 2. POTHOLE COUNT SCORE — 25%
    #
    # More separate potholes indicate more widespread road damage.
    # We cap the useful contribution at 5 potholes.
    count_score = min(pothole_count / 5.0, 1.0) * 25

    # 3. AI CONFIDENCE SCORE — 25%
    #
    # Higher confidence means the model is more certain that the
    # detected objects are actually potholes.
    confidence_score = avg_confidence * 25

    # Combined raw score.
    raw_score = area_score + count_score + confidence_score

    # Keep the useful CivicFix score between 20 and 100.
    # A detected issue should never be shown as 0-19.
    road_damage_score = int(round(
        max(20, min(100, raw_score))
    ))

    # ------------------------------------------------------------
    # SEVERITY IS DIRECTLY DERIVED FROM THE DAMAGE SCORE
    # ------------------------------------------------------------

    if road_damage_score <= 50:
        severity = "Low"
    elif road_damage_score <= 75:
        severity = "Medium"
    else:
        severity = "High"

    return {
        "detected": True,
        "category": class_name,
        "confidence": round(confidence, 3),
        "severity": severity,
        "road_damage_score": road_damage_score,
        "pothole_count": pothole_count,
    }


# ---------------- Local Category Validation (Candidate 1 YOLO) ----------------

ALLOWED_CIVIC_CATEGORIES = [
    "Pothole / Road Damage",
    "Garbage / Waste",
    "Street Light",
    "Water Leakage",
    "Waterlogging / Drainage",
    "Traffic Light / Signal",
    "Other Civic Issue",
    "Unclear / Unsupported",
]

CATEGORY_ID_TO_TITLE = {
    "pothole": "Pothole / Road Damage",
    "garbage": "Garbage / Waste",
    "street_light": "Street Light",
    "water_leakage": "Water Leakage",
    "waterlogging": "Waterlogging / Drainage",
    "traffic_signal": "Traffic Light / Signal",
    "other": "Other Civic Issue",
}


class AIProviderError(Exception):
    def __init__(self, status_code: int, detail: str, is_timeout: bool = False, is_network: bool = False, is_rate_limit: bool = False):
        super().__init__(detail)
        self.status_code = status_code
        self.detail = detail
        self.is_timeout = is_timeout
        self.is_network = is_network
        self.is_rate_limit = is_rate_limit


def preprocess_image_for_ai(image_bytes: bytes, mime_type: str) -> tuple[str, str]:
    """
    Process and downscale image in memory with PIL to 1024x1024 JPEG to minimize upload size & latency.
    Returns (base64_data, actual_mime).
    """
    try:
        pil_img = Image.open(io.BytesIO(image_bytes))
        pil_img = ImageOps.exif_transpose(pil_img) or pil_img
        pil_img = pil_img.convert("RGB")
        pil_img.thumbnail((1024, 1024), Image.Resampling.LANCZOS)
        buf = io.BytesIO()
        pil_img.save(buf, format="JPEG", quality=85)
        processed_jpeg_bytes = buf.getvalue()
        base64_data = base64.b64encode(processed_jpeg_bytes).decode("utf-8")
        actual_mime = "image/jpeg"
    except Exception as exc:
        logger.warning("Could not optimize image for AI in memory, falling back to raw bytes: %s", exc)
        base64_data = base64.b64encode(image_bytes).decode("utf-8")
        actual_mime = mime_type if mime_type in ["image/jpeg", "image/png", "image/webp", "image/heic", "image/heif"] else "image/jpeg"
    return base64_data, actual_mime


def _extract_json_from_text(text: str) -> dict:
    """
    Safely parses JSON from model output, stripping code blocks or extra wrapping if present.
    """
    text = text.strip()
    if text.startswith("```"):
        lines = text.split("\n")
        if lines[0].startswith("```"):
            lines = lines[1:]
        if lines and lines[-1].strip().startswith("```"):
            lines = lines[:-1]
        text = "\n".join(lines).strip()
    try:
        return json.loads(text)
    except Exception:
        start_idx = text.find("{")
        end_idx = text.rfind("}")
        if start_idx != -1 and end_idx != -1 and end_idx > start_idx:
            return json.loads(text[start_idx : end_idx + 1])
        raise


def sanitize_and_validate_ai_response(parsed_result: dict, normalized_selected: str) -> dict:
    """
    Sanitizes raw AI JSON output into the strict CategoryValidationResponse structure.
    """
    detected_cat = parsed_result.get("detected_category", "Unclear / Unsupported")
    if detected_cat not in ALLOWED_CIVIC_CATEGORIES:
        detected_cat = "Unclear / Unsupported"

    confidence = parsed_result.get("confidence", 0.0)
    try:
        confidence = float(confidence)
        confidence = max(0.0, min(1.0, confidence))
    except (ValueError, TypeError):
        confidence = 0.0

    reason = parsed_result.get("reason") or f"Detected as {detected_cat}"

    # Compute final matched flag strictly
    if detected_cat == "Unclear / Unsupported":
        matched = False
        can_submit = True
        validation_status = "NEEDS_REVIEW"
    elif normalized_selected.lower() == "other civic issue":
        matched = detected_cat != "Unclear / Unsupported"
        can_submit = True
        validation_status = "MATCH" if matched else "MISMATCH"
    else:
        matched = detected_cat.strip().lower() == normalized_selected.strip().lower()
        can_submit = matched
        validation_status = "MATCH" if matched else "MISMATCH"

    return {
        "matched": matched,
        "detected_category": detected_cat,
        "confidence": round(confidence, 3),
        "reason": str(reason),
        "can_submit": can_submit,
        "validation_status": validation_status,
    }


def validate_category_local(image_bytes: bytes, selected_category: str) -> dict:
    """
    Validates civic category deterministically using Phase 6B Candidate 1 YOLOv8n visual evidence.
    Zero external AI calls (zero external network dependency).
    Produces a 100% backward-compatible payload matching CategoryValidationResponse.
    Distinguishes MATCH, MISMATCH, INVALID, and NEEDS_REVIEW outcomes.
    """
    from ai.validation_service import validate_civic_image, ValidationDecisionState

    val_result = validate_civic_image(
        image_bytes=image_bytes,
        selected_category=selected_category,
    )

    is_road_defect = val_result.normalized_selected_category == "Pothole / Road Damage"

    if val_result.decision == ValidationDecisionState.VALID:
        conf = round(val_result.confidence, 3)
        score = int(min(100, max(20, round(val_result.confidence * 100))))
        sev = "High" if score > 75 else ("Medium" if score > 50 else "Low")
        return {
            "matched": True,
            "detected_category": val_result.normalized_selected_category,
            "confidence": conf,
            "reason": val_result.reason,
            "can_submit": True,
            "validation_status": "MATCH",
            "severity": sev,
            "road_damage_score": score if is_road_defect else None,
        }
    elif val_result.decision == ValidationDecisionState.CATEGORY_MISMATCH:
        detected = (
            val_result.detected_categories[0]
            if val_result.detected_categories
            else "Unclear / Unsupported"
        )
        return {
            "matched": False,
            "detected_category": detected,
            "confidence": round(val_result.confidence, 3),
            "reason": val_result.reason,
            "can_submit": False,
            "validation_status": "MISMATCH",
            "severity": None,
            "road_damage_score": None,
        }
    elif val_result.decision == ValidationDecisionState.DEFERRED_TO_LANGUAGE_REASONING:
        # 'Other Civic Issue' or non-concrete category:
        # Accepted as provisional Other Civic Issue for municipal review, but
        # no Candidate1 class confidence exists for this deferred result.
        return {
            "matched": True,
            "detected_category": "Other Civic Issue",
            "confidence": None,
            "reason": "Accepted as Other Civic Issue for municipal review.",
            "can_submit": True,
            "validation_status": "MATCH",
            "severity": "Not analyzed",
            "road_damage_score": None,
        }
    elif val_result.decision == ValidationDecisionState.NEEDS_REVIEW:
        conf = round(val_result.confidence, 3) if val_result.confidence else 0.0
        score = int(min(100, max(20, round(conf * 100)))) if conf else 20
        return {
            "matched": False,
            "detected_category": "Unclear / Unsupported",
            "confidence": conf,
            "reason": val_result.reason,
            "can_submit": True,
            "validation_status": "NEEDS_REVIEW",
            "severity": "Low",
            "road_damage_score": score if is_road_defect else None,
        }
    elif val_result.decision == ValidationDecisionState.LOW_CONFIDENCE:
        conf = round(val_result.confidence, 3) if val_result.confidence else 0.0
        score = int(min(100, max(20, round(conf * 100)))) if conf else 20
        best_sub = val_result.best_detection
        is_matching_sub = (
            best_sub is not None
            and best_sub.category == val_result.normalized_selected_category
        )
        if is_matching_sub:
            return {
                "matched": False,
                "detected_category": val_result.normalized_selected_category,
                "confidence": conf,
                "reason": (
                    f"Visual evidence indicates possible {val_result.normalized_selected_category} "
                    f"({conf:.2f}), but confidence is below the automatic threshold (0.40). "
                    f"Flagged for municipal officer review."
                ),
                "can_submit": True,
                "validation_status": "NEEDS_REVIEW",
                "severity": "Low",
                "road_damage_score": score if is_road_defect else None,
            }
        else:
            return {
                "matched": False,
                "detected_category": "Unclear / Unsupported",
                "confidence": conf,
                "reason": val_result.reason,
                "can_submit": False,
                "validation_status": "MISMATCH",
                "severity": None,
                "road_damage_score": None,
            }
    elif val_result.decision == ValidationDecisionState.NO_DETECTION:
        thresh = getattr(val_result, "validation_threshold", 0.40) or 0.40
        reason_msg = (
            val_result.reason
            if val_result.reason
            else f"Visual verification could not confirm defect with automatic confidence (threshold {thresh:.2f}). Flagged for municipal officer review."
        )
        return {
            "matched": False,
            "detected_category": "Unclear / Unsupported",
            "confidence": 0.0,
            "reason": reason_msg,
            "can_submit": True,
            "validation_status": "NEEDS_REVIEW",
            "severity": "Low",
            "road_damage_score": 20 if is_road_defect else None,
        }
    else:
        # INVALID_IMAGE, ERROR
        return {
            "matched": False,
            "detected_category": "Unclear / Unsupported",
            "confidence": 0.0,
            "reason": val_result.reason,
            "can_submit": False,
            "validation_status": "INVALID",
            "severity": None,
            "road_damage_score": None,
        }


class CategoryValidationResponse(BaseModel):
    matched: bool
    detected_category: str
    confidence: Optional[float]
    reason: str
    can_submit: bool = True
    validation_status: str = "MATCH"
    severity: Optional[str] = None
    road_damage_score: Optional[int] = None


@app.post("/validate-category", response_model=CategoryValidationResponse)
async def validate_category(
    file: UploadFile = File(...),
    selected_category: str = Form(...),
):
    """
    Local Category Validation endpoint powered by CivicFix Candidate 1 YOLOv8n.
    Validates whether the image matches the selected civic category locally with ZERO external AI dependencies.
    """
    image_bytes = await file.read()
    if not image_bytes:
        raise HTTPException(status_code=400, detail="Uploaded image file is empty.")

    MAX_VALIDATE_IMAGE_BYTES = 3 * 1024 * 1024  # 3 MB safety ceiling for Render 512MB RAM
    if len(image_bytes) > MAX_VALIDATE_IMAGE_BYTES:
        raise HTTPException(
            status_code=413,
            detail="Image too large. Please use a smaller image.",
        )

    return await asyncio.to_thread(
        validate_category_local,
        image_bytes=image_bytes,
        selected_category=selected_category,
    )


# ---------------- Phase 7B Isolated Candidate 1 Inference Router ----------------
try:
    from ai.candidate1_adapter import internal_ai_router
    app.include_router(internal_ai_router)
    logger.info("Mounted Phase 7B Candidate 1 isolated internal router at /ai/internal/candidate1")
except Exception as exc:
    logger.warning("Failed to mount Phase 7B Candidate 1 internal router: %s", exc)

# ---------------- Phase 7E Isolated Language Reasoning Router ----------------
try:
    from ai.reasoning_router import reasoning_router
    app.include_router(reasoning_router)
    logger.info("Mounted Phase 7E isolated language reasoning router at /ai/internal/reason")
except Exception as exc:
    logger.warning("Failed to mount Phase 7E reasoning router: %s", exc)

# ---------------- Phase 8A Human Review Router ----------------
try:
    from routers.review_router import review_router
    app.include_router(review_router)
    logger.info("Mounted Phase 8A Human Review router at /reviews")
except Exception as exc:
    logger.warning("Failed to mount Phase 8A review router: %s", exc)

# ---------------- Phase C Isolated Benchmark Review Router ----------------
try:
    from routers.benchmark_review_router import benchmark_review_router
    app.include_router(benchmark_review_router)
    logger.info("Mounted Phase C Benchmark Review router at /benchmark-review")
except Exception as exc:
    logger.warning("Failed to mount Phase C benchmark review router: %s", exc)

logger.info("[STARTUP] FastAPI initialized")


# ---------------- Final ML Phase: Multi-Model Orchestrator Endpoint ----------------
@app.post("/ai/internal/multi-model/predict")
async def multi_model_predict(
    file: UploadFile = File(...),
    selected_category: str = Form(...),
):
    """
    Isolated internal diagnostic endpoint executing the unified 4-algorithm ML pipeline:
    YOLOv8n + Random Forest (Severity) + XGBoost (Priority) + Logistic Regression (Human Review).
    """
    image_bytes = await file.read()
    if not image_bytes:
        raise HTTPException(status_code=400, detail="Uploaded image file is empty.")

    MAX_VALIDATE_IMAGE_BYTES = 3 * 1024 * 1024
    if len(image_bytes) > MAX_VALIDATE_IMAGE_BYTES:
        raise HTTPException(status_code=413, detail="Image too large.")

    from ai.multi_model_orchestrator import MultiModelOrchestrator
    orchestrator = MultiModelOrchestrator.get_instance()
    return await asyncio.to_thread(
        orchestrator.orchestrate,
        image_bytes=image_bytes,
        selected_category=selected_category,
    )


# ---------------- Phase 7G/7H/7I Rollout Diagnostic Endpoint ----------------
@app.get("/ai/rollout/status")
async def get_ai_rollout_status():

    """Diagnostic endpoint returning current AI rollout state, canary parameters, and shadow metrics."""
    return rollout_manager.get_status_dict()
