import json
import logging
import uuid
from datetime import datetime
from io import BytesIO
from typing import Literal

from fastapi import (
    APIRouter,
    Depends,
    File,
    Form,
    HTTPException,
    Query,
    Response,
    UploadFile,
    status,
)
from PIL import Image
from sqlalchemy import case
from sqlalchemy.orm import Session

from app import geo, policy, worker
from app.auth import current_user, require_member
from app.db import get_db
from app.models import (
    AlbumEdition,
    AlbumExport,
    Photo,
    PhotoFeedback,
    PhotoGrant,
    PhotoPreference,
    Trip,
    TripMember,
    User,
    utcnow,
)
from app.notify import notify
from app.schemas import AudienceIn, BulkAudienceIn, CaptionIn, FeedbackIn
from app.serializers import photo_manage_out, photo_viewer_out
from app.storage import StorageError, storage

router = APIRouter(tags=["photos"])
log = logging.getLogger("safar.photos")

MAX_BYTES = 25 * 1024 * 1024
ALLOWED = {"JPEG": ".jpg", "PNG": ".png", "WEBP": ".webp", "MPO": ".jpg"}
_MIME = {"JPEG": "image/jpeg", "PNG": "image/png", "WEBP": "image/webp", "MPO": "image/jpeg"}


def _plan_stop(trip, day: int | None, index: int | None) -> dict | None:
    """The plan item a photo was added from, if the tags point at a real one."""
    if day is None or index is None or not trip.plan_json:
        return None
    for d in trip.plan_json.get("days", []):
        if d.get("day") == day:
            items = d.get("items", [])
            return items[index] if 0 <= index < len(items) else None
    return None


def _members_map(db: Session, trip_id: str) -> dict[str, str]:
    rows = (
        db.query(TripMember)
        .filter(TripMember.trip_id == trip_id)
        .all()
    )
    return {m.user_id: m.user.name for m in rows}


def _apply_photo_audience(
    db: Session,
    photo: Photo,
    trip: Trip,
    actor_id: str,
    recipient_ids: list[str],
    category: str,
    export_allowed: bool,
    reason: str | None = None,
    caption: str | None = None,
) -> None:
    now = utcnow()
    valid_recipients = policy.verify_trip_recipients(db, trip.id, recipient_ids)
    existing = {
        g.member_id: g
        for g in db.query(PhotoGrant).filter(PhotoGrant.photo_id == photo.id).all()
    }
    target_set = set(valid_recipients)

    for mid, grant in existing.items():
        if mid not in target_set and grant.revoked_at is None:
            grant.revoked_at = now

    grant_reason = reason or ("scenery" if category == "scenery" else ("group" if category == "group" else "manual"))
    for mid in valid_recipients:
        grant = existing.get(mid)
        if grant is None:
            db.add(
                PhotoGrant(
                    photo_id=photo.id,
                    member_id=mid,
                    trip_id=trip.id,
                    reason=grant_reason[:32],
                    confirmed_by=actor_id,
                    confirmed_at=now,
                    revoked_at=None,
                )
            )
        else:
            grant.reason = grant_reason[:32]
            grant.confirmed_by = actor_id
            grant.confirmed_at = now
            grant.revoked_at = None

    if valid_recipients:
        photo.state = "approved"
        photo.category = category if category != "unreviewed" else ("scenery" if len(valid_recipients) > 1 else "people")
        photo.export_allowed = bool(export_allowed)
    else:
        photo.state = "private"
        photo.category = "private"
        photo.export_allowed = False

    photo.suspend_reason = ""
    if caption is not None:
        photo.caption = caption.strip()
    photo.version = (photo.version or 1) + 1


def _bump_trip_after_photo_change(db: Session, trip: Trip, reason: str) -> None:
    trip.album_revision = (trip.album_revision or 1) + 1
    worker.invalidate_stale_work(db, trip, mark_editions_stale=True)
    if trip.status == "ended":
        worker.queue_trip_editions(db, trip, reason=reason)


