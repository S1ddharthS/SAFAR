"""Durable database-backed background worker for SAFAR Yaadein.

Supports both:
- Embedded background thread started alongside FastAPI on local SQLite setups.
- Standalone worker process: `python -m app.worker`.
"""

from __future__ import annotations

import logging
import secrets
import threading
import time
from datetime import timedelta

from sqlalchemy import update
from sqlalchemy.orm import Session

from app import album_engine, face_matching, geo, pdf_render, policy, vision
from app.config import settings
from app.db import SessionLocal
from app.models import (
    AlbumEdition,
    AlbumExport,
    AlbumJob,
    AlbumLink,
    Photo,
    Trip,
    TripFaceProfile,
    TripMember,
    User,
    utcnow,
)
from app.notify import notify
from app.storage import StorageError, storage

log = logging.getLogger("safar.worker")

ANALYSIS_VERSION = 1
DEFAULT_LEASE_SECONDS = 60

_wake = threading.Event()
_stop = threading.Event()
_thread: threading.Thread | None = None
_thread_lock = threading.Lock()


def wake() -> None:
    _wake.set()


def ensure_album_link(db: Session, edition: AlbumEdition) -> AlbumLink:
    """Return the single active opaque locator for an edition, creating one if needed."""
    link = (
        db.query(AlbumLink)
        .filter(AlbumLink.edition_id == edition.id, AlbumLink.revoked_at.is_(None))
        .order_by(AlbumLink.created_at.desc())
        .first()
    )
    if link is not None:
        return link
    link = AlbumLink(
        opaque_id=secrets.token_urlsafe(24),
        edition_id=edition.id,
        trip_id=edition.trip_id,
        recipient_id=edition.member_id,
    )
    db.add(link)
    db.flush()
    return link


def rotate_album_link(db: Session, edition: AlbumEdition) -> AlbumLink:
    """Revoke existing active links for this edition and issue one new opaque locator."""
    now = utcnow()
    db.query(AlbumLink).filter(
        AlbumLink.edition_id == edition.id,
        AlbumLink.revoked_at.is_(None),
    ).update({AlbumLink.revoked_at: now}, synchronize_session=False)
    link = AlbumLink(
        opaque_id=secrets.token_urlsafe(24),
        edition_id=edition.id,
        trip_id=edition.trip_id,
        recipient_id=edition.member_id,
    )
    db.add(link)
    db.flush()
    return link


def enqueue_job(
    db: Session,
    *,
    job_key: str,
    task: str,
    trip_id: str,
    revision: int,
    member_id: str | None = None,
    payload: dict | None = None,
    max_attempts: int = 3,
    requeue: bool = False,
) -> AlbumJob:
    existing = db.query(AlbumJob).filter(AlbumJob.job_key == job_key).first()
    if existing is not None:
        if requeue and existing.status in {"failed", "cancelled"}:
            existing.status = "queued"
            existing.attempts = 0
            existing.available_at = utcnow()
            existing.lease_until = None
            existing.error_code = ""
            existing.error_message = ""
            existing.updated_at = utcnow()
        return existing
    job = AlbumJob(
        job_key=job_key,
        task=task,
        trip_id=trip_id,
        member_id=member_id,
        revision=revision,
        payload_json=payload or {},
        status="queued",
        attempts=0,
        max_attempts=max_attempts,
        available_at=utcnow(),
    )
    db.add(job)
    return job


