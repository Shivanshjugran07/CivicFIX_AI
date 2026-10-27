# CIVICFIX AI — COMPREHENSIVE TECHNICAL HANDOVER REPORT

**Document Identifier:** `CIVICFIX_AI_TECHNICAL_HANDOVER.md`  
**Generated At:** October 24, 2026 (Local Time: 18:10:00+05:30)  
**Primary Repository Path:** `d:\CivicFix`  
**System Perspective:** Senior Software Architect, Lead Flutter Engineer, Senior Backend Systems Engineer, Lead ML/AI Architect, Database Architect, and Forensic Technical Auditor  
**Purpose:** Authoritative technical handover report detailing the current, verified implementation state of the CivicFix AI ecosystem for engineering continuation, auditing, and college viva presentation.

---

## CRITICAL AUDIT & INTEGRITY PRINCIPLES

1. **Source Code Grounded:** Every claim, metric, path, and schema in this document has been established by direct inspection of the physical repository files (`backend/`, `civicfix_app/`, `municipality_dashboard/`, `ml_training/`).
2. **Explicit Evidence Standard:** Features described in plans, comments, or documentation are never assumed to be operational unless physical code, routes, and schemas exist.
3. **Strict Categorization:** Implementations are categorized under:
   - `VERIFIED`: Source code inspected, dependencies present, operational tests/contracts confirmed.
   - `IMPLEMENTED_UNVERIFIED`: Code fully written and present, but live operational execution not verified against production services during this turn.
   - `PARTIAL`: Code present but incomplete, missing critical links or dependencies.
   - `PLANNED`: Documented or UI placeholder exists, but underlying business logic or service is unbuilt.
   - `BLOCKED`: Implementation halted by explicit resource, dependency, or architectural constraints.
   - `BROKEN`: Code exists but fails execution or exhibits runtime defects.
   - `UNKNOWN`: Insufficient evidence to draw an authoritative conclusion.
4. **Confidentiality:** No credentials, secret keys, production connection strings, or user records are exposed. Only environment variable names and presence are reported.

---

## 1. EXECUTIVE SUMMARY

### 1.1 Project Overview
**CivicFix AI** is a civic defect reporting and municipal lifecycle management ecosystem. The platform empowers citizens to report public infrastructure defects (potholes, road cracks, surface garbage, malfunctioning street lights, burst water pipes, drainage overflow/waterlogging, and broken traffic signals) using mobile imagery and GPS positioning. Reports undergo automated road proximity checks, perceptual image deduplication, and computer vision validation before being ingested into a municipal review and triage pipeline.

### 1.2 System Architecture
The platform is organized into three operational tiers and one training sandbox:
1. **Mobile Frontend Client (`civicfix_app/`):** A production-grade **Flutter (Dart 3.12.2+)** application providing distinct citizen and municipal officer workflows. It features a step-by-step reporting wizard, GPS geocoding, local image caching, an in-app GIS map, complaint lifecycle tracking, and an operational portal containing human ML data verification and benchmark case review screens.
2. **Backend Application (`backend/`):** A **Python 3.11+ / FastAPI** asynchronous REST service hosted monolithically in `backend/main.py` (3,384+ lines), supported by modular engines in `backend/ai/` and `backend/routers/`. It integrates CPU-optimized PyTorch with Ultralytics for computer vision inference, Resend for email OTP delivery, Firebase Admin for push notifications and officer authentication, and OSRM for drivable road distance verification.
3. **Database & Object Storage:** A managed **PostgreSQL** database hosted on **Supabase**, interfaced through **SQLAlchemy 2.0 ORM** and tracked via **Alembic** migrations (4 revisions). Complaint images are persisted to private Supabase Storage buckets in production (`complaint-images`), with fallback to structured local disk directories in development.
4. **Municipal Web Console (`municipality_dashboard/`):** A lightweight **React 19 / Vite** web portal providing municipal staff with aggregate defect metrics, ward distribution charts, and a review queue interface.
5. **ML Training & Experimentation Sandbox (`ml_training/` & `colab_transfer/`):** An isolated workspace containing dataset cards, evaluation scripts, training manifests, and an 8-class YOLOv8s v2 checkpoint prepared for Google Colab GPU training.

### 1.3 Current Implementation Status & Maturity
- **Core Citizen Reporting Flow:** `VERIFIED`. End-to-end pipeline (photo capture, OSRM road proximity check, pHash duplicate detection, Candidate 1 YOLOv8n validation, Supabase/local image storage, and database ingestion) is fully written and tested.
- **In-App Mobile Review & ML Labeling:** `VERIFIED`. Municipal officers can sign in via `OfficerLoginScreen`, view tickets on `OfficerDashboardScreen`, open `MlVerificationScreen`, and record human ground-truth labels via `POST /reviews/mobile-label`.
- **AI/ML Multi-Algorithm Architecture:** `PARTIAL` / `GATED`. The system defines four supervised ML algorithms (YOLOv8n vision, Random Forest severity, XGBoost priority, Logistic Regression review probability). YOLOv8n is fully trained, operational, and authoritative. The three tabular models are fully coded with feature extractors, cross-validation, and inference engines, but are placed behind an automated **Trainability Gate** requiring 100 to 300 human-verified database labels before active training can occur. Until the gate is satisfied, they run in safe heuristic fallback mode.
- **Local Language Reasoning (Qwen2.5-1.5B):** `BLOCKED`. A secondary multimodal reasoning layer is fully designed and coded in `ai/language_reasoner.py` and `ai/language_provider.py`, but blocked in production due to Render free-tier RAM limits (512MB) and omitted PyPI dependencies (`transformers`, `accelerate`). Safe fallback routes ambiguous reports to human municipal review without rejecting citizens.
- **Smart Route:** `PLANNED`. Displayed on the citizen home dashboard as an inactive quick action marked "Soon" (`comingSoon: true`). No routing or pathfinding engine is implemented.
- **Overall Maturity:** High Alpha / Pre-Production. Core citizen reporting, computer vision validation, database schema, authentication, and mobile reviewer portals are complete and robustly tested (352 backend unit test methods, 270 Flutter test assertions). Production deployment is constrained primarily by cloud container memory limits and the data cold-start threshold for secondary tabular models.

---

## 2. PROJECT STRUCTURE

```text
d:\CivicFix\
├── .gitignore
├── civicfix_candidate2_yolov8n_best.pt      # Candidate 2 YOLOv8n checkpoint (6.2 MB)
├── civicfix_phase6_yolov8n_candidate1_best.pt# Active Production Candidate 1 YOLOv8n (6.2 MB, MD5: b45bcab46ef610a951d0fa1734cf90df)
├── civicfix_yolov8n_v1_best.pt              # Early v1 YOLOv8n checkpoint (6.2 MB)
├── civicfix_yolov8s_v2_best.pt              # 8-Class YOLOv8s checkpoint (22.5 MB)
├── yolov8n.pt / yolov8s.pt / yolo26n.pt     # Base pretrained weights
│
├── backend/                                 # Python FastAPI Backend Root
│   ├── .env / .env.example                  # Environment configuration
│   ├── alembic.ini                          # Alembic migration configuration
│   ├── best.pt                              # Legacy frozen baseline YOLO checkpoint (6.2 MB)
│   ├── civicfix_phase6_yolov8n_candidate1_best.pt # Backend copy of active Candidate 1 weights
│   ├── create_reviewer_account.py           # CLI utility to seed reviewer/admin accounts
│   ├── Dockerfile                           # Container definition (Python 3.11-slim, CPU PyTorch, font pre-bake)
│   ├── firebase-service-account.json        # Google Firebase Admin service account credential
│   ├── get_reviewer_token.py                # CLI helper to obtain JWT tokens for testing
│   ├── main.py                              # Central Monolith (3,384 lines): Engine, ORM models, core endpoints
│   ├── render.yaml                          # Render web service deployment descriptor
│   ├── requirements.txt                     # Pinned backend dependencies
│   ├── restore_baseline_complaints.py       # Fixture database seeder for test complaints
│   ├── restore_targeted_accounts.py         # Fixture account restoration utility
│   │
│   ├── ai/                                  # Machine Learning & AI Decision Subsystem
│   │   ├── candidate1_adapter.py            # Thread-safe singleton inference adapter for Candidate 1 YOLOv8n
│   │   ├── category_mapping.py              # Canonical category strings, aliases, and class ID maps
│   │   ├── dataset_pipeline.py              # 22-feature extraction vector, anti-leakage checks, trainability gates
│   │   ├── feature_extractor.py             # Feature normalization & bounding box geometry extraction
│   │   ├── language_provider.py             # Multimodal provider abstraction (MockProvider, LocalQwenProvider)
│   │   ├── language_reasoner.py             # Civic reasoning engine, prompt formulation, decision sanitize
│   │   ├── lr_review_engine.py              # Logistic Regression human review probability engine
│   │   ├── model_registry.py                # Checksum auditing & model artifact metadata registry
│   │   ├── multi_model_orchestrator.py      # Unified 4-algorithm execution orchestrator
│   │   ├── performance_monitor.py           # Latency tracking and rolling inference metrics
│   │   ├── prompts/civic_reasoning.py       # Strict system prompts and schemas for multimodal LLM
│   │   ├── reasoning_router.py              # FastAPI router for language reasoning endpoints
│   │   ├── review_service.py                # Review candidate creation, sampling, and resolution logic
│   │   ├── rf_engine.py                     # Random Forest severity classification engine
│   │   ├── rf_shadow.py                     # Shadow evaluator for experimental model comparison
│   │   ├── rollout_manager.py               # Canary routing and shadow execution manager
│   │   ├── unified_validator.py             # Combined visual-language validation pipeline
│   │   ├── validation_service.py            # Authoritative visual verification engine (validate_civic_image)
│   │   └── xgboost_engine.py                # XGBoost municipal priority & risk score engine
│   │
│   ├── alembic/                             # Database Migrations
│   │   ├── env.py                           # Migration runner bound to Base.metadata
│   │   └── versions/
│   │       ├── 0001_initial_schema.py       # Baseline: complaints, users, notifications, departments, officers
│   │       ├── 0002_password_reset_fields.py# OTP and token hash fields for password reset
│   │       ├── 0003_complaint_ai_reviews.py # complaint_ai_reviews table for human audit & ML ground truth
│   │       └── 0004_priority_review.py      # Adds final_priority & human_review_required columns
│   │
│   ├── data/complaint_images/               # Local disk persistent storage for complaint images
│   ├── routers/
│   │   ├── benchmark_review_router.py       # Router for Phase C isolated benchmark test case reviews
│   │   └── review_router.py                 # Router for municipal review queue, officer dashboard, mobile labels
│   └── test_*.py                            # 26 Unit and Integration test files (352 test methods)
│
├── civicfix_app/                            # Flutter Mobile Client Root
│   ├── pubspec.yaml                         # Flutter package configuration & pinned assets
│   ├── assets/images/ & assets/sounds/      # Mascot animations, branding logos, operational portal assets
│   ├── lib/
│   │   ├── main.dart                        # Entry point, Splash, Login, Citizen Dashboard, Map, Notifications (6,700+ lines)
│   │   ├── report_flow.dart                 # 8-step reporting wizard, photo picker, AI scan, duplicate corroborate
│   │   ├── officer_portal_screens.dart      # Officer login, dashboard, metrics, GIS command center, complaint detail
│   │   ├── ml_verification_screen.dart      # Mobile ML human ground-truth labeling screen (Severity/Priority/Review)
│   │   ├── benchmark_review_screen.dart     # Mobile benchmark test-case evaluation screen
│   │   ├── more_screens.dart                # Profile, My Complaints, Nearby Issues, Impact, Rewards
│   │   ├── civic_hero_welcome_screen.dart   # Onboarding & mascot welcome screen
│   │   ├── api_service.dart                 # Central HTTP/Multipart networking client (2,270+ lines)
│   │   ├── core/
│   │   │   ├── services/permission_service.dart # Camera & location permission handler
│   │   │   └── theme/                       # Design system (colors, typography, shadows, radius, animations)
│   │   └── widgets/                         # Reusable UI widgets (mascots, buttons, cards, rain painter, GIS map)
│   └── test/                                # 30 Flutter widget and unit test files (270 test definitions)
│
├── municipality_dashboard/                  # React Municipal Operations Web Console
│   ├── package.json                         # React 19, Vite 8, Oxlint
│   ├── src/
│   │   ├── main.jsx / App.jsx               # Dashboard layout, statistics, ward donut chart
│   │   ├── config.js / api/client.js        # REST client with auth headers
│   │   └── components/
│   │       ├── LoginPage.jsx                # Web login form
│   │       ├── ReviewQueue.jsx              # Review ticket queue table
│   │       ├── ReviewDetailModal.jsx        # Image comparison and ticket resolution modal
│   │       └── DatasetReadiness.jsx         # ML dataset accumulation progress & trainability gate bar
│   └── test/review_console.test.js          # Node.js console unit test
│
├── ml_training/                             # Computer Vision Training Framework
│   ├── TRAINING_PLAN.md                     # Training specification & GPU parameters
│   ├── DATASET_CARD.md                      # Annotation specs & 7-class head definitions
│   ├── requirements-ml.txt                  # Dedicated ML training dependencies
│   ├── configs/ / master_dataset/ / scripts/# Dataset loaders and sandboxed training scripts
│   └── runs/                                # Training run outputs (isolated from backend)
│
└── colab_transfer/                          # Google Colab Training Package
    ├── CivicFix_YOLOv8s_v2_Colab.zip        # 1.09 GB archive containing 8,443 images/labels + last.pt checkpoint
    └── TRANSFER_MANIFEST.txt                # Cryptographic checksums and resume instructions
```

