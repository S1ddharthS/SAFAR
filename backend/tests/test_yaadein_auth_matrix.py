from datetime import date, timedelta
from io import BytesIO

from PIL import Image, TiffImagePlugin

from app import worker
from app.models import Photo
from app.seed import kerala_plan


def _jpeg_with_exif(color=(200, 120, 40), lat=9.9686, lon=76.2418, taken="2026:01:10 09:15:00") -> bytes:
    img = Image.new("RGB", (640, 480), color)
    px = img.load()
    for x in range(0, 640, 4):
        for y in range(0, 480, 4):
            if (x * 7 + y * 13) % 5 == 0:
                px[x, y] = (255 - color[0], 255 - color[1], 255 - color[2])
    exif = Image.Exif()
    exif[271] = "TestPhone"
    exif[272] = "Pixel 9"
    exif.get_ifd(0x8769)[36867] = taken

    def dms(v):
        v = abs(v)
        d = int(v)
        m = int((v - d) * 60)
        s = round(((v - d) * 60 - m) * 60, 2)
        return (TiffImagePlugin.IFDRational(d), TiffImagePlugin.IFDRational(m), TiffImagePlugin.IFDRational(s))

    gps = exif.get_ifd(0x8825)
    gps[1] = "N" if lat >= 0 else "S"
    gps[2] = dms(lat)
    gps[3] = "E" if lon >= 0 else "W"
    gps[4] = dms(lon)
    buf = BytesIO()
    img.save(buf, "JPEG", exif=exif)
    return buf.getvalue()


def _setup_four_members(client, make_user):
    a = make_user("Arjun")
    b = make_user("Bhavna")
    c = make_user("Chirag")
    d = make_user("Devika")
    outsider = make_user("Outsider")
    start = date.today()
    trip = client.post(
        "/trips",
        json={
            "title": "Coorg Escape",
            "destination": "Coorg",
            "start_date": start.isoformat(),
            "end_date": (start + timedelta(days=2)).isoformat(),
            "plan": kerala_plan(start),
        },
        headers=a["headers"],
    ).json()
    code = client.post(f"/trips/{trip['id']}/invites", headers=a["headers"]).json()["code"]
    for u in (b, c, d):
        assert client.post(f"/invites/{code}/accept", headers=u["headers"]).status_code == 200
    return trip, a, b, c, d, outsider