def queue_trip_editions(
    db: Session,
    trip: Trip,
    reason: str = "trip_ended",
    member_ids: list[str] | None = None,
) -> list[AlbumEdition]:
    """Queue one edition job per eligible member keyed by (trip, member, revision)."""
    if not settings.enable_personal_albums:
        return []
    members = db.query(TripMember).filter(TripMember.trip_id == trip.id).all()
    target_set = set(member_ids) if member_ids is not None else None
    now = utcnow()
    editions: list[AlbumEdition] = []
    for m in members:
        if target_set is not None and m.user_id not in target_set:
            continue
        edition = (
            db.query(AlbumEdition)
            .filter(AlbumEdition.trip_id == trip.id, AlbumEdition.member_id == m.user_id)
            .first()
        )
        if edition is None:
            edition = AlbumEdition(
                trip_id=trip.id,
                member_id=m.user_id,
                active_revision=trip.album_revision,
                state="queued",
                stage="Queued",
                progress=0,
            )
            db.add(edition)
            db.flush()
        else:
            edition.active_revision = trip.album_revision
            edition.state = "queued"
            edition.stage = "Queued"
            edition.progress = 0
            edition.error = ""
            edition.updated_at = now
        ensure_album_link(db, edition)
        enqueue_job(
            db,
            job_key=f"edition:{trip.id}:{m.user_id}:{trip.album_revision}",
            task="generate_edition",
            trip_id=trip.id,
            member_id=m.user_id,
            revision=trip.album_revision,
            payload={"reason": reason},
        )
        editions.append(edition)
    return editions


def invalidate_stale_work(db: Session, trip: Trip, mark_editions_stale: bool = True) -> None:
    """Cancel superseded edition jobs and revoke outdated exports immediately."""
    now = utcnow()
    db.query(AlbumJob).filter(
        AlbumJob.trip_id == trip.id,
        AlbumJob.task == "generate_edition",
        AlbumJob.revision < trip.album_revision,
        AlbumJob.status.in_(["queued", "working"]),
    ).update({AlbumJob.status: "cancelled", AlbumJob.updated_at: now}, synchronize_session=False)

    exports = db.query(AlbumExport).filter(
        AlbumExport.trip_id == trip.id,
        AlbumExport.revision < trip.album_revision,
        AlbumExport.status.in_(["queued", "working", "ready"]),
    ).all()
    for exp in exports:
        exp.status = "revoked"
        exp.updated_at = now

    if mark_editions_stale:
        db.query(AlbumEdition).filter(
            AlbumEdition.trip_id == trip.id,
            AlbumEdition.state.in_(["queued", "working", "ready", "empty"]),
        ).update({AlbumEdition.state: "stale", AlbumEdition.updated_at: now}, synchronize_session=False)


def reclaim_expired_leases(db: Session) -> int:
    now = utcnow()
    expired = (
        db.query(AlbumJob)
        .filter(
            AlbumJob.status == "working",
            AlbumJob.lease_until.isnot(None),
            AlbumJob.lease_until < now,
        )
        .all()
    )
    count = 0
    for job in expired:
        if job.attempts < job.max_attempts:
            job.status = "queued"
            job.lease_until = None
            job.available_at = now
            job.error_code = "LEASE_EXPIRED"
        else:
            job.status = "failed"
            job.lease_until = None
            job.error_code = "MAX_ATTEMPTS"
            job.error_message = "Worker lease expired after maximum attempts"
        job.updated_at = now
        count += 1
    if count:
        db.commit()
    return count


def claim_next_job(db: Session, lease_seconds: int = DEFAULT_LEASE_SECONDS) -> AlbumJob | None:
    reclaim_expired_leases(db)
    now = utcnow()
    candidates = (
        db.query(AlbumJob.id)
        .filter(AlbumJob.status == "queued", AlbumJob.available_at <= now)
        .order_by(AlbumJob.created_at.asc())
        .limit(5)
        .all()
    )
    for (job_id,) in candidates:
        res = db.execute(
            update(AlbumJob)
            .where(AlbumJob.id == job_id, AlbumJob.status == "queued")
            .values(
                status="working",
                attempts=AlbumJob.attempts + 1,
                lease_until=now + timedelta(seconds=lease_seconds),
                updated_at=now,
            )
        )
        db.commit()
        if res.rowcount == 1:
            return db.get(AlbumJob, job_id)
    return None