---

## 3. TECHNOLOGY STACK AND ENVIRONMENT

| Technology / Package | Verified Version | Implementation Purpose | Repository Location | Configuration / Runtime Status | Verification Limitations |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Python** | `3.11.9` | Backend runtime | System / `backend/venv` | Verified via virtualenv runtime | Tested locally on Windows x64 |
| **FastAPI** | `0.141.1` | REST API framework | `backend/requirements.txt` | Fully configured in `main.py` | Verified in requirements |
| **Starlette** | `1.6.0` | ASGI core layer | `backend/requirements.txt` | Operational dependency of FastAPI | Verified in requirements |
| **Uvicorn** | `0.52.1` | ASGI production server | `backend/requirements.txt` | Configured in `Dockerfile` CMD | Verified in requirements |
| **SQLAlchemy** | `2.0.51` | Relational ORM | `backend/requirements.txt` | Declarative models in `main.py` | Session pool configured |
| **Alembic** | `1.16.5` | DB schema migrations | `backend/requirements.txt` | Configured in `alembic.ini` (4 revisions) | Ran via Dockerfile startup |
| **psycopg2-binary** | `2.9.12` | PostgreSQL driver | `backend/requirements.txt` | Connects to Supabase PostgreSQL | Requires valid DATABASE_URL |
| **PyTorch (torch)** | `>=2.0.0` (CPU) | Neural network runtime | `backend/requirements.txt`, `Dockerfile` | Installed via CPU wheel on Docker | CUDA disabled in production |
| **Torchvision** | `>=0.15.0` (CPU) | Image transform runtime | `backend/requirements.txt` | Bundled with torch | Verified in requirements |
| **Ultralytics** | `8.4.120` | YOLOv8 inference framework | `backend/requirements.txt` | Model loading in `candidate1_adapter.py` | Checks local fonts on boot |
| **Scikit-Learn** | `>=1.4.0` | Tabular ML (RF, LR) | `backend/requirements.txt` | Engines in `rf_engine.py`, `lr_review_engine.py` | Training gated (0/300 labels) |
| **XGBoost** | `>=2.0.0` | Tabular Gradient Boosting | `backend/requirements.txt` | Engine in `xgboost_engine.py` | Training gated (0/300 labels) |
| **ImageHash** | `4.3.2` | Perceptual image hashing | `backend/requirements.txt` | Deduplication in `main.py` (pHash) | Difference threshold <= 12 |
| **Pillow (PIL)** | `12.3.0` | Image decode & EXIF fix | `backend/requirements.txt` | Image sanitization in `validation_service.py`| Transpose applied |
| **Firebase Admin** | `7.5.0` | FCM push & Officer auth | `backend/requirements.txt` | Configured in `main.py` via service account | Requires service account JSON |
| **Passlib / Bcrypt**| `1.7.4` / `4.0.1` | Secure password hashing | `backend/requirements.txt` | User auth hashing in `main.py` | Bcrypt schemes verified |
| **PyJWT** | `2.13.0` | JWT bearer token issuing | `backend/requirements.txt` | Auth token generation in `main.py` | Uses HS256 algorithm |
| **Flutter SDK** | `^3.12.2` (Dart) | Mobile cross-platform | `civicfix_app/pubspec.yaml` | Android target configured (minSdk 21) | Dart analysis passed |
| **flutter_map** | `^8.2.2` | In-app OpenStreetMap | `civicfix_app/pubspec.yaml` | MapScreen and GIS Command Center | Uses OSM tile server |
| **geolocator** | `^13.0.1` | Native GPS positioning | `civicfix_app/pubspec.yaml` | Used in reporting wizard & map | Requires Android location perm |
| **geocoding** | `^5.0.0` | Reverse geocoding | `civicfix_app/pubspec.yaml` | Converts lat/long to street addresses | Platform dependent |
| **firebase_auth** | `^5.7.0` | Mobile Firebase auth | `civicfix_app/pubspec.yaml` | Officer phone/email auth in Flutter | Connects to Firebase project |
| **firebase_messaging**| `^15.1.6` | Push notification client| `civicfix_app/pubspec.yaml` | Background message handler in `main.dart`| Requires FCM registration |
| **React** | `^19.2.8` | Web UI framework | `municipality_dashboard/package.json`| Configured in `src/App.jsx` | Production build via Vite |
| **Vite** | `^8.2.0` | Frontend bundler | `municipality_dashboard/package.json`| Configured in `vite.config.js` | Dev server runs on port 5173 |

---

## 4. FLUTTER APPLICATION DEEP DIVE

### 4.1 Entry Point & Lifecycle Initialization (`civicfix_app/lib/main.dart`)
- **Initialization:** `main()` ensures `WidgetsFlutterBinding.ensureInitialized()`, initializes `Firebase.initializeApp()`, registers `@pragma('vm:entry-point') firebaseMessagingBackgroundHandler` for background push notifications, and runs `CivicFixApp`.
- **Theming:** Wraps the root `MaterialApp` in a `ValueListenableBuilder<ThemeMode>` bound to `CivicThemeController.modeNotifier`, supporting dynamic dark and light mode switching (`AppTheme.lightTheme` and `AppTheme.darkTheme`).
- **Initial Route:** Points to `SplashScreen()`, which executes an animated procedural skyline render (`CivicCityBackgroundPainter`), probes network connectivity against `ApiService.probeAndEnsureBaseUrl()`, and routes users to either `HomeScreen` (if authenticated) or `LoginScreen`.

### 4.2 Application Navigation Map

```mermaid
flowchart TD
    Splash["SplashScreen\n(main.dart)"] -->|Unauthenticated| Login["LoginScreen\n(main.dart)"]
    Splash -->|Authenticated Citizen| Home["HomeScreen\n(Bottom Navigation)"]
    Login -->|Register / Forgot Password| AuthAux["OtpVerification / ForgotPassword\n(main.dart)"]
    Login -->|Tap Operational Portal Banner| SplashPortal["OperationalPortalOpeningSplash\n(main.dart)"]
    SplashPortal --> OfficerLogin["OfficerLoginScreen\n(officer_portal_screens.dart)"]
    OfficerLogin --> OfficerDash["OfficerDashboardScreen\n(officer_portal_screens.dart)"]

    subgraph Citizen Experience
        Home --> Tab1["HomeDashboardTab\n(Citizen Feed & Quick Actions)"]
        Home --> Tab2["MapScreen\n(Local Defect GIS Map)"]
        Home --> Tab3["ReportIssueScreen\n(report_flow.dart: 8-Step Wizard)"]
        Home --> Tab4["MoreScreens\n(My Complaints, Impact, Profile)"]
        Tab1 -->|Quick Action: Report| Tab3
        Tab1 -->|Quick Action: Smart Route| SmartRoute["Smart Route\n(Disabled: 'Soon')"]
        Tab1 -->|Bell Icon| NotifScreen["NotificationsScreen\n(main.dart)"]
        Tab3 -->|Submit Success| Timeline["TimelineScreen\n(report_flow.dart)"]
        Timeline -->|Tap 'Verify ML Data'| MLVerifyCitizen["MlVerificationScreen\n(Read-Only for Citizens)"]
    end

    subgraph Municipal Officer Experience
        OfficerDash --> GISMap["GisCommandCenterMapScreen\n(widgets/)"]
        OfficerDash --> BenchReview["BenchmarkReviewScreen\n(benchmark_review_screen.dart)"]
        OfficerDash --> OffDetail["OfficerComplaintDetailScreen\n(officer_portal_screens.dart)"]
        OffDetail -->|Tap 'Audit Ground Truth'| MLVerifyOfficer["MlVerificationScreen\n(Full Labeling Rights)"]
    end
```

### 4.3 Screen-by-Screen Implementation Audit

