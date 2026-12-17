from datetime import date, timedelta
from io import BytesIO

import numpy as np
from PIL import Image

from app import worker
from app.db import SessionLocal
from app.models import AlbumEdition, AlbumJob, Notification, Photo, utcnow
from app.seed import kerala_plan


def _jpeg(color=(120, 180, 90), taken="2026:01:10 11:00:00") -> bytes:
    img = Image.new("RGB", (640, 480), color)
    px = img.load()
    for x in range(0, 640, 4):
        for y in range(0, 480, 4):
            if (x * 5 + y * 11) % 5 == 0:
                px[x, y] = (255 - color[0], 255 - color[1], 255 - color[2])
    exif = Image.Exif()
    exif.get_ifd(0x8769)[36867] = taken
    buf = BytesIO()
    img.save(buf, "JPEG", exif=exif)
    return buf.getvalue()


def test_end_trip_idempotent_resume_lease_recovery_and_retry(client, make_user):
    a = make_user("Host")
    b = make_user("Friend")
    start = date.today()
    trip = client.post(
        "/trips",
        json={
            "title": "Beach Trip",
            "destination": "Goa",
            "start_date": start.isoformat(),
            "end_date": (start + timedelta(days=2)).isoformat(),
            "plan": kerala_plan(start),
        },
        headers=a["headers"],
    ).json()
    tid = trip["id"]
    code = client.post(f"/trips/{tid}/invites", headers=a["headers"]).json()["code"]
    client.post(f"/invites/{code}/accept", headers=b["headers"])

    up = client.post(
        f"/trips/{tid}/photos",
        files=[("files", ("g.jpg", _jpeg(), "image/jpeg"))],
        headers=a["headers"],
    ).json()
    pid = up["uploaded"][0]["id"]
    client.put(
        f"/trips/{tid}/photos/{pid}/audience",
        json={"recipient_ids": [a["id"], b["id"]], "category": "scenery", "export_allowed": True},
        headers=a["headers"],
    )

    assert client.post(f"/trips/{tid}/start", headers=a["headers"]).status_code == 200
    assert client.post(f"/trips/{tid}/end", headers=a["headers"]).status_code == 200
    # Repeated End Trip request must leave the same work in place (no duplicate editions/jobs/notifications)
    assert client.post(f"/trips/{tid}/end", headers=a["headers"]).status_code == 200

    with SessionLocal() as db:
        assert db.query(AlbumEdition).filter(AlbumEdition.trip_id == tid).count() == 2
        jobs = db.query(AlbumJob).filter(AlbumJob.trip_id == tid, AlbumJob.task == "generate_edition").all()
        assert len(jobs) == 2
        # Simulate worker crash mid-job on A's edition (working + expired lease)
        job_a = next(j for j in jobs if j.member_id == a["id"])
        job_a.status = "working"
        job_a.attempts = 1
        job_a.lease_until = utcnow() - timedelta(seconds=30)
        db.commit()

    # Reclaim expired lease and drain all jobs
    with SessionLocal() as db:
        reclaimed = worker.reclaim_expired_leases(db)
        assert reclaimed == 1
    worker.drain_jobs()

    # Only ONE album_ready notification per member!
    notes_a = [n for n in client.get("/me/notifications", headers=a["headers"]).json()["items"] if n["kind"] == "album_ready"]
    notes_b = [n for n in client.get("/me/notifications", headers=b["headers"]).json()["items"] if n["kind"] == "album_ready"]
    assert len(notes_a) == 1 and len(notes_b) == 1

    # Simulate exhausted failed job + explicit retry
    with SessionLocal() as db:
        failed_job = AlbumJob(
            job_key=f"edition:{tid}:{a['id']}:retry_test",
            task="generate_edition",
            trip_id=tid,
            member_id=a["id"],
            revision=trip["album_revision"] + 1,
            status="failed",
            attempts=3,
            max_attempts=3,
            error_code="TEST_FAIL",
        )
        db.add(failed_job)
        db.commit()
        fjid = failed_job.id

    assert client.post(f"/album-jobs/{fjid}/retry", headers=b["headers"]).status_code == 404
    assert client.post(f"/album-jobs/{fjid}/retry", headers=a["headers"]).status_code == 202

    # Resume trip -> invalidates editions and cancels stale queued jobs
    assert client.post(f"/trips/{tid}/resume", headers=a["headers"]).status_code == 200
    assert client.get(f"/trips/{tid}/album/me", headers=a["headers"]).json()["state"] == "stale"

    # End again -> rebuilds cleanly
    assert client.post(f"/trips/{tid}/end", headers=a["headers"]).status_code == 200
    worker.drain_jobs()
    assert client.get(f"/trips/{tid}/album/me", headers=a["headers"]).json()["state"] == "ready"