def renew_lease(job_id: str, lease_seconds: int = DEFAULT_LEASE_SECONDS) -> None:
    now = utcnow()
    with SessionLocal() as db:
        db.execute(
            update(AlbumJob)
            .where(AlbumJob.id == job_id, AlbumJob.status == "working")
            .values(lease_until=now + timedelta(seconds=lease_seconds), updated_at=now)
        )
        db.commit()


def _handle_analyze_photo(job: AlbumJob) -> None:
    photo_id = (job.payload_json or {}).get("photo_id")
    if not photo_id:
        return
    with SessionLocal() as db:
        photo = db.get(Photo, photo_id)
        if photo is None or photo.deleted:
            return
        trip = db.get(Trip, photo.trip_id)
        if trip is None:
            return
        rel = photo.file_path
        lat, lon, has_place = photo.lat, photo.lon, bool(photo.place_name)
        already_vision = photo.analyzed and photo.analysis_version >= ANALYSIS_VERSION
        profiles = db.query(TripFaceProfile).filter(TripFaceProfile.trip_id == trip.id).all()
        active_members = {
            m.user_id for m in db.query(TripMember).filter(TripMember.trip_id == trip.id).all()
        }
        db.expunge_all()

    try:
        data = storage.read(rel)
    except StorageError as exc:
        log.warning("Photo %s unreadable during analysis: %s", photo_id, exc)
        return

    renew_lease(job.id)
    vis = vision.analyze(data) if not already_vision else None
    place = ""
    if lat is not None and lon is not None and not has_place:
        place = geo.reverse_geocode(lat, lon)

    with SessionLocal() as db:
        photo = db.get(Photo, photo_id)
        trip = db.get(Trip, job.trip_id)
        if photo is None or photo.deleted or trip is None:
            return
        if vis is not None:
            photo.sharpness = vis["sharpness"]
            photo.brightness = vis["brightness"]
            photo.is_blurry = vis["is_blurry"]
            photo.aesthetic = vis["aesthetic"]
            photo.tags = vis["tags"]
            photo.embedding = vis["embedding"]
            photo.analyzed = True
            photo.analysis_version = ANALYSIS_VERSION
        if place:
            photo.place_name = place
        suggestions, bucket = face_matching.analyze_photo_for_review(
            data, photo.tags or [], trip, profiles, active_members
        )
        photo.suggested_audience = suggestions
        photo.suggested_bucket = bucket
        db.commit()


def _handle_generate_edition(job: AlbumJob) -> None:
    if not settings.enable_personal_albums or not job.member_id:
        return
    with SessionLocal() as db:
        trip = db.get(Trip, job.trip_id)
        member = db.get(User, job.member_id)
        edition = (
            db.query(AlbumEdition)
            .filter(AlbumEdition.trip_id == job.trip_id, AlbumEdition.member_id == job.member_id)
            .first()
        )
        if (
            trip is None
            or member is None
            or edition is None
            or trip.status != "ended"
            or trip.album_revision != job.revision
            or policy.current_member(db, member.id, trip.id) is None
        ):
            job.status = "cancelled"
            job.updated_at = utcnow()
            db.commit()
            return
        edition.state = "working"
        edition.stage = "Selecting your permitted moments"
        edition.progress = 25
        edition.updated_at = utcnow()
        db.commit()

    renew_lease(job.id)

    with SessionLocal() as db:
        trip = db.get(Trip, job.trip_id)
        member = db.get(User, job.member_id)
        edition = (
            db.query(AlbumEdition)
            .filter(AlbumEdition.trip_id == job.trip_id, AlbumEdition.member_id == job.member_id)
            .first()
        )
        fresh_job = db.get(AlbumJob, job.id)
        if (
            trip is None
            or member is None
            or edition is None
            or fresh_job is None
            or fresh_job.status != "working"
            or trip.status != "ended"
            or trip.album_revision != job.revision
            or policy.current_member(db, member.id, trip.id) is None
        ):
            if fresh_job is not None:
                fresh_job.status = "cancelled"
                fresh_job.updated_at = utcnow()
                db.commit()
            return

        state, manifest = album_engine.build_personal_manifest(
            db, trip, member, edition, job.revision
        )

        # Re-verify membership, ended state, job state, and revision right before publishing.
        db.expire_all()
        trip_now = db.get(Trip, job.trip_id)
        job_now = db.get(AlbumJob, job.id)
        member_now = policy.current_member(db, job.member_id, job.trip_id)
        if (
            trip_now is None
            or job_now is None
            or job_now.status != "working"
            or trip_now.status != "ended"
            or trip_now.album_revision != job.revision
            or member_now is None
        ):
            if job_now is not None:
                job_now.status = "cancelled"
                job_now.updated_at = utcnow()
                db.commit()
            return

        edition_now = (
            db.query(AlbumEdition)
            .filter(AlbumEdition.trip_id == trip_now.id, AlbumEdition.member_id == job.member_id)
            .first()
        )
        if edition_now is None:
            return
        edition_now.state = state
        edition_now.active_revision = job.revision
        edition_now.manifest_json = manifest
        edition_now.stage = "Ready" if state == "ready" else "No shared photos yet"
        edition_now.progress = 100
        edition_now.error = ""
        edition_now.updated_at = utcnow()
        link = ensure_album_link(db, edition_now)
        notify(
            db,
            [job.member_id],
            "album_ready",
            f"Your {trip_now.destination or trip_now.title} Yaadein album is ready",
            "Open your personal story, gallery, and PDF preview.",
            trip_id=trip_now.id,
            link=f"/a/{link.opaque_id}",
            dedupe_prefix=f"yaadein:{trip_now.id}:{job.revision}",
        )
        db.commit()


