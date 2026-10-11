"""
CivicFix AI — Targeted Two-Account Restoration Script

Purpose:
Restores the two missing essential authentication accounts:
1. Citizen: shivanshjugran130@gmail.com (ID: 78405fdd-a082-41d1-b2af-3dff9c971c40, role: citizen)
2. Officer: shivanshjugran130+officer@gmail.com (ID: 6e7ec19e-f172-48bf-9c92-cedde839272d, role: municipality)

Safety features:
- Idempotent: Skips if account already exists with identical ID and email.
- Conflict Abortion: Hard-aborts if ID or email conflicts with another user.
- Zero Plaintext Password: Generates high-entropy random placeholder hash via bcrypt.
- Dry-Run by default: Requires explicit --commit flag to persist changes.
"""

import os
import sys
import secrets
from datetime import datetime
from dotenv import load_dotenv

# Add backend directory to sys.path
backend_dir = os.path.dirname(os.path.abspath(__file__))
if backend_dir not in sys.path:
    sys.path.insert(0, backend_dir)

load_dotenv(os.path.join(backend_dir, ".env"))

from main import SessionLocal, UserDB, hash_password

CITIZEN_ID = "78405fdd-a082-41d1-b2af-3dff9c971c40"
CITIZEN_EMAIL = "shivanshjugran130@gmail.com"
CITIZEN_NAME = "Shivansh Jugran"
CITIZEN_ROLE = "citizen"

OFFICER_ID = "6e7ec19e-f172-48bf-9c92-cedde839272d"
OFFICER_EMAIL = "shivanshjugran130+officer@gmail.com"
OFFICER_NAME = "Municipal Officer / Reviewer"
OFFICER_ROLE = "municipality"


def run_restoration(commit: bool = False):
    print("=" * 65)
    print(" CivicFix AI — Targeted Two-Account Restoration")
    print(f" Mode: {'[LIVE PRODUCTION COMMIT]' if commit else '[DRY-RUN SIMULATION (NO WRITES)]'}")
    print("=" * 65)

    db = SessionLocal()
    try:
        targets = [
            {
                "id": CITIZEN_ID,
                "name": CITIZEN_NAME,
                "email": CITIZEN_EMAIL.lower(),
                "role": CITIZEN_ROLE,
            },
            {
                "id": OFFICER_ID,
                "name": OFFICER_NAME,
                "email": OFFICER_EMAIL.lower(),
                "role": OFFICER_ROLE,
            },
        ]

        staged_users = []

        for target in targets:
            tid = target["id"]
            temail = target["email"]

            existing_id = db.query(UserDB).filter(UserDB.id == tid).first()
            existing_email = db.query(UserDB).filter(UserDB.email == temail).first()

            # Case 1: Exact match already exists -> Idempotent skip
            if existing_id and existing_email and existing_id.id == existing_email.id:
                print(f"[IDEMPOTENT SKIP] Account '{temail}' already exists with ID '{tid}'.")
                continue

            # Case 2: ID exists with a DIFFERENT email -> Conflict abort!
            if existing_id and existing_id.email != temail:
                raise RuntimeError(
                    f"[CONFLICT ABORT] ID '{tid}' is already assigned to a different email: '{existing_id.email}'. Aborting."
                )

            # Case 3: Email exists with a DIFFERENT ID -> Conflict abort!
            if existing_email and existing_email.id != tid:
                raise RuntimeError(
                    f"[CONFLICT ABORT] Email '{temail}' is already registered with a different ID: '{existing_email.id}'. Aborting."
                )

            # Case 4: Neither exists -> Stage insertion
            # Generate irreversible bcrypt hash from ephemeral secret
            ephemeral_secret = secrets.token_urlsafe(48)
            secure_hash = hash_password(ephemeral_secret)
            del ephemeral_secret  # Permanently purge plaintext from memory

            user_obj = UserDB(
                id=tid,
                name=target["name"],
                email=temail,
                hashed_password=secure_hash,
                is_verified=True,
                role=target["role"],
                created_at=datetime.utcnow(),
            )
            staged_users.append(user_obj)
            print(f"[STAGED] Inserting: {temail}")
            print(f"         ID:       {tid}")
            print(f"         Role:     {target['role']}")
            print(f"         Verified: True")

        if not staged_users:
            print("\n[INFO] Both accounts already exist with exact IDs and emails. Zero changes required.")
            db.rollback()
            return

        for u in staged_users:
            db.add(u)

        if commit:
            db.commit()
            print("\n" + "=" * 65)
            print(f" [SUCCESS] Successfully inserted and committed {len(staged_users)} account(s).")
            print("=" * 65)
        else:
            db.rollback()
            print("\n" + "=" * 65)
            print(f" [DRY-RUN COMPLETE] {len(staged_users)} account(s) verified & staged, then ROLLED BACK.")
            print(" Zero records were modified in the database.")
            print("=" * 65)

    except Exception as exc:
        db.rollback()
        print(f"\n[FATAL ERROR] Restoration aborted: {exc}", file=sys.stderr)
        raise
    finally:
        db.close()


if __name__ == "__main__":
    is_commit = "--commit" in sys.argv
    run_restoration(commit=is_commit)
