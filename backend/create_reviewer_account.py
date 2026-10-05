"""
CivicFix — Create / Enable Municipality Reviewer Account.
Creates or updates a verified municipality reviewer account in PostgreSQL
using the existing UserDB model, bcrypt hashing, and role-based permissions.
"""

import os
import sys
import uuid
from datetime import datetime

# Add current dir to sys.path
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from main import SessionLocal, UserDB, hash_password, verify_password, create_access_token

REVIEWER_EMAIL = "reviewer@municipality.gov"
REVIEWER_NAME = "Municipal Quality Reviewer"
REVIEWER_ROLE = "municipality"
DEV_PASSWORD = "CivicFixReviewer2026!"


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
                hashed_password=hash_password(DEV_PASSWORD),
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
            user.hashed_password = hash_password(DEV_PASSWORD)
            db.commit()
            db.refresh(user)

        # Verification tests
        assert verify_password(DEV_PASSWORD, user.hashed_password), "Password verification failed"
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
    main()