def _handle_render_export(job: AlbumJob) -> None:
    export_id = (job.payload_json or {}).get("export_id")
    if not export_id or not job.member_id:
        return
    with SessionLocal() as db:
        exp = db.get(AlbumExport, export_id)
        trip = db.get(Trip, job.trip_id)
        member = db.get(User, job.member_id)
        edition = (
            db.query(AlbumEdition)
            .filter(AlbumEdition.trip_id == job.trip_id, AlbumEdition.member_id == job.member_id)
            .first()
        )
        if (
            exp is None
            or trip is None
            or member is None
            or edition is None
            or exp.status in {"revoked", "failed"}
            or exp.revision != trip.album_revision
            or policy.current_member(db, member.id, trip.id) is None
        ):
            if exp is not None:
                exp.status = "revoked"
                exp.updated_at = utcnow()
                db.commit()
            return
        exp.status = "working"
        exp.updated_at = utcnow()
        db.commit()

    renew_lease(job.id)

    with SessionLocal() as db:
        exp = db.get(AlbumExport, export_id)
        trip = db.get(Trip, job.trip_id)
        member = db.get(User, job.member_id)
        edition = (
            db.query(AlbumEdition)
            .filter(AlbumEdition.trip_id == job.trip_id, AlbumEdition.member_id == job.member_id)
            .first()
        )
        if (
            exp is None
            or trip is None
            or member is None
            or edition is None
            or exp.revision != trip.album_revision
            or policy.current_member(db, member.id, trip.id) is None
        ):
            if exp is not None:
                exp.status = "revoked"
                exp.updated_at = utcnow()
                db.commit()
            return

        export_manifest = album_engine.build_export_manifest(
            db, trip, member, edition, exp.revision
        )
        if export_manifest is None:
            exp.status = "failed"
            exp.error = "No exportable photos available"
            exp.updated_at = utcnow()
            db.commit()
            return

        pdf_bytes = pdf_render.render_album_pdf(db, member.id, export_manifest)

        # Final check before storing/marking ready: ensure no grant/membership/revision changed mid-render.
        db.expire_all()
        trip_now = db.get(Trip, job.trip_id)
        exp_now = db.get(AlbumExport, export_id)
        rechecked = (
            album_engine.filter_manifest_for_viewer(db, member.id, export_manifest, action="export")
            if trip_now and policy.current_member(db, member.id, trip_now.id)
            else None
        )
        if (
            trip_now is None
            or exp_now is None
            or exp_now.status == "revoked"
            or trip_now.album_revision != exp_now.revision
            or rechecked is None
        ):
            if exp_now is not None:
                exp_now.status = "revoked"
                exp_now.error = "Permissions changed while rendering PDF"
                exp_now.updated_at = utcnow()
                db.commit()
            return

        rel = f"exports/{trip_now.id}/{exp_now.id}.pdf"
        storage.put(rel, pdf_bytes, "application/pdf")
        exp_now.file_path = rel
        exp_now.manifest_json = rechecked
        exp_now.status = "ready"
        exp_now.error = ""
        exp_now.updated_at = utcnow()
        db.commit()