def test_opaque_links_forwarding_rotation_and_revocation(client, make_user):
    a = make_user("A")
    b = make_user("B")
    start = date.today()
    trip = client.post(
        "/trips",
        json={"title": "Coorg", "destination": "Coorg", "start_date": start.isoformat(), "end_date": start.isoformat(), "plan": kerala_plan(start)},
        headers=a["headers"],
    ).json()
    tid = trip["id"]
    code = client.post(f"/trips/{tid}/invites", headers=a["headers"]).json()["code"]
    client.post(f"/invites/{code}/accept", headers=b["headers"])

    # Empty trip still generates an empty edition + opaque link
    client.post(f"/trips/{tid}/start", headers=a["headers"])
    client.post(f"/trips/{tid}/end", headers=a["headers"])
    worker.drain_jobs()

    ed_a = client.get(f"/trips/{tid}/album/me", headers=a["headers"]).json()
    assert ed_a["state"] == "empty"
    assert ed_a["manifest"]["message"] == "No shared photos yet"
    opaque_a = ed_a["opaque_id"]

    # Neutral landing page leaks zero trip/user metadata
    landing = client.get(f"/a/{opaque_a}")
    assert landing.status_code == 200
    assert "Coorg" not in landing.text and "no-store" in landing.headers.get("cache-control", "")

    # Auth required, forwarding to B fails with 404, A resolves
    assert client.get(f"/album-links/{opaque_a}").status_code == 401
    assert client.get(f"/album-links/{opaque_a}", headers=b["headers"]).status_code == 404
    assert client.get(f"/album-links/{opaque_a}", headers=a["headers"]).status_code == 200

    # Rotate link -> old opaque_id stops working
    rotated = client.post(f"/trips/{tid}/album/me/link?rotate=true", headers=a["headers"]).json()
    assert rotated["opaque_id"] != opaque_a
    assert client.get(f"/album-links/{opaque_a}", headers=a["headers"]).status_code == 404
    assert client.get(f"/album-links/{rotated['opaque_id']}", headers=a["headers"]).status_code == 200

    # Revoke link -> link fails, ordinary in-app membership remains intact
    assert client.delete(f"/trips/{tid}/album/me/link", headers=a["headers"]).status_code == 204
    assert client.get(f"/album-links/{rotated['opaque_id']}", headers=a["headers"]).status_code == 404
    assert client.get(f"/trips/{tid}/album/me", headers=a["headers"]).status_code == 200


