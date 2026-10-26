"""Add officer category permissions, user active status, and audit_logs table."""

from alembic import op
import sqlalchemy as sa

revision = "0005_officer_management_and_audit"
down_revision = "0004_priority_review"
branch_labels = None
depends_on = None


def upgrade() -> None:
    conn = op.get_bind()
    inspector = sa.inspect(conn)

    # 0. Ensure alembic_version can store revision identifiers up to 64 chars on PostgreSQL
    if conn.dialect.name == "postgresql":
        conn.execute(sa.text("ALTER TABLE alembic_version ALTER COLUMN version_num TYPE VARCHAR(64)"))

    # 1. Update officers table
    if "officers" in inspector.get_table_names():
        officer_cols = [c["name"] for c in inspector.get_columns("officers")]
        if "assigned_categories" not in officer_cols:
            op.add_column("officers", sa.Column("assigned_categories", sa.Text(), nullable=True))
        if "user_id" not in officer_cols:
            op.add_column("officers", sa.Column("user_id", sa.String(), nullable=True))
        if "is_active" not in officer_cols:
            op.add_column("officers", sa.Column("is_active", sa.Boolean(), nullable=True, server_default=sa.text("true")))

    # 2. Update users table
    if "users" in inspector.get_table_names():
        user_cols = [c["name"] for c in inspector.get_columns("users")]
        if "department_id" not in user_cols:
            op.add_column("users", sa.Column("department_id", sa.String(), nullable=True))
        if "is_active" not in user_cols:
            op.add_column("users", sa.Column("is_active", sa.Boolean(), nullable=True, server_default=sa.text("true")))

    # 3. Create audit_logs table
    if "audit_logs" not in inspector.get_table_names():
        op.create_table(
            "audit_logs",
            sa.Column("id", sa.String(), primary_key=True),
            sa.Column("action", sa.String(), nullable=False),
            sa.Column("actor_id", sa.String(), nullable=False),
            sa.Column("actor_email", sa.String(), nullable=True),
            sa.Column("target_id", sa.String(), nullable=True),
            sa.Column("target_type", sa.String(), nullable=True),
            sa.Column("details", sa.Text(), nullable=True),
            sa.Column("created_at", sa.DateTime(), nullable=False, server_default=sa.func.now()),
        )
        op.create_index("ix_audit_logs_action", "audit_logs", ["action"])
        op.create_index("ix_audit_logs_actor_id", "audit_logs", ["actor_id"])
        op.create_index("ix_audit_logs_target_id", "audit_logs", ["target_id"])


def downgrade() -> None:
    conn = op.get_bind()
    inspector = sa.inspect(conn)

    # 1. Drop audit_logs
    if "audit_logs" in inspector.get_table_names():
        op.drop_table("audit_logs")

    # 2. Drop user columns
    if "users" in inspector.get_table_names():
        user_cols = [c["name"] for c in inspector.get_columns("users")]
        if "is_active" in user_cols:
            op.drop_column("users", "is_active")
        if "department_id" in user_cols:
            op.drop_column("users", "department_id")

    # 3. Drop officer columns
    if "officers" in inspector.get_table_names():
        officer_cols = [c["name"] for c in inspector.get_columns("officers")]
        if "is_active" in officer_cols:
            op.drop_column("officers", "is_active")
        if "user_id" in officer_cols:
            op.drop_column("officers", "user_id")
        if "assigned_categories" in officer_cols:
            op.drop_column("officers", "assigned_categories")