@router.post("/trips/{trip_id}/photos", status_code=201)
async def upload_photos(
    trip_id: str,
    files: list[UploadFile] = File(...),
    device_lat: float | None = Form(default=None),
    device_lon: float | None = Form(default=None),
    meta: str | None = Form(default=None),
    stop_day: int | None = Form(default=None),
    stop_index: int | None = Form(default=None),
    expected_stop: str | None = Form(default=None, max_length=300),
    request_id: str | None = Form(default=None, pattern=r"^[A-Za-z0-9_-]{8,64}$"),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Upload private photos. Newly uploaded items start `pending` until uploader review."""
    trip = require_member(db, trip_id, user)
    # A queued upload may have committed even if the response never reached the phone.
    photo_id = None
    if request_id:
        if len(files) != 1:
            raise HTTPException(422, "Send one queued photo at a time")
        photo_id = uuid.uuid5(uuid.NAMESPACE_URL, f"safar:photo:{trip.id}:{user.id}:{request_id}").hex
        existing = db.get(Photo, photo_id)
        if existing:
            return _upload_result(db, trip, existing.batch_id, [existing] if not existing.deleted_at else [], [], replayed=True)
    stop = _plan_stop(trip, stop_day, stop_index)
    if expected_stop is not None and (not stop or stop.get("name") != expected_stop):
        raise HTTPException(409, "The stop changed. Choose upload without a stop in Offline trips.")
    if len(files) > 100:
        raise HTTPException(status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, "Upload at most 100 photos at a time")
    hints: list[dict] = []
    if meta:
        try:
            parsed = json.loads(meta)
            hints = [h if isinstance(h, dict) else {} for h in parsed] if isinstance(parsed, list) else []
        except json.JSONDecodeError:
            hints = []

    batch_id = uuid.uuid4().hex[:16]
    saved: list[Photo] = []
    skipped: list[dict] = []

    for index, upload in enumerate(files):
        hint = hints[index] if index < len(hints) else {}
        data = await upload.read()
        name = upload.filename or "photo"
        if len(data) > MAX_BYTES:
            skipped.append({"file": name, "reason": "Larger than 25 MB"})
            continue
        try:
            with Image.open(BytesIO(data)) as img:
                fmt = img.format or ""
            if fmt not in ALLOWED:
                raise ValueError(f"unsupported format {fmt or 'unknown'}")
            thumb_data = geo.thumbnail_bytes(data)
            display_data = geo.stripped_display_bytes(data)
        except Exception as exc:
            skipped.append({"file": name, "reason": f"Not a supported image ({exc}). Use JPEG/PNG/WebP."})
            continue

        stem = uuid.uuid4().hex
        original = f"{trip.id}/raw/{stem}{ALLOWED[fmt]}"
        display = f"{trip.id}/display/{stem}.jpg"
        thumb = f"{trip.id}/thumbs/{stem}.jpg"
        try:
            storage.put(original, data, _MIME[fmt])
            storage.put(display, display_data, "image/jpeg")
            storage.put(thumb, thumb_data, "image/jpeg")
        except StorageError as exc:
            log.warning("Storage upload failed: %s", exc)
            storage.delete([original, display, thumb])
            skipped.append({"file": name, "reason": "Could not save the photo right now. Try again.", "retryable": True})
            continue

        exif = geo.read_exif(data)
        taken_at, time_source = exif["taken_at"], "exif"
        if taken_at is None:
            taken_at, time_source = _parse_time(hint.get("taken_at")), "client"
        if taken_at is None:
            taken_at, time_source = utcnow(), "upload"

        lat, lon, loc_source = exif["lat"], exif["lon"], "exif"
        if lat is None and _valid_coord(hint.get("lat"), hint.get("lon")):
            lat, lon, loc_source = float(hint["lat"]), float(hint["lon"]), "gallery"
        if lat is None and stop and stop.get("lat") and stop.get("lon"):
            lat, lon, loc_source = float(stop["lat"]), float(stop["lon"]), "stop"
        if lat is None and device_lat is not None and device_lon is not None:
            lat, lon, loc_source = device_lat, device_lon, "device"
        if lat is None and trip.lat is not None:
            lat, lon, loc_source = trip.lat, trip.lon, "trip"
        if lat is None:
            loc_source = "none"

        photo = Photo(
            trip_id=trip.id,
            user_id=user.id,
            file_path=original,
            display_path=display,
            thumb_path=thumb,
            original_name=name[:255],
            taken_at=taken_at,
            time_source=time_source,
            lat=lat,
            lon=lon,
            location_source=loc_source,
            width=exif["width"],
            height=exif["height"],
            state="pending",
            category="unreviewed",
            export_allowed=False,
            version=1,
            batch_id=batch_id,
            suggested_audience=[],
            suggested_bucket="check_these",
            stop_day=stop_day if stop else None,
            stop_index=stop_index if stop else None,
            place_name=str(stop.get("name", ""))[:160] if stop else "",
        )
        if photo_id:
            from app.routers.live import _lock_journey
            _lock_journey(db, trip)
            current = _plan_stop(trip, stop_day, stop_index)
            existing = db.get(Photo, photo_id, populate_existing=True)
            if existing or (expected_stop is not None and (not current or current.get("name") != expected_stop)):
                storage.delete([original, display, thumb])
                if existing:
                    return _upload_result(db, trip, existing.batch_id, [existing] if not existing.deleted_at else [], [], replayed=True)
                raise HTTPException(409, "The stop changed. Choose upload without a stop in Offline trips.")
            photo.id = photo_id
        db.add(photo)
        db.flush()
        worker.enqueue_job(
            db,
            job_key=f"analyze:{photo.id}",
            task="analyze_photo",
            trip_id=trip.id,
            revision=trip.album_revision or 1,
            member_id=user.id,
            payload={"photo_id": photo.id},
        )
        saved.append(photo)

    db.commit()
    for photo in saved:
        db.refresh(photo)
    if saved:
        worker.wake()
    return _upload_result(db, trip, batch_id, saved, skipped)


def _upload_result(db, trip, batch_id, saved, skipped, replayed=False):
    members_by_id = _members_map(db, trip.id)
    return {
        "replayed": replayed,
        "batch_id": batch_id,
        "uploaded": [photo_manage_out(p, [], members_by_id) for p in saved],
        "skipped": skipped,
        "with_gps": sum(1 for p in saved if p.location_source in ("exif", "gallery")),
        "with_time": sum(1 for p in saved if p.time_source in ("exif", "client")),
    }


def _parse_time(value) -> datetime | None:
    if not value:
        return None
    try:
        parsed = datetime.fromisoformat(str(value).replace("Z", "+00:00"))
    except ValueError:
        return None
    return parsed.replace(tzinfo=None)


def _valid_coord(lat, lon) -> bool:
    try:
        lat, lon = float(lat), float(lon)
    except (TypeError, ValueError):
        return False
    return -90 <= lat <= 90 and -180 <= lon <= 180 and not (lat == 0 and lon == 0)


@router.get("/trips/{trip_id}/photos")
def list_photos(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Return ONLY photos this viewer is currently permitted to view."""
    require_member(db, trip_id, user)
    photos = (
        policy.permitted_photos_query(db, user.id, trip_id, "view")
        .order_by(Photo.taken_at, Photo.created_at, Photo.id)
        .all()
    )
    favs = {
        pr.photo_id
        for pr in db.query(PhotoPreference)
        .filter(PhotoPreference.member_id == user.id, PhotoPreference.favorite.is_(True))
        .all()
    }
    return [photo_viewer_out(p, viewer_id=user.id, favorite=p.id in favs) for p in photos]


@router.get("/trips/{trip_id}/photos/review")
def review_queue(
    trip_id: str,
    status_filter: Literal["pending", "suspended", "approved", "private", "quarantined", "all"] = Query(
        default="pending", alias="status"
    ),
    batch_id: str | None = Query(default=None),
    bucket: str | None = Query(default=None),
    limit: int = Query(default=40, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Uploader-only management & audience confirmation queue."""
    require_member(db, trip_id, user)
    base_q = policy.permitted_photos_query(db, user.id, trip_id, "manage")
    pending_count = base_q.filter(Photo.state == "pending").count()
    suspended_count = base_q.filter(Photo.state == "suspended").count()
    quarantined_count = base_q.filter(Photo.state == "quarantined").count()

    q = base_q
    if status_filter == "pending":
        q = q.filter(Photo.state.in_(["pending", "suspended", "quarantined"]))
    elif status_filter != "all":
        q = q.filter(Photo.state == status_filter)
    if batch_id:
        q = q.filter(Photo.batch_id == batch_id)
    if bucket:
        q = q.filter(Photo.suggested_bucket == bucket)

    bucket_order = case(
        (Photo.state == "suspended", 0),
        (Photo.suggested_bucket == "person", 1),
        (Photo.suggested_bucket == "group", 2),
        (Photo.suggested_bucket == "scenery", 3),
        else_=4,
    )
    total = q.count()
    items = (
        q.order_by(bucket_order, Photo.created_at.desc(), Photo.id)
        .offset(offset)
        .limit(limit)
        .all()
    )
    photo_ids = [p.id for p in items]
    grants_by_photo: dict[str, list[PhotoGrant]] = {}
    if photo_ids:
        for g in (
            db.query(PhotoGrant)
            .filter(PhotoGrant.photo_id.in_(photo_ids), PhotoGrant.revoked_at.is_(None))
            .all()
        ):
            grants_by_photo.setdefault(g.photo_id, []).append(g)

    members = (
        db.query(TripMember)
        .filter(TripMember.trip_id == trip_id)
        .order_by(TripMember.joined_at)
        .all()
    )
    members_by_id = {m.user_id: m.user.name for m in members}
    bucket_counts = {
        "person": base_q.filter(Photo.state == "pending", Photo.suggested_bucket == "person").count(),
        "group": base_q.filter(Photo.state == "pending", Photo.suggested_bucket == "group").count(),
        "scenery": base_q.filter(Photo.state == "pending", Photo.suggested_bucket == "scenery").count(),
        "check_these": base_q.filter(Photo.state == "pending", Photo.suggested_bucket == "check_these").count(),
    }
    return {
        "items": [photo_manage_out(p, grants_by_photo.get(p.id, []), members_by_id) for p in items],
        "total": total,
        "limit": limit,
        "offset": offset,
        "pending_count": pending_count,
        "suspended_count": suspended_count,
        "quarantined_count": quarantined_count,
        "buckets": bucket_counts,
        "members": [{"id": m.user_id, "name": m.user.name, "role": m.role} for m in members],
    }


@router.put("/trips/{trip_id}/photos/review/bulk")
def bulk_update_audience(
    trip_id: str,
    body: BulkAudienceIn,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Uploader applies the same audience/category/export setting to multiple photos atomically."""
    trip = require_member(db, trip_id, user)
    unique_ids = list(dict.fromkeys(body.photo_ids))
    photos = [policy.require_photo_access(db, user, pid, "manage") for pid in unique_ids]
    if any(p.trip_id != trip_id for p in photos):
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Photo not found")

    for p in photos:
        expected = body.expected_versions.get(p.id)
        if expected is not None and expected != p.version:
            raise HTTPException(status.HTTP_409_CONFLICT, "Photo was updated concurrently; refresh and retry")

    for p in photos:
        _apply_photo_audience(
            db,
            p,
            trip,
            user.id,
            body.recipient_ids,
            body.category,
            body.export_allowed,
            reason=body.reason,
        )

    _bump_trip_after_photo_change(db, trip, reason="bulk_audience_update")
    db.commit()
    worker.wake()

    members_by_id = _members_map(db, trip_id)
    grants_by_photo: dict[str, list[PhotoGrant]] = {}
    for g in (
        db.query(PhotoGrant)
        .filter(PhotoGrant.photo_id.in_(unique_ids), PhotoGrant.revoked_at.is_(None))
        .all()
    ):
        grants_by_photo.setdefault(g.photo_id, []).append(g)

    return {
        "updated": [photo_manage_out(p, grants_by_photo.get(p.id, []), members_by_id) for p in photos],
        "album_revision": trip.album_revision,
    }


@router.put("/trips/{trip_id}/photos/{photo_id}/audience")
def update_photo_audience(
    trip_id: str,
    photo_id: str,
    body: AudienceIn,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Uploader replaces recipients, category, and export permission with optimistic locking."""
    trip = require_member(db, trip_id, user)
    photo = policy.require_photo_access(db, user, photo_id, "manage")
    if photo.trip_id != trip_id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Photo not found")
    if body.expected_version is not None and body.expected_version != photo.version:
        raise HTTPException(status.HTTP_409_CONFLICT, "Photo was modified elsewhere; refresh before saving")

    _apply_photo_audience(
        db,
        photo,
        trip,
        user.id,
        body.recipient_ids,
        body.category,
        body.export_allowed,
        reason=body.reason,
        caption=body.caption,
    )
    _bump_trip_after_photo_change(db, trip, reason="audience_update")
    db.commit()
    db.refresh(photo)
    worker.wake()

    grants = (
        db.query(PhotoGrant)
        .filter(PhotoGrant.photo_id == photo.id, PhotoGrant.revoked_at.is_(None))
        .all()
    )
    return photo_manage_out(photo, grants, _members_map(db, trip_id))


@router.get("/photos/{photo_id}/media/{variant}")
def get_photo_media(
    photo_id: str,
    variant: Literal["thumb", "display", "raw"],
    scope: Literal["view", "export", "manage"] = Query(default="view"),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Authorize viewer and stream stripped display/thumb or uploader-only raw bytes."""
    photo = policy.require_photo_access(db, user, photo_id, scope)
    if variant == "raw" and scope != "manage":
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Media not found")

    if variant == "thumb":
        rel = photo.thumb_path or photo.file_path
    elif variant == "display":
        rel = photo.display_path or photo.file_path
    else:
        rel = photo.file_path

    try:
        data = storage.read(rel)
    except StorageError:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Media not found")

    media_type = "image/jpeg"
    if variant == "display" and not photo.display_path:
        data = geo.stripped_display_bytes(data)
    elif variant == "thumb" and not photo.thumb_path:
        data = geo.thumbnail_bytes(data)
    elif variant == "raw":
        lower = rel.lower()
        if lower.endswith(".png"):
            media_type = "image/png"
        elif lower.endswith(".webp"):
            media_type = "image/webp"

    return Response(
        content=data,
        media_type=media_type,
        headers={
            "Cache-Control": "private, no-store",
            "Pragma": "no-cache",
            "X-Content-Type-Options": "nosniff",
        },
    )


@router.patch("/photos/{photo_id}")
def edit_caption(
    photo_id: str,
    body: CaptionIn,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    photo = policy.require_photo_access(db, user, photo_id, "manage")
    trip = db.get(Trip, photo.trip_id)
    photo.caption = body.caption.strip()
    photo.version = (photo.version or 1) + 1
    if trip is not None:
        _bump_trip_after_photo_change(db, trip, reason="caption_edit")
    db.commit()
    db.refresh(photo)
    worker.wake()
    grants = (
        db.query(PhotoGrant)
        .filter(PhotoGrant.photo_id == photo.id, PhotoGrant.revoked_at.is_(None))
        .all()
    )
    return photo_manage_out(photo, grants, _members_map(db, photo.trip_id))


@router.delete("/photos/{photo_id}", status_code=204)
def delete_photo(
    photo_id: str,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Uploader deletes their own photo contribution; immediately inaccessible everywhere."""
    photo = policy.require_photo_access(db, user, photo_id, "manage")
    trip = db.get(Trip, photo.trip_id)
    now = utcnow()
    paths = [p for p in (photo.file_path, photo.display_path, photo.thumb_path) if p]

    photo.deleted_at = now
    photo.export_allowed = False
    photo.version = (photo.version or 1) + 1
    db.query(PhotoGrant).filter(
        PhotoGrant.photo_id == photo.id, PhotoGrant.revoked_at.is_(None)
    ).update({PhotoGrant.revoked_at: now}, synchronize_session=False)

    if trip is not None:
        _bump_trip_after_photo_change(db, trip, reason="photo_deleted")

    db.commit()
    worker.wake()
    storage.delete(paths)


@router.post("/photos/{photo_id}/feedback")
def photo_feedback(
    photo_id: str,
    body: FeedbackIn,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Viewer feedback: hide/unhide for self, favorite, report wrong tag (suspends distribution), or request review."""
    photo = db.get(Photo, photo_id)
    if photo is None or photo.deleted or policy.current_member(db, user, photo.trip_id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Photo not found")
    trip = db.get(Trip, photo.trip_id)
    assert trip is not None
    now = utcnow()

    pref = (
        db.query(PhotoPreference)
        .filter(PhotoPreference.member_id == user.id, PhotoPreference.photo_id == photo.id)
        .first()
    )

    if body.action in {"hide", "favorite", "unfavorite", "wrong_tag", "request_review"}:
        # Must either be currently allowed to view OR be the uploader managing/reporting.
        can_view = policy.allowed(db, user, photo, "view")
        if body.action in {"favorite", "unfavorite"} and not can_view:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Photo not found")
        if body.action in {"hide", "wrong_tag", "request_review"} and not (
            can_view or photo.user_id == user.id
        ):
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Photo not found")

    if body.action == "hide":
        if pref is None:
            db.add(PhotoPreference(member_id=user.id, photo_id=photo.id, hidden=True, favorite=False, updated_at=now))
        else:
            pref.hidden = True
            pref.updated_at = now
        db.add(PhotoFeedback(photo_id=photo.id, trip_id=trip.id, reporter_id=user.id, kind="hide", note=body.note.strip()))
        # Immediately revoke this viewer's exports & mark their edition stale.
        db.query(AlbumExport).filter(
            AlbumExport.trip_id == trip.id,
            AlbumExport.member_id == user.id,
            AlbumExport.status.in_(["queued", "working", "ready"]),
        ).update({AlbumExport.status: "revoked", AlbumExport.updated_at: now}, synchronize_session=False)
        db.query(AlbumEdition).filter(
            AlbumEdition.trip_id == trip.id,
            AlbumEdition.member_id == user.id,
        ).update({AlbumEdition.state: "stale", AlbumEdition.updated_at: now}, synchronize_session=False)
        trip.album_revision = (trip.album_revision or 1) + 1
        if trip.status == "ended":
            worker.queue_trip_editions(db, trip, reason="viewer_hid_photo", member_ids=[user.id])
        db.commit()
        worker.wake()
        return {"ok": True, "action": "hide", "hidden": True}

    if body.action == "unhide":
        if pref is not None:
            pref.hidden = False
            pref.updated_at = now
            if policy.active_grant(db, photo.id, user.id) is not None and photo.state == "approved":
                trip.album_revision = (trip.album_revision or 1) + 1
                if trip.status == "ended":
                    worker.queue_trip_editions(db, trip, reason="viewer_unhid_photo", member_ids=[user.id])
            db.commit()
            worker.wake()
        return {"ok": True, "action": "unhide", "hidden": False}

    if body.action in {"favorite", "unfavorite"}:
        fav = body.action == "favorite"
        if pref is None:
            db.add(PhotoPreference(member_id=user.id, photo_id=photo.id, hidden=False, favorite=fav, updated_at=now))
        else:
            pref.favorite = fav
            pref.updated_at = now
        trip.album_revision = (trip.album_revision or 1) + 1
        if trip.status == "ended":
            worker.queue_trip_editions(db, trip, reason="favorite_toggled", member_ids=[user.id])
        db.commit()
        worker.wake()
        return {"ok": True, "action": body.action, "favorite": fav}

    if body.action == "wrong_tag":
        # Immediately suspend distribution pending uploader review and notify uploader.
        photo.state = "suspended"
        photo.suspend_reason = body.note.strip() or f"Wrong tag reported by {user.name}"
        photo.version = (photo.version or 1) + 1
        db.add(
            PhotoFeedback(
                photo_id=photo.id,
                trip_id=trip.id,
                reporter_id=user.id,
                kind="wrong_tag",
                note=body.note.strip(),
            )
        )
        notify(
            db,
            [photo.user_id],
            "photo_review_needed",
            f"Check photo audience in {trip.title}",
            f"{user.name} flagged a wrong tag. Distribution is paused until you review.",
            trip_id=trip.id,
            link=f"/trip/{trip.id}/review",
            actor_id=user.id,
            dedupe_prefix=f"wrong_tag:{photo.id}:{photo.version}",
        )
        _bump_trip_after_photo_change(db, trip, reason="wrong_tag_suspended")
        db.commit()
        worker.wake()
        return {"ok": True, "action": "wrong_tag", "photo_state": "suspended"}

    # request_review
    db.add(
        PhotoFeedback(
            photo_id=photo.id,
            trip_id=trip.id,
            reporter_id=user.id,
            kind="request_review",
            note=body.note.strip(),
        )
    )
    notify(
        db,
        [photo.user_id],
        "photo_review_needed",
        f"Review requested in {trip.title}",
        body.note.strip() or f"{user.name} asked you to review a photo's sharing settings.",
        trip_id=trip.id,
        link=f"/trip/{trip.id}/review",
        actor_id=user.id,
    )
    db.commit()
    return {"ok": True, "action": "request_review"}