#### 1. Authentication Screens (`civicfix_app/lib/main.dart`)
- **Files:** `civicfix_app/lib/main.dart` (lines 2,135–3,309).
- **Classes:** `LoginScreen`, `ForgotPasswordScreen`, `OtpVerificationScreen`.
- **Responsibilities:** Citizen email/password login, account registration, email OTP verification, password reset request, and password reset OTP confirmation.
- **API Endpoints Called:**
  - `POST /auth/login` (exchanges email/password for JWT).
  - `POST /auth/register` (creates unverified account, triggers Resend OTP email).
  - `POST /auth/verify-otp` (validates OTP, sets `is_verified=True`, returns JWT).
  - `POST /auth/resend-otp` (regenerates OTP code and re-delivers).
  - `POST /auth/forgot-password` (issues password reset OTP).
  - `POST /auth/verify-password-reset-otp` (validates reset OTP, returns reset token).
  - `POST /auth/reset-password` (commits new password using reset token).
- **Token Storage:** Implemented in `ApiService._activeToken` (in-memory string variable). **Critical Limitation:** Tokens are currently held in runtime memory and are not persisted to device encrypted storage (`flutter_secure_storage` is omitted). App restarts require user re-authentication.

#### 2. Citizen Dashboard & Home Screen (`civicfix_app/lib/main.dart`)
- **Files:** `civicfix_app/lib/main.dart` (lines 3,310–4,876).
- **Classes:** `HomeScreen`, `HomeDashboardTab`, `_QuickAction`, `_ActivityTile`.
- **Responsibilities:** Main shell hosting four bottom navigation items (Home, Explore Map, Report Issue, More). Displays greeting mascot, live complaint status statistics (Active, In Review, Resolved), recent user activity feed, and quick-action shortcuts.
- **Smart Route Button:** Located at lines 4,217–4,224 of `main.dart`. Rendered as an inactive `_QuickAction(icon: Icons.alt_route_rounded, label: 'Smart Route', comingSoon: true)`. It displays a "Soon" badge and executes no navigation.

#### 3. 8-Step Report Issue Flow (`civicfix_app/lib/report_flow.dart`)
- **Files:** `civicfix_app/lib/report_flow.dart` (5,900+ lines).
- **Classes:** `ReportIssueScreen`, `_PhotoStepScreen`, `_LocationStepScreen`, `_ExactLocationStepScreen`, `_IssueTypeStepScreen`, `_AIProcessingStepScreen`, `_DetailsStepScreen`, `_ReviewStepScreen`, `_ComplaintSuccessStepScreen`, `TimelineScreen`.
- **Step-by-Step Flow:**
  1. *Step 1: Category Selection:* Citizen chooses one of 7 canonical categories.
  2. *Step 2: Photo Capture:* Captures photo via camera or selects from gallery via `image_picker`. Applies compression.
  3. *Step 3: Location Determination:* Queries device GPS via `geolocator`, resolves reverse geocoding via `geocoding`.
  4. *Step 4: Road Verification:* Calls `GET /validate-road-location` (or `GET /nearby-roads`). If the location is >75m from any mapped drivable road (checked via OSRM), the step displays a blocking error requiring the citizen to position closer to a road.
  5. *Step 5: AI Pre-Validation & Scan Animation:* Displays animated visual radar sweep (`_AiScanOverlayPainter`). Calls `POST /validate-category` or `POST /detect`. If an authoritative category mismatch occurs, the scanner stops and presents an inline error requiring the citizen to retake the photo or select a matching category.
  6. *Step 6: Duplicate Check:* Calls `POST /complaints/check-duplicate`. If a complaint with the same category, GPS distance <=100m, and perceptual hash difference <=12 exists:
     - Active duplicate: Informs citizen and offers to corroborate (incrementing `corroboration_count`) instead of filing a duplicate.
     - Resolved duplicate: Informs citizen of historical resolution and allows logging a recurrence.
  7. *Step 7: Details & Description:* Collects optional citizen narrative description.
  8. *Step 8: Final Submission:* Citizen reviews summary and presses submit. Calls multipart endpoint `POST /complaints/check-and-create`. Displays animated success celebration (`_ComplaintSuccessStepScreen`) and transitions to `TimelineScreen`.

#### 4. Complaint Tracking Timeline (`civicfix_app/lib/report_flow.dart`)
- **Class:** `TimelineScreen` (lines 5,476–5,900).
- **Responsibilities:** Visual tracker rendering the 3-phase lifecycle (`Submitted` -> `In Progress` -> `Resolved`), showing assigned officer/department metadata, road damage severity meters, and map coordinates.
- **ML Verification Screen Navigation:** Contains an action bar button (`IconButton(icon: Icon(Icons.fact_check_outlined), tooltip: 'Verify ML Data')`) at line 5,713 that pushes `MlVerificationScreen(complaintId: widget.complaintId)`.

#### 5. Mobile ML Verification & Ground-Truth Screen (`civicfix_app/lib/ml_verification_screen.dart`)
- **Class:** `MlVerificationScreen` (lines 17–460).
- **Responsibilities:** Dedicated ground-truth labeling UI accessible from both the citizen timeline and the municipal officer portal.
- **Fields:**
  - Displays complaint ID, original category, location, and submitted image.
  - Displays server AI detection results (detected category, confidence percentage, model version, and reasoning decision).
  - Collects three mandatory human ground-truth labels: **Final Severity** (`Low`, `Medium`, `High`), **Final Priority** (`Low`, `Medium`, `High`, `Urgent`), and **Human Review Required** (`Yes`, `No`), plus optional reviewer notes.
- **Role Enforcement:** Enforces strict client-side role guarding:
  ```dart
  final user = ApiService.currentUser;
  if (user != null && !user.isReviewerOrAdmin) {
    setState(() {
      _errorMessage = 'Access denied: Citizen accounts cannot modify training ground-truth data. Please sign in with an authorized reviewer or municipal admin account.';
    });
    return;
  }
  ```
- **API Call:** Dispatches `POST /reviews/mobile-label` via `ApiService.saveMobileMlLabel(...)`.

#### 6. Mobile Officer Portal & Benchmark Review (`civicfix_app/lib/officer_portal_screens.dart` & `benchmark_review_screen.dart`)
- **Classes:** `OfficerLoginScreen`, `OfficerDashboardScreen`, `OfficerComplaintDetailScreen`, `BenchmarkReviewScreen`.
- **Responsibilities:** Allows municipal officers to sign in via Firebase ID token exchange (`POST /auth/officer-login`), view open municipal complaint queues, view GIS distribution maps, update complaint statuses (`PATCH /complaints/{id}/status`), and evaluate isolated computer vision test cases (`BenchmarkReviewScreen`).

---

## 5. BACKEND ARCHITECTURE

### 5.1 Entry Point & Monolithic Structure (`backend/main.py`)
`backend/main.py` is the operational core of the backend (3,384 lines). It initializes:
- `FastAPI(title="CivicFix AI API", lifespan=lifespan)`
- CORS middleware with origin reflection and strict whitelist checks.
- Static file mount: `/images` mounted to `backend/data/complaint_images` for local asset retrieval.
- Lifespan context manager: Runs Firebase Admin initialization, verifies PostgreSQL connectivity with `SELECT 1`, conditionally seeds demo fixtures (`SEED_DEMO_DATA`), promotes `INITIAL_ADMIN_EMAIL` to `role="admin"`, and pre-warms the Candidate 1 YOLOv8n model on container startup using a dummy tensor to prevent first-request cold-start latency.

### 5.2 Complete Backend API Endpoint Table

