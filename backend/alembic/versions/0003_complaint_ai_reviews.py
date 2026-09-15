"""Create complaint_ai_reviews table for Phase 8A human review infrastructure."""

from alembic import op
import sqlalchemy as sa

revision = "0003_complaint_ai_reviews"
down_revision = "0002_password_reset_fields"
branch_labels = None
depends_on = None


def upgrade() -> None:
    conn = op.get_bind()
    inspector = sa.inspect(conn)
    tables = inspector.get_table_names()
    if "complaint_ai_reviews" not in tables:
        op.create_table(
        "complaint_ai_reviews",
        sa.Column("id", sa.String(), primary_key=True, nullable=False),
        sa.Column("complaint_id", sa.String(), nullable=False, index=True),
        sa.Column("status", sa.String(), nullable=False, default="PENDING", index=True),
        sa.Column("reason", sa.String(), nullable=False),
        sa.Column("created_at", sa.DateTime(), nullable=False),
        sa.Column("assigned_at", sa.DateTime(), nullable=True),
        sa.Column("reviewed_at", sa.DateTime(), nullable=True),
        sa.Column("reviewer_id", sa.String(), nullable=True, index=True),
        sa.Column("reviewer_role", sa.String(), nullable=True),
        sa.Column("ai_category", sa.String(), nullable=False),
        sa.Column("final_category", sa.String(), nullable=True),
        sa.Column("ai_severity", sa.String(), nullable=False),
        sa.Column("final_severity", sa.String(), nullable=True),
        sa.Column("ai_confidence", sa.Float(), nullable=False, default=0.0),
        sa.Column("human_confidence", sa.Float(), nullable=True),
        sa.Column("ai_reasoning_decision", sa.String(), nullable=True),
        sa.Column("final_decision", sa.String(), nullable=True),
        sa.Column("ai_feature_snapshot", sa.Text(), nullable=True),
        sa.Column("model_version", sa.String(), nullable=False, default="civicfix_yolov8n_candidate1"),
        sa.Column("validation_version", sa.String(), nullable=False, default="unified_v1"),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("outcome", sa.String(), nullable=True),
        sa.Column("correction_source", sa.String(), nullable=True),
        sa.Column("audit_metadata", sa.Text(), nullable=True),
    )


def downgrade() -> None:
    op.drop_table("complaint_ai_reviews")