def test_four_account_acceptance_fixture_and_media_isolation(client, make_user):
    trip, a, b, c, d, outsider = _setup_four_members(client, make_user)
    tid = trip["id"]

    # D uploads 7 photos matching the specification fixture.
    files = [
        ("files", (f"p{i}.jpg", _jpeg_with_exif((20 * i, 30, 210), taken=f"2026:01:10 10:0{i}:00"), "image/jpeg"))
        for i in range(1, 8)
    ]
    up = client.post(f"/trips/{tid}/photos", files=files, headers=d["headers"])
    assert up.status_code == 201, up.text
    uploaded = up.json()["uploaded"]
    assert len(uploaded) == 7
    p1, p2, p3, p4, p5, p6, p7 = [u["id"] for u in uploaded]

    # Before confirmation, ALL 7 are pending and invisible to A, B, C, D galleries & outsider!
    for u in (a, b, c, d):
        assert client.get(f"/trips/{tid}/album/me/gallery", headers=u["headers"]).json()["items"] == []
        assert client.get(f"/trips/{tid}", headers=u["headers"]).json()["photo_count"] == 0
    assert client.get(f"/trips/{tid}", headers=outsider["headers"]).status_code == 404

    # D confirms audiences per fixture table:
    # 1 -> A, export Yes
    assert client.put(
        f"/trips/{tid}/photos/{p1}/audience",
        json={"recipient_ids": [a["id"]], "category": "people", "export_allowed": True, "expected_version": 1},
        headers=d["headers"],
    ).status_code == 200
    # 2 -> A, B, export Yes
    assert client.put(
        f"/trips/{tid}/photos/{p2}/audience",
        json={"recipient_ids": [a["id"], b["id"]], "category": "people", "export_allowed": True},
        headers=d["headers"],
    ).status_code == 200
    # 3 -> B, C, export No (view-only!)
    assert client.put(
        f"/trips/{tid}/photos/{p3}/audience",
        json={"recipient_ids": [b["id"], c["id"]], "category": "people", "export_allowed": False},
        headers=d["headers"],
    ).status_code == 200
    # 4 -> A, B, C, D, scenery, export Yes
    assert client.put(
        f"/trips/{tid}/photos/{p4}/audience",
        json={"recipient_ids": [a["id"], b["id"], c["id"], d["id"]], "category": "scenery", "export_allowed": True},
        headers=d["headers"],
    ).status_code == 200
    # 5 -> stays Pending
    # 6 -> marked private (Nobody)
    assert client.put(
        f"/trips/{tid}/photos/{p6}/audience",
        json={"recipient_ids": [], "category": "private", "export_allowed": False},
        headers=d["headers"],
    ).status_code == 200
    # 7 -> A, B, C, D, group, export Yes
    assert client.put(
        f"/trips/{tid}/photos/{p7}/audience",
        json={"recipient_ids": [a["id"], b["id"], c["id"], d["id"]], "category": "group", "export_allowed": True},
        headers=d["headers"],
    ).status_code == 200

    def gallery_ids(u):
        return {it["id"] for it in client.get(f"/trips/{tid}/album/me/gallery", headers=u["headers"]).json()["items"]}

    assert gallery_ids(a) == {p1, p2, p4, p7}
    assert gallery_ids(b) == {p2, p3, p4, p7}
    assert gallery_ids(c) == {p3, p4, p7}
    assert gallery_ids(d) == {p4, p7}

    # D can manage all 7 uploads; host A cannot manage any of D's uploads
    assert client.get(f"/trips/{tid}/photos/review?status=all", headers=d["headers"]).json()["total"] == 7
    assert client.get(f"/trips/{tid}/photos/review?status=all", headers=a["headers"]).json()["total"] == 0
    assert client.put(
        f"/trips/{tid}/photos/{p5}/audience",
        json={"recipient_ids": [a["id"]], "category": "people", "export_allowed": True},
        headers=a["headers"],
    ).status_code == 404

    # Direct media authorization matrix + EXIF stripping verification
    assert client.get(f"/photos/{p1}/media/thumb").status_code == 401
    assert client.get(f"/photos/{p1}/media/display", headers=b["headers"]).status_code == 404
    assert client.get(f"/photos/{p5}/media/thumb", headers=a["headers"]).status_code == 404
    assert client.get(f"/photos/{p6}/media/thumb", headers=a["headers"]).status_code == 404
    assert client.get(f"/photos/{p1}/media/thumb", headers=outsider["headers"]).status_code == 404
    assert client.get(f"/photos/{p2}/media/raw", headers=b["headers"]).status_code == 404
    assert client.get(f"/photos/{p2}/media/raw?scope=manage", headers=b["headers"]).status_code == 404
    assert client.get(f"/photos/{p2}/media/raw?scope=manage", headers=d["headers"]).status_code == 200

    # Stripped display & thumb have no EXIF / GPS / device make & model, and no-store cache headers
    disp = client.get(f"/photos/{p1}/media/display", headers=a["headers"])
    assert disp.status_code == 200
    assert "no-store" in disp.headers.get("cache-control", "")
    with Image.open(BytesIO(disp.content)) as stripped:
        exif = stripped.getexif()
        assert len(exif) == 0
        assert not exif.get_ifd(0x8825)

    # Start and end trip -> build personal editions
    assert client.post(f"/trips/{tid}/start", headers=a["headers"]).status_code == 200
    assert client.post(f"/trips/{tid}/end", headers=a["headers"]).status_code == 200
    worker.drain_jobs()

    # Check editions for all 4 accounts
    for u, allowed_set in ((a, {p1, p2, p4, p7}), (b, {p2, p3, p4, p7}), (c, {p3, p4, p7}), (d, {p4, p7})):
        ed = client.get(f"/trips/{tid}/album/me", headers=u["headers"]).json()
        assert ed["state"] == "ready"
        manifest = ed["manifest"]
        used = {pid for ch in manifest["chapters"] for pid in ch["photo_ids"]}
        assert used <= allowed_set
        assert p5 not in used and p6 not in used
        assert manifest["cover"]["photo_id"] in allowed_set
        assert manifest["postcard"]["photo_id"] in allowed_set

    # B exports PDF -> MUST exclude view-only Photo 3 and all copy derived from it!
    exp_req = client.post(f"/trips/{tid}/album/me/export", headers=b["headers"])
    assert exp_req.status_code == 202
    exp_id = exp_req.json()["id"]
    worker.drain_jobs()

    exp_status = client.get(f"/album-exports/{exp_id}", headers=b["headers"]).json()
    assert exp_status["status"] == "ready"
    exported_ids = {pid for ch in exp_status["manifest"]["chapters"] for pid in ch["photo_ids"]}
    assert p3 not in exported_ids
    assert exported_ids == {p2, p4, p7}
    assert client.get(f"/album-exports/{exp_id}/pdf", headers=a["headers"]).status_code == 404
    pdf_resp = client.get(f"/album-exports/{exp_id}/pdf", headers=b["headers"])
    assert pdf_resp.status_code == 200 and pdf_resp.content.startswith(b"%PDF-")

    # D withdraws Photo 2 -> old thumbnail, story, and server-hosted PDF immediately unavailable!
    b_link = client.get(f"/trips/{tid}/album/me", headers=b["headers"]).json()["opaque_id"]
    assert client.put(
        f"/trips/{tid}/photos/{p2}/audience",
        json={"recipient_ids": [], "category": "private", "export_allowed": False},
        headers=d["headers"],
    ).status_code == 200
    assert client.get(f"/photos/{p2}/media/thumb", headers=b["headers"]).status_code == 404
    assert client.get(f"/album-exports/{exp_id}", headers=b["headers"]).status_code == 409
    assert client.get(f"/album-exports/{exp_id}/pdf", headers=b["headers"]).status_code == 409

    # Even before worker rebuild finishes, live manifest already hides Photo 2!
    ed_b_now = client.get(f"/trips/{tid}/album/me", headers=b["headers"]).json()
    live_ids = {pid for ch in ed_b_now["manifest"]["chapters"] for pid in ch["photo_ids"]}
    assert p2 not in live_ids

    # After worker rebuilds, corrected book appears at B's same personal link (without p2, keeping viewable p3)!
    worker.drain_jobs()
    resolved = client.get(f"/album-links/{b_link}", headers=b["headers"]).json()
    assert resolved["state"] == "ready"
    rebuilt_ids = {pid for ch in resolved["manifest"]["chapters"] for pid in ch["photo_ids"]}
    assert rebuilt_ids == {p3, p4, p7}

    # New export after p2 withdrawal contains only exportable remaining photos {p4, p7}.
    exp_req2 = client.post(f"/trips/{tid}/album/me/export", headers=b["headers"])
    assert exp_req2.status_code == 202
    exp_id2 = exp_req2.json()["id"]
    worker.drain_jobs()
    exp2 = client.get(f"/album-exports/{exp_id2}", headers=b["headers"]).json()
    assert {pid for ch in exp2["manifest"]["chapters"] for pid in ch["photo_ids"]} == {p4, p7}


