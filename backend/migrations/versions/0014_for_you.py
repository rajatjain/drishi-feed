"""Opt-in reading profiles and cached article ratings."""
from alembic import op
import sqlalchemy as sa

revision = "0014"
down_revision = "0013"


def upgrade():
    op.create_table("reading_profiles",
        sa.Column("account_id", sa.String(36), sa.ForeignKey("accounts.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("preferences", sa.Text(), nullable=False),
        sa.Column("worker_digest", sa.String(64), nullable=False, unique=True),
        sa.Column("interests", sa.Text(), nullable=False),
        sa.Column("learned_at", sa.BigInteger(), nullable=False),
        sa.Column("updated", sa.BigInteger(), nullable=False),
        sa.Column("pending", sa.JSON(), nullable=False),
        sa.Column("lease", sa.String(36)),
        sa.Column("deadline", sa.BigInteger(), nullable=False),
        sa.Column("attempts", sa.Integer(), nullable=False))
    op.create_table("article_ratings",
        sa.Column("article_id", sa.String(36), sa.ForeignKey("articles.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("account_id", sa.String(36), sa.ForeignKey("reading_profiles.account_id", ondelete="CASCADE"),
                  nullable=False, index=True),
        sa.Column("body_bytes", sa.BigInteger(), nullable=False),
        sa.Column("assessment", sa.JSON(), nullable=False),
        sa.Column("relevance", sa.Float(), nullable=False),
        sa.Column("reason", sa.Text(), nullable=False),
        sa.Column("evaluated", sa.BigInteger(), nullable=False))


def downgrade():
    op.drop_table("article_ratings")
    op.drop_table("reading_profiles")
