"""SAFAR Yaadein personal albums, grants, editions, links, jobs, exports and face profiles.

Revision ID: 0002_yaadein
Revises: 0001_baseline
Create Date: 2026-12-16 00:10:00
"""

from __future__ import annotations

from alembic import op
import sqlalchemy as sa

revision = "0002_yaadein"
down_revision = "0001_baseline"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("trips") as batch:
        batch.add_column(sa.Column("album_revision", sa.Integer(), nullable=False, server_default="1"))

    with op.batch_alter_table("photos") as batch:
        batch.add_column(sa.Column("display_path", sa.String(255), nullable=False, server_default=""))
        batch.add_column(sa.Column("state", sa.String(16), nullable=False, server_default="pending"))
        batch.add_column(sa.Column("category", sa.String(24), nullable=False, server_default="unreviewed"))
        batch.add_column(sa.Column("export_allowed", sa.Boolean(), nullable=False, server_default=sa.false()))
        batch.add_column(sa.Column("analysis_version", sa.Integer(), nullable=False, server_default="0"))
        batch.add_column(sa.Column("version", sa.Integer(), nullable=False, server_default="1"))
        batch.add_column(sa.Column("deleted_at", sa.DateTime(), nullable=True))
        batch.add_column(sa.Column("batch_id", sa.String(32), nullable=False, server_default=""))
        batch.add_column(sa.Column("suggested_audience", sa.JSON(), nullable=False, server_default="[]"))
        batch.add_column(sa.Column("suggested_bucket", sa.String(32), nullable=False, server_default="check_these"))
        batch.add_column(sa.Column("suspend_reason", sa.String(200), nullable=False, server_default=""))

    op.create_index("ix_photos_state", "photos", ["state"])
    op.create_index("ix_photos_batch_id", "photos", ["batch_id"])

    with op.batch_alter_table("notifications") as batch:
        batch.add_column(sa.Column("dedupe_key", sa.String(128), nullable=True))
        batch.create_unique_constraint("uq_notifications_dedupe_key", ["dedupe_key"])

    op.create_table(
        "photo_grants",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("photo_id", sa.String(32), sa.ForeignKey("photos.id", ondelete="CASCADE"), nullable=False),
        sa.Column("member_id", sa.String(32), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("trip_id", sa.String(32), sa.ForeignKey("trips.id", ondelete="CASCADE"), nullable=False),
        sa.Column("reason", sa.String(32), nullable=False, server_default="manual"),
        sa.Column("confirmed_by", sa.String(32), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("confirmed_at", sa.DateTime(), nullable=False),
        sa.Column("revoked_at", sa.DateTime(), nullable=True),
        sa.UniqueConstraint("photo_id", "member_id", name="uq_photo_grant"),
    )
    op.create_index("ix_photo_grants_photo_id", "photo_grants", ["photo_id"])
    op.create_index("ix_photo_grants_member_id", "photo_grants", ["member_id"])
    op.create_index("ix_photo_grants_trip_id", "photo_grants", ["trip_id"])
    op.create_index("ix_photo_grants_member_photo", "photo_grants", ["member_id", "photo_id"])

    op.create_table(
        "photo_preferences",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("member_id", sa.String(32), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("photo_id", sa.String(32), sa.ForeignKey("photos.id", ondelete="CASCADE"), nullable=False),
        sa.Column("hidden", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("favorite", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("updated_at", sa.DateTime(), nullable=False),
        sa.UniqueConstraint("member_id", "photo_id", name="uq_photo_preference"),
    )
    op.create_index("ix_photo_preferences_member_id", "photo_preferences", ["member_id"])
    op.create_index("ix_photo_preferences_photo_id", "photo_preferences", ["photo_id"])

    op.create_table(
        "photo_feedback",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("photo_id", sa.String(32), sa.ForeignKey("photos.id", ondelete="CASCADE"), nullable=False),
        sa.Column("trip_id", sa.String(32), sa.ForeignKey("trips.id", ondelete="CASCADE"), nullable=False),
        sa.Column("reporter_id", sa.String(32), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("kind", sa.String(24), nullable=False),
        sa.Column("note", sa.String(400), nullable=False, server_default=""),
        sa.Column("resolved_at", sa.DateTime(), nullable=True),
        sa.Column("created_at", sa.DateTime(), nullable=False),
    )
    op.create_index("ix_photo_feedback_photo_id", "photo_feedback", ["photo_id"])
    op.create_index("ix_photo_feedback_trip_id", "photo_feedback", ["trip_id"])

    op.create_table(
        "album_editions",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("trip_id", sa.String(32), sa.ForeignKey("trips.id", ondelete="CASCADE"), nullable=False),
        sa.Column("member_id", sa.String(32), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("active_revision", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("state", sa.String(20), nullable=False, server_default="queued"),
        sa.Column("stage", sa.String(120), nullable=False, server_default="Queued"),
        sa.Column("progress", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("manifest_json", sa.JSON(), nullable=True),
        sa.Column("cover_override_id", sa.String(32), nullable=True),
        sa.Column("style_choice", sa.String(24), nullable=False, server_default=""),
        sa.Column("manual_order", sa.JSON(), nullable=True),
        sa.Column("error", sa.Text(), nullable=False, server_default=""),
        sa.Column("created_at", sa.DateTime(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), nullable=False),
        sa.UniqueConstraint("trip_id", "member_id", name="uq_album_edition"),
    )
    op.create_index("ix_album_editions_trip_id", "album_editions", ["trip_id"])
    op.create_index("ix_album_editions_member_id", "album_editions", ["member_id"])

    op.create_table(
        "album_links",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("opaque_id", sa.String(64), nullable=False),
        sa.Column("edition_id", sa.String(32), sa.ForeignKey("album_editions.id", ondelete="CASCADE"), nullable=False),
        sa.Column("trip_id", sa.String(32), sa.ForeignKey("trips.id", ondelete="CASCADE"), nullable=False),
        sa.Column("recipient_id", sa.String(32), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("expires_at", sa.DateTime(), nullable=True),
        sa.Column("revoked_at", sa.DateTime(), nullable=True),
        sa.Column("created_at", sa.DateTime(), nullable=False),
        sa.UniqueConstraint("opaque_id", name="uq_album_links_opaque_id"),
    )
    op.create_index("ix_album_links_opaque_id", "album_links", ["opaque_id"], unique=True)
    op.create_index("ix_album_links_edition_id", "album_links", ["edition_id"])
    op.create_index("ix_album_links_trip_id", "album_links", ["trip_id"])
    op.create_index("ix_album_links_recipient_id", "album_links", ["recipient_id"])

    op.create_table(
        "album_jobs",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("job_key", sa.String(128), nullable=False),
        sa.Column("task", sa.String(32), nullable=False),
        sa.Column("trip_id", sa.String(32), sa.ForeignKey("trips.id", ondelete="CASCADE"), nullable=False),
        sa.Column("member_id", sa.String(32), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=True),
        sa.Column("revision", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("payload_json", sa.JSON(), nullable=True),
        sa.Column("status", sa.String(16), nullable=False, server_default="queued"),
        sa.Column("attempts", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("max_attempts", sa.Integer(), nullable=False, server_default="3"),
        sa.Column("available_at", sa.DateTime(), nullable=False),
        sa.Column("lease_until", sa.DateTime(), nullable=True),
        sa.Column("error_code", sa.String(64), nullable=False, server_default=""),
        sa.Column("error_message", sa.Text(), nullable=False, server_default=""),
        sa.Column("created_at", sa.DateTime(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), nullable=False),
        sa.UniqueConstraint("job_key", name="uq_album_jobs_job_key"),
    )
    op.create_index("ix_album_jobs_job_key", "album_jobs", ["job_key"], unique=True)
    op.create_index("ix_album_jobs_task", "album_jobs", ["task"])
    op.create_index("ix_album_jobs_trip_id", "album_jobs", ["trip_id"])
    op.create_index("ix_album_jobs_member_id", "album_jobs", ["member_id"])
    op.create_index("ix_album_jobs_status", "album_jobs", ["status"])
    op.create_index("ix_album_jobs_available_at", "album_jobs", ["available_at"])
    op.create_index("ix_album_jobs_lease_until", "album_jobs", ["lease_until"])

    op.create_table(
        "album_exports",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("edition_id", sa.String(32), sa.ForeignKey("album_editions.id", ondelete="CASCADE"), nullable=False),
        sa.Column("trip_id", sa.String(32), sa.ForeignKey("trips.id", ondelete="CASCADE"), nullable=False),
        sa.Column("member_id", sa.String(32), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("revision", sa.Integer(), nullable=False),
        sa.Column("status", sa.String(16), nullable=False, server_default="queued"),
        sa.Column("file_path", sa.String(255), nullable=False, server_default=""),
        sa.Column("manifest_json", sa.JSON(), nullable=True),
        sa.Column("error", sa.Text(), nullable=False, server_default=""),
        sa.Column("created_at", sa.DateTime(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), nullable=False),
    )
    op.create_index("ix_album_exports_edition_id", "album_exports", ["edition_id"])
    op.create_index("ix_album_exports_trip_id", "album_exports", ["trip_id"])
    op.create_index("ix_album_exports_member_id", "album_exports", ["member_id"])

    op.create_table(
        "trip_face_profiles",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("trip_id", sa.String(32), sa.ForeignKey("trips.id", ondelete="CASCADE"), nullable=False),
        sa.Column("member_id", sa.String(32), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("consent_version", sa.String(32), nullable=False, server_default="v1"),
        sa.Column("encrypted_template", sa.LargeBinary(), nullable=False),
        sa.Column("model_version", sa.String(64), nullable=False),
        sa.Column("expires_at", sa.DateTime(), nullable=False),
        sa.Column("created_at", sa.DateTime(), nullable=False),
        sa.UniqueConstraint("trip_id", "member_id", name="uq_trip_face_profile"),
    )
    op.create_index("ix_trip_face_profiles_trip_id", "trip_face_profiles", ["trip_id"])
    op.create_index("ix_trip_face_profiles_member_id", "trip_face_profiles", ["member_id"])

    # Data migration defaults for legacy records:
    # 1. Quarantine photos with missing ownership or uploader no longer in trip_members.
    # 2. Mark valid legacy photos as pending with export_allowed=False; preserve original files.
    # 3. Retire legacy shared albums.
    op.execute(
        sa.text(
            """
            UPDATE photos
            SET state = 'quarantined',
                export_allowed = :exp_false,
                category = 'unreviewed',
                version = 1,
                suggested_bucket = 'check_these'
            WHERE user_id IS NULL
               OR NOT EXISTS (SELECT 1 FROM users u WHERE u.id = photos.user_id)
               OR NOT EXISTS (
                   SELECT 1 FROM trip_members tm
                   WHERE tm.trip_id = photos.trip_id AND tm.user_id = photos.user_id
               )
            """
        ).bindparams(exp_false=False)
    )
    op.execute(
        sa.text(
            """
            UPDATE photos
            SET state = 'pending',
                export_allowed = :exp_false,
                category = 'unreviewed',
                version = 1,
                suggested_bucket = 'check_these'
            WHERE state != 'quarantined'
            """
        ).bindparams(exp_false=False)
    )
    op.execute(sa.text("UPDATE albums SET status = 'retired', stage = 'Retired'"))


def downgrade() -> None:
    op.drop_table("trip_face_profiles")
    op.drop_table("album_exports")
    op.drop_table("album_jobs")
    op.drop_table("album_links")
    op.drop_table("album_editions")
    op.drop_table("photo_feedback")
    op.drop_table("photo_preferences")
    op.drop_table("photo_grants")

    with op.batch_alter_table("notifications") as batch:
        batch.drop_constraint("uq_notifications_dedupe_key", type_="unique")
        batch.drop_column("dedupe_key")

    op.drop_index("ix_photos_batch_id", table_name="photos")
    op.drop_index("ix_photos_state", table_name="photos")
    with op.batch_alter_table("photos") as batch:
        batch.drop_column("suspend_reason")
        batch.drop_column("suggested_bucket")
        batch.drop_column("suggested_audience")
        batch.drop_column("batch_id")
        batch.drop_column("deleted_at")
        batch.drop_column("version")
        batch.drop_column("analysis_version")
        batch.drop_column("export_allowed")
        batch.drop_column("category")
        batch.drop_column("state")
        batch.drop_column("display_path")

    with op.batch_alter_table("trips") as batch:
        batch.drop_column("album_revision")
