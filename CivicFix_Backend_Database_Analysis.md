# CivicFix AI — Complete Backend & Database Architecture Analysis Report

> **Generated:** 2026-10-23  
> **Analyst:** Read-only static analysis of `d:\CivicFix`  
> **Scope:** Backend, database, AI/ML, Flutter integration, viva preparation

---

## Executive Summary

CivicFix AI is a civic issue reporting application with a **monolithic FastAPI backend** contained almost entirely in a single file (`backend/main.py`, 3,384 lines). The backend manages authentication, complaint submission, AI/ML validation, duplicate detection, push notifications, and administrative workflows.

**Key verified facts:**
- Backend root: `d:\CivicFix\backend\`
- All database models, API endpoints, ORM session management, and Pydantic schemas are in **one file**: `backend/main.py`
- Database: PostgreSQL via Supabase, accessed through SQLAlchemy (synchronous, psycopg2)
- 6 ORM-defined tables confirmed: `complaints`, `users`, `notifications`, `departments`, `officers`, `complaint_ai_reviews`
- 4 Alembic migration scripts manage schema evolution
- Flutter communicates with the backend using HTTP REST via `civicfix_app/lib/api_service.dart`
- Firebase is used for **officer login verification only** — not for citizen auth
- YOLO (Candidate 1, YOLOv8n) is the **primary active AI model** for image validation
- Logistic Regression, Random Forest, and XGBoost engines are **defined and coded** but require a trained dataset to activate — they are in `NOT_REACHED` state by default
- Images are stored in **Supabase Storage** (production) and `backend/data/complaint_images/` (local development)

---

## Part A — Project Structure

### Directory Tree (Relevant Files Only)

```
d:\CivicFix\
├── backend/                          ← Backend root
│   ├── main.py                       ← ENTIRE backend (models, routes, auth, DB) [3,384 lines]
│   ├── requirements.txt              ← Python dependencies
│   ├── alembic.ini                   ← Alembic configuration
│   ├── Dockerfile                    ← Container deployment
│   ├── render.yaml                   ← Render.com deployment config
│   ├── firebase-service-account.json ← Firebase Admin credentials (sensitive)
│   ├── best.pt                       ← Legacy YOLO model weights
│   ├── civicfix_phase6_yolov8n_candidate1_best.pt ← Active Candidate 1 YOLO
│   ├── ai/
│   │   ├── candidate1_adapter.py     ← Candidate 1 YOLO inference wrapper
│   │   ├── category_mapping.py       ← YOLO class → app category mapping
│   │   ├── dataset_pipeline.py       ← Feature extraction for ML (22 features)
│   │   ├── feature_extractor.py      ← Additional feature extraction
│   │   ├── language_provider.py      ← LLM/VLM provider abstraction
│   │   ├── language_reasoner.py      ← LLM reasoning orchestration
│   │   ├── lr_review_engine.py       ← Logistic Regression engine
│   │   ├── model_registry.py         ← Model registry
│   │   ├── multi_model_orchestrator.py ← 4-algorithm ML pipeline
│   │   ├── performance_monitor.py    ← Inference monitoring
│   │   ├── reasoning_router.py       ← LLM routing logic
│   │   ├── review_service.py         ← AI review record creation
│   │   ├── rf_engine.py              ← Random Forest engine
│   │   ├── rf_shadow.py              ← RF shadow evaluation
│   │   ├── rollout_manager.py        ← Feature flag / canary manager
│   │   ├── unified_validator.py      ← Unified validation pipeline
│   │   ├── validation_service.py     ← Primary YOLO-based validation
│   │   ├── xgboost_engine.py         ← XGBoost engine
│   │   └── prompts/
│   │       └── civic_reasoning.py    ← LLM prompt templates
│   ├── alembic/
│   │   └── versions/
│   │       ├── 0001_initial_schema.py
│   │       ├── 0002_password_reset_fields.py
│   │       ├── 0003_complaint_ai_reviews.py
│   │       └── 0004_priority_review.py
│   ├── routers/
│   │   ├── review_router.py          ← AI review queue endpoints
│   │   └── benchmark_review_router.py
│   └── data/
│       ├── complaint_images/         ← Local image storage (dev only)
│       └── benchmark/                ← Benchmark images for testing
│
├── civicfix_app/                     ← Flutter frontend
│   └── lib/
│       ├── main.dart                 ← App entry point
│       ├── api_service.dart          ← ALL backend HTTP calls [2,271 lines]
│       ├── report_flow.dart          ← Complaint submission UI
│       ├── more_screens.dart         ← History, notifications, profile
│       ├── officer_portal_screens.dart ← Officer/admin UI
│       ├── ml_verification_screen.dart ← AI verification UI
│       └── widgets/                  ← Reusable UI widgets
│
├── municipality_dashboard/           ← React/Vite web dashboard
│   └── src/
│       ├── App.jsx
│       ├── api/                      ← Dashboard API calls
│       └── components/               ← Dashboard UI components
│
├── ml_training/                      ← Offline ML training scripts
├── datasets/                         ← Training datasets
└── runs/                             ← YOLO training run outputs
```

### File Inventory Table

| File Path | Category | Purpose | Evidence |
|-----------|----------|---------|----------|
| `backend/main.py` | Backend + DB | FastAPI app, all ORM models, all API routes, auth, business logic | Lines 1–3384 |
| `backend/requirements.txt` | Config | All Python dependencies | Full file |
| `backend/alembic.ini` | DB Config | Alembic migration configuration | Full file |
| `backend/Dockerfile` | Deployment | Container build config | File present |
| `backend/render.yaml` | Deployment | Render.com deployment | File present |
| `backend/ai/validation_service.py` | AI/ML | YOLO-based category validation | Full file |
| `backend/ai/candidate1_adapter.py` | AI/ML | Candidate 1 YOLOv8n inference singleton | Imported in validation_service.py |
| `backend/ai/category_mapping.py` | AI/ML | YOLO class ID → app category mapping | Imported in main.py |
| `backend/ai/lr_review_engine.py` | AI/ML | Logistic Regression review probability engine | Lines 1–300 |
| `backend/ai/rf_engine.py` | AI/ML | Random Forest severity classifier | Lines 1–326 |
| `backend/ai/xgboost_engine.py` | AI/ML | XGBoost priority predictor | Lines 1–303 |
| `backend/ai/multi_model_orchestrator.py` | AI/ML | 4-algorithm ML pipeline coordinator | Lines 1–207 |
| `backend/ai/unified_validator.py` | AI/ML | Unified YOLO+reasoning validation pipeline | Called in check-and-create |
| `backend/ai/rollout_manager.py` | AI/ML | Feature flag / canary routing manager | Lines 1–260 |
| `backend/ai/review_service.py` | AI/ML | Creates `complaint_ai_reviews` DB records | Called in main.py L2579 |
| `backend/routers/review_router.py` | Backend | AI review queue REST endpoints | Full file |
| `backend/alembic/versions/0001_initial_schema.py` | DB Migration | Creates all initial tables | Full file |
| `backend/alembic/versions/0002_password_reset_fields.py` | DB Migration | Adds password reset columns to users | Full file |
| `backend/alembic/versions/0003_complaint_ai_reviews.py` | DB Migration | Creates complaint_ai_reviews table | Full file |
| `backend/alembic/versions/0004_priority_review.py` | DB Migration | Adds final_priority, human_review_required | Full file |
| `civicfix_app/lib/api_service.dart` | Flutter | All HTTP calls to backend | Lines 1–2271 |
| `civicfix_app/lib/report_flow.dart` | Flutter | Complaint submission UI flow | File present |
| `civicfix_app/lib/more_screens.dart` | Flutter | Complaint history, notifications | File present |
| `civicfix_app/lib/officer_portal_screens.dart` | Flutter | Municipal officer UI | File present |

---

## Part B — Backend File Analysis

### Primary Backend File: `backend/main.py` (3,384 lines)

This single file contains everything that in a typical larger project would be split across many files.

#### Sub-sections within `main.py`:

**1. Environment & Configuration (Lines 47–131)**
- Loads `.env` file using `python-dotenv`
- Reads: `DATABASE_URL`, `JWT_SECRET_KEY`, `RESEND_API_KEY`, `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_STORAGE_BUCKET`, `APP_ENV`, `CORS_ORIGINS`
- Fails hard (raises `RuntimeError`) if `DATABASE_URL` or `JWT_SECRET_KEY` are missing

**2. Database Setup (Lines 133–149)**
```python
engine = create_engine(DATABASE_URL, pool_pre_ping=True, pool_size=5, max_overflow=5)
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
Base = declarative_base()

