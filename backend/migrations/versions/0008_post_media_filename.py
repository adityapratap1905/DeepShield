"""Preserve a filename on uploaded social media rows.

Revision ID: 0008_post_media_filename
Revises: 0007_post_scan_report_link
"""

from alembic import op
import sqlalchemy as sa


revision = "0008_post_media_filename"
down_revision = "0007_post_scan_report_link"
branch_labels = None
depends_on = None


def upgrade() -> None:
    bind = op.get_bind()
    columns = {column["name"] for column in sa.inspect(bind).get_columns("post_media")}
    if "filename" not in columns:
        op.add_column(
            "post_media",
            sa.Column("filename", sa.String(255), nullable=False, server_default="upload"),
        )


def downgrade() -> None:
    bind = op.get_bind()
    columns = {column["name"] for column in sa.inspect(bind).get_columns("post_media")}
    if "filename" in columns:
        with op.batch_alter_table("post_media") as batch:
            batch.drop_column("filename")
