"""Add user-owned analysis history and independent detector findings.

Revision ID: 0004_analysis_history
Revises: 0003_comment_replies
"""

from alembic import op

from app.models import AnalysisFinding, AnalysisRun

revision = "0004_analysis_history"
down_revision = "0003_comment_replies"
branch_labels = None
depends_on = None


def upgrade() -> None:
    bind = op.get_bind()
    AnalysisRun.__table__.create(bind=bind, checkfirst=True)
    AnalysisFinding.__table__.create(bind=bind, checkfirst=True)


def downgrade() -> None:
    bind = op.get_bind()
    AnalysisFinding.__table__.drop(bind=bind, checkfirst=True)
    AnalysisRun.__table__.drop(bind=bind, checkfirst=True)
