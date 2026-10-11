"""Firebase officer authentication and authorized review access tests.

This replaces the legacy reviewer@municipality.gov password/OTP smoke test.
The current officer login uses Firebase ID tokens and looks up the verified
email in CivicFix UserDB, so all records here live in an isolated in-memory DB.
"""

import unittest
from unittest.mock import patch

from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

import main
from main import Base, UserDB, app, get_db


TEST_DB_URL = "sqlite:///:memory:"
test_engine = create_engine(
    TEST_DB_URL,
    connect_args={"check_same_thread": False},
    poolclass=StaticPool,
)
TestingSessionLocal = sessionmaker(
    autocommit=False,
    autoflush=False,
    bind=test_engine,
)


def override_get_db():
    db = TestingSessionLocal()
    try:
        yield db
    finally:
        db.close()


class TestReviewerLoginFlow(unittest.TestCase):
    OFFICER_EMAIL = "shivanshjugran130+officer@gmail.com"

    @classmethod
    def setUpClass(cls):
        Base.metadata.create_all(bind=test_engine)
        cls._previous_get_db_override = app.dependency_overrides.get(get_db)
        app.dependency_overrides[get_db] = override_get_db
        cls.client = TestClient(app)
        cls.db = TestingSessionLocal()

        # These fixtures are confined to SQLite :memory: and never touch the
        # configured production UserDB.
        cls.users = {
            "officer": UserDB(
                id="usr_firebase_officer_test",
                name="CivicFix Officer",
                email=cls.OFFICER_EMAIL,
                hashed_password="unused-firebase-login-fixture",
                role="municipality",
                is_verified=True,
            ),
            "reviewer": UserDB(
                id="usr_firebase_reviewer_test",
                name="CivicFix Reviewer",
                email="reviewer@civicfix.test",
                hashed_password="unused-firebase-login-fixture",
                role="reviewer",
                is_verified=True,
            ),
            "admin": UserDB(
                id="usr_firebase_admin_test",
                name="CivicFix Admin",
                email="admin@civicfix.test",
                hashed_password="unused-firebase-login-fixture",
                role="admin",
                is_verified=True,
            ),
            "citizen": UserDB(
                id="usr_firebase_citizen_test",
                name="CivicFix Citizen",
                email="citizen@civicfix.test",
                hashed_password="unused-firebase-login-fixture",
                role="citizen",
                is_verified=True,
            ),
            "unverified": UserDB(
                id="usr_firebase_unverified_test",
                name="Unverified Officer",
                email="unverified@civicfix.test",
                hashed_password="unused-firebase-login-fixture",
                role="municipality",
                is_verified=False,
            ),
        }
        cls.db.add_all(cls.users.values())
        cls.db.commit()

    @classmethod
    def tearDownClass(cls):
        cls.db.close()
        Base.metadata.drop_all(bind=test_engine)
        if cls._previous_get_db_override is None:
            app.dependency_overrides.pop(get_db, None)
        else:
            app.dependency_overrides[get_db] = cls._previous_get_db_override

    def _officer_login(self, email, *, email_verified=True, side_effect=None):
        token = "test-firebase-id-token"
        claims = {"email": email, "email_verified": email_verified}
        firebase_app = object()
        with patch("main.firebase_app", new=firebase_app):
            with patch(
                "main.firebase_auth.verify_id_token",
                return_value=claims,
                side_effect=side_effect,
            ) as verify_token:
                response = self.client.post(
                    "/auth/officer-login",
                    json={"id_token": token},
                )
                verify_token.assert_called_once_with(token, app=firebase_app, clock_skew_seconds=10)
        return response

    def test_reviewer_full_login_and_access(self):
        """The current Firebase officer identity can log in and use review APIs."""
        user = self.db.query(UserDB).filter(UserDB.email == self.OFFICER_EMAIL).first()
        self.assertIsNotNone(user)
        self.assertEqual(user.role, "municipality")
        self.assertTrue(user.is_verified)

        login_res = self._officer_login(self.OFFICER_EMAIL)
        self.assertEqual(login_res.status_code, 200)
        data = login_res.json()
        self.assertIn("access_token", data)
        self.assertEqual(data["user"]["email"], self.OFFICER_EMAIL)
        self.assertEqual(data["user"]["role"], "municipality")
        headers = {"Authorization": f"Bearer {data['access_token']}"}

        me_res = self.client.get("/auth/me", headers=headers)
        self.assertEqual(me_res.status_code, 200)
        self.assertEqual(me_res.json()["email"], self.OFFICER_EMAIL)
        self.assertEqual(me_res.json()["role"], "municipality")

        queue_res = self.client.get("/reviews/queue", headers=headers)
        self.assertEqual(queue_res.status_code, 200)
        self.assertIn("reviews", queue_res.json())

        stats_res = self.client.get("/reviews/stats", headers=headers)
        self.assertEqual(stats_res.status_code, 200)
        self.assertIn("total_reviews", stats_res.json())

    def test_authorized_reviewer_and_admin_roles_are_accepted(self):
        for email, role in (
            ("reviewer@civicfix.test", "reviewer"),
            ("admin@civicfix.test", "admin"),
        ):
            with self.subTest(role=role):
                response = self._officer_login(email)
                self.assertEqual(response.status_code, 200)
                self.assertIn("access_token", response.json())
                self.assertEqual(response.json()["user"]["role"], role)

    def test_citizen_is_rejected(self):
        response = self._officer_login("citizen@civicfix.test")
        self.assertEqual(response.status_code, 403)
        self.assertIn("not authorized", response.json()["detail"])

    def test_unknown_firebase_email_is_unauthorized(self):
        response = self._officer_login("unknown@civicfix.test")
        self.assertEqual(response.status_code, 401)

    def test_unverified_firebase_email_is_rejected(self):
        response = self._officer_login(
            "reviewer@civicfix.test",
            email_verified=False,
        )
        self.assertEqual(response.status_code, 403)

    def test_unverified_civicfix_account_is_rejected(self):
        response = self._officer_login("unverified@civicfix.test")
        self.assertEqual(response.status_code, 403)

    def test_invalid_firebase_token_is_rejected(self):
        response = self._officer_login(
            self.OFFICER_EMAIL,
            side_effect=main.firebase_auth.InvalidIdTokenError("invalid token"),
        )
        self.assertEqual(response.status_code, 401)

    def test_expired_firebase_token_is_rejected(self):
        response = self._officer_login(
            self.OFFICER_EMAIL,
            side_effect=main.firebase_auth.ExpiredIdTokenError("expired token", None),
        )
        self.assertEqual(response.status_code, 401)

    def test_firebase_unavailable_fails_closed(self):
        with patch("main.firebase_app", None):
            with patch("main.firebase_auth.verify_id_token") as verify_token:
                response = self.client.post(
                    "/auth/officer-login",
                    json={"id_token": "test-firebase-id-token"},
                )
        self.assertEqual(response.status_code, 503)
        verify_token.assert_not_called()


if __name__ == "__main__":
    unittest.main()
