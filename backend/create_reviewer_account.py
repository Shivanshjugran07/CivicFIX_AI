"""
CivicFix — Create / Enable Municipality Reviewer Account.
Creates or updates a verified municipality reviewer account in PostgreSQL
using the existing UserDB model, bcrypt hashing, and role-based permissions.
"""

import os
import sys
import uuid
import argparse
from datetime import datetime

# Add current dir to sys.path
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from firebase_admin import auth as firebase_auth
from main import (
    RESEND_API_KEY,
    SessionLocal,
    UserDB,
    create_access_token,
    firebase_app,
    hash_password,
    send_resend_email,
    verify_password,
)

import secrets

REVIEWER_EMAIL = "reviewer@municipality.gov"
REVIEWER_NAME = "Municipal Quality Reviewer"
REVIEWER_ROLE = "municipality"
OFFICER_PASSWORD = os.getenv("OFFICER_SEED_PASSWORD") or secrets.token_urlsafe(24)


def provision_firebase_auth_user():
    """Create the Firebase identity only when explicitly requested.

    A newly created identity has no password and is not marked verified. The
    user receives Firebase-generated verification and password-reset links via
    the existing Resend configuration. Links and credentials are never printed.
    """
    if firebase_app is None:
        raise RuntimeError("Firebase Admin credentials are not configured; no Firebase account was changed.")
    if not RESEND_API_KEY:
        raise RuntimeError("RESEND_API_KEY is required to send the Firebase account setup links.")

    db = SessionLocal()
    try:
        user = db.query(UserDB).filter(UserDB.email == REVIEWER_EMAIL.lower()).first()
        if not user or user.role != REVIEWER_ROLE or not user.is_verified:
            raise RuntimeError(
                "A verified municipality reviewer record must exist in CivicFix before Firebase provisioning."
            )
        reviewer_name = user.name
    finally:
        db.close()

    try:
        existing = firebase_auth.get_user_by_email(REVIEWER_EMAIL, app=firebase_app)
        if existing.disabled:
            raise RuntimeError("The Firebase Auth account exists but is disabled; it was not changed.")
        print("FIREBASE_AUTH_ACCOUNT: already exists; credentials were not changed")
        return
    except firebase_auth.UserNotFoundError:
        pass
    except RuntimeError:
        raise
    except Exception as exc:
        raise RuntimeError(
            f"Firebase Auth lookup failed ({type(exc).__name__}); verify Auth configuration and service-account permissions."
        ) from None

    created_user = None
    try:
        created_user = firebase_auth.create_user(
            email=REVIEWER_EMAIL,
            display_name=reviewer_name,
            email_verified=False,
            app=firebase_app,
        )
        verification_link = firebase_auth.generate_email_verification_link(
            REVIEWER_EMAIL, app=firebase_app
        )
        password_reset_link = firebase_auth.generate_password_reset_link(
            REVIEWER_EMAIL, app=firebase_app
        )
        send_resend_email(
            REVIEWER_EMAIL,
            "Set up your CivicFix officer account",
            "To activate your CivicFix officer account, first verify your email:\n\n"
            f"{verification_link}\n\n"
            "Then choose your Firebase password using this link:\n\n"
            f"{password_reset_link}\n\n"
            "If you did not expect this message, contact your administrator.",
        )
    except Exception as exc:
        if created_user is not None:
            try:
                firebase_auth.delete_user(created_user.uid, app=firebase_app)
            except Exception:
                pass
        raise RuntimeError(
            f"Firebase account provisioning failed ({type(exc).__name__}); no links or credentials were printed."
        ) from None

    print("FIREBASE_AUTH_ACCOUNT: created; verification and password setup links were emailed")


def main():
    db = SessionLocal()
    try:
        user = db.query(UserDB).filter(UserDB.email == REVIEWER_EMAIL.lower()).first()
        created = False
        if not user:
            user = UserDB(
                id=str(uuid.uuid4()),
                name=REVIEWER_NAME,
                email=REVIEWER_EMAIL.lower(),
                hashed_password=hash_password(OFFICER_PASSWORD),
                is_verified=True,
                role=REVIEWER_ROLE,
                created_at=datetime.utcnow(),
            )
            db.add(user)
            db.commit()
            db.refresh(user)
            created = True
        else:
            # Ensure proper role, verification, and password
            user.name = REVIEWER_NAME
            user.role = REVIEWER_ROLE
            user.is_verified = True
            user.hashed_password = hash_password(OFFICER_PASSWORD)
            db.commit()
            db.refresh(user)

        # Verification tests
        assert verify_password(OFFICER_PASSWORD, user.hashed_password), "Password verification failed"
        assert user.role == REVIEWER_ROLE, f"Role mismatch: {user.role}"
        assert user.is_verified is True, "User is not marked as verified"

        # Generate standard JWT access token
        token = create_access_token({"sub": user.id, "role": user.role})
        assert token is not None and len(token) > 20, "Token generation failed"

        print(f"SUCCESS: Account {user.email}")
        print(f"ACTION: {'CREATED' if created else 'UPDATED'}")
        print(f"USER_ID: {user.id}")
        print(f"ROLE: {user.role}")
        print(f"IS_VERIFIED: {user.is_verified}")
        print(f"AUTH_SYSTEM: Bcrypt + PyJWT (Unmodified existing)")
        print(f"DEV_TOKEN_GENERATED: TRUE")

    finally:
        db.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Provision the CivicFix municipality reviewer account.")
    parser.add_argument(
        "--provision-firebase-auth",
        action="store_true",
        help="Create the Firebase Auth identity if missing and email secure setup links; do not change an existing Firebase password.",
    )
    args = parser.parse_args()
    if args.provision_firebase_auth:
        try:
            provision_firebase_auth_user()
        except RuntimeError as exc:
            print(f"ERROR: {exc}", file=sys.stderr)
            raise SystemExit(1) from None
    else:
        main()
