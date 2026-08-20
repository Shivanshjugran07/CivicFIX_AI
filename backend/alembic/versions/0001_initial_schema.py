"""Create CivicFix schema for Supabase PostgreSQL."""

from alembic import op
import sqlalchemy as sa

revision = "0001_initial_schema"
down_revision = None
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "complaints",
        sa.Column("id", sa.String(), primary_key=True),
        sa.Column("category", sa.String(), nullable=False),
        sa.Column("severity", sa.String(), nullable=False, server_default="Medium"),
        sa.Column("status", sa.String(), nullable=False, server_default="Submitted"),
        sa.Column("location", sa.String(), nullable=False),
        sa.Column("latitude", sa.Float(), nullable=False),
        sa.Column("longitude", sa.Float(), nullable=False),
        sa.Column("road_damage_score", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("image_hash", sa.String(), nullable=True),
        sa.Column("image_storage_path", sa.String(), nullable=True),
        sa.Column("duplicate_of_complaint_id", sa.String(), nullable=True),
        sa.Column("corroboration_count", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("assigned_department_id", sa.String(), nullable=True),
        sa.Column("assigned_officer_id", sa.String(), nullable=True),
        sa.Column("reporter_user_id", sa.String(), nullable=True),
        sa.Column("reported_at", sa.DateTime(), nullable=False),
    )
    op.create_index("ix_complaints_id", "complaints", ["id"])
    op.create_index("ix_complaints_duplicate_of_complaint_id", "complaints", ["duplicate_of_complaint_id"])
    op.create_table(
        "notifications",
        sa.Column("id", sa.String(), primary_key=True),
        sa.Column("user_id", sa.String(), nullable=False),
        sa.Column("complaint_id", sa.String(), nullable=False),
        sa.Column("message", sa.String(), nullable=False),
        sa.Column("is_read", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("created_at", sa.DateTime(), nullable=False),
    )
    op.create_index("ix_notifications_id", "notifications", ["id"])
    op.create_index("ix_notifications_user_id", "notifications", ["user_id"])
    op.create_table("departments", sa.Column("id", sa.String(), primary_key=True), sa.Column("name", sa.String(), nullable=False, unique=True))
    op.create_index("ix_departments_id", "departments", ["id"])
    op.create_table("officers", sa.Column("id", sa.String(), primary_key=True), sa.Column("name", sa.String(), nullable=False), sa.Column("phone", sa.String(), nullable=True), sa.Column("department_id", sa.String(), nullable=False))
    op.create_index("ix_officers_id", "officers", ["id"])
    op.create_table(
        "users",
        sa.Column("id", sa.String(), primary_key=True),
        sa.Column("name", sa.String(), nullable=False),
        sa.Column("email", sa.String(), nullable=False, unique=True),
        sa.Column("hashed_password", sa.String(), nullable=False),
        sa.Column("is_verified", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("otp_code", sa.String(), nullable=True),
        sa.Column("otp_expires_at", sa.DateTime(), nullable=True),
        sa.Column("fcm_token", sa.String(), nullable=True),
        sa.Column("role", sa.String(), nullable=False, server_default="citizen"),
        sa.Column("created_at", sa.DateTime(), nullable=False),
    )
    op.create_index("ix_users_id", "users", ["id"])
    op.create_index("ix_users_email", "users", ["email"])


def downgrade() -> None:
    op.drop_table("users")
    op.drop_table("officers")
    op.drop_table("departments")
    op.drop_table("notifications")
    op.drop_table("complaints")