_HANDLERS = {
    "analyze_photo": _handle_analyze_photo,
    "generate_edition": _handle_generate_edition,
    "render_export": _handle_render_export,
}


def run_one_job() -> bool:
    """Claim and run a single queued job. Returns True if a job was processed."""
    with SessionLocal() as db:
        job = claim_next_job(db)
        if job is None:
            return False
        job_id = job.id
        task = job.task
        attempts = job.attempts
        max_attempts = job.max_attempts

    handler = _HANDLERS.get(task)
    try:
        if handler is None:
            raise RuntimeError(f"Unknown job task {task}")
        handler(job)
        with SessionLocal() as db:
            row = db.get(AlbumJob, job_id)
            if row is not None and row.status == "working":
                row.status = "done"
                row.lease_until = None
                row.error_code = ""
                row.error_message = ""
                row.updated_at = utcnow()
                db.commit()
    except Exception as exc:
        log.exception("Job %s (%s) failed on attempt %s", job_id, task, attempts)
        now = utcnow()
        with SessionLocal() as db:
            row = db.get(AlbumJob, job_id)
            if row is not None and row.status == "working":
                row.lease_until = None
                row.error_code = type(exc).__name__[:64]
                row.error_message = str(exc)[:500]
                row.updated_at = now
                if attempts < max_attempts:
                    row.status = "queued"
                    row.available_at = now + timedelta(seconds=min(30, 2**attempts))
                else:
                    row.status = "failed"
                    if task == "generate_edition" and row.member_id:
                        ed = (
                            db.query(AlbumEdition)
                            .filter(
                                AlbumEdition.trip_id == row.trip_id,
                                AlbumEdition.member_id == row.member_id,
                            )
                            .first()
                        )
                        if ed is not None and ed.active_revision == row.revision:
                            ed.state = "failed"
                            ed.stage = "Generation failed"
                            ed.error = row.error_message
                            ed.updated_at = now
                db.commit()
    return True


def drain_jobs(max_jobs: int = 100) -> int:
    """Synchronously process queued jobs until empty or max_jobs reached (used in tests/CLI)."""
    ran = 0
    while ran < max_jobs and run_one_job():
        ran += 1
    return ran


def _loop(poll_seconds: float = 1.0) -> None:
    while not _stop.is_set():
        try:
            did_work = run_one_job()
        except Exception:
            log.exception("Worker loop error")
            did_work = False
        if not did_work:
            _wake.wait(timeout=poll_seconds)
            _wake.clear()


def start_worker(poll_seconds: float = 1.0) -> None:
    global _thread
    with _thread_lock:
        if _thread is not None and _thread.is_alive():
            return
        _stop.clear()
        _wake.clear()
        _thread = threading.Thread(target=_loop, args=(poll_seconds,), daemon=True, name="safar-yaadein-worker")
        _thread.start()


def stop_worker() -> None:
    global _thread
    with _thread_lock:
        _stop.set()
        _wake.set()
        if _thread is not None:
            _thread.join(timeout=3.0)
            _thread = None


if __name__ == "__main__":
    from app.db import run_migrations

    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    log.info("Starting standalone SAFAR Yaadein worker")
    run_migrations()
    try:
        _loop(poll_seconds=1.0)
    except KeyboardInterrupt:
        stop_worker()