| HTTP Method | Route | Purpose | Auth / Role Requirement | Request Schema / Payload | Response Schema | Source File & Line | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `GET` | `/` | Root service descriptor | None (Public) | None | JSON greeting & version | `backend/main.py:1579` | `VERIFIED` |
| `GET` | `/health` | Liveness & health probe | None (Public) | None | `{"status": "ok", "app": "CivicFix AI API"}` | `backend/main.py:1584` | `VERIFIED` |
| `POST` | `/auth/register` | Register new user | None (Public) | `UserCreate` (name, email, password) | `RegisterResponse` (message, email) | `backend/main.py:1592` | `VERIFIED` |
| `POST` | `/auth/verify-otp` | Verify email OTP code | None (Public) | `VerifyOTP` (email, otp) | `TokenResponse` (access_token, token_type, role) | `backend/main.py:1632` | `VERIFIED` |
| `POST` | `/auth/resend-otp` | Resend verification OTP | None (Public) | `ResendOTP` (email) | `RegisterResponse` | `backend/main.py:1655` | `VERIFIED` |
| `POST` | `/auth/login` | Citizen / Officer login | None (Public) | `UserLogin` (email, password) | `RegisterResponse` / Token payload | `backend/main.py:1679` | `VERIFIED` |
| `POST` | `/auth/officer-login` | Officer portal login | Firebase ID Token / Bearer | `{"id_token": str}` | `TokenResponse` | `backend/main.py:1709` | `VERIFIED` |
| `POST` | `/auth/forgot-password` | Request password reset | None (Public) | `ForgotPasswordRequest` (email) | `RegisterResponse` | `backend/main.py:1769` | `VERIFIED` |
| `POST` | `/auth/verify-password-reset-otp`| Verify reset OTP | None (Public) | `VerifyPasswordResetOTPRequest` | `{"reset_token": str}` | `backend/main.py:1792` | `VERIFIED` |
| `POST` | `/auth/reset-password` | Set new password | None (Public) | `ResetPasswordRequest` | `{"message": str}` | `backend/main.py:1820` | `VERIFIED` |
| `GET` | `/auth/me` | Fetch active user session | Bearer JWT (Any authenticated) | None | `UserOut` | `backend/main.py:1845` | `VERIFIED` |
| `POST` | `/users/fcm-token` | Register device push token | Bearer JWT (Any authenticated) | `{"fcm_token": str}` | `{"message": str}` | `backend/main.py:1850` | `VERIFIED` |
| `GET` | `/complaints` | List civic complaints | None (Optional JWT filter) | Query params (`skip`, `limit`, `status`) | `list[Complaint]` | `backend/main.py:1861` | `VERIFIED` |
| `GET` | `/complaints/{complaint_id}`| Get complaint detail | None (Public) | Path param (`complaint_id`) | `Complaint` | `backend/main.py:1869` | `VERIFIED` |
| `POST` | `/complaints` | Raw complaint creation | Bearer JWT (Optional) | `ComplaintCreate` JSON | `Complaint` | `backend/main.py:1938` | `VERIFIED` |
| `GET` | `/nearby-roads` | OSRM road candidate search | None (Public) | Query (`lat`, `lon`, `radius`) | List of snapped road names & coordinates | `backend/main.py:1951` | `VERIFIED` |
| `GET` | `/validate-road-location` | Verify coordinate near road | None (Public) | Query (`latitude`, `longitude`) | `{"valid": bool, "distance_meters": float}` | `backend/main.py:2173` | `VERIFIED` |
| `POST` | `/complaints/check-duplicate` | Pre-submission check | None (Public) | Multipart (`file`, `category`, `lat`, `lon`) | `{"has_duplicate": bool, ...}` | `backend/main.py:2251` | `VERIFIED` |
| `POST` | `/complaints/check-and-create`| Unified submission pipeline | None (Optional JWT) | Multipart (`file`, `category`, `severity`, coords, etc.) | Created complaint or duplicate corroboration | `backend/main.py:2317` | `VERIFIED` |
| `PATCH`| `/complaints/{id}/status` | Mutate complaint status | Bearer JWT (`admin`, `municipality`, `reviewer`) | Query (`status`) | `Complaint` | `backend/main.py:2648` | `VERIFIED` |
| `GET` | `/stats` | Defect summary statistics | None (Public) | None | Total, Active, In Progress, Resolved counts | `backend/main.py:2690` | `VERIFIED` |
| `GET` | `/admin/departments` | List municipal depts | Bearer JWT (`admin`) | None | `list[DepartmentOut]` | `backend/main.py:2706` | `VERIFIED` |
| `POST` | `/admin/departments` | Create municipal dept | Bearer JWT (`admin`) | `DepartmentCreate` | `DepartmentOut` | `backend/main.py:2712` | `VERIFIED` |
| `GET` | `/admin/officers` | List assigned officers | Bearer JWT (`admin`) | None | `list[OfficerOut]` | `backend/main.py:2728` | `VERIFIED` |
| `POST` | `/admin/officers` | Register municipal officer | Bearer JWT (`admin`) | `OfficerCreate` | `OfficerOut` | `backend/main.py:2744` | `VERIFIED` |
| `PATCH`| `/complaints/{id}/assign` | Assign complaint to officer | Bearer JWT (`admin`, `municipality`) | `{"officer_id": str, "department_id": str}` | `Complaint` | `backend/main.py:2772` | `VERIFIED` |
| `GET` | `/notifications` | List user in-app alerts | Bearer JWT (Authenticated user) | None | `list[NotificationOut]` | `backend/main.py:2839` | `VERIFIED` |
| `GET` | `/notifications/unread-count`| Unread notification badge | Bearer JWT (Authenticated user) | None | `{"unread_count": int}` | `backend/main.py:2862` | `VERIFIED` |
| `PATCH`| `/notifications/{id}/read` | Mark single notification read | Bearer JWT (Authenticated user) | Path (`notification_id`) | `NotificationOut` | `backend/main.py:2875` | `VERIFIED` |
| `PATCH`| `/notifications/mark-all-read`| Mark all notifications read | Bearer JWT (Authenticated user) | None | `{"message": str}` | `backend/main.py:2893` | `VERIFIED` |
| `POST` | `/detect` | Raw YOLO object detection | None (Public) | Multipart (`file`, optional `conf`) | Detected bounding boxes, classes, timings | `backend/main.py:2905` | `VERIFIED` |
| `POST` | `/validate-category` | Category validation check | None (Public) | Multipart (`file`, `selected_category`) | `CategoryValidationResponse` | `backend/main.py:3290` | `VERIFIED` |
| `POST` | `/ai/internal/multi-model/predict` | Internal 4-model fan-out | None (Internal service) | Multipart (`file`, `selected_category`) | Predictions from YOLO + RF + XGB + LR | `backend/main.py:3353` | `VERIFIED` |
| `GET` | `/ai/rollout/status` | Canary & rollout stats | None (Internal / Admin) | None | Canary percentage, shadow sample counts | `backend/main.py:3380` | `VERIFIED` |
| `GET` | `/reviews` | List AI review tickets | Bearer JWT (`admin`, `municipality`, `reviewer`) | Query (`status`, `skip`, `limit`) | List of serialized review records | `backend/routers/review_router.py:185` | `VERIFIED` |
| `GET` | `/reviews/queue` | Priority review queue | Bearer JWT (`admin`, `municipality`, `reviewer`) | Query (`priority`, `category`) | Prioritized review ticket items | `backend/routers/review_router.py:216` | `VERIFIED` |
| `GET` | `/reviews/stats` | Review queue statistics | Bearer JWT (`admin`, `municipality`, `reviewer`) | None | Counts by review state (PENDING, RESOLVED) | `backend/routers/review_router.py:228` | `VERIFIED` |
| `POST` | `/reviews/mobile-label` | Save mobile ML ground truth | Bearer JWT (`admin`, `municipality`, `reviewer`) | `MobileMlLabelPayload` (severity, priority, notes) | Updated review record | `backend/routers/review_router.py:251` | `VERIFIED` |
| `GET` | `/reviews/complaint/{id}` | Review detail for complaint | Bearer JWT (`admin`, `municipality`, `reviewer`) | Path (`complaint_id`) | Review metadata & AI feature snapshot | `backend/routers/review_router.py:376` | `VERIFIED` |
| `GET` | `/reviews/ml-readiness` | Audit ML dataset readiness | Bearer JWT (`admin`, `municipality`, `reviewer`) | None | Sample counts vs 300-gate threshold | `backend/routers/review_router.py:466` | `VERIFIED` |
| `GET` | `/reviews/officer/summary`| Officer operational metrics | Bearer JWT (`admin`, `municipality`, `reviewer`) | None | High-priority counts, intake trends | `backend/routers/review_router.py:476` | `VERIFIED` |
| `GET` | `/reviews/officer/complaints`| Filtered officer complaints | Bearer JWT (`admin`, `municipality`, `reviewer`) | Query (`tab`, `category`, `severity`) | Paginated complaints for officer portal | `backend/routers/review_router.py:613` | `VERIFIED` |
| `POST` | `/reviews/{id}/claim` | Claim review ticket | Bearer JWT (`admin`, `municipality`, `reviewer`) | Path (`review_id`) | Assigned review record | `backend/routers/review_router.py:762` | `VERIFIED` |
| `POST` | `/reviews/{id}/resolve` | Human resolve review ticket | Bearer JWT (`admin`, `municipality`, `reviewer`) | `ReviewResolvePayload` (final category, notes) | Resolved review record | `backend/routers/review_router.py:778` | `VERIFIED` |
| `POST` | `/reviews/{id}/escalate`| Escalate ticket to admin | Bearer JWT (`admin`, `municipality`, `reviewer`) | `{"reason": str}` | Escalated review record | `backend/routers/review_router.py:810` | `VERIFIED` |
| `POST` | `/reviews/{id}/adjudicate`| Admin adjudication | Bearer JWT (`admin` strictly) | `ReviewAdjudicatePayload` | Final adjudicated review record | `backend/routers/review_router.py:833` | `VERIFIED` |
| `GET` | `/reviews/export/ml-dataset`| Export verified ML vectors | Bearer JWT (`admin`, `municipality`, `reviewer`) | Query (`format`: json/csv) | Feature vectors and ground-truth targets | `backend/routers/review_router.py:863` | `VERIFIED` |
| `GET` | `/benchmark-review/cases` | List benchmark test cases | Bearer JWT (`admin`, `municipality`, `reviewer`) | Query (`priority`, `category`) | Benchmark case metadata list | `backend/routers/benchmark_review_router.py:259` | `VERIFIED` |
| `GET` | `/benchmark-review/cases/{id}/image`| Fetch benchmark case image | Bearer JWT (`admin`, `municipality`, `reviewer`) | Path (`case_id`) | Binary JPEG image stream | `backend/routers/benchmark_review_router.py:302` | `VERIFIED` |
| `POST` | `/benchmark-review/submit`| Submit benchmark audit | Bearer JWT (`admin`, `municipality`, `reviewer`) | `BenchmarkReviewSubmission` | Evaluation confirmation | `backend/routers/benchmark_review_router.py:373` | `VERIFIED` |
| `POST` | `/ai/reason` | Multimodal language reason | None (Internal / Service) | `{"image_b64": str, "category": str}` | `CivicReasoningResult` | `backend/ai/reasoning_router.py:24` | `VERIFIED` |
| `POST` | `/ai/unified-validate` | Combined vision-language | None (Internal / Service) | Multipart (`file`, `selected_category`) | `UnifiedValidationResult` | `backend/ai/reasoning_router.py:74` | `VERIFIED` |

---

## 6. DATABASE ARCHITECTURE

### 6.1 Database Schema Definition & Entity-Relationship
The database schema consists of exactly 6 tables declared in `backend/main.py` via SQLAlchemy declarative models:

```mermaid
erDiagram
    users {
        string id PK
        string name
        string email UK
        string hashed_password
        boolean is_verified
        string otp_code
        datetime otp_expires_at
        string fcm_token
        string role
        string password_reset_otp_hash
        datetime password_reset_otp_expires_at
        string password_reset_token_hash
        datetime password_reset_token_expires_at
        datetime created_at
    }

    complaints {
        string id PK
        string category
        string severity
        string status
        string location
        float latitude
        float longitude
        integer road_damage_score
        string image_hash
        string image_storage_path
        string duplicate_of_complaint_id FK
        integer corroboration_count
        string assigned_department_id FK
        string assigned_officer_id FK
        string reporter_user_id FK
        datetime reported_at
    }

    complaint_ai_reviews {
        string id PK
        string complaint_id FK
        string status
        string reason
        datetime created_at
        datetime assigned_at
        datetime reviewed_at
        string reviewer_id FK
        string reviewer_role
        string ai_category
        string final_category
        string ai_severity
        string final_severity
        string final_priority
        boolean human_review_required
        float ai_confidence
        float human_confidence
        string ai_reasoning_decision
        string final_decision
        text ai_feature_snapshot
        string model_version
        string validation_version
        text notes
        string outcome
        string correction_source
        text audit_metadata
    }

    notifications {
        string id PK
        string user_id FK
        string complaint_id FK
        string message
        boolean is_read
        datetime created_at
    }

    departments {
        string id PK
        string name UK
    }

    officers {
        string id PK
        string name
        string phone
        string department_id FK
    }

    users ||--o{ complaints : "reports"
    users ||--o{ notifications : "receives"
    users ||--o{ complaint_ai_reviews : "audits (as reviewer)"
    complaints ||--o{ complaint_ai_reviews : "generates audit ticket"
    complaints ||--o{ complaints : "corroborates duplicate of"
    departments ||--o{ officers : "employs"
    departments ||--o{ complaints : "assigned to"
    officers ||--o{ complaints : "handles"
```

