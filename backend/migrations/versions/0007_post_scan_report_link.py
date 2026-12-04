"""Add optional scan report references to existing social posts.

Revision ID: 0007_post_scan_report_link
Revises: 0006_model_feedback
"""

from alembic import op
import sqlalchemy as sa


revision = "0007_post_scan_report_link"
down_revision = "0006_model_feedback"
branch_labels = None
depends_on = None


def upgrade() -> None:
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    columns = {column["name"] for column in inspector.get_columns("posts")}
    unique_scan_report_link = any(
        constraint.get("column_names") == ["scan_report_id"]
        for constraint in inspector.get_unique_constraints("posts")
    ) or any(
        index.get("unique") and index.get("column_names") == ["scan_report_id"]
        for index in inspector.get_indexes("posts")
    )

    if "scan_report_id" not in columns or not unique_scan_report_link:
        with op.batch_alter_table("posts") as batch:
            if "scan_report_id" not in columns:
                batch.add_column(sa.Column("scan_report_id", sa.String(36), nullable=True))
                batch.create_foreign_key(
                    "fk_posts_scan_report_id_scan_reports",
                    "scan_reports",
                    ["scan_report_id"],
                    ["id"],
                    ondelete="SET NULL",
                )
            if not unique_scan_report_link:
                batch.create_unique_constraint(
                    "uq_posts_scan_report_id", ["scan_report_id"]
                )


def downgrade() -> None:
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    columns = {column["name"] for column in inspector.get_columns("posts")}
    if "scan_report_id" not in columns:
        return
    foreign_keys = {
        item.get("name") for item in inspector.get_foreign_keys("posts")
    }
    unique_constraints = {
        item.get("name") for item in inspector.get_unique_constraints("posts")
    }
    indexes = {item.get("name") for item in inspector.get_indexes("posts")}
    with op.batch_alter_table("posts") as batch:
        if "uq_posts_scan_report_id" in unique_constraints:
            batch.drop_constraint("uq_posts_scan_report_id", type_="unique")
        elif "uq_posts_scan_report_id" in indexes:
            batch.drop_index("uq_posts_scan_report_id")
        if "fk_posts_scan_report_id_scan_reports" in foreign_keys:
            batch.drop_constraint("fk_posts_scan_report_id_scan_reports", type_="foreignkey")
        batch.drop_column("scan_report_id")
