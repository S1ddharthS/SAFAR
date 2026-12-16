"""Personal trip album editions, gallery, opaque links, server PDF exports, and optional face enrollment."""

from __future__ import annotations

import html
import re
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
from fastapi.responses import HTMLResponse
from sqlalchemy import exists, select
from sqlalchemy.orm import Session

from app import album_engine, face_matching, policy, worker
from app.auth import current_user, require_member
from app.config import settings
from app.db import get_db
from app.models import (
    AlbumEdition,
    AlbumExport,
    AlbumJob,
    AlbumLink,
    Photo,
    PhotoGrant,
    PhotoPreference,
    Trip,
    TripFaceProfile,
    User,
    utcnow,
)
from app.schemas import AlbumLinkIn, AlbumPatchIn
from app.serializers import iso, photo_viewer_out
from app.storage import StorageError, storage

router = APIRouter(tags=["yaadein"])

_NEUTRAL_LANDING_HTML = """<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="robots" content="noindex, nofollow">
  <title>SAFAR Yaadein</title>
  <style>
    body { font-family: system-ui, -apple-system, sans-serif; background: #f5f2ea; color: #171612;
           display: grid; place-items: center; min-height: 100vh; margin: 0; padding: 24px; }
    main { max-width: 420px; background: #fff; border: 1px solid #e5dfd2; border-radius: 20px;
           padding: 28px; box-shadow: 0 12px 32px rgba(0,0,0,0.06); }
    h1 { font-size: 20px; margin: 0 0 8px; }
    p { font-size: 14px; line-height: 1.5; color: #5a5448; margin: 0; }
  </style>
</head>
<body>
  <main>
    <h1>SAFAR Yaadein</h1>
    <p>Open this link inside the SAFAR app and sign in with your account to view your personal trip memories.</p>
  </main>
</body>
</html>
"""


def _require_albums_enabled() -> None:
    if not settings.enable_personal_albums:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "Personal album delivery is temporarily paused")


def _active_link(db: Session, edition_id: str) -> AlbumLink | None:
    now = utcnow()
    link = (
        db.query(AlbumLink)
        .filter(AlbumLink.edition_id == edition_id, AlbumLink.revoked_at.is_(None))
        .order_by(AlbumLink.created_at.desc())
        .first()
    )
    if link is not None and link.expires_at is not None and link.expires_at < now:
        return None
    return link


def _edition_payload(db: Session, trip: Trip, user: User, edition: AlbumEdition | None) -> dict:
    visible_count = policy.permitted_photos_query(db, user.id, trip.id, "view").count()
    exportable_count = policy.permitted_photos_query(db, user.id, trip.id, "export").count()
    latest_job = (
        db.query(AlbumJob)
        .filter(
            AlbumJob.trip_id == trip.id,
            AlbumJob.member_id == user.id,
            AlbumJob.task == "generate_edition",
            AlbumJob.revision == trip.album_revision,
        )
        .order_by(AlbumJob.created_at.desc())
        .first()
    )

    if edition is None:
        return {
            "trip_id": trip.id,
            "trip_title": trip.title,
            "destination": trip.destination,
            "trip_status": trip.status,
            "trip_revision": trip.album_revision,
            "active_revision": 0,
            "state": "not_started",
            "stage": "End the trip to generate your personal book" if trip.status != "ended" else "Waiting to queue",
            "progress": 0,
            "style": album_engine.choose_book_style(trip, []),
            "available_styles": list(album_engine.BOOK_STYLES.values()),
            "cover_override_id": None,
            "manual_order": None,
            "link": None,
            "visible_count": visible_count,
            "exportable_count": exportable_count,
            "manifest": None,
            "error": "",
            "job_id": latest_job.id if latest_job else None,
            "job_status": latest_job.status if latest_job else None,
        }

    link = _active_link(db, edition.id)
    filtered = album_engine.filter_manifest_for_viewer(
        db, user.id, edition.manifest_json, action="view"
    )
    state = edition.state
    if state in {"ready", "empty", "stale"} and filtered is None and visible_count == 0:
        state = "empty"
    elif state == "stale" and filtered is not None:
        # Serve live-filtered manifest while stale rebuild catches up.
        state = "stale"

    return {
        "id": edition.id,
        "trip_id": trip.id,
        "trip_title": trip.title,
        "destination": trip.destination,
        "trip_status": trip.status,
        "trip_revision": trip.album_revision,
        "active_revision": edition.active_revision,
        "state": state,
        "stage": edition.stage,
        "progress": edition.progress,
        "style": (filtered or {}).get("style") or edition.style_choice or album_engine.choose_book_style(trip, []),
        "available_styles": list(album_engine.BOOK_STYLES.values()),
        "cover_override_id": edition.cover_override_id,
        "manual_order": edition.manual_order,
        "link": f"/a/{link.opaque_id}" if link else None,
        "opaque_id": link.opaque_id if link else None,
        "visible_count": visible_count,
        "exportable_count": exportable_count,
        "manifest": filtered,
        "error": edition.error,
        "job_id": latest_job.id if latest_job else None,
        "job_status": latest_job.status if latest_job else None,
        "updated_at": iso(edition.updated_at),
    }


