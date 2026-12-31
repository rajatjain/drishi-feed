"""Keep ranking progress across batches and backend restarts."""
from alembic import op
import sqlalchemy as sa

revision = "0015"
down_revision = "0014"


def upgrade():
    op.add_column("reading_profiles", sa.Column("completed", sa.Integer(), nullable=False, server_default="0"))
    op.add_column("reading_profiles", sa.Column("queued_at", sa.BigInteger(), nullable=False, server_default="0"))
    # Ratings after the previous run belong to a currently active run.
    op.execute("""
        UPDATE reading_profiles SET queued_at = unixepoch(), completed = (
            SELECT count(*) FROM article_ratings
            WHERE article_ratings.account_id = reading_profiles.account_id
              AND evaluated > CASE WHEN json_array_length(pending) > 0 THEN updated ELSE 0 END
        )
    """)


def downgrade():
    op.drop_column("reading_profiles", "queued_at")
    op.drop_column("reading_profiles", "completed")
