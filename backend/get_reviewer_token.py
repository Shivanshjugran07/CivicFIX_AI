"""
CivicFix — Get / Refresh Reviewer Development Session Token.
Prints a fresh valid JWT bearer token for reviewer@municipality.gov
for instant access via the dashboard's "Reviewer Token" tab.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from main import SessionLocal, UserDB, create_access_token

def get_token():
    db = SessionLocal()
    try:
        user = db.query(UserDB).filter(UserDB.email == "reviewer@municipality.gov").first()
        if not user:
            print("ERROR: reviewer@municipality.gov does not exist in database.")
            return None
        token = create_access_token({"sub": user.id, "role": user.role})
        print(token)
        return token
    finally:
        db.close()

if __name__ == "__main__":
    get_token()
