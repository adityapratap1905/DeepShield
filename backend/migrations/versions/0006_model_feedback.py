"""Add opt-in user feedback for photo model review."""

from alembic import op

from app.models import ModelFeedback

revision = "0006_model_feedback"
down_revision = "0005_fact_check_reports"
branch_labels = None
depends_on = None


def upgrade() -> None:
    ModelFeedback.__table__.create(bind=op.get_bind(), checkfirst=True)


def downgrade() -> None:
    ModelFeedback.__table__.drop(bind=op.get_bind(), checkfirst=True)