### 6.2 Relational Model Analysis
- **Primary Keys:** `complaints.id` uses human-readable formatted identifiers (e.g., `CFX-2026-AB1234`). All other tables (`users`, `notifications`, `departments`, `officers`, `complaint_ai_reviews`) utilize UUID v4 strings.
- **Foreign Key Constraints:** **Critical Architectural Finding:** Foreign keys (`reporter_user_id`, `complaint_id`, `department_id`, `duplicate_of_complaint_id`) are maintained logically through application logic rather than explicit SQL `ForeignKey(...)` schema constraints in SQLAlchemy. While indexes (`ix_complaints_id`, `ix_notifications_user_id`, `ix_complaint_ai_reviews_complaint_id`) exist, the absence of database-level cascade constraints means orphaned records could theoretically exist if a user or complaint were hard-deleted (though the API supports only status mutation, never hard deletion).
- **Enums & Strings:** Status fields (`status`, `severity`, `role`, `final_priority`) are stored as varchar/string types rather than native PostgreSQL `ENUM` types. This provides schema flexibility but requires application-level validation.

### 6.3 Alembic Migration History & The Duplicate Table Issue
The migration chain in `backend/alembic/versions/` contains 4 linear revisions:
1. `0001_initial_schema.py`: Creates baseline tables (`complaints`, `notifications`, `departments`, `officers`, `users`).
2. `0002_password_reset_fields.py`: Adds OTP and token hash columns to `users`.
3. `0003_complaint_ai_reviews.py`: Creates `complaint_ai_reviews` for human audit records.
4. `0004_priority_review.py`: Adds `final_priority` and `human_review_required` columns.

#### Forensic Analysis of: `psycopg2.errors.DuplicateTable: relation "complaint_ai_reviews" already exists`
- **Root Cause Established:** In earlier development iterations, `Base.metadata.create_all(bind=engine)` was executed directly during application startup inside an app worker. This created the `complaint_ai_reviews` table in PostgreSQL without recording the revision in the `alembic_version` table. Subsequently, when the production deployment script executed `alembic upgrade head`, Alembic found that the database was at revision `0002` and executed `0003_complaint_ai_reviews.py`. Because the physical table already existed, PostgreSQL raised a fatal `DuplicateTable` error, halting container deployment.
- **Current Code Resolution:**
  1. In `backend/main.py` lines 1,532–1,534, `create_all()` has been completely removed from application workers, accompanied by an explicit architectural comment:
     ```python
     # Schema changes are intentionally applied before startup with
     # `alembic upgrade head`, never with create_all() in an app worker.
     ```
  2. In `backend/alembic/versions/0003_complaint_ai_reviews.py`, the upgrade migration was made strictly idempotent using runtime table inspection:
     ```python
     inspector = sa.inspect(conn)
     tables = inspector.get_table_names()
     if "complaint_ai_reviews" not in tables:
         op.create_table("complaint_ai_reviews", ...)
     ```
  3. In `0004_priority_review.py`, column additions are similarly guarded with column existence inspections.

---

## 7. COMPLETE AI/ML INVENTORY

The CivicFix AI ecosystem specifies four distinct machine learning algorithms coordinated by a multi-model orchestrator, augmented by a frozen legacy baseline and a secondary multimodal language reasoning provider.

### 7.1 Detailed Model Inventory Table

| Algorithm / Model | Architecture & Framework | Purpose | Dataset & Version | Weights & Path | Input / Output Schema | Decision Thresholds / Hyperparameters | DB & API Integration | Execution Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Model 1: Candidate 1 YOLOv8n** *(Primary Visual Detector)* | Ultralytics YOLOv8n (Nano), PyTorch, 3,012,213 parameters | Real-time object detection and authoritative category validation | `phase6_clean7` (7 classes, RDD2022 + TACO + municipal captures) | `civicfix_phase6_yolov8n_candidate1_best.pt`<br>MD5: `b45bcab46ef610a951d0fa1734cf90df` | In: 3-channel RGB image (bytes or array)<br>Out: Bounding boxes `[x1, y1, x2, y2]`, class ID `[0..6]`, confidence | Default threshold: `0.40`<br>Raw permissive pre-filter: `0.15`<br>mAP50: `0.5613` | Integrated into `POST /complaints/check-and-create`, `/validate-category`, `/detect`<br>Persisted in `complaints` & `complaint_ai_reviews` | `VERIFIED`<br>(Operational in local & container boot) |
| **Model 2: Random Forest Severity Engine** *(Tabular Severity)* | `sklearn.ensemble.RandomForestClassifier` (100 estimators, max_depth=8) | Predicts authoritative complaint severity (`Low`, `Medium`, `High`) | 22 engineered features derived from YOLO detections & complaint metadata | Path: `backend/ai/models/civicfix_rf_severity_v1.pkl` (Model file not yet serialized) | In: 22-dimensional float vector<br>Out: `prediction: str`, `confidence: float`, class probabilities | Abstention threshold: `0.45`<br>Minimum training gate: `300` human-verified samples | Integrated into `MultiModelOrchestrator` & `POST /ai/internal/multi-model/predict` | `IMPLEMENTED_UNVERIFIED`<br>(Code complete; placed in `TRAINING_GATED` heuristic fallback due to 0 labels) |
| **Model 3: XGBoost Priority Engine** *(Tabular Priority & Risk)* | `xgboost.XGBClassifier` (n_estimators=100, max_depth=5, lr=0.05) | Predicts municipal dispatch priority (`Low`, `Medium`, `High`, `Urgent`) & risk score (0-100) | 22 engineered features (same vector, zero target leakage) | Path: `backend/ai/models/civicfix_xgb_priority_v1.json` (Not yet serialized) | In: 22-dimensional float vector<br>Out: `priority: str`, `confidence: float`, `risk_score: float` | Decision boundaries on risk score:<br>>75: Urgent, >50: High, >25: Medium, <=25: Low | Integrated into `MultiModelOrchestrator` & `POST /ai/internal/multi-model/predict` | `IMPLEMENTED_UNVERIFIED`<br>(Code complete; placed in `TRAINING_GATED` heuristic fallback due to 0 labels) |
| **Model 4: Logistic Regression Review Engine** *(Tabular Probability)* | `sklearn.linear_model.LogisticRegression` (with `StandardScaler`, balanced class weight) | Estimates calibrated probability that human municipal review is required | 22 engineered features (leakage-checked) | Path: `backend/ai/models/civicfix_lr_review_v1.pkl` (Not yet serialized) | In: 22-dimensional float vector<br>Out: `required: bool`, `probability: float`, `confidence: float` | Review trigger threshold: `prob >= 0.50`<br>Minimum training gate: `100` human-verified samples | Integrated into `MultiModelOrchestrator`<br>Sets `human_review_required` in `complaint_ai_reviews` | `IMPLEMENTED_UNVERIFIED`<br>(Code complete; placed in `TRAINING_GATED` heuristic fallback due to 0 labels) |
| **Auxiliary Model: Qwen2.5-1.5B-Instruct** *(Local Multimodal Reasoner)* | `Qwen/Qwen2.5-1.5B-Instruct` CausalLM via HuggingFace Transformers | Secondary visual-language reasoning for "Other Civic Issue" & ambiguous detections | `prompt_schema_v1` (structured JSON reasoning schema) | Intended: Local weights directory or HF hub cache (No local weights present in repo) | In: RGB image + user text prompt<br>Out: JSON `{"civic_relevant": bool, "decision": "VALID"\|"AMBIGUOUS", ...}` | Temperature: `0.1`, max_tokens: `256`<br>Hard execution timeout: `3.5s` | Invoked via `ai.unified_validator.py` and `ai/reasoning_router.py` | `BLOCKED`<br>(Blocked by Render 512MB RAM ceiling and omitted dependencies; safe human fallback active) |
| **Legacy Baseline YOLO** *(Frozen Baseline)* | Ultralytics YOLOv8n, PyTorch, 3,012,213 parameters | Pre-Phase 7 baseline weights preserved for regression audits | Legacy civic defect dataset | `backend/best.pt`<br>MD5: `6453b5c04fbadbb6938fd78b99a8f1b9` | Same as Candidate 1 | Legacy confidence threshold: `0.25` | Audited in `test_local_qwen.py` and `test_candidate1_adapter.py` | `VERIFIED`<br>(Frozen / Retired fallback) |
| **Candidate 2 YOLOv8n** *(Experimental Checkpoint)* | Ultralytics YOLOv8n, PyTorch | Experimental model checkpoint | Phase 6 candidate dataset | `civicfix_candidate2_yolov8n_best.pt`<br>MD5: `4140745c26a67ebd9dcf4f607c4a13f3` | Same as Candidate 1 | Audited in benchmark evaluation | Evaluated via `test_benchmark_review_backend.py` | `VERIFIED`<br>(Benchmark only) |
| **YOLOv8s v2 (8-Class)** *(Small Architecture)* | Ultralytics YOLOv8s (Small), 11,140,000 parameters (~22.5 MB) | 8-class extended model (adds `other_civic_hazard`) for future edge deployment | 8,443 images, 17,802 annotations (train: 7213, val: 716, test: 514) | `civicfix_yolov8s_v2_best.pt`<br>and `colab_transfer/last.pt` | In: 640x640 RGB image<br>Out: 8 classes (0..7) | Epoch 20 checkpoint; intended for 100 epochs on Google Colab | Manifest in `colab_transfer/TRANSFER_MANIFEST.txt` | `VERIFIED`<br>(Training paused at Epoch 20; archived for Colab) |

### 7.2 The 22 Engineered Feature Schema (`backend/ai/dataset_pipeline.py`)
The three tabular models (Random Forest, XGBoost, Logistic Regression) consume an identical 22-dimensional feature vector extracted from YOLO detections and complaint metadata. Target leakage is guarded by `check_feature_leakage()`, which enforces that no post-submission outcomes (such as municipal status or reviewer notes) enter the feature vector:

1. `num_detections`: Total detections count.
2. `primary_class_id`: Integer class ID of highest-confidence detection.
3. `primary_confidence`: Confidence of primary detection (0.0–1.0).
4. `primary_bbox_area`: Normalized area of primary bounding box.
5. `primary_bbox_aspect_ratio`: Width-to-height ratio.
6. `has_pothole`: Boolean (1.0 or 0.0) indicating pothole presence.
7. `has_road_crack`: Boolean indicating crack presence.
8. `has_garbage`: Boolean indicating garbage presence.
9. `has_street_light`: Boolean indicating street light fixture.
10. `has_water_leak`: Boolean indicating water pipe leak.
11. `has_waterlog`: Boolean indicating standing water/drainage.
12. `has_traffic_light`: Boolean indicating traffic light fixture.
13. `category_matches_primary`: Boolean indicating whether citizen choice matched YOLO primary class.
14. `road_damage_score_norm`: Normalized road damage score (0.0–1.0).
15. `corroboration_count_norm`: Duplicate report corroboration count normalized (`min(count / 10.0, 1.0)`).
16. `has_user_description`: Boolean indicating presence of citizen text.
17. `description_length_norm`: Length of citizen description (`min(len / 500.0, 1.0)`).
18. `hour_of_day_norm`: Reporting hour normalized (0.0–1.0).
19. `is_weekend`: Boolean indicating Saturday/Sunday report.
20. `bbox_center_dist_from_image_center`: Euclidean distance of primary box centroid from (0.5, 0.5).
21. `mean_detection_confidence`: Average confidence across all detected bounding boxes.
22. `confidence_spread`: Difference between highest and lowest detection confidence.

