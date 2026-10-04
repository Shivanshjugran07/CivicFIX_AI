"""Add final_priority and human_review_required to complaint_ai_reviews."""

from alembic import op
import sqlalchemy as sa

revision = "0004_priority_review"
down_revision = "0003_complaint_ai_reviews"
branch_labels = None
depends_on = None


def upgrade() -> None:
    conn = op.get_bind()
    inspector = sa.inspect(conn)
    cols = [c["name"] for c in inspector.get_columns("complaint_ai_reviews")]
    if "final_priority" not in cols:
        op.add_column("complaint_ai_reviews", sa.Column("final_priority", sa.String(), nullable=True))
    if "human_review_required" not in cols:
        op.add_column("complaint_ai_reviews", sa.Column("human_review_required", sa.Boolean(), nullable=True))


def downgrade() -> None:
    conn = op.get_bind()
    inspector = sa.inspect(conn)
    cols = [c["name"] for c in inspector.get_columns("complaint_ai_reviews")]
    if "human_review_required" in cols:
        op.drop_column("complaint_ai_reviews", "human_review_required")
    if "final_priority" in cols:
        op.drop_column("complaint_ai_reviews", "final_priority")