def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
```

**3. ORM Models / Table Definitions (Lines 152–249)**
Six SQLAlchemy model classes: `ComplaintDB`, `NotificationDB`, `DepartmentDB`, `OfficerDB`, `UserDB`, `ComplaintAIReviewDB`

**4. Authentication (Lines 252–402)**

| Function | Purpose |
|----------|---------|
| `hash_password(password)` | Bcrypt hash via passlib |
| `verify_password(plain, hashed)` | Bcrypt verify |
| `create_access_token(data)` | Signs JWT with HS256, 7-day expiry |
| `get_current_user(token, db)` | JWT decode + DB user lookup (FastAPI Depends) |
| `require_municipality_user(...)` | RBAC guard: only admin/municipality/reviewer |

**5. Notification System (Lines 405–429)**
- `create_notification()`: Saves `NotificationDB` record AND triggers FCM push if user has `fcm_token`

**6. Duplicate Detection (Lines 432–598)**
- `haversine_distance_meters()`: GPS distance calculation
- `find_duplicate_candidate()`: 3-way check: category + 100m GPS + perceptual hash diff ≤ 12
- `should_increment_corroboration()`: Determines if duplicate counts as new independent citizen report

**7. Image Storage (Lines 1113–1255)**
- `store_complaint_image()`: Uploads to Supabase Storage (production) or local disk (development)
- `fetch_supabase_storage_object()`: Retrieves image via service-role key

**8. Firebase Admin (Lines 1047–1094)**
- `initialize_firebase_admin()`: Loads credentials, initializes `firebase_admin`
- `send_push_notification()`: Sends FCM via `firebase_admin.messaging`

**9. API Endpoints (Lines 1579–3384)**

---

### `backend/routers/review_router.py`
- **Responsibility:** AI review queue for municipal staff
- **Auth:** `require_reviewer_user()` — admin/municipality/reviewer only
- **DB interaction:** Queries and updates `ComplaintAIReviewDB` and `ComplaintDB`

### `backend/ai/validation_service.py`
- **Key function:** `validate_civic_image(image_bytes, selected_category)`
- **Uses:** `Candidate1InferenceService.predict_bytes()` (YOLOv8n)
- **Returns:** `CivicValidationResult` with decision: VALID / CATEGORY_MISMATCH / NO_DETECTION / LOW_CONFIDENCE / NEEDS_REVIEW
- **No database interaction**

### `backend/ai/lr_review_engine.py`
- **Purpose:** Logistic Regression — predict probability a complaint needs human review
- **Status:** ⚠️ Engine complete, model file absent → state `NOT_REACHED`

### `backend/ai/rf_engine.py`
- **Purpose:** Random Forest — predict complaint severity (Low/Medium/High)
- **Status:** ⚠️ Engine complete, not trained → state `NOT_REACHED`

### `backend/ai/xgboost_engine.py`
- **Purpose:** XGBoost — predict municipal priority and risk score
- **Status:** ⚠️ Engine complete, model file may be absent

### `backend/ai/multi_model_orchestrator.py`
- **Purpose:** Coordinates YOLO → feature extraction → RF + XGBoost + LR
- **Status:** Coded, inactive until tabular models are trained

---

## Part C — Database-Related Files

### Database Connection Configuration

| Location | Symbol | Evidence |
|----------|---------|----------|
| `backend/main.py` L134 | `create_engine(DATABASE_URL, ...)` | Synchronous SQLAlchemy engine |
| `backend/main.py` L140 | `SessionLocal = sessionmaker(...)` | Session factory |
| `backend/main.py` L141 | `Base = declarative_base()` | ORM base class |
| `backend/main.py` L144 | `def get_db()` | FastAPI dependency injection |
| `backend/alembic.ini` | `sqlalchemy.url =` | Blank — reads from env at runtime |

### ORM Model Definitions (all in `backend/main.py`)

| Class | Table | Lines |
|-------|-------|-------|
| `ComplaintDB` | `complaints` | 153–171 |
| `NotificationDB` | `notifications` | 174–182 |
| `DepartmentDB` | `departments` | 185–189 |
| `OfficerDB` | `officers` | 192–199 |
| `UserDB` | `users` | 201–217 |
| `ComplaintAIReviewDB` | `complaint_ai_reviews` | 220–248 |

### Database Migration Chain

```
0001_initial_schema → 0002_password_reset_fields → 0003_complaint_ai_reviews → 0004_priority_review
```

### CRUD Operation Locations

| Operation | Model | Location in main.py |
|-----------|-------|---------------------|
| INSERT user | `UserDB` | `register()` L1606 |
| SELECT user by email | `UserDB` | `login()` L1681 |
| UPDATE user OTP | `UserDB` | `login()` L1688 |
| INSERT complaint | `ComplaintDB` | `check_and_create_complaint()` L2560 |
| SELECT all complaints | `ComplaintDB` | `get_complaints()` L1865 |
| UPDATE complaint status | `ComplaintDB` | `update_status()` L2675 |
| UPDATE complaint assignment | `ComplaintDB` | `assign_complaint()` L2790 |
| INSERT notification | `NotificationDB` | `create_notification()` L412 |
| SELECT notifications | `NotificationDB` | `get_notifications()` L2844 |
| INSERT ai review | `ComplaintAIReviewDB` | `review_service.create_review_candidate()` L2605 |

---

## Part D — Database Table Inventory

> Live Supabase database structure could **not be independently verified** (read-only analysis, no live DB access). Tables below are confirmed from ORM model definitions and Alembic migration scripts only.

### Table: `complaints`

| Column | Type | Nullable | Default | Notes |
|--------|------|----------|---------|-------|
| `id` | String | NOT NULL | — | PK (e.g. "CFX-2026-XXXXXX") |
| `category` | String | NOT NULL | — | YOLO-validated civic category |
| `severity` | String | NOT NULL | "Medium" | Low / Medium / High |
| `status` | String | NOT NULL | "Submitted" | Submitted / Pending / In Progress / Resolved / Rejected |
| `location` | String | NOT NULL | — | Human-readable address |
| `latitude` | Float | NOT NULL | — | GPS latitude |
| `longitude` | Float | NOT NULL | — | GPS longitude |
| `road_damage_score` | Integer | NOT NULL | 0 | 20–100 |
| `image_hash` | String | NULL | — | Perceptual hash (pHash) |
| `image_storage_path` | String | NULL | — | Path in Supabase Storage or local |
| `duplicate_of_complaint_id` | String | NULL | — | Link to original (no DB FK constraint) |
| `corroboration_count` | Integer | NOT NULL | 0 | Independent citizen corroborations |
| `assigned_department_id` | String | NULL | — | FK-style to departments |
| `assigned_officer_id` | String | NULL | — | FK-style to officers |
| `reporter_user_id` | String | NULL | — | FK-style to users (null = anonymous) |
| `reported_at` | DateTime | NOT NULL | utcnow | Submission timestamp |

**Indexes:** `ix_complaints_id`, `ix_complaints_duplicate_of_complaint_id`

### Table: `users`

| Column | Type | Nullable | Default | Notes |
|--------|------|----------|---------|-------|
| `id` | String | NOT NULL | — | PK (UUID) |
| `name` | String | NOT NULL | — | Full name |
| `email` | String | NOT NULL | — | Unique, indexed |
| `hashed_password` | String | NOT NULL | — | Bcrypt hash |
| `is_verified` | Boolean | NOT NULL | false | Email OTP verified |
| `otp_code` | String | NULL | — | 6-digit OTP |
| `otp_expires_at` | DateTime | NULL | — | OTP expiry |
| `fcm_token` | String | NULL | — | Firebase Cloud Messaging device token |
| `role` | String | NOT NULL | "citizen" | citizen / municipality / reviewer / admin |
| `password_reset_otp_hash` | String | NULL | — | Added in migration 0002 |
| `password_reset_otp_expires_at` | DateTime | NULL | — | Added in migration 0002 |
| `password_reset_token_hash` | String | NULL | — | Added in migration 0002 |
| `password_reset_token_expires_at` | DateTime | NULL | — | Added in migration 0002 |
| `created_at` | DateTime | NOT NULL | — | Account creation time |

**Indexes:** `ix_users_id`, `ix_users_email` (unique)

### Table: `notifications`

| Column | Type | Nullable | Default | Notes |
|--------|------|----------|---------|-------|
| `id` | String | NOT NULL | — | PK (UUID) |
| `user_id` | String | NOT NULL | — | FK-style to users, indexed |
| `complaint_id` | String | NOT NULL | — | Related complaint |
| `message` | String | NOT NULL | — | Notification text |
| `is_read` | Boolean | NOT NULL | false | Read status |
| `created_at` | DateTime | NOT NULL | — | Creation timestamp |

### Table: `departments`

| Column | Type | Nullable | Default |
|--------|------|----------|---------|
| `id` | String | NOT NULL | — |
| `name` | String | NOT NULL | — |

### Table: `officers`

| Column | Type | Nullable | Default |
|--------|------|----------|---------|
| `id` | String | NOT NULL | — |
| `name` | String | NOT NULL | — |
| `phone` | String | NULL | — |
| `department_id` | String | NOT NULL | — |

### Table: `complaint_ai_reviews`

| Column | Type | Nullable | Default | Notes |
|--------|------|----------|---------|-------|
| `id` | String | NOT NULL | — | PK (UUID) |
| `complaint_id` | String | NOT NULL | — | Indexed, FK-style |
| `status` | String | NOT NULL | "PENDING" | PENDING / CLAIMED / RESOLVED / ESCALATED |
| `reason` | String | NOT NULL | — | Why it needs review |
| `created_at` | DateTime | NOT NULL | — | |
| `assigned_at` | DateTime | NULL | — | When reviewer claimed |
| `reviewed_at` | DateTime | NULL | — | When review completed |
| `reviewer_id` | String | NULL | — | Indexed |
| `reviewer_role` | String | NULL | — | |
| `ai_category` | String | NOT NULL | — | YOLO-detected category |
| `final_category` | String | NULL | — | Human-confirmed |
| `ai_severity` | String | NOT NULL | — | AI-assigned severity |
| `final_severity` | String | NULL | — | Human-confirmed |
| `final_priority` | String | NULL | — | Added in migration 0004 |
| `human_review_required` | Boolean | NULL | — | Added in migration 0004 |
| `ai_confidence` | Float | NOT NULL | 0.0 | YOLO confidence score |
| `human_confidence` | Float | NULL | — | |
| `ai_reasoning_decision` | String | NULL | — | |
| `final_decision` | String | NULL | — | ACCEPTED / REJECTED |
| `ai_feature_snapshot` | Text | NULL | — | JSON of 22 ML features |
| `model_version` | String | NOT NULL | "civicfix_yolov8n_candidate1" | |
| `validation_version` | String | NOT NULL | "unified_v1" | |
| `notes` | Text | NULL | — | |
| `outcome` | String | NULL | — | |
| `correction_source` | String | NULL | — | |
| `audit_metadata` | Text | NULL | — | JSON audit trail |

> **Note on Foreign Keys:** No explicit SQLAlchemy `ForeignKey()` constraints are defined in the ORM. Relationships between tables are maintained by application logic only. This is intentional for simplicity with Supabase.

---

## Part E — Backend vs Database Explanation

### Backend (`backend/main.py`)
The backend is the application's "brain" — a Python program running on Render.com. It:
1. Receives HTTP requests from Flutter and the municipality dashboard
2. Validates authentication (JWT tokens)
3. Runs AI models (YOLO validates images)
4. Applies business logic (duplicate detection, road validation, status transitions)
5. Reads/writes data from/to the database
6. Returns JSON responses

### Database (`PostgreSQL on Supabase`)
The database permanently stores all structured data:
- Complaint records with GPS, category, status, image path
- User accounts with hashed passwords and roles
- Notifications and their read status
- Department and officer assignments
- AI review audit trail

### How They Connect
SQLAlchemy translates Python ORM calls to SQL:
```python
# Python (in main.py)
db.query(ComplaintDB).filter(ComplaintDB.id == "CFX-001").first()
# Becomes SQL:
SELECT * FROM complaints WHERE id = 'CFX-001' LIMIT 1;
```

### Key Distinction
**Backend** = contains application logic, coordinates operations, temporary  
**PostgreSQL** = persistently stores structured records, permanent

---

## Part F — Complete Complaint Lifecycle Trace

### Submission Flow (Confirmed from Code)

```
[1] Flutter UI (report_flow.dart)
    User takes photo, selects category, taps Submit