@router.get("/trips/{trip_id}/album/me")
def get_my_album(
    trip_id: str,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    _require_albums_enabled()
    trip = require_member(db, trip_id, user)
    edition = (
        db.query(AlbumEdition)
        .filter(AlbumEdition.trip_id == trip_id, AlbumEdition.member_id == user.id)
        .first()
    )
    return _edition_payload(db, trip, user, edition)


@router.get("/trips/{trip_id}/album/me/gallery")
def get_my_gallery(
    trip_id: str,
    filter_by: Literal["all", "personal", "group", "scenery", "favorites", "by_others"] = Query(
        default="all", alias="filter"
    ),
    place: str | None = Query(default=None),
    stop_day: int | None = Query(default=None),
    limit: int = Query(default=40, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Paginated personal gallery strictly enforced by the centralized policy."""
    require_member(db, trip_id, user)
    base_q = policy.permitted_photos_query(db, user.id, trip_id, "view")
    visible_count = base_q.count()
    exportable_count = policy.permitted_photos_query(db, user.id, trip_id, "export").count()

    q = base_q
    if filter_by == "scenery":
        q = q.filter(Photo.category == "scenery")
    elif filter_by == "group":
        q = q.filter(Photo.category == "group")
    elif filter_by == "personal":
        personal_grant = exists(
            select(1).where(
                PhotoGrant.photo_id == Photo.id,
                PhotoGrant.member_id == user.id,
                PhotoGrant.revoked_at.is_(None),
                PhotoGrant.reason.in_(["manual", "face_confirmed"]),
            )
        )
        q = q.filter((Photo.category == "people") | personal_grant)
    elif filter_by == "favorites":
        is_fav = exists(
            select(1).where(
                PhotoPreference.photo_id == Photo.id,
                PhotoPreference.member_id == user.id,
                PhotoPreference.favorite.is_(True),
            )
        )
        q = q.filter(is_fav)
    elif filter_by == "by_others":
        q = q.filter(Photo.user_id != user.id)

    if place and place.strip():
        q = q.filter(Photo.place_name.ilike(f"%{place.strip()}%"))
    if stop_day is not None:
        q = q.filter(Photo.stop_day == stop_day)

    total = q.count()
    items = (
        q.order_by(Photo.taken_at, Photo.created_at, Photo.id)
        .offset(offset)
        .limit(limit)
        .all()
    )
    fav_ids = {
        pr.photo_id
        for pr in db.query(PhotoPreference)
        .filter(
            PhotoPreference.member_id == user.id,
            PhotoPreference.photo_id.in_([p.id for p in items]),
            PhotoPreference.favorite.is_(True),
        )
        .all()
    } if items else set()

    places = sorted({p.place_name for p in base_q.all() if p.place_name})
    return {
        "items": [photo_viewer_out(p, viewer_id=user.id, favorite=p.id in fav_ids) for p in items],
        "total": total,
        "limit": limit,
        "offset": offset,
        "visible_count": visible_count,
        "exportable_count": exportable_count,
        "places": places,
    }


@router.patch("/trips/{trip_id}/album/me")
def patch_my_album(
    trip_id: str,
    body: AlbumPatchIn,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    _require_albums_enabled()
    trip = require_member(db, trip_id, user)
    edition = (
        db.query(AlbumEdition)
        .filter(AlbumEdition.trip_id == trip_id, AlbumEdition.member_id == user.id)
        .first()
    )
    if edition is None:
        edition = AlbumEdition(
            trip_id=trip_id,
            member_id=user.id,
            active_revision=trip.album_revision,
            state="queued" if trip.status == "ended" else "stale",
        )
        db.add(edition)
        db.flush()

    if body.style is not None:
        edition.style_choice = body.style
    if body.clear_cover:
        edition.cover_override_id = None
    elif body.cover_photo_id is not None:
        cover_photo = policy.require_photo_access(db, user, body.cover_photo_id, "view")
        if cover_photo.trip_id != trip_id:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Photo not found")
        edition.cover_override_id = cover_photo.id

    if body.manual_order is not None:
        for pid in body.manual_order:
            ph = policy.require_photo_access(db, user, pid, "view")
            if ph.trip_id != trip_id:
                raise HTTPException(status.HTTP_404_NOT_FOUND, "Photo not found")
        edition.manual_order = list(dict.fromkeys(body.manual_order))

    edition.updated_at = utcnow()
    if trip.status == "ended":
        state, manifest = album_engine.build_personal_manifest(
            db, trip, user, edition, trip.album_revision
        )
        edition.state = state
        edition.active_revision = trip.album_revision
        edition.manifest_json = manifest
        edition.stage = "Ready" if state == "ready" else "No shared photos yet"
        edition.progress = 100
        worker.ensure_album_link(db, edition)
    # Invalidate old exports since style/cover/order changed
    db.query(AlbumExport).filter(
        AlbumExport.trip_id == trip_id,
        AlbumExport.member_id == user.id,
        AlbumExport.status.in_(["queued", "working", "ready"]),
    ).update({AlbumExport.status: "revoked", AlbumExport.updated_at: utcnow()}, synchronize_session=False)
    trip.album_revision = (trip.album_revision or 1) + 1
    if edition.manifest_json:
        edition.manifest_json["revision"] = trip.album_revision
        edition.active_revision = trip.album_revision
    db.commit()
    db.refresh(edition)
    return _edition_payload(db, trip, user, edition)


@router.post("/trips/{trip_id}/album/me/retry", status_code=202)
def retry_my_album(
    trip_id: str,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    _require_albums_enabled()
    trip = require_member(db, trip_id, user)
    if trip.status != "ended":
        raise HTTPException(status.HTTP_409_CONFLICT, "End the trip first to build the finished album")
    edition = (
        db.query(AlbumEdition)
        .filter(AlbumEdition.trip_id == trip_id, AlbumEdition.member_id == user.id)
        .first()
    )
    if edition is None:
        worker.queue_trip_editions(db, trip, reason="manual_retry", member_ids=[user.id])
    else:
        edition.state = "queued"
        edition.stage = "Queued"
        edition.progress = 0
        edition.error = ""
        edition.updated_at = utcnow()
        worker.enqueue_job(
            db,
            job_key=f"edition:{trip.id}:{user.id}:{trip.album_revision}",
            task="generate_edition",
            trip_id=trip.id,
            member_id=user.id,
            revision=trip.album_revision,
            payload={"reason": "manual_retry"},
            requeue=True,
        )
    db.commit()
    worker.wake()
    edition = (
        db.query(AlbumEdition)
        .filter(AlbumEdition.trip_id == trip_id, AlbumEdition.member_id == user.id)
        .first()
    )
    return _edition_payload(db, trip, user, edition)


@router.post("/album-jobs/{job_id}/retry", status_code=202)
def retry_job(
    job_id: str,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    job = db.get(AlbumJob, job_id)
    if job is None or policy.current_member(db, user, job.trip_id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Job not found")
    if job.member_id is not None and job.member_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Job not found")
    trip = db.get(Trip, job.trip_id)
    if trip is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Trip not found")
    if job.status in {"failed", "cancelled"}:
        job.status = "queued"
        job.attempts = 0
        job.available_at = utcnow()
        job.lease_until = None
        job.error_code = ""
        job.error_message = ""
        job.revision = trip.album_revision
        job.updated_at = utcnow()
        db.commit()
        worker.wake()
    return {"id": job.id, "status": job.status, "attempts": job.attempts}


@router.post("/trips/{trip_id}/album/me/link")
def create_or_rotate_link(
    trip_id: str,
    body: AlbumLinkIn | None = None,
    rotate: bool = Query(default=False),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    _require_albums_enabled()
    require_member(db, trip_id, user)
    edition = (
        db.query(AlbumEdition)
        .filter(AlbumEdition.trip_id == trip_id, AlbumEdition.member_id == user.id)
        .first()
    )
    if edition is None:
        edition = AlbumEdition(trip_id=trip_id, member_id=user.id, active_revision=0, state="queued")
        db.add(edition)
        db.flush()
    do_rotate = rotate or bool(body and body.rotate)
    link = worker.rotate_album_link(db, edition) if do_rotate else worker.ensure_album_link(db, edition)
    db.commit()
    return {
        "opaque_id": link.opaque_id,
        "url": f"/a/{link.opaque_id}",
        "expires_at": iso(link.expires_at),
        "created_at": iso(link.created_at),
    }


@router.delete("/trips/{trip_id}/album/me/link", status_code=204)
def revoke_my_link(
    trip_id: str,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    require_member(db, trip_id, user)
    now = utcnow()
    db.query(AlbumLink).filter(
        AlbumLink.trip_id == trip_id,
        AlbumLink.recipient_id == user.id,
        AlbumLink.revoked_at.is_(None),
    ).update({AlbumLink.revoked_at: now}, synchronize_session=False)
    db.commit()


@router.get("/album-links/{opaque_id}")
def resolve_album_link(
    opaque_id: str,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Resolve an opaque personal locator ONLY for its bound recipient with active membership."""
    _require_albums_enabled()
    link = db.query(AlbumLink).filter(AlbumLink.opaque_id == opaque_id).first()
    if (
        link is None
        or link.revoked_at is not None
        or (link.expires_at is not None and link.expires_at < utcnow())
        or link.recipient_id != user.id
        or policy.current_member(db, user.id, link.trip_id) is None
    ):
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Album link not found")
    trip = db.get(Trip, link.trip_id)
    edition = db.get(AlbumEdition, link.edition_id)
    if trip is None or edition is None or edition.state == "revoked":
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Album link not found")
    payload = _edition_payload(db, trip, user, edition)
    payload["redirect_path"] = f"/trip/{trip.id}/album"
    return payload


@router.get("/a/{opaque_id}", response_class=HTMLResponse, include_in_schema=False)
def neutral_link_landing(opaque_id: str):
    """Neutral pre-login landing page with zero trip/photo metadata for messaging link previews."""
    body = _NEUTRAL_LANDING_HTML
    if settings.web_app_url and re.fullmatch(r"[A-Za-z0-9_-]{8,128}", opaque_id):
        target = html.escape(f"{settings.web_app_url}/#/a/{opaque_id}", quote=True)
        cta = (
            f'<p style="margin-top:16px"><a href="{target}" '
            'style="display:inline-block;padding:10px 16px;border-radius:10px;'
            'background:#171612;color:#fff;text-decoration:none;font-weight:600">'
            "Continue in SAFAR Web</a></p>"
        )
        body = body.replace("</main>", f"    {cta}\n  </main>")
    return HTMLResponse(
        content=body,
        status_code=200,
        headers={
            "Cache-Control": "private, no-store",
            "X-Robots-Tag": "noindex, nofollow",
            "X-Content-Type-Options": "nosniff",
        },
    )


@router.get("/.well-known/assetlinks.json", include_in_schema=False)
def android_asset_links():
    """Android App Links manifest for /a/{opaque_id}."""
    if not settings.android_sha256_cert_fingerprints:
        return []
    return [
        {
            "relation": ["delegate_permission/common.handle_all_urls"],
            "target": {
                "namespace": "android_app",
                "package_name": settings.android_app_package,
                "sha256_cert_fingerprints": settings.android_sha256_cert_fingerprints,
            },
        }
    ]


@router.get("/.well-known/apple-app-site-association", include_in_schema=False)
def apple_app_site_association():
    """iOS Universal Links manifest for /a/* personal links."""
    details = (
        [{"appID": settings.apple_team_app_id, "paths": ["/a/*"]}]
        if settings.apple_team_app_id
        else []
    )
    return {"applinks": {"apps": [], "details": details}}


def _validate_export_access(db: Session, user: User, export_id: str) -> tuple[AlbumExport, Trip]:
    exp = db.get(AlbumExport, export_id)
    if exp is None or exp.member_id != user.id or policy.current_member(db, user.id, exp.trip_id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Export not found")
    trip = db.get(Trip, exp.trip_id)
    if trip is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Export not found")
    now = utcnow()
    if exp.status == "revoked":
        raise HTTPException(status.HTTP_409_CONFLICT, "This export is no longer valid; generate a new PDF")
    if exp.revision != trip.album_revision:
        file_to_del = exp.file_path
        exp.status = "revoked"
        exp.file_path = ""
        exp.updated_at = now
        db.commit()
        if file_to_del:
            storage.delete([file_to_del])
        raise HTTPException(status.HTTP_409_CONFLICT, "Album changed since this export was created")

    if exp.status == "ready":
        rechecked = album_engine.filter_manifest_for_viewer(
            db, user.id, exp.manifest_json, action="export"
        )
        orig_ids = [pid for ch in (exp.manifest_json or {}).get("chapters", []) for pid in ch.get("photo_ids", [])]
        new_ids = [pid for ch in (rechecked or {}).get("chapters", []) for pid in ch.get("photo_ids", [])]
        if rechecked is None or orig_ids != new_ids:
            file_to_del = exp.file_path
            exp.status = "revoked"
            exp.file_path = ""
            exp.updated_at = now
            db.commit()
            if file_to_del:
                storage.delete([file_to_del])
            raise HTTPException(status.HTTP_409_CONFLICT, "Permissions changed; generate a new PDF")
    return exp, trip


@router.post("/trips/{trip_id}/album/me/export", status_code=202)
def queue_pdf_export(
    trip_id: str,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    _require_albums_enabled()
    trip = require_member(db, trip_id, user)
    exportable_count = policy.permitted_photos_query(db, user.id, trip_id, "export").count()
    if exportable_count == 0:
        raise HTTPException(status.HTTP_409_CONFLICT, "No exportable photos are available for PDF export")
    edition = (
        db.query(AlbumEdition)
        .filter(AlbumEdition.trip_id == trip_id, AlbumEdition.member_id == user.id)
        .first()
    )
    if edition is None:
        edition = AlbumEdition(
            trip_id=trip_id,
            member_id=user.id,
            active_revision=trip.album_revision,
            state="ready",
        )
        db.add(edition)
        db.flush()

    existing = (
        db.query(AlbumExport)
        .filter(
            AlbumExport.trip_id == trip_id,
            AlbumExport.member_id == user.id,
            AlbumExport.revision == trip.album_revision,
            AlbumExport.status.in_(["queued", "working", "ready"]),
        )
        .order_by(AlbumExport.created_at.desc())
        .first()
    )
    if existing is not None:
        return {
            "id": existing.id,
            "trip_id": trip_id,
            "revision": existing.revision,
            "status": existing.status,
            "exportable_count": exportable_count,
            "download_url": f"/album-exports/{existing.id}/pdf" if existing.status == "ready" else None,
        }

    exp = AlbumExport(
        edition_id=edition.id,
        trip_id=trip_id,
        member_id=user.id,
        revision=trip.album_revision,
        status="queued",
    )
    db.add(exp)
    db.flush()
    worker.enqueue_job(
        db,
        job_key=f"export:{trip_id}:{user.id}:{trip.album_revision}:{exp.id}",
        task="render_export",
        trip_id=trip_id,
        member_id=user.id,
        revision=trip.album_revision,
        payload={"export_id": exp.id},
    )
    db.commit()
    worker.wake()
    return {
        "id": exp.id,
        "trip_id": trip_id,
        "revision": exp.revision,
        "status": exp.status,
        "exportable_count": exportable_count,
        "download_url": None,
    }


@router.get("/album-exports/{export_id}")
def get_pdf_export_status(
    export_id: str,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    _require_albums_enabled()
    exp, _ = _validate_export_access(db, user, export_id)
    return {
        "id": exp.id,
        "trip_id": exp.trip_id,
        "revision": exp.revision,
        "status": exp.status,
        "error": exp.error,
        "download_url": f"/album-exports/{exp.id}/pdf" if exp.status == "ready" else None,
        "manifest": exp.manifest_json if exp.status == "ready" else None,
        "created_at": iso(exp.created_at),
    }


@router.get("/album-exports/{export_id}/pdf")
def download_pdf_export(
    export_id: str,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    _require_albums_enabled()
    exp, trip = _validate_export_access(db, user, export_id)
    if exp.status != "ready" or not exp.file_path:
        raise HTTPException(status.HTTP_409_CONFLICT, "PDF export is not ready yet")
    try:
        data = storage.read(exp.file_path)
    except StorageError:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Export file not found")
    safe_title = "".join(c if c.isalnum() else "_" for c in (trip.destination or trip.title or "safar")).strip("_") or "safar"
    return Response(
        content=data,
        media_type="application/pdf",
        headers={
            "Cache-Control": "private, no-store",
            "Pragma": "no-cache",
            "X-Content-Type-Options": "nosniff",
            "Content-Disposition": f'inline; filename="{safe_title}_yaadein.pdf"',
        },
    )


# --------------------------------------------------------------------------- optional trip-only face matching


@router.get("/trips/{trip_id}/album/me/face-profile")
def get_face_profile_status(
    trip_id: str,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Return consent & enrollment status only; never returns templates."""
    trip = require_member(db, trip_id, user)
    prof = (
        db.query(TripFaceProfile)
        .filter(TripFaceProfile.trip_id == trip_id, TripFaceProfile.member_id == user.id)
        .first()
    )
    active = prof is not None and face_matching.is_within_matching_window(trip, prof.expires_at)
    return {
        "available": bool(settings.enable_face_matching),
        "enrolled": active,
        "consent_version": prof.consent_version if active else face_matching.CONSENT_VERSION,
        "model_version": prof.model_version if active else face_matching.MODEL_VERSION,
        "expires_at": iso(prof.expires_at) if active else iso(face_matching.matching_window_end(trip)),
    }


@router.put("/trips/{trip_id}/album/me/face-profile")
async def enroll_face_profile(
    trip_id: str,
    selfie: UploadFile = File(...),
    consent_accepted: bool = Form(...),
    consent_version: str = Form(default=face_matching.CONSENT_VERSION),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Enroll trip-only encrypted face template; deletes source selfie immediately."""
    if not settings.enable_face_matching:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "Face matching is disabled")
    if not consent_accepted:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Explicit consent is required to enable matching")
    trip = require_member(db, trip_id, user)
    data = await selfie.read()
    if not data or len(data) > 10 * 1024 * 1024:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Upload a selfie image under 10 MB")
    try:
        encrypted, model_ver = face_matching.enroll_selfie_template(data)
    except face_matching.FaceEnrollmentError as exc:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, str(exc))
    finally:
        # Discard source selfie reference immediately after enrollment.
        del data

    expires_at = face_matching.matching_window_end(trip)
    prof = (
        db.query(TripFaceProfile)
        .filter(TripFaceProfile.trip_id == trip_id, TripFaceProfile.member_id == user.id)
        .first()
    )
    if prof is None:
        prof = TripFaceProfile(
            trip_id=trip_id,
            member_id=user.id,
            consent_version=consent_version[:32],
            encrypted_template=encrypted,
            model_version=model_ver[:64],
            expires_at=expires_at,
        )
        db.add(prof)
    else:
        prof.consent_version = consent_version[:32]
        prof.encrypted_template = encrypted
        prof.model_version = model_ver[:64]
        prof.expires_at = expires_at
    db.flush()

    # Re-queue analysis for pending photos in this trip so suggestions stay fresh without auto-granting.
    pending_photos = (
        db.query(Photo)
        .filter(Photo.trip_id == trip_id, Photo.deleted_at.is_(None), Photo.state == "pending")
        .all()
    )
    for ph in pending_photos:
        worker.enqueue_job(
            db,
            job_key=f"analyze:{ph.id}:enroll:{user.id}:{int(utcnow().timestamp())}",
            task="analyze_photo",
            trip_id=trip_id,
            revision=trip.album_revision,
            member_id=ph.user_id,
            payload={"photo_id": ph.id},
        )
    db.commit()
    worker.wake()
    return {
        "available": True,
        "enrolled": True,
        "consent_version": prof.consent_version,
        "model_version": prof.model_version,
        "expires_at": iso(prof.expires_at),
    }


@router.delete("/trips/{trip_id}/album/me/face-profile")
def withdraw_face_profile(
    trip_id: str,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Withdraw consent, delete encrypted template, and clear pending suggestions referencing user."""
    require_member(db, trip_id, user)
    db.query(TripFaceProfile).filter(
        TripFaceProfile.trip_id == trip_id,
        TripFaceProfile.member_id == user.id,
    ).delete(synchronize_session=False)

    pending = (
        db.query(Photo)
        .filter(Photo.trip_id == trip_id, Photo.deleted_at.is_(None), Photo.state == "pending")
        .all()
    )
    for ph in pending:
        sugg = [
            s
            for s in (ph.suggested_audience or [])
            if (s.get("member_id") if isinstance(s, dict) else s) != user.id
        ]
        if len(sugg) != len(ph.suggested_audience or []):
            ph.suggested_audience = sugg
            if not sugg and ph.suggested_bucket in {"person", "group"}:
                ph.suggested_bucket = "check_these"
    db.commit()
    return {"available": bool(settings.enable_face_matching), "enrolled": False}
