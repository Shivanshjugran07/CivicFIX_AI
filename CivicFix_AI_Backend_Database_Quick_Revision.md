# CIVICFIX AI — BACKEND & DATABASE QUICK REVISION SHEET

**Purpose:** 10-Minute Rapid Revision for College Viva & Faculty Presentation  
**Project:** CivicFix AI  
**Student:** BCA AI & Data Science  
**Technology Stack:** Flutter (Dart) + Python (FastAPI) + PostgreSQL (Supabase) + SQLAlchemy ORM + YOLOv8n (AI)  

---

## 1. THE 15 MOST IMPORTANT FILE PATHS TO MEMORIZE

| # | Exact File Path | What It Does (Core Responsibility) | One Sentence to Tell Faculty |
| :--- | :--- | :--- | :--- |
| **1** | `backend/main.py` | Central backend monolith (3,384 lines). Holds engine, ORM models, session setup, auth, and complaint routes. | *"Ma'am, yeh humara main backend file hai jisme FastAPI app, PostgreSQL connection, saare 6 ORM tables, aur core REST endpoints ek saath defined hain."* |
| **2** | `backend/alembic/env.py` | Connects Alembic migration tool to SQLAlchemy `Base.metadata`. | *"Yeh file Alembic ko batati hai ki humare models mein kya changes hue hain taaki database schema safely migrate ho sake."* |
| **3** | `backend/alembic/versions/0001_initial_schema.py` | Baseline migration script for initial database tables. | *"Yeh initial migration script hai jisne database mein complaints, users, notifications, departments, aur officers ke tables create kiye the."* |
| **4** | `backend/alembic/versions/0003_complaint_ai_reviews.py` | Migration that created the `complaint_ai_reviews` table. | *"Is migration ne AI review table banaya jisme YOLO model ke audit records aur municipal reviewer ke decisions save hote hain."* |
| **5** | `backend/ai/validation_service.py` | Visual validation logic (`validate_civic_image`) using YOLOv8n. | *"Yeh service citizen ki photo aur selected category ko check karti hai; agar photo mein pothole ki jagah selfie ya garbage ho toh request reject kar deti hai."* |
| **6** | `backend/ai/candidate1_adapter.py` | Thread-safe singleton that loads YOLOv8n weights into memory. | *"Yeh singleton class model weights ko server start hote hi RAM mein pre-warm karti hai taaki har prediction fast ho."* |
| **7** | `backend/ai/review_service.py` | Review ticket creation and human resolution logic. | *"Jab AI model kisi photo par doubtful hota hai, yeh service review table mein ticket generate karti hai jo dashboard par dikhta hai."* |
| **8** | `backend/routers/review_router.py` | FastAPI router for municipal reviewer endpoints (`/reviews`). | *"Yeh modular router hai jisme officers review queue dekh sakte hain, tickets claim kar sakte hain, aur category resolve kar sakte hain."* |
| **9** | `backend/requirements.txt` | Pinned list of all Python dependencies. | *"Isme humare backend ke exact libraries (FastAPI, SQLAlchemy, psycopg2, ultralytics) specify hain."* |
| **10**| `backend/alembic.ini` | Configuration file for Alembic database migration environment. | *"Yeh file migration settings aur script location configure karti hai."* |
| **11**| `civicfix_app/lib/api_service.dart` | Flutter HTTP communication client (2,271 lines). | *"Yeh mobile app ka network layer hai jo multipart photos stream karta hai aur JWT token ke saath backend ko call karta hai."* |
| **12**| `civicfix_app/lib/main.dart` | Flutter client entry point. | *"Yeh mobile application ka main entry point hai jahan se app initialize hoti hai."* |
| **13**| `backend/data/complaint_images/` | Local development storage folder for uploaded photos. | *"Jab Supabase cloud storage use na ho raha ho, tab local development mein photos is folder mein save hoti hain."* |
| **14**| `backend/models/civicfix_phase6_yolov8n_candidate1_best.pt` | Fine-tuned YOLOv8n PyTorch model weights. | *"Yeh humara trained YOLO model artifact hai jo road defects detect karne ke liye use hota hai."* |
| **15**| `backend/.env` | Environment variables (Database URL, JWT Secret, API keys). | *"Is file mein confidential credentials jaise Supabase connection string aur JWT secret securely rakhe jaate hain."* |

---

## 2. BACKEND VS DATABASE — KEY DIFFERENCES

