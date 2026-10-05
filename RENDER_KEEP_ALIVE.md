# CivicFix AI — Render Free-Tier Keep-Alive Configuration

## Overview

CivicFix AI's backend is hosted on the Render Free Tier (`https://civicfix-ai-weos.onrender.com`). Render Free Tier web services automatically spin down to save compute resources after **15 minutes of inactivity**. When a new inbound request arrives after spin-down, Render spins up the container, which takes approximately **50 to 70 seconds** (cold-start delay).

This cold-start delay was identified as the root cause of intermittent AI Verification timeouts on mobile devices (e.g., Motorola Edge 50 Fusion) during field reporting.

### Why External Keep-Alive?

A sleeping Render instance cannot wake itself with an internal timer, cron job, or background loop because its CPU and container are completely halted when idle. **The keep-alive trigger must originate from an external service.**

---

## External Keep-Alive Configuration

Set up an external uptime monitor or periodic HTTP pinger with the following exact specifications:

| Parameter | Setting |
| :--- | :--- |
| **Endpoint URL** | `https://civicfix-ai-weos.onrender.com/health` |
| **HTTP Method** | `GET` |
| **Interval** | Every **10 minutes or less** (recommended: **5 to 8 minutes**) |
| **Expected HTTP Status** | `200 OK` |
| **Expected Response Body** | `{"status": "ok", "database": "connected"}` |
| **Request Type** | Lightweight health check |
| **Timeout Setting** | 10 seconds (standard HTTP ping) |

---

## Recommended Free Uptime Monitor Providers

You can use any standard free uptime monitor. Here are three recommended options:

### 1. Cron-job.org (Recommended - 100% Free & Flexible Intervals)
1. Sign up / log in to [cron-job.org](https://cron-job.org).
2. Create a **New Cronjob**.
3. **Title:** `CivicFix Render Keep-Alive`
4. **URL:** `https://civicfix-ai-weos.onrender.com/health`
5. **Execution Schedule:** Every 8 minutes (`*/8 * * * *`).
6. **Request Method:** `GET`
7. Save the job.

### 2. UptimeRobot (Free Plan - 5-Minute Checks)
1. Sign up / log in to [uptimerobot.com](https://uptimerobot.com).
2. Click **Add New Monitor**.
3. **Monitor Type:** `HTTP(s)`
4. **Friendly Name:** `CivicFix AI Backend Health`
5. **URL (or IP):** `https://civicfix-ai-weos.onrender.com/health`
6. **Monitoring Interval:** `5 minutes`
7. Create monitor.

### 3. BetterStack / Healthchecks.io
- Configure standard HTTP GET heartbeat against `https://civicfix-ai-weos.onrender.com/health` at 5-10 minute cadence.

---

## Strict Keep-Alive Safety Rules

The external monitor must adhere strictly to these rules:

1. **GET `/health` Only:** Send only lightweight HTTP GET requests to `/health`.
2. **Never Call Inference Endpoints:** Do NOT target `/validate-category` or `/detect` for keep-alive.
3. **No Image Uploads:** Do NOT send multipart/form-data or upload images.
4. **Zero AI Execution:** Do NOT trigger YOLO inference, Qwen, or Random Forest execution.
5. **Memory Conservation:** The `/health` endpoint only performs a minimal `SELECT 1` database ping, keeping the container warm with zero AI memory spikes.
6. **Treat HTTP 200 as Healthy:** Expected JSON response is `{"status": "ok", "database": "connected"}`.

---

## Important Operational Statement

> **Important:** External keep-alive can reduce or prevent normal idle spin-down, but Render Free Tier can still restart instances for other reasons (such as weekly/monthly free compute limits, platform infrastructure maintenance, container memory pressure, or manual redeployments).
>
> Application code cannot permanently disable Render Free Tier idling. External keep-alive minimizes cold-start impact under normal operating conditions safely and reliably.
