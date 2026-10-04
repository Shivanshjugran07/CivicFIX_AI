# CivicFix AI backend

FastAPI backend for the CivicFix Flutter app and municipality dashboard. It uses
Supabase PostgreSQL, Alembic migrations, YOLOv8 (`best.pt`), email OTP/JWT auth,
duplicate corroboration, Firebase Cloud Messaging, and optional Supabase Storage.

## Supabase setup

1. Create a Supabase project and copy a PostgreSQL connection string from
   **Project Settings → Database**. Put it in `DATABASE_URL`; never commit it.
2. Create a **private** Storage bucket named `complaint-images` (or choose a
   different `SUPABASE_STORAGE_BUCKET`). Set `SUPABASE_URL` and the server-only
   `SUPABASE_SERVICE_ROLE_KEY` to enable image persistence.
3. Copy `.env.example` to `.env` and fill in the real values. Set exact allowed
   dashboard origins in `CORS_ORIGINS`; production refuses to start without it.
4. Apply the database schema once:

```powershell
venv\Scripts\activate
pip install -r requirements.txt
alembic upgrade head
uvicorn main:app --host 0.0.0.0 --port 8000
```

`/health` confirms that the process can reach PostgreSQL. The application never
creates or changes tables on startup; migrations are the source of truth.

## Municipality access

All department/officer routes, assignment, and complaint status updates now
require a JWT for a user whose role is `admin` or `municipality`. New users are
citizens by default. To bootstrap the first administrator, register and verify
the account, set its email as `INITIAL_ADMIN_EMAIL`, then restart the backend.
For subsequent staff accounts, update `users.role` through a controlled database
admin process. Do not expose a public role-promotion endpoint.

Status transitions are: `Submitted → In Progress → Resolved`; legacy `Pending`
can move to Submitted, In Progress, or Resolved. Resolved issues cannot be
reopened through this API.

## Deployment

The supplied `Dockerfile` runs `alembic upgrade head` before Uvicorn and includes
`best.pt`. `render.yaml` can create a Render Docker web service. Add every value
from `.env.example` as a secret environment variable in the host; do not upload
`.env` or Firebase service-account JSON. Set the host health check to `/health`.

## Existing API compatibility

Existing citizen routes and response formats are preserved, including `/detect`,
`/auth/*`, `/complaints/*`, `/notifications/*`, `/stats`, and FCM token updates.
The multipart complaint route now stores an internal Storage object path when
configured and increments the canonical complaint's corroboration count when a
duplicate is detected. Neither internal field is added to existing responses.

Municipality client calls must now include `Authorization: Bearer <staff JWT>`
for protected endpoints.

## Password reset

The password reset flow uses the existing SMTP configuration:

1. `POST /auth/forgot-password` with `{ "email": "..." }` always returns a
   generic response to avoid account enumeration.
2. `POST /auth/verify-password-reset-otp` with email and the six-digit code
   returns a one-time `reset_token`.
3. `POST /auth/reset-password` with email, reset token, and `new_password`
   changes the bcrypt password hash. Both the OTP and reset token expire after
   10 minutes and are cleared once used.

## Render Free-Tier Keep-Alive & Cold-Start Mitigation

Render Free Tier web services spin down after 15 minutes of inactivity and can take
50–70 seconds to wake up upon receiving inbound traffic. Because a sleeping container
cannot wake itself using internal timers or self-ping loops, keep-alive must be
managed **externally**.

### External Uptime Monitor Configuration

Configure an external monitoring service (e.g., BetterStack, UptimeRobot, Cron-Job.org, or Healthchecks.io) with the following exact parameters:

- **Target URL:** `https://civicfix-ai-weos.onrender.com/health`
- **HTTP Method:** `GET`
- **Request Interval:** Every 10 minutes or less (recommended: 5–8 minutes; Render spins down at 15 minutes)
- **Expected Status Code:** `HTTP 200 OK`
- **Expected Response Body:** `{"status": "ok", "database": "connected"}`
- **Request Type:** Lightweight health check

### Strict Keep-Alive Safety Rules

The external monitor MUST:
1. Send **only** lightweight HTTP GET requests to `/health`.
2. Target the production HTTPS endpoint (`https://civicfix-ai-weos.onrender.com/health`).
3. **NEVER** target `/validate-category` or `/detect` for keep-alive pings.
4. **NEVER** upload images or send multipart POST payloads.
5. **NEVER** trigger YOLO inference, Qwen, or Random Forest execution.
6. Treat `HTTP 200 OK` as healthy.

> **Operational Note:** External keep-alive can reduce or prevent normal idle spin-down, but Render Free Tier can still restart instances for other reasons (such as platform maintenance, monthly free-tier compute budget, container memory limits, or redeployments).