def test_optimistic_lock_wrong_tag_hide_delete_and_member_leave(client, make_user):
    trip, a, b, c, d, outsider = _setup_four_members(client, make_user)
    tid = trip["id"]
    up = client.post(
        f"/trips/{tid}/photos",
        files=[("files", ("pic.jpg", _jpeg_with_exif(), "image/jpeg"))],
        headers=d["headers"],
    ).json()
    pid = up["uploaded"][0]["id"]

    # Optimistic version conflict
    assert client.put(
        f"/trips/{tid}/photos/{pid}/audience",
        json={"recipient_ids": [a["id"], b["id"]], "category": "people", "export_allowed": True, "expected_version": 99},
        headers=d["headers"],
    ).status_code == 409

    # Granting a non-member (outsider) fails cleanly
    assert client.put(
        f"/trips/{tid}/photos/{pid}/audience",
        json={"recipient_ids": [outsider["id"]], "category": "people", "export_allowed": True},
        headers=d["headers"],
    ).status_code == 422

    # Valid confirmation
    assert client.put(
        f"/trips/{tid}/photos/{pid}/audience",
        json={"recipient_ids": [a["id"], b["id"]], "category": "people", "export_allowed": True, "expected_version": 1},
        headers=d["headers"],
    ).status_code == 200

    # A hides for self; B still sees it; A unhiding restores only because grant still active
    assert client.post(f"/photos/{pid}/feedback", json={"action": "hide"}, headers=a["headers"]).status_code == 200
    assert client.get(f"/photos/{pid}/media/thumb", headers=a["headers"]).status_code == 404
    assert client.get(f"/photos/{pid}/media/thumb", headers=b["headers"]).status_code == 200
    assert client.post(f"/photos/{pid}/feedback", json={"action": "unhide"}, headers=a["headers"]).status_code == 200
    assert client.get(f"/photos/{pid}/media/thumb", headers=a["headers"]).status_code == 200

    # B reports wrong tag -> IMMEDIATELY suspends distribution for EVERYONE and notifies uploader D
    fb = client.post(f"/photos/{pid}/feedback", json={"action": "wrong_tag", "note": "Not me"}, headers=b["headers"])
    assert fb.status_code == 200 and fb.json()["photo_state"] == "suspended"
    assert client.get(f"/photos/{pid}/media/thumb", headers=a["headers"]).status_code == 404
    assert client.get(f"/photos/{pid}/media/thumb", headers=b["headers"]).status_code == 404
    assert client.get(f"/photos/{pid}/media/thumb?scope=manage", headers=d["headers"]).status_code == 200
    notes_d = client.get("/me/notifications", headers=d["headers"]).json()["items"]
    assert any(n["kind"] == "photo_review_needed" for n in notes_d)

    # D re-confirms only for A -> A sees it again; B leaves & rejoins -> no historical grant!
    assert client.put(
        f"/trips/{tid}/photos/{pid}/audience",
        json={"recipient_ids": [a["id"], b["id"]], "category": "people", "export_allowed": True},
        headers=d["headers"],
    ).status_code == 200
    assert client.get(f"/photos/{pid}/media/thumb", headers=b["headers"]).status_code == 200

    assert client.delete(f"/trips/{tid}/members/{b['id']}", headers=b["headers"]).status_code == 204
    assert client.get(f"/photos/{pid}/media/thumb", headers=b["headers"]).status_code == 404

    code = client.post(f"/trips/{tid}/invites", headers=a["headers"]).json()["code"]
    assert client.post(f"/invites/{code}/accept", headers=b["headers"]).status_code == 200
    assert client.get(f"/photos/{pid}/media/thumb", headers=b["headers"]).status_code == 404

    # Host A cannot delete D's photo; D can delete it
    assert client.delete(f"/photos/{pid}", headers=a["headers"]).status_code == 404
    assert client.delete(f"/photos/{pid}", headers=d["headers"]).status_code == 204
    assert client.get(f"/photos/{pid}/media/thumb", headers=a["headers"]).status_code == 404


def test_well_known_app_links_and_supabase_migration_script(client):
    landing = client.get("/a/some_opaque_locator")
    assert landing.status_code == 200
    assert "noindex" in landing.headers.get("x-robots-tag", "")
    assert "SAFAR Yaadein" in landing.text

    assetlinks = client.get("/.well-known/assetlinks.json")
    assert assetlinks.status_code == 200
    assert isinstance(assetlinks.json(), list)

    aasa = client.get("/.well-known/apple-app-site-association")
    assert aasa.status_code == 200
    assert "applinks" in aasa.json()

    from pathlib import Path

    script = (Path(__file__).resolve().parent.parent / "scripts" / "migrate_to_supabase.py").read_text(
        encoding="utf-8"
    )
    assert "run_migrations()" in script
    assert "Base.metadata.create_all" not in script
    assert "display_path" in script
