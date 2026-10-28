"""Add performance indexes for complaints and notifications.

Revision ID: 0006_performance_indexes
Revises: 0005_officer_management_and_audit
Create Date: 2026-10-28
"""

from alembic import op
import sqlalchemy as sa

revision = "0006_performance_indexes"
down_revision = "0005_officer_management_and_audit"
branch_labels = None
depends_on = None


def upgrade() -> None:
    conn = op.get_bind()
    inspector = sa.inspect(conn)

    # 1. Indexes on complaints table
    if "complaints" in inspector.get_table_names():
        existing_indexes = {i["name"] for i in inspector.get_indexes("complaints")}
        if "ix_complaints_reported_at" not in existing_indexes:
            op.create_index(
                "ix_complaints_reported_at",
                "complaints",
                ["reported_at"],
            )
        if "ix_complaints_reporter_user_id" not in existing_indexes:
            op.create_index(
                "ix_complaints_reporter_user_id",
                "complaints",
                ["reporter_user_id"],
            )
        if "ix_complaints_status" not in existing_indexes:
            op.create_index(
                "ix_complaints_status",
                "complaints",
                ["status"],
            )

    # 2. Composite index on notifications table (user_id, is_read)
    if "notifications" in inspector.get_table_names():
        existing_notif_indexes = {i["name"] for i in inspector.get_indexes("notifications")}
        if "ix_notifications_user_id_is_read" not in existing_notif_indexes:
            op.create_index(
                "ix_notifications_user_id_is_read",
                "notifications",
                ["user_id", "is_read"],
            )


def downgrade() -> None:
    conn = op.get_bind()
    inspector = sa.inspect(conn)

    if "notifications" in inspector.get_table_names():
        existing_notif_indexes = {i["name"] for i in inspector.get_indexes("notifications")}
        if "ix_notifications_user_id_is_read" in existing_notif_indexes:
            op.drop_index("ix_notifications_user_id_is_read", table_name="notifications")

    if "complaints" in inspector.get_table_names():
        existing_indexes = {i["name"] for i in inspector.get_indexes("complaints")}
        if "ix_complaints_status" in existing_indexes:
            op.drop_index("ix_complaints_status", table_name="complaints")
        if "ix_complaints_reporter_user_id" in existing_indexes:
            op.drop_index("ix_complaints_reporter_user_id", table_name="complaints")
        if "ix_complaints_reported_at" in existing_indexes:
            op.drop_index("ix_complaints_reported_at", table_name="complaints")