[2] api_service.dart: ApiService.submitComplaint()
    HTTP POST multipart/form-data → /complaints/check-and-create
    Fields: file, category, severity, road_damage_score, latitude, longitude, location
    Headers: Authorization: Bearer <JWT> (if logged in)

[3] FastAPI: check_and_create_complaint() [main.py L2317]

[4] ROAD VALIDATION
    find_nearest_road(latitude, longitude) → OSRM API call
    If > 75m from road: HTTP 422 error

[5] IMAGE PROCESSING
    PIL: open, EXIF-transpose, convert RGB
    imagehash.phash(image) → perceptual hash for duplicate check

[6] DUPLICATE CHECK
    find_duplicate_candidate(db, new_hash, category, lat, lon)
    → db.query(ComplaintDB).filter(status != "Rejected").all()
    → 3-way check: category match + ≤100m GPS + hash diff ≤12
    If duplicate + not override: increment corroboration, return existing

[7] AI VALIDATION
    Route A (Unified): validate_civic_report() [ai/unified_validator.py]
    Route B (Legacy): validate_civic_image() [ai/validation_service.py]
        → Candidate1InferenceService.predict_bytes() — YOLOv8n inference
        → Map YOLO classes → app categories
        → Decision: VALID / MISMATCH / NO_DETECTION / NEEDS_REVIEW
    If CATEGORY_MISMATCH: HTTP 422 rejected

