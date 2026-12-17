"""Trip coordination, expenses recorded offline and private travel documents."""
from alembic import op
import sqlalchemy as sa

revision = "0004_travel"
down_revision = "0003_together"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("trips", sa.Column("coordination", sa.JSON(), nullable=True))
    op.create_table("travel_documents",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("trip_id", sa.String(32), sa.ForeignKey("trips.id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.String(32), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("title", sa.String(120), nullable=False),
        sa.Column("mime", sa.String(32), nullable=False),
        sa.Column("shared", sa.Boolean(), nullable=False),
        sa.Column("reminder", sa.DateTime(), nullable=True))
    op.create_index("ix_travel_docs_trip", "travel_documents", ["trip_id"])
    op.add_column("expenses", sa.Column("scope", sa.String(16), nullable=False, server_default="group"))
    op.add_column("expenses", sa.Column("request_key", sa.String(100), nullable=True))
    op.create_index("uq_expense_request", "expenses", ["request_key"], unique=True)


def downgrade():
    op.drop_index("uq_expense_request", table_name="expenses")
    op.drop_column("expenses", "scope")
    op.drop_column("expenses", "request_key")
    op.drop_table("travel_documents")
    op.drop_column("trips", "coordination")
