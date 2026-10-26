"""
CivicFix AI — Officer Management, Category Permissions & Audit Backend Verification Suite.
Verifies:
1. User & Role Management endpoints (/admin/users, /admin/users/{id}/role, /admin/users/{id}/status)
2. Officer Management & Category Permissions (/admin/officers, /admin/officers/{id}/categories, /admin/officers/{id}/status)
3. Category-based assignment validation on /complaints/{id}/assign
4. Audit log recording and retrieval on /admin/audit-logs
5. RBAC enforcement (citizen blocked with 403, municipality/admin accepted)
"""

import unittest
import secrets
from datetime import datetime
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool
from fastapi.testclient import TestClient

from main import (
    app,
    Base,
    ComplaintDB,
    DepartmentDB,
    OfficerDB,
    UserDB,
    AuditLogDB,
    get_db,
    hash_password,
    create_access_token,
)

TEST_DB_URL = "sqlite:///:memory:"
test_engine = create_engine(TEST_DB_URL, connect_args={"check_same_thread": False}, poolclass=StaticPool)
TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=test_engine)


def override_get_db():
    db = TestingSessionLocal()
    try:
        yield db
    finally:
        db.close()


class TestOfficerManagement(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        Base.metadata.create_all(bind=test_engine)
        app.dependency_overrides[get_db] = override_get_db
        cls.client = TestClient(app)
        cls.db = TestingSessionLocal()

        # Seed users
        cls.admin_pass = secrets.token_urlsafe(16)
        cls.citizen_pass = secrets.token_urlsafe(16)

        cls.admin_user = UserDB(
            id="usr_admin_mgmt_01",
            name="Admin User",
            email="admin_mgmt@civicfix.test",
            hashed_password=hash_password(cls.admin_pass),
            role="admin",
            is_verified=True,
            is_active=True,
        )
        cls.db.add(cls.admin_user)

        cls.citizen_user = UserDB(
            id="usr_citizen_mgmt_01",
            name="Citizen Jane",
            email="citizen_mgmt@civicfix.test",
            hashed_password=hash_password(cls.citizen_pass),
            role="citizen",
            is_verified=True,
            is_active=True,
        )
        cls.db.add(cls.citizen_user)

        # Seed Department
        cls.dept_roads = DepartmentDB(id="dept_roads_01", name="Roads & Infrastructure")
        cls.dept_sanitation = DepartmentDB(id="dept_san_01", name="Sanitation & Waste")
        cls.db.add(cls.dept_roads)
        cls.db.add(cls.dept_sanitation)

        # Seed Officers
        cls.officer_pothole_only = OfficerDB(
            id="off_pothole_01",
            name="Officer Rajesh (Roads)",
            phone="9876543210",
            department_id="dept_roads_01",
            assigned_categories='["Pothole / Road Damage"]',
            is_active=True,
        )
        cls.db.add(cls.officer_pothole_only)

        cls.officer_sanitation_only = OfficerDB(
            id="off_san_01",
            name="Officer Suresh (Waste)",
            phone="9876543211",
            department_id="dept_san_01",
            assigned_categories='["Garbage / Waste"]',
            is_active=True,
        )
        cls.db.add(cls.officer_sanitation_only)

        # Seed Complaint
        cls.complaint_pothole = ComplaintDB(
            id="CFX-MGMT-POTHOLE-01",
            category="Pothole / Road Damage",
            severity="High",
            status="Submitted",
            location="MG Road, Sector 4",
            latitude=28.4595,
            longitude=77.0266,
            road_damage_score=85,
            reported_at=datetime.utcnow(),
        )
        cls.db.add(cls.complaint_pothole)

        cls.db.commit()

        # Auth tokens
        cls.admin_token = create_access_token({"sub": cls.admin_user.id})
        cls.citizen_token = create_access_token({"sub": cls.citizen_user.id})

    @classmethod
    def tearDownClass(cls):
        cls.db.close()
        Base.metadata.drop_all(bind=test_engine)

    def test_01_citizen_blocked_from_admin_endpoints(self):
        headers = {"Authorization": f"Bearer {self.citizen_token}"}
        resp = self.client.get("/admin/users", headers=headers)
        self.assertEqual(resp.status_code, 403)

        resp2 = self.client.get("/admin/audit-logs", headers=headers)
        self.assertEqual(resp2.status_code, 403)

    def test_02_admin_lists_users(self):
        headers = {"Authorization": f"Bearer {self.admin_token}"}
        resp = self.client.get("/admin/users", headers=headers)
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertIsInstance(data, list)
        emails = [u["email"] for u in data]
        self.assertIn("admin_mgmt@civicfix.test", emails)
        self.assertIn("citizen_mgmt@civicfix.test", emails)

    def test_03_update_user_role_and_status(self):
        headers = {"Authorization": f"Bearer {self.admin_token}"}
        # Update citizen to reviewer
        resp = self.client.patch(
            f"/admin/users/{self.citizen_user.id}/role",
            json={"role": "reviewer"},
            headers=headers,
        )
        self.assertEqual(resp.status_code, 200)
        self.assertEqual(resp.json()["role"], "reviewer")

        # Invalid role rejected
        resp_inv = self.client.patch(
            f"/admin/users/{self.citizen_user.id}/role",
            json={"role": "super_god_mode"},
            headers=headers,
        )
        self.assertEqual(resp_inv.status_code, 400)

        # Toggle status
        resp_stat = self.client.patch(
            f"/admin/users/{self.citizen_user.id}/status",
            json={"is_active": False},
            headers=headers,
        )
        self.assertEqual(resp_stat.status_code, 200)
        self.assertFalse(resp_stat.json()["is_active"])

    def test_04_list_officers_returns_categories_and_active_flag(self):
        headers = {"Authorization": f"Bearer {self.admin_token}"}
        resp = self.client.get("/admin/officers", headers=headers)
        self.assertEqual(resp.status_code, 200)
        officers = resp.json()
        self.assertGreaterEqual(len(officers), 2)
        pothole_off = next(o for o in officers if o["id"] == "off_pothole_01")
        self.assertIn("Pothole / Road Damage", pothole_off["assigned_categories"])
        self.assertTrue(pothole_off["is_active"])

    def test_05_update_officer_categories(self):
        headers = {"Authorization": f"Bearer {self.admin_token}"}
        # Grant pothole officer waterlogging permissions too
        resp = self.client.patch(
            "/admin/officers/off_pothole_01/categories",
            json={"categories": ["Pothole / Road Damage", "Waterlogging / Drainage"]},
            headers=headers,
        )
        self.assertEqual(resp.status_code, 200)
        data = resp.json()
        self.assertIn("Pothole / Road Damage", data["assigned_categories"])
        self.assertIn("Waterlogging / Drainage", data["assigned_categories"])

    def test_06_assignment_category_validation(self):
        headers = {"Authorization": f"Bearer {self.admin_token}"}
        # Attempt to assign Sanitation officer (Garbage only) to Pothole complaint
        resp = self.client.patch(
            "/complaints/CFX-MGMT-POTHOLE-01/assign",
            json={"officer_id": "off_san_01"},
            headers=headers,
        )
        self.assertEqual(resp.status_code, 422)
        self.assertIn("does not have permission for category", resp.json()["detail"])

        # Attempt to assign Roads officer (Pothole permitted) -> Success
        resp2 = self.client.patch(
            "/complaints/CFX-MGMT-POTHOLE-01/assign",
            json={"officer_id": "off_pothole_01"},
            headers=headers,
        )
        self.assertEqual(resp2.status_code, 200)
        data2 = resp2.json()
        self.assertEqual(data2["assigned_officer_id"], "off_pothole_01")
        self.assertEqual(data2["status"], "In Progress")

    def test_07_deactivated_officer_cannot_be_assigned(self):
        headers = {"Authorization": f"Bearer {self.admin_token}"}
        # Deactivate pothole officer
        self.client.patch(
            "/admin/officers/off_pothole_01/status",
            json={"is_active": False},
            headers=headers,
        )

        # Attempt assignment
        resp = self.client.patch(
            "/complaints/CFX-MGMT-POTHOLE-01/assign",
            json={"officer_id": "off_pothole_01"},
            headers=headers,
        )
        self.assertEqual(resp.status_code, 422)
        self.assertIn("is deactivated", resp.json()["detail"])

        # Reactivate
        self.client.patch(
            "/admin/officers/off_pothole_01/status",
            json={"is_active": True},
            headers=headers,
        )

    def test_08_audit_logs_persisted_and_retrievable(self):
        headers = {"Authorization": f"Bearer {self.admin_token}"}
        resp = self.client.get("/admin/audit-logs", headers=headers)
        self.assertEqual(resp.status_code, 200)
        logs = resp.json()
        self.assertIsInstance(logs, list)
        self.assertGreater(len(logs), 0)

        actions = [log["action"] for log in logs]
        self.assertIn("ROLE_CHANGE", actions)
        self.assertIn("CATEGORY_PERMISSION_UPDATE", actions)
        self.assertIn("COMPLAINT_ASSIGNMENT", actions)


if __name__ == "__main__":
    unittest.main()