def test_skipped_stop_identical_dups_presets_and_revoked_cover(client, make_user):
    a = make_user("A")
    b = make_user("B")
    start = date.today()
    trip = client.post(
        "/trips",
        json={"title": "Hills", "destination": "Coorg", "start_date": start.isoformat(), "end_date": (start + timedelta(days=1)).isoformat(), "plan": kerala_plan(start)},
        headers=a["headers"],
    ).json()
    tid = trip["id"]
    code = client.post(f"/trips/{tid}/invites", headers=a["headers"]).json()["code"]
    client.post(f"/invites/{code}/accept", headers=b["headers"])

    client.post(f"/trips/{tid}/start", headers=a["headers"])
    client.post(f"/trips/{tid}/live/1/mode/independent", headers=b["headers"]).raise_for_status()
    # B skips stop (1, 0) while A visits stop (1, 0)
    client.post(f"/trips/{tid}/stops/1/0/reach", headers=a["headers"])
    client.post(f"/trips/{tid}/stops/1/0/skip", headers=b["headers"])
    client.patch(f"/trips/{tid}/stops/1/0", json={"note": "Best sunrise chai"}, headers=a["headers"])

    # Upload 3 photos:
    # p_stop: at stop (1, 0) shared to both A and B (B skipped it -> must go to shared section!)
    # p_dup_a, p_dup_b: identical embeddings; p_dup_a granted to A ONLY (higher aesthetic), p_dup_b granted to B ONLY
    up = client.post(
        f"/trips/{tid}/photos",
        files=[
            ("files", ("stop.jpg", _jpeg((180, 120, 60)), "image/jpeg")),
            ("files", ("dup_a.jpg", _jpeg((90, 150, 200)), "image/jpeg")),
            ("files", ("dup_b.jpg", _jpeg((90, 150, 200)), "image/jpeg")),
        ],
        data={"stop_day": "1", "stop_index": "0"},
        headers=a["headers"],
    ).json()
    p_stop, p_dup_a, p_dup_b = [u["id"] for u in up["uploaded"]]

    # Assign identical unit embeddings to p_dup_a (aesthetic 9.0) and p_dup_b (aesthetic 6.0)
    vec = (np.ones(512, dtype=np.float32) / np.sqrt(512)).astype(np.float16).tobytes()
    with SessionLocal() as db:
        pa = db.get(Photo, p_dup_a)
        pb = db.get(Photo, p_dup_b)
        pa.embedding = vec
        pa.aesthetic = 9.0
        pa.analyzed = True
        pa.stop_day = None
        pa.stop_index = None
        pb.embedding = vec
        pb.aesthetic = 6.0
        pb.analyzed = True
        pb.stop_day = None
        pb.stop_index = None
        db.commit()

    client.put(f"/trips/{tid}/photos/{p_stop}/audience", json={"recipient_ids": [a["id"], b["id"]], "category": "scenery", "export_allowed": True}, headers=a["headers"])
    client.put(f"/trips/{tid}/photos/{p_dup_a}/audience", json={"recipient_ids": [a["id"]], "category": "people", "export_allowed": True}, headers=a["headers"])
    client.put(f"/trips/{tid}/photos/{p_dup_b}/audience", json={"recipient_ids": [b["id"]], "category": "people", "export_allowed": True}, headers=a["headers"])

    client.post(f"/trips/{tid}/end", headers=a["headers"])
    worker.drain_jobs()

    ed_a = client.get(f"/trips/{tid}/album/me", headers=a["headers"]).json()
    ed_b = client.get(f"/trips/{tid}/album/me", headers=b["headers"]).json()

    # Coorg auto-picks pine_paper style
    assert ed_a["style"] == "pine_paper"
    # A's stop chapter keeps A's note
    assert any(ch.get("note") == "Best sunrise chai" for ch in ed_a["manifest"]["chapters"])
    # B skipped stop (1, 0): p_stop goes into shared section, NEVER leaks A's note, AND p_dup_b is NOT dropped!
    b_chapters = ed_b["manifest"]["chapters"]
    assert any(ch.get("is_shared_section") and p_stop in ch["photo_ids"] for ch in b_chapters)
    assert all(ch.get("note", "") == "" for ch in b_chapters)
    b_all_ids = {pid for ch in b_chapters for pid in ch["photo_ids"]}
    assert p_dup_b in b_all_ids and p_dup_a not in b_all_ids

    # Custom style + cover override, then revoke that cover photo
    patched = client.patch(
        f"/trips/{tid}/album/me",
        json={"style": "ocean_sand", "cover_photo_id": p_dup_b},
        headers=b["headers"],
    ).json()
    assert patched["style"] == "ocean_sand"
    assert patched["manifest"]["cover"]["photo_id"] == p_dup_b

    # Revoke p_dup_b -> cover immediately falls back to permitted p_stop!
    client.put(f"/trips/{tid}/photos/{p_dup_b}/audience", json={"recipient_ids": [], "category": "private", "export_allowed": False}, headers=a["headers"])
    after_revoke = client.get(f"/trips/{tid}/album/me", headers=b["headers"]).json()
    assert after_revoke["manifest"]["cover"]["photo_id"] == p_stop
