"""
Verification script for municipality reviewer account login flow and RBAC authorization.
"""

import unittest
from unittest.mock import patch
from fastapi.testclient import TestClient
from main import app, SessionLocal, UserDB

class TestReviewerLoginFlow(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)
        self.db = SessionLocal()

    def tearDown(self):
        self.db.close()

    @patch("main.send_resend_email")
    def test_reviewer_full_login_and_access(self, mock_send):
        mock_send.return_value = None
        # 1. Check user exists and has role municipality
        user = self.db.query(UserDB).filter(UserDB.email == "reviewer@municipality.gov").first()
        self.assertIsNotNone(user, "User reviewer@municipality.gov must exist in DB")
        self.assertEqual(user.role, "municipality")
        self.assertTrue(user.is_verified)

        # 2. Test POST /auth/login
        login_res = self.client.post("/auth/login", json={
            "email": "reviewer@municipality.gov",
            "password": "CivicFixReviewer2026!",
        })
        self.assertEqual(login_res.status_code, 200)
        self.assertIn("OTP sent", login_res.json()["message"])

        # 3. Retrieve the generated OTP from DB
        self.db.refresh(user)
        otp = user.otp_code
        self.assertIsNotNone(otp, "OTP code must be generated and persisted in DB")
        self.assertEqual(len(otp), 6)

        # 4. Test POST /auth/verify-otp
        verify_res = self.client.post("/auth/verify-otp", json={
            "email": "reviewer@municipality.gov",
            "otp": otp,
        })
        self.assertEqual(verify_res.status_code, 200)
        data = verify_res.json()
        self.assertIn("access_token", data)
        self.assertEqual(data["user"]["role"], "municipality")
        token = data["access_token"]

        # 5. Test GET /auth/me
        me_res = self.client.get("/auth/me", headers={"Authorization": f"Bearer {token}"})
        self.assertEqual(me_res.status_code, 200)
        me_data = me_res.json()
        self.assertEqual(me_data["email"], "reviewer@municipality.gov")
        self.assertEqual(me_data["role"], "municipality")

        # 6. Test GET /reviews/queue with authenticated token
        queue_res = self.client.get("/reviews/queue", headers={"Authorization": f"Bearer {token}"})
        self.assertEqual(queue_res.status_code, 200)
        self.assertIn("reviews", queue_res.json())

        # 7. Test GET /reviews/stats with authenticated token
        stats_res = self.client.get("/reviews/stats", headers={"Authorization": f"Bearer {token}"})
        self.assertEqual(stats_res.status_code, 200)
        self.assertIn("total_reviews", stats_res.json())
        print("ALL VERIFICATION CHECKS PASSED: Reviewer login and /reviews access verified successfully!")

if __name__ == "__main__":
    unittest.main()