### 7.3 Evaluation of the 4-Algorithm Requirement
- **Requirement Fulfilled in Code:** The architecture specifically defines and implements four algorithms (1 Vision + 3 Tabular). They are not merely different endpoints or thresholds of the same model.
- **Operational Reality:** Candidate 1 YOLOv8n is fully trained, operational, and authoritative. The Random Forest, XGBoost, and Logistic Regression engines are fully implemented with cross-validation and training routines, but are programmatically locked behind the **Trainability Gate** (`audit_all_ml_targets(db)` reports `trainable=False` because the database currently contains 0 human-verified review labels). The system gracefully falls back to deterministic rule-based heuristics until municipal officers accumulate >=300 verified review labels through `MlVerificationScreen` or the web dashboard.

---

## 8. COMPLAINT VALIDATION DECISION FLOW

### 8.1 End-to-End Decision Flowchart

```mermaid
flowchart TD
    A["Citizen Captures Photo\n& Selects Category"] --> B["Step 4: OSRM Road Proximity Check\n(router.project-osrm.org)"]
    B -->|Distance > 75m| B_Reject["HTTP 422: Rejected\n'Location not close enough to a road'"]
    B -->|Distance <= 75m| C["Step 6: Perceptual Hashing (pHash)\n& Duplicate Candidate Search"]
    
    C -->|Distance <= 100m, Same Category,\nHash Diff <= 12| Dup{"Duplicate Issue Status?"}
    Dup -->|Active: Submitted / In Progress| D_Active["Increment Corroboration Count\nReturn Existing Complaint\n(duplicate: true)"]
    Dup -->|Resolved Historical Issue| D_Recur["Flag as Recurrence\nAllow Citizen to Continue"]
    
    C -->|No Duplicate Match| E["Execute Candidate 1 YOLOv8n\n(Permissive threshold 0.15)"]
    D_Recur --> E
    
    E --> F{"Is Category 'Other Civic Issue'?"}
    F -->|Yes| F_Other["Bypass YOLO Rejection\nStatus: Pending\nRoute to Municipal Review"]
    
    F -->|No| G{"Detections >= 0.40 Threshold?"}
    
    G -->|Yes: Matches Category| H_Valid["Decision: VALID\nStatus: Submitted\nAuthoritative Severity Calculated\nStore in Supabase / Local Storage\nSave Complaint & Review Audit Record"]
    
    G -->|Yes: None Match Category| Submerged{"Selected Pothole but\nDetected Waterlog?"}
    Submerged -->|Yes: Standing water may conceal pothole| H_Review["Decision: NEEDS_REVIEW\nStatus: Pending\nRoute to Municipal Human Review"]
    Submerged -->|No: Hard Mismatch| H_Mismatch["Decision: CATEGORY_MISMATCH\nHTTP 422: Submission Blocked\nPrompt Citizen to Retake / Re-categorize"]
    
    G -->|No: Detections exist but < 0.40| LowSub{"Matching Subthreshold Detection?"}
    LowSub -->|Yes| H_LowConf["Decision: LOW_CONFIDENCE\nStatus: Pending\nRoute to Municipal Human Review"]
    LowSub -->|No| H_LowMismatch["Decision: LOW_CONFIDENCE\nStatus: Pending\nRoute to Municipal Human Review"]
    
    G -->|No: Zero Detections| H_NoDet["Decision: NO_DETECTION\nStatus: Pending\nRoute to Municipal Human Review"]
```

### 8.2 Detailed Stage Breakdown
1. **Road Proximity Guard:** Handled in `backend/main.py:find_nearest_road()`. Coordinates are queried against OSRM (`/nearest/v1/driving/{lon},{lat}`). If the nearest drivable road is farther than 75 meters, the API immediately aborts with HTTP 422.
2. **Duplicate Detection:** Handled in `backend/main.py:find_duplicate_candidate()`. Checks complaints with matching canonical categories within a 100-meter Haversine radius. Calculates perceptual hash difference (`imagehash.phash(image)`). If the Hamming difference is <= 12:
   - Rejected complaints are strictly ignored.
   - Resolved complaints are flagged as recurring issues.
   - Active complaints trigger corroboration increments without creating redundant database rows.
3. **Computer Vision Validation (`backend/ai/validation_service.py`):**
   - Candidate 1 YOLOv8n evaluates the image bytes.
   - Detections are mapped to application categories via `YOLO_CLASS_ID_TO_APP_CATEGORY`.
   - If `selected_category == "Other Civic Issue"`, the system decodes image bytes to guarantee file validity, skips YOLO rejection, and defers the report to municipal review (`DEFERRED_TO_LANGUAGE_REASONING`).
   - If high-confidence detections match the user selection, the report is accepted (`VALID`), server-side severity is calculated from model confidence and bounding box geometries, and status is set to `Submitted`.
   - If an ambiguous road condition occurs (user selected "Pothole / Road Damage" but only standing water `waterlog` is detected), the system triggers the **Submerged Defect Rule**: it routes the report to human review (`NEEDS_REVIEW`) under status `Pending` instead of falsely rejecting it.
   - If clear visual defects exist but completely contradict the category (e.g., user selected "Street Light" but the image shows a "Pothole"), the report is rejected with HTTP 422 (`CATEGORY_MISMATCH`).
   - If objects are detected below threshold (<0.40) or no objects are detected, the report is accepted under status `Pending` and queued for municipal human audit.

---

## 9. AUTHENTICATION, AUTHORIZATION AND SECURITY

### 9.1 Authentication Mechanisms
- **Citizen Authentication:** Traditional email and password flow with email verification OTP. Passwords are encrypted using Passlib with the `bcrypt` algorithm. Upon registration, an unverified row is created in `users` with a 6-digit numeric OTP expiring in 10 minutes (`otp_expires_at`).
- **Transactional OTP Delivery:** Delivered via Resend HTTPS REST API (`https://api.resend.com/emails`). If `RESEND_API_KEY` is absent, the backend logs a warning and OTP delivery fails closed.
- **Session Tokens:** Stateless JWT bearer tokens signed using `PyJWT` with the `HS256` algorithm and `JWT_SECRET_KEY`. Standard expiration is 10,080 minutes (7 days). Payload contains `sub` (user UUID), `email`, and `role`.
- **Officer Authentication:** Supports dual authentication:
  1. Standard JWT bearer token with role verification.
  2. Firebase Authentication ID token exchange (`POST /auth/officer-login`). The mobile app signs in with Firebase Auth and transmits the Firebase ID token. The backend verifies the token using `firebase_admin.auth.verify_id_token()`, checks if the user exists in `users` with an authorized role (`officer`, `reviewer`, `admin`), and returns an authoritative CivicFix JWT.

### 9.2 Role-Based Access Control (RBAC) Matrix

| User Role | Report Complaints | View Public Complaints | Access Notifications | Update Complaint Status | Assign Officers | Claim / Resolve Reviews | Adjudicate Reviews | Submit Mobile ML Labels | Access Admin Routes |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Guest / Anonymous** | Yes | Yes | No | No | No | No | No | No | No |
| **Citizen (`citizen`)** | Yes | Yes | Yes (Own) | No | No | No | No | No | No |
| **Reviewer (`reviewer`)**| Yes | Yes | Yes | Yes | No | Yes | No | Yes | No |
| **Municipality (`municipality`)**| Yes | Yes | Yes | Yes | Yes | Yes | No | Yes | No |
| **Administrator (`admin`)**| Yes | Yes | Yes | Yes | Yes | Yes | Yes | Yes | Yes |

### 9.3 Security Controls & Audit Findings
- **Initial Admin Promotion:** `backend/main.py:promote_initial_admin()` checks `INITIAL_ADMIN_EMAIL` on startup and elevates that user row to `role="admin"`.
- **Upload File Validation:** Images are inspected using PIL (`Image.open(io.BytesIO(bytes))`). Non-image payloads trigger immediate HTTP 422 errors. MIME types are resolved explicitly via `_infer_image_media_type()` to prevent MIME confusion attacks.
- **Secret Management:** Secrets (`DATABASE_URL`, `JWT_SECRET_KEY`, `RESEND_API_KEY`, `SUPABASE_SERVICE_ROLE_KEY`) are read exclusively from environment variables.
- **CORS Configuration:** `CORSMiddleware` parses `CORS_ORIGINS`. In development, defaults allow `http://localhost:5173`. In production, strict origin checks are enforced.
- **Rate Limiting:** **Security Gap:** There is currently no Redis-backed or in-memory rate limiting middleware (such as `slowapi`) active on login, registration, or OTP endpoints. Brute-force protection on the 6-digit OTP relies entirely on OTP expiration.

---

## 10. INTEGRATIONS AND EXTERNAL SERVICES

### 10.1 External Service Dependency Summary

| External Service | Integration Role | Code Location | Required Configuration Keys | Operational Fallback Behavior | External AI Dependency? |
| :--- | :--- | :--- | :--- | :--- | :---: |
| **Supabase PostgreSQL** | Primary relational database | `backend/main.py`<br>`backend/alembic/` | `DATABASE_URL` | Fails closed on boot if unreachable | **NO** |
| **Supabase Storage** | Persistent cloud image bucket (`complaint-images`) | `backend/main.py:store_complaint_image()` | `SUPABASE_URL`<br>`SUPABASE_SERVICE_ROLE_KEY`<br>`SUPABASE_STORAGE_BUCKET` | In development: Falls back to local disk (`backend/data/complaint_images`). In production: Fails closed. | **NO** |
| **Resend** | Transactional email delivery for OTP verification | `backend/main.py:send_resend_email()` | `RESEND_API_KEY`<br>`RESEND_FROM_EMAIL` | Throws `RuntimeError` if key missing | **NO** |
| **Firebase Auth** | Mobile officer authentication | `backend/main.py:officer_login()` | `FIREBASE_CREDENTIALS_PATH` | Rejects officer login if credentials missing | **NO** |
| **Firebase Cloud Messaging (FCM)** | Mobile push notification delivery | `backend/main.py:send_push_notification()` | `FIREBASE_CREDENTIALS_PATH` | Silently skips push if credentials or token missing | **NO** |
| **OSRM (Project OSRM)** | Road distance validation & nearby road search | `backend/main.py:osrm_nearest_waypoints()` | Public HTTPS endpoint (`https://router.project-osrm.org`) | Throws HTTP 503 if OSRM times out (5.0s limit) | **NO** |
| **External AI APIs (OpenAI, Gemini, Claude, Groq)** | None | None | None | **Zero External AI Dependencies.** The validation pipeline is strictly local/edge. | **NO** |

