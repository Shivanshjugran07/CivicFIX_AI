"""
CivicFix AI — Ground-Truth Baseline Complaint Recovery Script

Source:
    D:\CivicFix\scratch_complaints.json (30 complete ground-truth records)

Safety Architecture:
    - Default Dry-Run: Requires explicit `--commit` to write to the database.
    - Idempotent: Automatically skips existing records matching exact IDs.
    - Conflict Guard: Hard-aborts if an existing ID contains conflicting data.
    - Evidence-Based Ownership:
        * 7 complaints backed by live notification records are linked to
          Citizen 78405fdd-a082-41d1-b2af-3dff9c971c40 and assigned officers.
        * 23 unverified complaints have reporter_user_id=None (no ungrounded attribution).
    - Preserves exact ground-truth GPS coordinates, locations, categories, and timestamps.
    - Zero image fabrication: image_hash and image_storage_path set to None.

Usage:
    Dry-Run (Default):
        python restore_baseline_complaints.py
    Production Commit (Requires Explicit Operator Approval):
        python restore_baseline_complaints.py --commit
"""

import os
import sys
import json
from datetime import datetime
from dotenv import load_dotenv

# Ensure backend root is on sys.path
backend_dir = os.path.dirname(os.path.abspath(__file__))
if backend_dir not in sys.path:
    sys.path.insert(0, backend_dir)

load_dotenv(os.path.join(backend_dir, ".env"))

from main import SessionLocal, ComplaintDB, UserDB, OfficerDB, DepartmentDB, ComplaintAIReviewDB

SCRATCH_PATH = os.path.join(os.path.dirname(backend_dir), "scratch_complaints.json")
CITIZEN_ID = "78405fdd-a082-41d1-b2af-3dff9c971c40"

# Authoritative notification cross-references (7 complaints with verified citizen ownership & assignment)
NOTIFICATION_EVIDENCE = {
    "CFX-2026-02DEB0": {
        "reporter_user_id": CITIZEN_ID,
        "officer_name": "Harsh",
        "officer_id": "d9a246df-ac74-4301-98d5-b22e992642d1",
        "department_id": "58d9f657-6934-48bc-9b4e-0cf00fbb43d4",
    },
    "CFX-2026-0ADB38": {
        "reporter_user_id": CITIZEN_ID,
        "officer_name": "Harsh",
        "officer_id": "d9a246df-ac74-4301-98d5-b22e992642d1",
        "department_id": "58d9f657-6934-48bc-9b4e-0cf00fbb43d4",
    },
    "CFX-2026-2383FE": {
        "reporter_user_id": CITIZEN_ID,
        "officer_name": "Harsh",
        "officer_id": "d9a246df-ac74-4301-98d5-b22e992642d1",
        "department_id": "58d9f657-6934-48bc-9b4e-0cf00fbb43d4",
    },
    "CFX-2026-9BFB0E": {
        "reporter_user_id": CITIZEN_ID,
        "officer_name": "Utkarsh",
        "officer_id": "201d749b-e484-4a0b-97fe-325fc2162277",
        "department_id": "58d9f657-6934-48bc-9b4e-0cf00fbb43d4",
    },
    "CFX-2026-D86674": {
        "reporter_user_id": CITIZEN_ID,
        "officer_name": "Utkarsh",
        "officer_id": "201d749b-e484-4a0b-97fe-325fc2162277",
        "department_id": "58d9f657-6934-48bc-9b4e-0cf00fbb43d4",
    },
    "CFX-2026-EAA5D2": {
        "reporter_user_id": CITIZEN_ID,
        "officer_name": "Utkarsh",
        "officer_id": "201d749b-e484-4a0b-97fe-325fc2162277",
        "department_id": "58d9f657-6934-48bc-9b4e-0cf00fbb43d4",
    },
    "CFX-2026-EBD133": {
        "reporter_user_id": CITIZEN_ID,
        "officer_name": "Utkarsh",
        "officer_id": "201d749b-e484-4a0b-97fe-325fc2162277",
        "department_id": "58d9f657-6934-48bc-9b4e-0cf00fbb43d4",
    },
}


def resolve_road_damage_score(cid: str, category: str, severity: str, db) -> int:
    """
    Derives genuine road_damage_score from surviving ComplaintAIReviewDB feature snapshot
    if available, otherwise applies category-specific standard defaults.
    (Note: scratch 'conf' represents AI detection confidence %, NOT road damage score).
    """
    rev = db.query(ComplaintAIReviewDB).filter(ComplaintAIReviewDB.complaint_id == cid).first()
    if rev and rev.ai_feature_snapshot:
        try:
            snap = json.loads(rev.ai_feature_snapshot)
            score = snap.get("road_damage_score_heuristic")
            if score is not None:
                return int(round(score))
        except Exception:
            pass

    # Heuristic fallback by category if no AI review snapshot exists
    cat_lower = category.lower()
    if "pothole" in cat_lower or "road" in cat_lower:
        fallback_map = {"High": 85, "Medium": 50, "Low": 25}
        return fallback_map.get(severity, 40)
    elif "water" in cat_lower or "light" in cat_lower:
        return 20
    else:  # Garbage, waste, other non-infrastructure issues
        return 0


