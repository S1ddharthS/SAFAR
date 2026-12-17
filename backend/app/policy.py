"""Centralized authorization policy for SAFAR Yaadein personal albums and media."""

from __future__ import annotations

from fastapi import HTTPException, status
from sqlalchemy import exists, select
from sqlalchemy.orm import Session

from app.models import Photo, PhotoGrant, PhotoPreference, TripMember, User


def current_member(db: Session, viewer: User | str, trip_id: str) -> TripMember | None:
    viewer_id = viewer.id if hasattr(viewer, "id") else str(viewer)
    return (
        db.query(TripMember)
        .filter(TripMember.trip_id == trip_id, TripMember.user_id == viewer_id)
        .first()
    )


def hidden_by(db: Session, viewer: User | str, photo_id: str) -> bool:
    viewer_id = viewer.id if hasattr(viewer, "id") else str(viewer)
    return bool(
        db.query(PhotoPreference.id)
        .filter(
            PhotoPreference.member_id == viewer_id,
            PhotoPreference.photo_id == photo_id,
            PhotoPreference.hidden.is_(True),
        )
        .first()
    )


def active_grant(db: Session, photo_id: str, viewer: User | str) -> PhotoGrant | None:
    viewer_id = viewer.id if hasattr(viewer, "id") else str(viewer)
    return (
        db.query(PhotoGrant)
        .filter(
            PhotoGrant.photo_id == photo_id,
            PhotoGrant.member_id == viewer_id,
            PhotoGrant.revoked_at.is_(None),
        )
        .first()
    )


def allowed(db: Session, viewer: User | str, photo: Photo | None, action: str) -> bool:
    """Authoritative single decision rule for manage, view, and export actions."""
    viewer_id = viewer.id if hasattr(viewer, "id") else str(viewer)
    if photo is None or photo.deleted or not current_member(db, viewer_id, photo.trip_id):
        return False
    if action == "manage":
        return viewer_id == photo.uploader_id
    if action not in {"view", "export"} or photo.state != "approved":
        return False
    if hidden_by(db, viewer_id, photo.id) or not active_grant(db, photo.id, viewer_id):
        return False
    return action == "view" or bool(photo.export_allowed)


def permitted_photos_query(db: Session, viewer: User | str, trip_id: str, action: str = "view"):
    """Single SQL query equivalent to allowed() for lists, gallery, covers, and batch jobs."""
    viewer_id = viewer.id if hasattr(viewer, "id") else str(viewer)
    is_member_expr = exists(
        select(1).where(TripMember.trip_id == trip_id, TripMember.user_id == viewer_id)
    )
    q = db.query(Photo).filter(
        Photo.trip_id == trip_id,
        Photo.deleted_at.is_(None),
        is_member_expr,
    )
    if action == "manage":
        return q.filter(Photo.user_id == viewer_id)
    if action not in {"view", "export"}:
        return q.filter(False)
    has_grant = exists(
        select(1).where(
            PhotoGrant.photo_id == Photo.id,
            PhotoGrant.member_id == viewer_id,
            PhotoGrant.trip_id == trip_id,
            PhotoGrant.revoked_at.is_(None),
        )
    )
    is_hidden = exists(
        select(1).where(
            PhotoPreference.photo_id == Photo.id,
            PhotoPreference.member_id == viewer_id,
            PhotoPreference.hidden.is_(True),
        )
    )
    q = q.filter(Photo.state == "approved", has_grant, ~is_hidden)
    if action == "export":
        q = q.filter(Photo.export_allowed.is_(True))
    return q


def require_photo_access(db: Session, viewer: User, photo_id: str, action: str) -> Photo:
    """Resolve photo and enforce policy; foreign or unauthorized resources return 404."""
    photo = db.get(Photo, photo_id)
    if not allowed(db, viewer, photo, action):
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Photo not found")
    assert photo is not None
    return photo


def verify_trip_recipients(db: Session, trip_id: str, recipient_ids: list[str]) -> list[str]:
    """Validate that every recipient ID is a current member of the given trip."""
    unique = list(dict.fromkeys(recipient_ids))
    if not unique:
        return []
    members = {
        m.user_id
        for m in db.query(TripMember)
        .filter(TripMember.trip_id == trip_id, TripMember.user_id.in_(unique))
        .all()
    }
    missing = [uid for uid in unique if uid not in members]
    if missing:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "All recipients must be current members of this trip",
        )
    return unique