| Aspect | Backend (Python / FastAPI) | Database (PostgreSQL / Supabase) |
| :--- | :--- | :--- |
| **Where it lives** | Runs in server RAM (Memory) as a Python process. | Stores data permanently on Server Hard Disk / SSD. |
| **Main Role** | Logic & Processing (validates input, runs AI, checks rules). | Storage & Retrieval (holds tables, indexes, and records). |
| **Primary Tool** | FastAPI, Python 3.11, PyTorch/YOLO. | PostgreSQL 15+, Supabase Cloud. |
| **Bridge Between Them** | **SQLAlchemy ORM** (`SessionLocal`, `get_db()`, `ComplaintDB`). | Receives raw SQL commands (`SELECT`, `INSERT`, `UPDATE`). |
| **If it restarts** | Active variables reset, but code reboots instantly. | Data is safe and persistent; nothing is lost. |

---

## 3. THE ACTUAL COMPLAINT SUBMISSION FLOW

**Endpoint:** `POST /complaints/check-and-create` (in `backend/main.py` lines 2317–2645)

```text
1. Road Check (OSRM API):
   -> Checks if user's GPS is within 75 meters of a mapped road.
   -> If distance > 75m: Returns HTTP 422 ("Not close enough to a road").

2. Image Hash & Duplicate Check:
   -> Computes perceptual hash (pHash) using imagehash library.
   -> Queries DB within 100 meters with matching category.
   -> If hash difference <= 12: Existing complaint found! Increments corroboration_count, returns duplicate.

3. YOLOv8n AI Validation:
   -> Calls validate_civic_image() in backend/ai/validation_service.py.
   -> If CATEGORY_MISMATCH: Returns HTTP 422 ("Visual verification failed").
   -> If AMBIGUOUS / LOW_CONFIDENCE: Status set to "Pending", routes to human review.
   -> If VALID: Sets authoritative severity (Low/Medium/High) and road_damage_score.

4. Image Upload:
   -> store_complaint_image() uploads photo bytes to Supabase Storage bucket 'complaint-images'.
   -> Returns storage path string (e.g. "complaints/2026/10/23/uuid-photo.jpg").

5. Database Insert (The Exact Code):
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
   db.add(new_complaint)
   create_review_candidate(db, complaint_id=new_complaint.id, ...)
   db.commit()
   db.refresh(new_complaint)
```

---

## 4. DATABASE TABLES QUICK REFERENCE

| Table Name | Primary Key | Key Columns | Purpose in CivicFix AI |
| :--- | :--- | :--- | :--- |
| **`complaints`** | `id` (e.g. `CFX-2026-AB12`) | `category`, `status`, `latitude`, `longitude`, `image_storage_path`, `corroboration_count` | Stores every reported civic defect ticket and lifecycle status. |
| **`users`** | `id` (UUID string) | `email`, `hashed_password`, `role`, `is_verified`, `otp_code`, `fcm_token` | Stores citizen and municipal officer accounts with auth state. |
| **`notifications`** | `id` (UUID string) | `user_id`, `complaint_id`, `message`, `is_read`, `created_at` | In-app alerts sent to citizens when complaint status changes. |
| **`departments`** | `id` (UUID string) | `name` (Unique) | Municipal departments (Roads, Sanitation, Electricity, etc.). |
| **`officers`** | `id` (UUID string) | `name`, `phone`, `department_id` | Field officers assigned to resolve specific complaints. |
| **`complaint_ai_reviews`** | `id` (UUID string) | `complaint_id`, `status`, `reason`, `ai_category`, `final_category`, `ai_confidence` | Audit trail of YOLO predictions and human reviewer resolutions. |

---

## 5. AUTHENTICATION QUICK SUMMARY

- **Citizens:** 
  1. Register with email + password (hashed using bcrypt).
  2. 6-digit OTP sent via Resend API to user's real email.
  3. Verify OTP -> Server issues **7-day JWT token** (`HS256` signed).
  4. Subsequent requests pass `Authorization: Bearer <token>` in header.
- **Municipal Officers:**
  1. Login via Firebase Auth on mobile/web dashboard.
  2. Frontend sends Firebase ID token to `POST /auth/officer-login`.
  3. Server validates signature with Firebase Admin SDK -> issues CivicFix JWT.
- **Role-Based Guards:** `require_municipality_user` checks `user.role in {"admin", "municipality", "reviewer"}` for status update and assignment endpoints.

---

## 6. ONE-MINUTE EXPLANATION FOR FACULTY

### In English:
> *"Good morning Ma'am. CivicFix AI uses a high-performance **Python FastAPI** backend connected to a managed **PostgreSQL** database on **Supabase** using **SQLAlchemy 2.0 ORM** and **Alembic** migrations.*
> 
> *When a citizen submits a complaint from the Flutter app, the backend runs a 5-step pipeline: it validates road proximity via OSRM (<=75m), catches visual duplicates using perceptual hashing (pHash), validates the issue category using our fine-tuned **YOLOv8n** model, uploads the photo to Supabase Cloud Storage, and atomically commits the complaint record to PostgreSQL.*
> 
> *Authentication is handled via bcrypt passwords, email OTP via Resend, and 7-day signed JWT tokens. When officers update a status, citizens receive automated push notifications via Firebase Cloud Messaging."*

