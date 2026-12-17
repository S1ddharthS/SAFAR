"""Default trip members to travelling together and distinguish host reports."""
from alembic import op
import sqlalchemy as sa

revision = "0003_together"
down_revision = "0002_yaadein"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("trip_members", sa.Column("independent", sa.Boolean(), nullable=False, server_default=sa.false()))
    op.add_column("stop_visits", sa.Column("via_host", sa.Boolean(), nullable=False, server_default=sa.false()))


def downgrade():
    op.drop_column("stop_visits", "via_host")
    op.drop_column("trip_members", "independent")