---

## 11. TESTING AND QUALITY

### 11.1 Test Suite Inventory
- **Backend Test Suite:** 26 test files residing in `backend/` containing **352 individual unit and integration test methods**.
- **Flutter Test Suite:** 30 test files residing in `civicfix_app/test/` containing **270 widget and unit test definitions**.
- **Municipality Dashboard Test Suite:** 1 test file (`municipality_dashboard/test/review_console.test.js`) executed via Node.js.

### 11.2 Key Backend Test Suites
- `test_candidate1_adapter.py`: Verifies singleton lifecycle, parameter count (3,012,213), class names, and MD5 hash invariant (`b45bcab46ef610a951d0fa1734cf90df`).
- `test_category_validation.py`: Verifies category mapping, permissive pre-filtering, and decision state transitions.
- `test_ml_4algorithms.py`: Validates MD5 invariants, dataset audit trainability gates, 22-feature anti-leakage checks, Random Forest, XGBoost, and Logistic Regression pipelines, and multi-model orchestration.
- `test_duplicate_detection.py` & `test_phase2_safe_duplicate_detection.py`: Verifies pHash calculations, Haversine distance bounds (100m), corroboration logic, and exclusion of rejected complaints.
- `test_image_persistence_pipeline.py`: Tests Supabase Storage uploads, local disk fallback, and MIME type resolution.
- `test_local_qwen.py`: Validates language provider abstraction, mock reasoning, schema sanitization, and graceful failure handling when Qwen is unavailable.

### 11.3 Testing Quality & Operational Limitations
- **Historical vs. Current Counts:** Previous project documentation cited "197 passing tests." The current repository defines **352 backend test methods** and **270 Flutter test assertions**.
- **Database Dependency during Testing:** Many backend tests instantiate `TestClient(app)` and execute queries using `cls.db = SessionLocal()`. Running the backend test suite without a mock database engine attempts to connect directly to the PostgreSQL database configured in `backend/.env`.

---

## 12. DEPLOYMENT AND ENVIRONMENT

### 12.1 Backend Deployment Configuration (Render)
- **Deployment Descriptor (`backend/render.yaml`):** Configures service `civicfix-backend` as an automated Docker deployment (`autoDeploy: true`) with health check path `/health`.
- **Docker Container (`backend/Dockerfile`):**
  - Base Image: `python:3.11-slim`
  - Memory & CPU Optimization Flags:
    `ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 MALLOC_ARENA_MAX=2 OMP_NUM_THREADS=1 YOLO_CONFIG_DIR=/app/.config/Ultralytics YOLO_OFFLINE=true`
  - PyTorch CPU Installation: Installs wheels explicitly from `https://download.pytorch.org/whl/cpu` to avoid bundling several gigabytes of unused CUDA binaries.
  - Startup Sequence: Runs `alembic upgrade head`, echoes confirmation, and launches Uvicorn on `${PORT:-8000}`.
- **Render Resource Constraint:** Render free-tier instances provide 512 MB of RAM. The CPU PyTorch runtime and YOLOv8n weights occupy ~280 MB of RAM, leaving ~230 MB for application workers. Attempting to load the 1.5B parameter Qwen model requires >=3.5 GB of memory, causing instant container OOM (Out-Of-Memory) termination.

### 12.2 Environment Variables Reference

| Variable Name | Required / Optional | Purpose | Production Default / Example |
| :--- | :---: | :--- | :--- |
| `APP_ENV` | Required | Application environment mode | `production` (or `development`) |
| `LOG_LEVEL` | Optional | Python logging verbosity | `INFO` |
| `DATABASE_URL` | Required | Supabase PostgreSQL connection string | `postgresql://postgres:***@db.***.supabase.co:5432/postgres` |
| `DB_POOL_SIZE` | Optional | SQLAlchemy connection pool size | `5` |
| `DB_MAX_OVERFLOW` | Optional | Connection pool max overflow | `5` |
| `CORS_ORIGINS` | Required | Permitted browser origins | `https://your-dashboard.onrender.com` |
| `JWT_SECRET_KEY` | Required | 256-bit secret for signing JWTs | High-entropy random hex string |
| `RESEND_API_KEY` | Required | Resend API key for OTP email delivery | `re_***` |
| `RESEND_FROM_EMAIL` | Optional | Verified sender email address | `CivicFix AI <onboarding@resend.dev>` |
| `INITIAL_ADMIN_EMAIL` | Optional | Email address auto-promoted to admin | `admin@civicfix.org` |
| `OFFICER_SEED_PASSWORD`| Optional | Password for account generation CLI | Strong password string |
| `SUPABASE_URL` | Required in Prod | Supabase project API URL | `https://***.supabase.co` |
| `SUPABASE_SERVICE_ROLE_KEY`| Required in Prod | Service role key for storage upload | Long JWT string |
| `SUPABASE_STORAGE_BUCKET`| Required in Prod | Storage bucket name for photos | `complaint-images` |
| `FIREBASE_CREDENTIALS_PATH`| Optional | Path to service account JSON | `./firebase-service-account.json` |
| `CANDIDATE1_MODEL_PATH` | Optional | Path to Candidate 1 weights | Defaults to `civicfix_phase6_yolov8n_candidate1_best.pt` |
| `CIVICFIX_VALIDATION_CONFIDENCE_THRESHOLD`| Optional | YOLO category match cutoff | `0.40` |
| `CIVICFIX_LOCAL_QWEN_PATH` | Optional | Local path / HF hub ID for Qwen | `Qwen/Qwen2.5-1.5B-Instruct` |
| `SEED_DEMO_DATA` | Optional | Flag to seed mock complaints | `false` |

---

## 13. KNOWN BUGS, LIMITATIONS AND BLOCKERS

| ID | Severity | Issue & Evidence | Affected Files | Root Cause | Recommended Next Action |
| :---: | :---: | :--- | :--- | :--- | :--- |
| **BLK-01** | `CRITICAL` | **Qwen2.5-1.5B Reasoning Blocked in Production**<br>Diagnostic probes confirm `is_available=False`. Render free-tier RAM (512MB) prevents loading 1.5B LLM; dependencies (`transformers`, `accelerate`) missing from `requirements.txt`. | `backend/ai/language_provider.py`<br>`backend/requirements.txt`<br>`backend/Dockerfile` | Render container memory limit and omitted PyPI packages. | Maintain the current deterministic fallback routing ambiguous reports to municipal human review. If multimodal reasoning is mandatory, deploy Qwen on an external GPU microservice (e.g. RunPod / vLLM) or upgrade instance tier. |
| **BLK-02** | `HIGH` | **Tabular ML Models Cold-Start Gate**<br>`audit_all_ml_targets()` reports `trainable=False` (0 verified samples). Random Forest, XGBoost, and Logistic Regression run in heuristic fallback mode. | `backend/ai/dataset_pipeline.py`<br>`backend/ai/rf_engine.py`<br>`backend/ai/xgboost_engine.py` | Training gate enforces >=300 human-verified database labels before training is allowed. | Use `civicfix_app`'s `MlVerificationScreen` or the web dashboard to label at least 300 complaints from seed/historical data. |
| **BUG-01** | `MEDIUM` | **Mobile Auth Token Held in Transient RAM**<br>`ApiService._activeToken` is lost upon app process death, requiring users to log in on every restart. | `civicfix_app/lib/api_service.dart` | Omission of persistent secure storage library. | Integrate `flutter_secure_storage` to persist JWT tokens across app restarts. |
| **BUG-02** | `MEDIUM` | **Missing Hard Foreign Key Schema Constraints**<br>`reporter_user_id` and `complaint_id` are defined as plain string columns without SQLAlchemy `ForeignKey(...)`. | `backend/main.py` | Database schema designed without hard foreign key cascading. | Add an Alembic migration introducing explicit foreign key constraints with `ON DELETE SET NULL`. |
| **LMT-01** | `LOW` | **Smart Route Feature Unimplemented**<br>Appears as a button with "Soon" badge on the citizen home dashboard. | `civicfix_app/lib/main.dart:4219` | Routing engine and defect-avoidance pathfinding logic have not been developed. | Build a graph-based routing service utilizing OSRM `/route` with cost penalties weighted by nearby pothole/road damage complaints. |

---

## 14. FEATURE COMPLETION MATRIX

| Feature Area | Sub-Feature / Capability | Status | Implementation Evidence |
| :--- | :--- | :---: | :--- |
| **Authentication** | Citizen Registration & Email OTP | `VERIFIED` | `backend/main.py:1592`, Resend API integration |
| | Citizen Password Login & JWT | `VERIFIED` | `backend/main.py:1679`, Bcrypt verification |
| | Password Reset via Secure OTP | `VERIFIED` | `backend/main.py:1769–1844`, Alembic revision `0002` |
| | Firebase Officer Authentication | `VERIFIED` | `backend/main.py:1709`, `civicfix_app/lib/officer_portal_screens.dart` |
| **Complaint Intake** | 8-Step Flutter Reporting Wizard | `VERIFIED` | `civicfix_app/lib/report_flow.dart` |
| | Photo Selection & Camera Capture | `VERIFIED` | `image_picker` integration in `_PhotoStepScreen` |
| | GPS Location & Reverse Geocoding | `VERIFIED` | `geolocator` and `geocoding` in `_LocationStepScreen` |
| | OSRM Road Distance Validation (75m)| `VERIFIED` | `backend/main.py:2173`, `GET /validate-road-location` |
| | Perceptual Hash Duplicate Detection | `VERIFIED` | `backend/main.py:528`, `POST /complaints/check-duplicate` |
| | Corroboration Count Incrementing | `VERIFIED` | `backend/main.py:2370`, increments `corroboration_count` |
| | Image Storage (Supabase & Local) | `VERIFIED` | `backend/main.py:1113`, `store_complaint_image()` |
| **AI / ML Pipeline** | Candidate 1 YOLOv8n Visual Validation | `VERIFIED` | `backend/ai/validation_service.py`, 7 classes, MD5 checked |
| | Submerged Defect Ambiguity Rule | `VERIFIED` | Waterlog + Pothole routes to `NEEDS_REVIEW` |
| | Four Distinct ML Algorithms (Architecture)| `VERIFIED` | `backend/ai/multi_model_orchestrator.py` |
| | Random Forest Severity Scoring | `PARTIAL` | Code complete; gated at 300 samples (`TRAINING_GATED`) |
| | XGBoost Municipal Priority Scoring | `PARTIAL` | Code complete; gated at 300 samples (`TRAINING_GATED`) |
| | Logistic Regression Review Probability | `PARTIAL` | Code complete; gated at 100 samples (`TRAINING_GATED`) |
| | Local Qwen2.5-1.5B Reasoning | `BLOCKED` | Code complete in `language_provider.py`; blocked by RAM |
| **Complaint Tracking** | 3-Phase Lifecycle Tracking | `VERIFIED` | `civicfix_app/lib/report_flow.dart:TimelineScreen` |
| | In-App Notifications | `VERIFIED` | `NotificationDB`, `main.py:2839` |
| | FCM Push Notifications | `VERIFIED` | `main.py:1080`, `civicfix_app/lib/main.dart` |
| **In-App Operations** | In-App Mobile ML Labeling | `VERIFIED` | `civicfix_app/lib/ml_verification_screen.dart`, `POST /reviews/mobile-label` |
| | Mobile Officer Portal & Dashboard | `VERIFIED` | `civicfix_app/lib/officer_portal_screens.dart` |
| | Mobile GIS Command Center Map | `VERIFIED` | `civicfix_app/lib/widgets/gis_command_center_map_screen.dart` |
| | Benchmark Test Case Review | `VERIFIED` | `civicfix_app/lib/benchmark_review_screen.dart`, `/benchmark-review` |
| **Routing** | Smart Route Defect-Avoidance Routing | `PLANNED` | Inactive button on Home Dashboard (`comingSoon: true`) |
| **Municipal Web** | Aggregate Defect Statistics & Charts | `VERIFIED` | `municipality_dashboard/src/App.jsx` |
| | Review Ticket Queue & Resolution | `VERIFIED` | `municipality_dashboard/src/components/ReviewQueue.jsx` |
| | Dataset Readiness Bar (0/300) | `VERIFIED` | `municipality_dashboard/src/components/DatasetReadiness.jsx` |