### In Hinglish:
> *"Ma'am, humara backend **Python FastAPI** mein bana hai aur database **PostgreSQL** hai jo **Supabase** par hosted hai. Dono ke beech connection **SQLAlchemy ORM** ke through hota hai.*
> 
> *Jab user Flutter app se complaint submit karta hai, toh backend pehle check karta hai ki location road ke paas hai ya nahi. Fir **imagehash** se duplicate check hota hai, aur humara fine-tuned **YOLOv8n** model photo ko scan karke verify karta hai ki selected category sahi hai ya spam.*
> 
> *Verification ke baad photo Supabase Storage mein upload hoti hai aur complaint ka data PostgreSQL database mein save ho jaata hai. Officers jab status update karte hain, toh citizen ko turant push notification milta hai."*

---

## 7. THE 15 MOST LIKELY VIVA QUESTIONS WITH SHORT ANSWERS

#### Q1: Backend aur Database mein kya difference hai?
**Ans:** Backend application ka brain hai jo logic execute karta hai aur calculations karta hai (FastAPI in RAM). Database persistent storage hai jo data ko hard disk par tables ke form mein permanently save karta hai (PostgreSQL).

#### Q2: FastAPI kyun choose kiya?
**Ans:** FastAPI asynchronous (`async/await`) aur high-performance hai. Iska PyTorch aur Python ML libraries ke saath native support hai, jisse YOLO AI model sub-second mein image validate kar deta hai.

#### Q3: PostgreSQL kyun use kiya?
**Ans:** CivicFix AI ka data relational hai (Users, Complaints, Departments). PostgreSQL enterprise-grade ACID compliance, robust indexing, aur spatial stability deta hai.

#### Q4: SQLAlchemy kya hota hai?
**Ans:** SQLAlchemy ek **ORM (Object Relational Mapper)** hai. Yeh SQL queries likhne ke bajaye Python classes (`ComplaintDB`) ke zariye database se interact karne ki suvidha deta hai aur SQL injection se bachata hai.

#### Q5: `get_db()` dependency injection kya karta hai?
**Ans:** Har incoming request ke liye ek naya database session create karta hai (`yield db`), aur request khatam hote hi session ko close kar deta hai (`db.close()`), preventing connection leaks.

#### Q6: Alembic kya hai aur kyun zaroori hai?
**Ans:** Alembic database migration tool hai. Live database ka data khoe bina schema changes (jaise naye columns ya tables add karna) ko version control karne ke liye use hota hai.

#### Q7: Primary Key kya hai? Humare tables mein kya hai?
**Ans:** Har table row ko uniquely identify karne wala column. `complaints` table mein `id` (e.g. `CFX-2026-XXXX`) aur `users` table mein `id` (UUID) primary keys hain.

#### Q8: Foreign Key humare models mein explicit kyun nahi hai?
**Ans:** Humare SQLAlchemy models mein relational integrity application business logic ke level par handle hoti hai, na ki database-level `ForeignKey()` constraints se.

#### Q9: Duplicate complaints kaise detect hoti hain?
**Ans:** Do cheezon se: 1) GPS coordinates (100m radius ke andar) aur 2) Image ka perceptual hash (`imagehash.phash`). Agar visual hash difference <= 12 ho, toh system duplicate mark kar deta hai.

#### Q10: YOLO model ka kya role hai?
**Ans:** YOLOv8n uploaded photo ko inspect karta hai. Agar citizen ne "Pothole" select kiya hai par photo garden ya bike ki hai, toh model mismatch detect karke HTTP 422 error dekar reject kar deta hai.

#### Q11: Images database ke andar kyun nahi save hoti?
**Ans:** Images large binary files hoti hain. Agar database mein store karenge toh database slow aur bloated ho jayega. Isliye images **Supabase Storage bucket** mein save hoti hain aur database mein sirf unka path store hota hai.

#### Q12: Database query fail ho jaye toh kya hota hai?
**Ans:** Code `try...except` mein wrapped hai. Failure par turant `db.rollback()` call hota hai taaki half-saved data na bache, aur user ko clean HTTP 500 error return hota hai.

#### Q13: Authentication kaise secure kiya gaya hai?
**Ans:** Passwords bcrypt algorithm se hash hote hain, email par 6-digit OTP Resend API se bhejte hain, aur login par HS256 algorithm se signed 7-day JWT access token issue hota hai.

#### Q14: Flutter backend se kaise baat karta hai?
**Ans:** `api_service.dart` ke zariye standard HTTPS REST calls bhejta hai. Binary photos ke liye `http.MultipartRequest` use karta hai aur har request ke header mein `Authorization: Bearer <JWT>` bhejta hai.

