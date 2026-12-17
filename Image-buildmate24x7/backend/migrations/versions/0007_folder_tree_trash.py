"""Track folder-tree trash batches for atomic recovery."""
from alembic import op
import sqlalchemy as sa

revision = "0007_folder_tree_trash"
down_revision = "0006_audit_events"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("folders", sa.Column("deleted_group_id", sa.Uuid(), nullable=True))
    op.add_column("assets", sa.Column("deleted_group_id", sa.Uuid(), nullable=True))
    op.create_index("ix_folders_deleted_group_id", "folders", ["deleted_group_id"])
    op.create_index("ix_assets_deleted_group_id", "assets", ["deleted_group_id"])


def downgrade() -> None:
    op.drop_index("ix_assets_deleted_group_id", table_name="assets")
    op.drop_index("ix_folders_deleted_group_id", table_name="folders")
    op.drop_column("assets", "deleted_group_id")
    op.drop_column("folders", "deleted_group_id")