---

## 15. DEVELOPMENT HISTORY AND ARCHITECTURAL DECISIONS

1. **Monolithic Backend Pattern:** Rather than splitting models, schemas, and routes across dozens of disjointed packages, the core database engine, ORM models, session pool, and complaint lifecycle endpoints were consolidated into `backend/main.py`. Modular routers (`backend/routers/review_router.py`, `backend/routers/benchmark_review_router.py`) were introduced specifically for review workflows and ML evaluations.
2. **Elimination of External AI APIs:** The platform architecture deliberately eliminated external closed-source AI APIs (such as OpenAI GPT-4 Vision, Google Gemini, or Claude). Visual validation was anchored strictly on edge-capable, fine-tuned YOLO checkpoints.
3. **Candidate 1 YOLOv8n Invariant:** In Phase 6B, Candidate 1 (`civicfix_phase6_yolov8n_candidate1_best.pt`) was selected as the authoritative production model across 7 civic classes, achieving mAP50 of 0.5613. Its MD5 checksum (`b45bcab46ef610a951d0fa1734cf90df`) was codified into regression test invariants to guarantee weight integrity.
4. **Resolution of DuplicateTable Migrations:** The `DuplicateTable` crash was eliminated by replacing implicit `create_all()` calls on worker startup with explicit, idempotent Alembic migrations that check table and column existence before executing DDL statements.
5. **Trainability Gate for Tabular Models:** To prevent training tabular models on noisy, sparse, or unverified citizen reports, an automated Trainability Gate was introduced in `backend/ai/dataset_pipeline.py`. It requires human reviewers to confirm ground-truth labels for at least 300 complaints before Random Forest or XGBoost models can be fitted.

---

## 16. RECOMMENDED DEVELOPMENT ROADMAP

### Phase 1: Immediate Blockers & Auth Hardening (Priority 1)
- **Task 1.1: Mobile Token Persistence:** Replace in-memory token storage in `civicfix_app/lib/api_service.dart` with `flutter_secure_storage`.
- **Task 1.2: Rate Limiting Middleware:** Add `slowapi` or an in-memory token-bucket limiter to `backend/main.py` covering `/auth/verify-otp`, `/auth/login`, and `/auth/register`.
- **Task 1.3: Foreign Key Database Constraints:** Generate an Alembic migration (`0005_enforce_foreign_keys.py`) to add explicit SQL foreign key constraints to `complaints` and `notifications`.

### Phase 2: Data Accumulation & Tabular ML Activation (Priority 2)
- **Task 2.1: Accumulate Ground-Truth Labels:** Utilize `MlVerificationScreen` in the mobile app and `ReviewQueue` in the web dashboard to label >=300 historical complaints.
- **Task 2.2: Execute Tabular Training:** Run `backend/ai/dataset_pipeline.py` and `backend/ai/rf_engine.py` / `xgboost_engine.py` to fit and serialize the Random Forest and XGBoost model artifacts.
- **Task 2.3: Promote Multi-Model Pipeline:** Switch `MultiModelOrchestrator` from heuristic fallback mode to active model inference mode.

### Phase 3: Language Reasoning Architecture (Priority 3)
- **Task 3.1: Resolve Qwen Hosting:** Either deploy Qwen2.5-1.5B on an external container with GPU acceleration (e.g. RunPod / HuggingFace Inference Endpoints) or configure a quantized GGUF model via `llama-cpp-python` if CPU RAM allows.
- **Task 3.2: Activate Unified Validator:** Enable canary routing in `backend/ai/rollout_manager.py` to route "Other Civic Issue" complaints through the multimodal reasoner.

### Phase 4: Smart Route Engine (Priority 4)
- **Task 4.1: Routing Service:** Develop a routing service in `backend/` that queries OSRM's `/route/v1/driving` API between origin and destination coordinates.
- **Task 4.2: Defect Cost Penalty:** Overlay active complaints from `complaints` (where status in `Submitted`, `In Progress`) as circular spatial avoidance zones, returning alternative paths that avoid severe road damage.
- **Task 4.3: Flutter UI Integration:** Wire the `Smart Route` quick-action button in `civicfix_app/lib/main.dart` to an interactive map route planner.

---

## 17. BEST NEXT TASK

### The Single Most Valuable Next Development Task:
**Implement Persistent Secure Authentication Token Storage in the Flutter Application (`civicfix_app`).**

### Why This Must Be Prioritized:
Currently, when a citizen or municipal officer logs into the Flutter app, `ApiService` stores the resulting JWT in a static string variable (`_activeToken`). If the Android OS reclaims the app process in the background or the user restarts the app, the token is destroyed, forcing the user to log in again. Furthermore, background push notification handlers (`firebaseMessagingBackgroundHandler`) cannot fetch user-specific data because no persisted credentials exist.

### Prerequisites & Inspection Checklist Before Coding:
1. Inspect `civicfix_app/pubspec.yaml` to verify whether `flutter_secure_storage` or `shared_preferences` is currently included (neither is currently present in dependencies).
2. Add `flutter_secure_storage: ^9.2.2` to `civicfix_app/pubspec.yaml`.
3. In `civicfix_app/lib/api_service.dart`, update `setAuthToken()`, `logout()`, and create an initialization method `initAuth()` that reads the encrypted token from device storage on splash launch.
4. Verify that `SplashScreen` in `civicfix_app/lib/main.dart` calls `await ApiService.initAuth()` before determining whether to navigate to `HomeScreen` or `LoginScreen`.

---

## 18. CHATGPT HANDOVER SUMMARY

```text
================================================================================
CIVICFIX AI — NEW CHATGPT CONVERSATION HANDOVER BRIEFING
================================================================================

1. PROJECT ESSENCE & TECH STACK:
   - CivicFix AI: An automated civic defect reporting and municipal lifecycle system.
   - Mobile: Flutter (Dart 3.12.2+), flutter_map, geolocator, image_picker, Firebase.
   - Backend: Python 3.11 / FastAPI monolith (backend/main.py: 3,384 lines) with modular routers.
   - Database: PostgreSQL on Supabase via SQLAlchemy 2.0 ORM & Alembic (4 revisions).
   - Vision AI: Ultralytics YOLOv8n Candidate 1 (7 classes, MD5: b45bcab46ef610a951d0fa1734cf90df).
   - Tabular AI: Random Forest (Severity), XGBoost (Priority), Logistic Regression (Review Prob).
   - Deployment: Docker container on Render web service (CPU PyTorch).

2. KEY SOURCE FILE PATHS:
   - backend/main.py: Monolithic engine, ORM models (6 tables), complaint submission & auth.
   - backend/ai/validation_service.py: Authoritative YOLO visual validation (validate_civic_image).
   - backend/ai/candidate1_adapter.py: Thread-safe singleton loading Candidate 1 weights.
   - backend/ai/multi_model_orchestrator.py: Coordinates the 4 supervised ML algorithms.
   - backend/ai/dataset_pipeline.py: 22 engineered features, leakage checks, trainability gates.
   - backend/routers/review_router.py: Municipal reviewer queue & mobile labeling API.
   - civicfix_app/lib/main.dart: Flutter entry, Splash, Login, Citizen Dashboard (6,700+ lines).
   - civicfix_app/lib/report_flow.dart: 8-step reporting wizard & complaint tracking timeline.
   - civicfix_app/lib/ml_verification_screen.dart: In-app ground-truth labeling UI.
   - civicfix_app/lib/officer_portal_screens.dart: Officer portal, dashboard, GIS map.
   - civicfix_app/lib/api_service.dart: Central HTTP/Multipart network layer (2,270+ lines).

3. CURRENT SYSTEM STATUS:
   - Citizen Reporting & Lifecycle: VERIFIED and operational.
   - OSRM Road Distance Check: VERIFIED (blocks complaints >75m from road).
   - Perceptual Hash Deduplication: VERIFIED (pHash diff <=12, within 100m, corroborates).
   - YOLO Visual Validation: VERIFIED (authoritative; submerged defect rule active).
   - Tabular Models (RF, XGB, LR): IMPLEMENTED but TRAINING_GATED (0/300 verified labels in DB).
   - Local Reasoning (Qwen2.5-1.5B): BLOCKED in production due to Render 512MB RAM ceiling.
   - Smart Route: PLANNED (inactive UI button with 'Soon' badge on Citizen Home).

4. CRITICAL INVARIANTS & CONSTRAINTS:
   - NEVER call external closed-source AI APIs (OpenAI, Gemini, Claude). All AI must be local/edge.
   - Candidate 1 weights MD5 MUST strictly remain: b45bcab46ef610a951d0fa1734cf90df.
   - Never run Base.metadata.create_all() at runtime; schema migrations must use Alembic.
   - Tabular models must NEVER override visual category decisions made by YOLO.

5. IMMEDIATE NEXT TASK:
   - Implement persistent JWT token storage in Flutter using flutter_secure_storage.
================================================================================
```