[8] IMAGE STORAGE
    store_complaint_image(image_bytes, filename, content_type)
    → Upload to Supabase Storage bucket 'complaint-images'
    → Returns: object_path e.g. "complaints/2026/10/23/uuid-filename.jpg"

[9] DATABASE INSERT
    new_complaint = ComplaintDB(id=new_id, category=..., severity=..., ...)
    db.add(new_complaint)

[10] AI REVIEW RECORD
    review_service.create_review_candidate() → inserts ComplaintAIReviewDB

[11] COMMIT
    db.commit() — atomic save of complaint + review record
    db.refresh(new_complaint)

[12] RESPONSE
    Return JSON: { "duplicate": false, "complaint": {...} }

[13] Flutter UI Update
    Display success, show complaint ID
```

### Complaint Retrieval Flow
```
Flutter: GET /complaints → get_complaints() [L1862]
→ db.query(ComplaintDB).all()
→ db.query(DepartmentDB).all() — for name lookup
→ db.query(OfficerDB).all() — for name lookup
→ to_response() builds JSON → returned to Flutter
```

### Status Update Flow
```
Municipality: PATCH /complaints/{id}/status → update_status() [L2648]
→ Validate allowed transitions (state machine)
→ c.status = new_status; db.commit()
→ create_notification() → NotificationDB insert + FCM push notification
```

### Image Storage Architecture
- **Production:** Supabase Storage (`complaint-images` bucket)  
  Path: `complaints/YYYY/MM/DD/<uuid>-<filename>.<ext>`
- **Development:** `backend/data/complaint_images/YYYY/MM/DD/`
- **Retrieval:** `GET /complaints/{id}/image` → local disk → Supabase → 404

---

## Part G — Technology Role Analysis

| Technology | Role | Key File | Active Status |
|-----------|------|---------|--------------|
| Flutter/Dart | Mobile UI + HTTP client | `civicfix_app/lib/` | ✅ Active |
| FastAPI | REST API server | `backend/main.py` | ✅ Active (Render.com) |
| PostgreSQL/Supabase | Persistent data storage | DB connection L134 | ✅ Active |
| SQLAlchemy | ORM — Python → SQL translation | `main.py` L134–248 | ✅ Active |
| Alembic | Schema migration management | `alembic/versions/` | ✅ Configured (4 migrations) |
| Firebase Auth | Officer login verification | `main.py` L1709 | ✅ Active (officers only) |
| Firebase FCM | Push notifications | `main.py` L1080 | ✅ Active |
| YOLO (YOLOv8n Candidate 1) | Image category validation | `ai/validation_service.py` | ✅ Active (pre-warmed at startup) |
| Logistic Regression | Review probability prediction | `ai/lr_review_engine.py` | ⚠️ NOT_REACHED (no trained model) |
| Random Forest | Severity classification | `ai/rf_engine.py` | ⚠️ NOT_REACHED (no trained model) |
| XGBoost | Priority prediction | `ai/xgboost_engine.py` | ⚠️ NOT_REACHED (model file may be absent) |
| Resend API | OTP email delivery | `main.py` L281 | ✅ Active (if API key configured) |
| OSRM | Road proximity validation | `main.py` L965 | ✅ Active |
| Geoapify | Nearby places lookup | `main.py` L713 | ✅ Active (if API key configured) |

> **Important:** LR, RF, and XGBoost are coded and structured but require sufficient verified training data from the review queue to be trained and activated. The `multi_model_orchestrator.py` wires them all together, but currently **only YOLO is active** for production validation.

---

## Part H — API Endpoint Inventory

### Authentication
| Method | Path | Auth Required | Purpose |
|--------|------|--------------|---------|
| POST | `/auth/register` | None | Create account + send OTP |
| POST | `/auth/verify-otp` | None | Verify OTP → issue JWT |
| POST | `/auth/resend-otp` | None | Resend OTP |
| POST | `/auth/login` | None | Password verify → send login OTP |
| POST | `/auth/officer-login` | None | Firebase token → CivicFix JWT |
| POST | `/auth/forgot-password` | None | Send password reset OTP |
| POST | `/auth/verify-password-reset-otp` | None | Verify reset OTP |
| POST | `/auth/reset-password` | None | Set new password |
| GET | `/auth/me` | JWT | Get current user |

### Complaints
| Method | Path | Auth Required | Purpose |
|--------|------|--------------|---------|
| GET | `/complaints` | None | Get all complaints |
| GET | `/complaints/{id}` | None | Get single complaint |
| GET/HEAD | `/complaints/{id}/image` | Optional JWT | Serve complaint image |
| POST | `/complaints/check-duplicate` | Optional JWT | Pre-submission duplicate check |
| POST | `/complaints/check-and-create` | Optional JWT | Full complaint submission with AI |
| PATCH | `/complaints/{id}/status` | JWT (municipality) | Update status |
| PATCH | `/complaints/{id}/assign` | JWT (municipality) | Assign department/officer |

### Location
| Method | Path | Auth Required | Purpose |
|--------|------|--------------|---------|
| GET | `/validate-road-location` | None | GPS road proximity check |
| GET | `/nearby-roads` | None | Road name lookup |

### AI Detection
| Method | Path | Auth Required | Purpose |
|--------|------|--------------|---------|
| POST | `/detect` | None | Legacy YOLO detection |
| POST | `/validate-category` | None | Candidate 1 validation |

### Administration
| Method | Path | Auth Required | Purpose |
|--------|------|--------------|---------|
| GET | `/admin/departments` | JWT (municipality) | List departments |
| POST | `/admin/departments` | JWT (municipality) | Create department |
| GET | `/admin/officers` | JWT (municipality) | List officers |
| POST | `/admin/officers` | JWT (municipality) | Create officer |
| GET | `/stats` | None | Complaint statistics |

### Notifications & Users
| Method | Path | Auth Required | Purpose |
|--------|------|--------------|---------|
| POST | `/users/fcm-token` | JWT | Save FCM push token |
| GET | `/notifications` | JWT | Get user notifications |
| GET | `/notifications/unread-count` | JWT | Count unread |
| PATCH | `/notifications/{id}/read` | JWT | Mark one read |
| PATCH | `/notifications/mark-all-read` | JWT | Mark all read |

### Reviews (from `review_router.py`, prefix `/reviews`)
| Method | Path | Auth Required | Purpose |
|--------|------|--------------|---------|
| GET | `/reviews/queue` | JWT (reviewer) | Get pending review queue |
| POST | `/reviews/{id}/claim` | JWT (reviewer) | Claim review ticket |
| POST | `/reviews/{id}/resolve` | JWT (reviewer) | Submit review decision |
| POST | `/reviews/{id}/escalate` | JWT (reviewer) | Escalate to admin |
| POST | `/reviews/{id}/adjudicate` | JWT (admin) | Admin override |

---

## Confirmed vs Unverified

### ✅ Confirmed Implementations

1. FastAPI backend as monolith in `main.py`
2. PostgreSQL via Supabase — `DATABASE_URL` env variable
3. SQLAlchemy — synchronous ORM, 6 model classes, full CRUD
4. Alembic — 4 migration scripts, complete chain
5. JWT authentication — HS256, 7-day tokens after OTP verify
6. OTP email via Resend API
7. Firebase Admin — officer login
8. FCM push notifications — on status change and assignment
9. YOLO Candidate 1 — pre-warmed at startup, active for all validation
10. Duplicate detection — 3-way: category + GPS 100m + perceptual hash
11. Supabase Storage — image upload via REST with service-role key
12. Road validation — OSRM API
13. Role-based access — 4 roles with enforcement
14. AI review queue — table + endpoints

### ⚠️ Partial / Coded but Not Active

1. Logistic Regression — engine complete, model file absent → NOT_REACHED
2. Random Forest — engine complete, not trained → NOT_REACHED
3. XGBoost — engine complete, model file may be absent
4. Multi-Model Orchestrator — coded, inactive until tabular models trained
5. Unified Validator — coded; activated by env flag

### ❌ Not Verified

1. Live Supabase DB tables — cannot confirm without live access
2. No explicit FK constraints in SQLAlchemy models
3. No `google-cloud-firestore` Firestore usage found (package installed but unused)
4. No DELETE endpoints for complaints or images

---

## Part H — Viva Q&A in Hinglish

**Q1. CivicFix AI mein backend kya hai?**

Backend ek Python program hai jo Render.com pe server pe run karta hai. Jab Flutter app complaint submit karta hai ya login karta hai, woh HTTP request backend ko bhejta hai. Backend request check karta hai, AI se image validate karta hai, aur database mein data save karta hai. Hamara backend ek file mein hai: `backend/main.py`.

---

**Q2. Backend kaunsi files mein implement hua hai?**

Main file hai `backend/main.py` — 3,384 lines ki ek badi file jisme sab kuch hai: database connection, ORM models, API routes, authentication, AI integration. Kuch extra routes hain `backend/routers/review_router.py` mein. AI logic `backend/ai/` folder mein hai.

---

**Q3. Database kya hota hai?**

Database ek structured permanent storage hoti hai — sochlo jaise bahut organized Excel sheets. Jab complaint submit hoti hai, uski details `complaints` table mein permanently save ho jaati hain. Server restart ho toh bhi data wahan rahega. Hamara database PostgreSQL hai jo Supabase pe cloud mein hosted hai.

---

**Q4. Project mein kaunsa database use hua hai?**

**PostgreSQL** use hua hai, jo **Supabase** platform pe hosted hai. Supabase free-tier mein PostgreSQL hosting aur Storage bucket deta hai images ke liye.

---

**Q5. Database connection kahan configure hua hai?**

`backend/main.py`, lines 134–149 pe:
```python
engine = create_engine(DATABASE_URL, pool_pre_ping=True)
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
```
`DATABASE_URL` `.env` file se aata hai, jisme Supabase PostgreSQL ka connection string hota hai.

---

**Q6. Database tables kahan define hue hain?**

`backend/main.py`, lines 152–249 pe, SQLAlchemy ORM classes ke roop mein:
- `ComplaintDB` → `complaints` table
- `UserDB` → `users` table
- `NotificationDB` → `notifications` table
- `DepartmentDB` + `OfficerDB` → departments, officers tables
- `ComplaintAIReviewDB` → `complaint_ai_reviews` table

---

**Q7. Complaint data kahan save hota hai?**

Do jagah:
1. **Complaint details** → PostgreSQL ka `complaints` table mein
2. **Complaint photo** → Supabase Storage bucket `complaint-images` mein (production), ya `backend/data/complaint_images/` mein (development)

---

**Q8. Backend PostgreSQL se kaise connect karta hai?**

SQLAlchemy library use karke:
1. `create_engine(DATABASE_URL)` — PostgreSQL se connection banata hai
2. `sessionmaker` — har request ke liye ek DB session banata hai
3. `get_db()` — FastAPI dependency injection — har endpoint ko automatically DB session milti hai
4. `psycopg2` driver actual database communication karta hai

---

**Q9. SQLAlchemy kya hai?**

SQLAlchemy Python ka ORM (Object-Relational Mapper) hai. Hum Python classes likhte hain aur SQLAlchemy automatically SQL queries generate karta hai. Humein raw SQL nahi likhna padata:
```python
# Python mein (SQLAlchemy)
db.query(ComplaintDB).filter(ComplaintDB.id == "CFX-001").first()
# Yeh SQL run hota hai:
SELECT * FROM complaints WHERE id = 'CFX-001' LIMIT 1;
```

---

**Q10. Alembic kya hai?**

Alembic ek database migration tool hai. Agar `complaints` table mein naya column add karna ho, toh Alembic ek Python script (migration) banata hai jo woh change safely apply karta hai bina old data delete kiye. Project mein 4 migrations hain (`0001` se `0004`). Command: `alembic upgrade head`.

---

**Q11. Database model aur schema mein kya fark hai?**

- **ORM Model** (`ComplaintDB`, `UserDB`): Python class jo database table represent karta hai. `backend/main.py` mein hain.
- **Pydantic Schema** (`Complaint`, `UserRegister`): Batata hai API request/response ka format kya hoga — validation ke liye. Bhi `main.py` mein lekin alag section mein.

Model = table structure in database. Schema = API request/response format.

---

**Q12. Backend aur database mein kya fark hai?**

| Backend | Database |
|---------|----------|
| Program jo logic run karta hai | Storage jahan data permanently rehta hai |
| `main.py` mein code hai | PostgreSQL mein tables hain |
| Server restart pe temporary state reset | Data permanently stored |
| AI models run karta hai | Data ko organize rakhta hai |

---

**Q13. Flutter se PostgreSQL tak complaint kaise jaati hai?**

1. Flutter (`report_flow.dart`): User photo leta hai, category select karta hai, submit dabata hai
2. `api_service.dart`: HTTP POST `/complaints/check-and-create`
3. FastAPI (`main.py`): `check_and_create_complaint()` receive karta hai
4. Road validation: OSRM API se GPS check
5. YOLO validation: `validate_civic_image()` → YOLOv8n image scan
6. Image upload: Supabase Storage mein photo save
7. DB insert: `db.add(new_complaint)` → `db.commit()` → PostgreSQL `complaints` table mein row add
8. Response: FastAPI JSON return → Flutter UI update

---

**Q14. Complaint status kaise update hota hai?**

Municipality officer dashboard se: `PATCH /complaints/{id}/status?status=Resolved`
`update_status()` function:
1. Allowed transitions check karta hai (state machine)
2. `c.status = "Resolved"` → `db.commit()`
3. `create_notification()` → NotificationDB insert + FCM push notification

---

**Q15. Images kahan store hoti hain?**

- **Production**: Supabase Storage bucket `complaint-images` mein
  Path: `complaints/YYYY/MM/DD/<uuid>-<filename>.jpg`
- **Development**: `backend/data/complaint_images/` local folder mein
- `complaints` table ka `image_storage_path` column yeh path store karta hai

---

**Q16. Database locally hai ya remotely?**

**Remotely hosted** — Supabase ke cloud servers pe. `.env` file mein `DATABASE_URL` ek Supabase PostgreSQL connection string hai. Local machine pe koi database nahi run hoti.

---

**Q17. Firebase ka kya purpose hai is project mein?**

Do kaam karta hai Firebase:
1. **Firebase Authentication** — Officers Firebase se login karte hain. Backend `firebase_auth.verify_id_token()` se token verify karta hai, phir apne DB se user lookup.
2. **Firebase Cloud Messaging (FCM)** — Push notifications citizen ke phone pe jab complaint status change ho.

Citizens ke liye Firebase auth nahi — woh email+password+OTP use karte hain.

---

**Q18. YOLO ka kya role hai complaint validation mein?**

YOLO (You Only Look Once) ek image detection AI model hai. CivicFix mein:
1. Citizen photo upload karta hai (e.g., pothole ki)
2. YOLO (`civicfix_phase6_yolov8n_candidate1_best.pt`) image scan karta hai
3. Agar YOLO pothole detect kare aur user ne "Pothole" select kiya → ✅ Valid, complaint submit
4. Agar YOLO garbage detect kare lekin user ne "Water Leakage" select kiya → ❌ HTTP 422 Category Mismatch — rejected
5. False complaints automatically reject ho jaate hain

---

**Q19. Logistic Regression kyun use hui hai, aur is project mein actually kya karti hai?**

**Theory mein:** Logistic Regression binary classification karta hai — predict karta hai ki ek complaint ko human municipal review chahiye ya nahi.

**Actually is project mein:** Engine code complete hai (`backend/ai/lr_review_engine.py`) lekin **abhi trained nahi hai**. Model file (`civicfix_lr_review_v1.pkl`) absent hai, isliye state `NOT_REACHED` hai. Yeh currently live pipeline mein active nahi hai. Jab review queue se sufficient training data milega, tab model train hoga.

---

**Q20. Teacher ko backend aur database kaise demonstrate karein?**

**Files jo dikhao:**
1. `backend/main.py` line 134 → engine creation (database connection)
2. `backend/main.py` line 153 → `ComplaintDB` model (table definition)
3. `backend/alembic/versions/0001_initial_schema.py` → migration script
4. `backend/main.py` line 2317 → `check_and_create_complaint()` (main endpoint)
5. `backend/ai/validation_service.py` → YOLO validation logic
6. `civicfix_app/lib/api_service.dart` line 673 → `register()` HTTP call

**Explanation flow:**
- "Yeh `ComplaintDB` class hai — yeh PostgreSQL mein `complaints` table represent karta hai"
- "Yeh `check_and_create_complaint()` hai — Flutter se POST request aata hai, YOLO validate karta hai, `db.add()` se complaint save hoti hai"
- "Yeh `api_service.dart` hai — Flutter se kaise HTTP request jaata hai backend pe"

---

## Short Presentation Script (2 Minutes)

"CivicFix AI ek civic issue reporting app hai jisme teen main parts hain:

**Flutter App** — citizen ka phone pe UI. User photo leke submit karta hai.

**FastAPI Backend** — `backend/main.py` mein. Yeh request receive karta hai, YOLO AI se image check karta hai ki complaint genuine hai, phir database mein save karta hai. Backend Render.com pe cloud mein deploy hai.

**PostgreSQL Database** — Supabase pe hosted hai. 6 tables hain: complaints, users, notifications, departments, officers, aur complaint_ai_reviews. SQLAlchemy use karke backend Python objects ko SQL mein convert karta hai.

Jab complaint submit hoti hai:
1. Flutter se POST request jaata hai `/complaints/check-and-create`
2. Backend GPS check karta hai (OSRM API se)
3. YOLOv8n model image scan karta hai — genuine civic issue hai ya nahi
4. Photo Supabase Storage mein save hoti hai
5. Complaint PostgreSQL mein save hoti hai
6. Agar officer status update kare, FCM se push notification milta hai citizen ko

Future mein Logistic Regression, Random Forest, aur XGBoost bhi active honge jab training data sufficient ho jaayega."

---

## Demo Checklist

```
☐ backend/main.py         Lines 134–149   → Database connection setup
☐ backend/main.py         Lines 153–249   → ORM model definitions (tables)
☐ backend/main.py         Lines 2317–2645 → check_and_create_complaint()
☐ backend/main.py         Lines 1861–1874 → get_complaints() and get_complaint()
☐ backend/main.py         Lines 2648–2687 → update_status()
☐ backend/main.py         Lines 1709–1761 → officer_login() with Firebase
☐ backend/alembic/versions/0001_initial_schema.py → Migration script
☐ backend/ai/validation_service.py              → YOLO validation logic
☐ backend/ai/candidate1_adapter.py              → YOLO model wrapper
☐ backend/ai/lr_review_engine.py                → Logistic Regression engine
☐ backend/ai/multi_model_orchestrator.py        → 4-algorithm ML pipeline
☐ civicfix_app/lib/api_service.dart  Lines 69–71  → Backend URL config
☐ civicfix_app/lib/api_service.dart  Lines 673–693 → register() HTTP call
☐ civicfix_app/lib/api_service.dart  Lines 739–776 → login() HTTP call
☐ backend/requirements.txt                        → All dependencies listed
```

---

## Architecture Diagram

```
┌─────────────────────┐     HTTP REST      ┌──────────────────────────┐
│   Flutter App       │ ─────────────────► │  FastAPI Backend          │
│ civicfix_app/lib/   │                    │  backend/main.py          │
│                     │ ◄─────────────────  │  (Render.com cloud)      │
│ api_service.dart    │     JSON response  │                           │
└─────────────────────┘                    │  ┌─────────────────────┐  │
                                           │  │ SQLAlchemy ORM       │  │