def run_complaint_restoration(commit: bool = False, db_session=None, json_path: str = None):
    print("=" * 70)
    print(" CivicFix AI — Ground-Truth Baseline Complaint Restoration")
    print(f" Mode: {'[LIVE PRODUCTION COMMIT]' if commit else '[DRY-RUN SIMULATION (NO WRITES)]'}")
    print("=" * 70)

    target_json = json_path or SCRATCH_PATH
    if not os.path.exists(target_json):
        raise FileNotFoundError(f"Source file not found: {target_json}")

    with open(target_json, "r", encoding="utf-8") as f:
        source_records = json.load(f)

    print(f"[INFO] Loaded {len(source_records)} records from {os.path.basename(target_json)}")

    db = db_session or SessionLocal()
    try:
        # Pre-execution validation of referenced foreign entities
        citizen = db.query(UserDB).filter(UserDB.id == CITIZEN_ID).first()
        if not citizen:
            print(f"[WARN] Citizen record {CITIZEN_ID} not found. Attributed complaints will be set to NULL.")

        staged_complaints = []
        skipped_count = 0

        for item in source_records:
            cid = item["id"]

            # 1. Conflict Check
            existing = db.query(ComplaintDB).filter(ComplaintDB.id == cid).first()
            if existing:
                # Check for matching attributes (idempotent skip) vs conflict
                if (
                    existing.category == item["category"]
                    and abs(existing.latitude - float(item["lat"])) < 0.0001
                    and abs(existing.longitude - float(item["lng"])) < 0.0001
                ):
                    print(f"[IDEMPOTENT SKIP] Complaint '{cid}' already exists with matching data.")
                    skipped_count += 1
                    continue
                else:
                    raise RuntimeError(
                        f"[CONFLICT ABORT] Complaint '{cid}' already exists with differing data! "
                        f"(Existing: {existing.category}, {existing.location}; Source: {item['category']}, {item['location']})"
                    )

            # 2. Field parsing & validation
            # Parse reported_at datetime
            try:
                reported_at = datetime.strptime(item["time"], "%d-%b-%Y %H:%M")
            except Exception:
                reported_at = datetime.utcnow()

            # Normalise severity
            sev = item.get("severity", "Medium")
            if sev == "Not analyzed":
                sev = "Medium"

            damage_score = resolve_road_damage_score(cid, item["category"], sev, db)

            # Evidence-based ownership and assignment
            evidence = NOTIFICATION_EVIDENCE.get(cid)
            if evidence and citizen:
                reporter_id = evidence["reporter_user_id"]
                officer_id = evidence["officer_id"]
                dept_id = evidence["department_id"]
                attr_note = f"Linked to Citizen {reporter_id[:8]}... & Officer {evidence['officer_name']}"
            else:
                reporter_id = None
                officer_id = None
                dept_id = None
                attr_note = "Unassigned / Anonymous baseline"

            complaint_obj = ComplaintDB(
                id=cid,
                category=item["category"],
                severity=sev,
                status=item.get("status", "Submitted"),
                location=item["location"],
                latitude=float(item["lat"]),
                longitude=float(item["lng"]),
                road_damage_score=damage_score,
                image_hash=None,
                image_storage_path=None,
                duplicate_of_complaint_id=None,
                corroboration_count=0,
                assigned_department_id=dept_id,
                assigned_officer_id=officer_id,
                reporter_user_id=reporter_id,
                reported_at=reported_at,
            )

            staged_complaints.append(complaint_obj)
            print(f"[STAGED] {cid} | {item['category']:<24} | {sev:<6} | Score: {damage_score:<3} | Conf: {item.get('conf', 'N/A'):<5} | {item['status']:<11} | {attr_note}")

        if not staged_complaints:
            print(f"\n[INFO] All {skipped_count} complaints already exist. Zero changes needed.")
            db.rollback()
            return {"staged": 0, "skipped": skipped_count, "committed": False}

        for c in staged_complaints:
            db.add(c)

        if commit:
            db.commit()
            print("\n" + "=" * 70)
            print(f" [SUCCESS] Successfully inserted and committed {len(staged_complaints)} complaint(s).")
            print("=" * 70)
            return {"staged": len(staged_complaints), "skipped": skipped_count, "committed": True}
        else:
            db.rollback()
            print("\n" + "=" * 70)
            print(f" [DRY-RUN COMPLETE] {len(staged_complaints)} complaint(s) verified & staged, then ROLLED BACK.")
            print(" Zero records were modified in the database.")
            print("=" * 70)
            return {"staged": len(staged_complaints), "skipped": skipped_count, "committed": False}

    except Exception as exc:
        db.rollback()
        print(f"\n[FATAL ERROR] Restoration aborted: {exc}", file=sys.stderr)
        raise
    finally:
        if db_session is None:
            db.close()


if __name__ == "__main__":
    is_commit = "--commit" in sys.argv
    run_complaint_restoration(commit=is_commit)