#### Q15: Complaint status kaun update kar sakta hai?
**Ans:** Sirf authorized municipal staff ya admins. Endpoint par `require_municipality_user` guard laga hai jo citizen tokens ko HTTP 403 Forbidden ke saath block kar deta hai.

---

## 8. API ENDPOINT CHEAT SHEET

| Method | Endpoint Path | Function | Auth Required | Purpose |
| :--- | :--- | :--- | :--- | :--- |
| **GET** | `/health` | `health()` | None | DB ping & server health check |
| **POST** | `/auth/register` | `register()` | None | Register citizen & trigger OTP email |
| **POST** | `/auth/verify-otp` | `verify_otp()` | None | Verify OTP & issue 7-day JWT token |
| **POST** | `/auth/login` | `login()` | None | Citizen login & send 2FA OTP |
| **POST** | `/auth/officer-login`| `officer_login()` | Firebase Token | Municipal officer Firebase authentication |
| **GET** | `/complaints` | `get_complaints()` | None | Fetch all complaints (supports filter) |
| **GET** | `/complaints/{id}` | `get_complaint()` | None | Fetch single complaint details |
| **POST** | `/complaints/check-and-create` | `check_and_create_complaint()` | Optional Citizen JWT | **Main Submission**: Road, Hash, YOLO, DB save |
| **PATCH**| `/complaints/{id}/status` | `update_status()` | Municipality JWT | Change status (`Submitted`->`In Progress`->`Resolved`)|
| **GET** | `/stats` | `get_stats()` | None | Summary counts for dashboard |
| **GET** | `/reviews/queue` | `get_review_queue()` | Reviewer JWT | Get pending AI verification tickets |
| **POST** | `/reviews/{id}/resolve` | `resolve_review_ticket()`| Reviewer JWT | Officer resolves category/severity |

---

## 9. ARCHITECTURE DIAGRAM

```text
+-------------------------------------------------------+
|              FLUTTER MOBILE CLIENT                    |
|  - Camera capture & GPS location                      |
|  - api_service.dart (Multipart HTTP + JWT Auth)       |
+--------------------------+----------------------------+
                           | HTTPS REST API
                           v
+-------------------------------------------------------+
|             FASTAPI BACKEND (main.py)                 |
|                                                       |
|  [Step 1: OSRM Road Proximity Check (<=75m)]          |
|                           |                           |
|  [Step 2: Perceptual Hash Duplicate Check (pHash)]    |
|                           |                           |
|  [Step 3: YOLOv8n AI Image Validation]                |
|           (backend/ai/validation_service.py)          |
|                           |                           |
|  [Step 4: Image Upload to Supabase Storage]           |
|                           |                           |
|  [Step 5: SQLAlchemy ORM Session & db.commit()]       |
+-------------+-----------------------------+-----------+
              |                             |
              v                             v
+---------------------------+ +-------------------------+
|    POSTGRESQL (Supabase)  | | SUPABASE STORAGE BUCKET |
|  - complaints             | |  'complaint-images'     |
|  - users                  | |  (Holds binary photos)  |
|  - notifications          | +-------------------------+
|  - departments & officers |
|  - complaint_ai_reviews   |
+---------------------------+
```

---

## 10. EXACT FILES & LINES TO OPEN DURING DEMO

Open these in VS Code when your teacher asks to see the code:

1. **`backend/main.py` lines 134–149:**  
   Show `create_engine()`, `SessionLocal`, and `def get_db()`.  
   *Say: "Ma'am, yeh connection pool aur dependency injection session setup hai."*

2. **`backend/main.py` lines 153–172:**  
   Show `ComplaintDB` class.  
   *Say: "Ma'am, yeh complaints table ka SQLAlchemy ORM model hai."*

3. **`backend/main.py` lines 2317–2380:**  
   Show `check_and_create_complaint()` start, road check, and perceptual duplicate check.  
   *Say: "Ma'am, yahan OSRM road check aur image duplicate detection hoti hai."*

4. **`backend/main.py` lines 2560–2578:**  
   Show `new_complaint = ComplaintDB(...)`, `db.add()`, and `db.commit()`.  
   *Say: "Ma'am, yeh actual database INSERT transaction hai."*

5. **`backend/ai/validation_service.py` lines 59–100:**  
   Show `validate_civic_image()`.  
   *Say: "Ma'am, yeh humara AI visual validation engine hai jo YOLO detections ko match karta hai."*

6. **`civicfix_app/lib/api_service.dart` lines 65–85 & 800+:**  
   Show production URL and `http.MultipartRequest`.  
   *Say: "Ma'am, yeh Flutter ka network service hai jo backend ke endpoints call karta hai."*
