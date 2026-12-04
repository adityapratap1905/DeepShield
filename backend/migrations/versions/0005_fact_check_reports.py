"""Add fact-check reports, candidate claims, and retrieved sources.

Revision ID: 0005_fact_check_reports
Revises: 0004_analysis_history
"""

from alembic import op

from app.models import EvidenceSource, FactCheckClaim, FactCheckReport

revision = "0005_fact_check_reports"
down_revision = "0004_analysis_history"
branch_labels = None
depends_on = None


def upgrade() -> None:
    bind = op.get_bind()
    FactCheckReport.__table__.create(bind=bind, checkfirst=True)
    FactCheckClaim.__table__.create(bind=bind, checkfirst=True)
    EvidenceSource.__table__.create(bind=bind, checkfirst=True)


def downgrade() -> None:
    bind = op.get_bind()
    EvidenceSource.__table__.drop(bind=bind, checkfirst=True)
    FactCheckClaim.__table__.drop(bind=bind, checkfirst=True)
    FactCheckReport.__table__.drop(bind=bind, checkfirst=True)