┌─────────────────────┐     HTTP REST      │  │ (L134–248 main.py)  │  │
│ Municipality Dash   │ ─────────────────► │  └────────┬────────────┘  │
│ municipality_       │                    │           │               │
│ dashboard/          │                    │           ▼               │
└─────────────────────┘            ┌───────┴───────────────────┐      │
                                   │  PostgreSQL (Supabase)     │      │
                                   │  - complaints              │      │
                                   │  - users                   │      │
                                   │  - notifications           │      │
                                   │  - departments             │      │
                                   │  - officers                │      │
                                   │  - complaint_ai_reviews    │      │
                                   └───────────────────────────┘      │
                                                                        │
              ┌─────────────────────────────────────────────────────────┤
              │ External Services                                        │
              │                                                          │
              │ Supabase Storage ← store_complaint_image()               │
              │ Firebase Auth    ← officer_login() Firebase verify       │
              │ Firebase FCM     ← send_push_notification()              │
              │ OSRM API         ← find_nearest_road()                   │
              │ Resend API       ← send_otp_email()                      │
              │ Geoapify API     ← fetch_nearby_named_places()           │
              │                                                          │
              │ YOLOv8n [ACTIVE] ← validate_civic_image()               │
              │ Random Forest [NOT_REACHED]                              │
              │ XGBoost [NOT_REACHED]                                    │
              │ Logistic Regression [NOT_REACHED]                        │
              └──────────────────────────────────────────────────────────┘
```

---

*Report saved at: `d:\CivicFix\CivicFix_Backend_Database_Analysis.md`*  
*Analysis performed: 2026-10-23. Read-only. No code or data was modified.*
