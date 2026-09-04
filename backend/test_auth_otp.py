import unittest
from unittest.mock import MagicMock, patch
from datetime import datetime, timedelta
import os
import sys

# Ensure backend directory is in sys.path
backend_dir = os.path.dirname(os.path.abspath(__file__))
if backend_dir not in sys.path:
    sys.path.insert(0, backend_dir)

# Set test environment variables
os.environ.setdefault("DATABASE_URL", "postgresql://test:test@localhost:5432/test")
os.environ.setdefault("JWT_SECRET_KEY", "test-secret-key-12345678901234567890")

import main
from main import (
    generate_otp,
    generate_secure_otp,
    login,
    resend_otp,
    send_otp_email,
    send_resend_email,
    UserDB,
    UserLogin,
    ResendOtp,
    hash_password,
)
from fastapi import HTTPException


class TestAuthOtpFlow(unittest.TestCase):
    def test_otp_generation(self):
        """Verify OTP is a 6-digit numeric string."""
        for _ in range(50):
            otp = generate_otp()
            self.assertEqual(len(otp), 6)
            self.assertTrue(otp.isdigit())

    def test_secure_otp_generation(self):
        """Verify secure OTP is a 6-digit numeric string."""
        for _ in range(50):
            otp = generate_secure_otp()
            self.assertEqual(len(otp), 6)
            self.assertTrue(otp.isdigit())

    def test_login_generates_and_commits_otp_before_background_task(self):
        """Verify login commits OTP to DB before adding to BackgroundTasks."""
        password = "SecurePassword123!"
        user = UserDB(
            id="user-123",
            name="Test User",
            email="test@example.com",
            hashed_password=hash_password(password),
            is_verified=True,
        )

        mock_db = MagicMock()
        mock_query = MagicMock()
        mock_query.filter.return_value.first.return_value = user
        mock_db.query.return_value = mock_query

        call_order = []
        mock_db.commit.side_effect = lambda: call_order.append("db.commit")

        mock_bg_tasks = MagicMock()
        mock_bg_tasks.add_task.side_effect = lambda *args: call_order.append("bg.add_task")

        payload = UserLogin(email="test@example.com", password=password)
        now_before = datetime.utcnow()
        response = login(payload, mock_bg_tasks, mock_db)

        # 1. Assert response
        self.assertIn("OTP sent to your email", response.message)
        self.assertEqual(response.email, "test@example.com")

        # 2. Assert OTP was generated & saved on user model
        self.assertIsNotNone(user.otp_code)
        self.assertEqual(len(user.otp_code), 6)
        self.assertTrue(user.otp_code.isdigit())

        # 3. Assert OTP expiry is ~10 minutes
        self.assertIsNotNone(user.otp_expires_at)
        time_diff = user.otp_expires_at - now_before
        self.assertTrue(timedelta(minutes=9, seconds=55) <= time_diff <= timedelta(minutes=10, seconds=5))

        # 4. Assert DB commit happened BEFORE background task was queued
        self.assertEqual(call_order, ["db.commit", "bg.add_task"])
        mock_bg_tasks.add_task.assert_called_once_with(send_otp_email, user.email, user.otp_code)

    def test_login_rolls_back_and_fails_if_db_commit_fails(self):
        """Verify login does NOT queue email or return success if db.commit fails."""
        password = "SecurePassword123!"
        user = UserDB(
            id="user-123",
            name="Test User",
            email="test@example.com",
            hashed_password=hash_password(password),
            is_verified=True,
        )

        mock_db = MagicMock()
        mock_query = MagicMock()
        mock_query.filter.return_value.first.return_value = user
        mock_db.query.return_value = mock_query
        mock_db.commit.side_effect = RuntimeError("Database connection lost")

        mock_bg_tasks = MagicMock()

        payload = UserLogin(email="test@example.com", password=password)
        with self.assertRaises(HTTPException) as ctx:
            login(payload, mock_bg_tasks, mock_db)

        self.assertEqual(ctx.exception.status_code, 500)
        mock_db.rollback.assert_called_once()
        mock_bg_tasks.add_task.assert_not_called()

    def test_resend_otp_generates_and_commits_before_background_task(self):
        """Verify resend-otp commits to DB before queuing background email."""
        user = UserDB(
            id="user-456",
            name="Test Resend",
            email="resend@example.com",
            hashed_password="hash",
            is_verified=True,
        )

        mock_db = MagicMock()
        mock_query = MagicMock()
        mock_query.filter.return_value.first.return_value = user
        mock_db.query.return_value = mock_query

        call_order = []
        mock_db.commit.side_effect = lambda: call_order.append("db.commit")

        mock_bg_tasks = MagicMock()
        mock_bg_tasks.add_task.side_effect = lambda *args: call_order.append("bg.add_task")

        payload = ResendOtp(email="resend@example.com")
        now_before = datetime.utcnow()
        response = resend_otp(payload, mock_bg_tasks, mock_db)

        self.assertIn("A new OTP has been sent", response.message)
        self.assertEqual(response.email, "resend@example.com")
        self.assertIsNotNone(user.otp_code)
        self.assertEqual(len(user.otp_code), 6)

        time_diff = user.otp_expires_at - now_before
        self.assertTrue(timedelta(minutes=9, seconds=55) <= time_diff <= timedelta(minutes=10, seconds=5))
        self.assertEqual(call_order, ["db.commit", "bg.add_task"])
        mock_bg_tasks.add_task.assert_called_once_with(send_otp_email, user.email, user.otp_code)

    def test_resend_otp_rolls_back_if_db_commit_fails(self):
        """Verify resend-otp rolls back and aborts if db.commit fails."""
        user = UserDB(
            id="user-456",
            name="Test Resend",
            email="resend@example.com",
            hashed_password="hash",
            is_verified=True,
        )

        mock_db = MagicMock()
        mock_query = MagicMock()
        mock_query.filter.return_value.first.return_value = user
        mock_db.query.return_value = mock_query
        mock_db.commit.side_effect = RuntimeError("DB write error")

        mock_bg_tasks = MagicMock()

        payload = ResendOtp(email="resend@example.com")
        with self.assertRaises(HTTPException) as ctx:
            resend_otp(payload, mock_bg_tasks, mock_db)

        self.assertEqual(ctx.exception.status_code, 500)
        mock_db.rollback.assert_called_once()
        mock_bg_tasks.add_task.assert_not_called()

    @patch("main.RESEND_FROM_EMAIL", "CivicFix AI <custom@civicfix.org>")
    @patch("main.RESEND_API_KEY", "re_test_key_123")
    @patch("main.requests.post")
    def test_send_resend_email_uses_configured_sender(self, mock_post):
        """Verify send_resend_email uses RESEND_FROM_EMAIL and RESEND_API_KEY."""
        mock_resp = MagicMock()
        mock_resp.ok = True
        mock_resp.status_code = 200
        mock_post.return_value = mock_resp

        send_resend_email("recipient@example.com", "Test Subject", "Test Body")

        mock_post.assert_called_once()
        args, kwargs = mock_post.call_args
        self.assertEqual(args[0], "https://api.resend.com/emails")
        self.assertEqual(kwargs["headers"]["Authorization"], "Bearer re_test_key_123")
        self.assertEqual(kwargs["json"]["from"], "CivicFix AI <custom@civicfix.org>")
        self.assertEqual(kwargs["json"]["to"], ["recipient@example.com"])
        self.assertEqual(kwargs["json"]["subject"], "Test Subject")
        self.assertEqual(kwargs["json"]["text"], "Test Body")

    @patch("main.RESEND_API_KEY", None)
    def test_send_resend_email_raises_if_api_key_missing(self):
        """Verify send_resend_email raises error when RESEND_API_KEY is not configured."""
        with self.assertRaises(RuntimeError) as ctx:
            send_resend_email("recipient@example.com", "Subject", "Body")
        self.assertIn("RESEND_API_KEY is not configured", str(ctx.exception))


if __name__ == "__main__":
    unittest.main()
