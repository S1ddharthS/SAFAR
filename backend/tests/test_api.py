from datetime import date, timedelta
from io import BytesIO

from PIL import Image, TiffImagePlugin

from app.seed import kerala_plan


def _jpeg(color=(200, 120, 40), lat=None, lon=None, taken=None, size=(640, 480), noise=True) -> bytes:
    img = Image.new("RGB", size, color)
    if noise:  # add texture so the blur detector sees a "sharp" photo
        px = img.load()
        for x in range(0, size[0], 4):
            for y in range(0, size[1], 4):
                if (x * 7 + y * 13) % 5 == 0:
                    px[x, y] = (255 - color[0], 255 - color[1], 255 - color[2])
    exif = Image.Exif()
    if taken:
        exif.get_ifd(0x8769)[36867] = taken
    if lat is not None:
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


def test_register_login_me(client, make_user):
    u = make_user("Asha")
    r = client.post("/auth/login", json={"email": u["email"], "password": "secret123"})
    assert r.status_code == 200
    assert client.get("/me", headers=u["headers"]).json()["name"] == "Asha"
    assert client.post("/auth/login", json={"email": u["email"], "password": "nope"}).status_code == 401
    assert client.get("/me").status_code == 401


def test_plan_without_ai_returns_503(client, make_user):
    u = make_user()
    r = client.post("/ai/plan", json={"prompt": "4 days in Kerala"}, headers=u["headers"])
    assert r.status_code == 503
    assert "AI is unavailable" in r.json()["detail"]


def test_open_trip_join_flow_and_matching(client, make_user):
    host = make_user("Host", ["nature", "food"])
    guest = make_user("Guest", ["nature"])
    start = date.today() + timedelta(days=10)
    r = client.post(
        "/trips",
        json={
            "title": "Kerala trip",
            "destination": "Munnar, Kerala",
            "start_date": start.isoformat(),
            "end_date": (start + timedelta(days=2)).isoformat(),
            "is_public": True,
            "max_members": 2,
            "interests": ["nature"],
            "plan": kerala_plan(start),
        },
        headers=host["headers"],
    )
    assert r.status_code == 201, r.text
    trip = r.json()
    assert trip["my_role"] == "owner" and trip["has_plan"] and trip["region"] == "Kerala, India"

    # Guest sees it in explore when searching another Kerala town
    found = client.get("/explore", params={"q": "Alleppey"}, headers=guest["headers"]).json()
    assert any(t["id"] == trip["id"] for t in found)
    assert client.get("/explore", params={"q": "Goa"}, headers=guest["headers"]).json() == []

    # Guest's own trip to Kochi on overlapping dates -> host trip shows as a match
    g = client.post(
        "/trips",
        json={"title": "Kochi", "destination": "Fort Kochi", "start_date": (start + timedelta(days=1)).isoformat(),
              "end_date": (start + timedelta(days=4)).isoformat()},
        headers=guest["headers"],
    ).json()
    matches = client.get(f"/trips/{g['id']}/matches", headers=guest["headers"]).json()
    assert matches and matches[0]["id"] == trip["id"] and matches[0]["overlap_days"] == 2

    # Request, approve, membership
    jr = client.post(f"/trips/{trip['id']}/join-requests", json={"message": "hi"}, headers=guest["headers"])
    assert jr.status_code == 201
    incoming = client.get("/me/join-requests", headers=host["headers"]).json()["incoming"]
    assert incoming[0]["user"]["name"] == "Guest"
    assert client.post(f"/join-requests/{jr.json()['id']}/approve", headers=guest["headers"]).status_code == 403
    ok = client.post(f"/join-requests/{jr.json()['id']}/approve", headers=host["headers"])
    assert ok.status_code == 200 and ok.json()["status"] == "approved"
    detail = client.get(f"/trips/{trip['id']}", headers=guest["headers"]).json()
    assert detail["my_role"] == "member" and detail["seats_left"] == 0

    # Full trip disappears from explore
    third = make_user("Third")
    assert all(t["id"] != trip["id"] for t in client.get("/explore", headers=third["headers"]).json())


def test_private_trip_hidden_and_invite(client, make_user):
    owner = make_user("Owner")
    friend = make_user("Friend")
    trip = client.post("/trips", json={"title": "Secret", "destination": "Goa"}, headers=owner["headers"]).json()
    assert client.get(f"/trips/{trip['id']}", headers=friend["headers"]).status_code == 404
    code = client.post(f"/trips/{trip['id']}/invites", headers=owner["headers"]).json()["code"]
    joined = client.post(f"/invites/{code.lower()}/accept", headers=friend["headers"])
    assert joined.status_code == 200 and joined.json()["my_role"] == "member"


def test_photo_upload_exif_and_album(client, make_user):
    a = make_user("Asha")
    b = make_user("Ben")
    trip = client.post(
        "/trips",
        json={"title": "Kochi day", "destination": "Kochi", "plan": kerala_plan(date.today())},
        headers=a["headers"],
    ).json()
    code = client.post(f"/trips/{trip['id']}/invites", headers=a["headers"]).json()["code"]
    client.post(f"/invites/{code}/accept", headers=b["headers"])

    files_a = [
        ("files", (f"a{i}.jpg", _jpeg((30 * i, 100, 160), 9.9686, 76.2418, f"2026:01:10 09:{10 + i}:00"), "image/jpeg"))
        for i in range(4)
    ]
    r = client.post(f"/trips/{trip['id']}/photos", files=files_a, headers=a["headers"])
    assert r.status_code == 201, r.text
    body = r.json()
    assert len(body["uploaded"]) == 4 and body["with_gps"] == 4 and body["with_time"] == 4
    first = body["uploaded"][0]
    assert abs(first["lat"] - 9.9686) < 0.001 and first["taken_at"].startswith("2026-01-10T09:10")

    # Ben's photos: later the same day, 60 km away -> a separate chapter; one is not an image
    files_b = [
        ("files", (f"b{i}.jpg", _jpeg((200, 40 * i, 90), 10.0889, 77.0595, f"2026:01:10 16:{10 + i}:00"), "image/jpeg"))
        for i in range(3)
    ] + [("files", ("notes.txt", b"hello", "text/plain"))]
    r = client.post(f"/trips/{trip['id']}/photos", files=files_b, headers=b["headers"])
    assert len(r.json()["uploaded"]) == 3 and len(r.json()["skipped"]) == 1

    # Pending uploads are private until confirmed by uploader -> gallery is empty, review queue has them
    assert len(client.get(f"/trips/{trip['id']}/photos", headers=b["headers"]).json()) == 0
    rev_a = client.get(f"/trips/{trip['id']}/photos/review", headers=a["headers"]).json()
    rev_b = client.get(f"/trips/{trip['id']}/photos/review", headers=b["headers"]).json()
    assert rev_a["total"] == 4 and rev_b["total"] == 3

    from app import worker
    worker.drain_jobs()

    # Confirm all uploaded photos as shared scenery for both A and B
    ids_a = [p["id"] for p in rev_a["items"]]
    ids_b = [p["id"] for p in rev_b["items"]]
    client.put(
        f"/trips/{trip['id']}/photos/review/bulk",
        json={"photo_ids": ids_a, "recipient_ids": [a["id"], b["id"]], "category": "scenery", "export_allowed": True},
        headers=a["headers"],
    )
    client.put(
        f"/trips/{trip['id']}/photos/review/bulk",
        json={"photo_ids": ids_b, "recipient_ids": [a["id"], b["id"]], "category": "scenery", "export_allowed": True},
        headers=b["headers"],
    )
    assert len(client.get(f"/trips/{trip['id']}/photos", headers=b["headers"]).json()) == 7

    # Legacy /uploads and /albums routes are retired
    assert client.post(f"/trips/{trip['id']}/albums", headers=a["headers"]).status_code == 410
    assert client.get(f"/uploads/{first['id']}.jpg").status_code == 404

    # Start and end trip -> queues personal Yaadein editions
    assert client.post(f"/trips/{trip['id']}/start", headers=a["headers"]).status_code == 200
    assert client.post(f"/trips/{trip['id']}/end", headers=a["headers"]).status_code == 200
    worker.drain_jobs()

    ed_b = client.get(f"/trips/{trip['id']}/album/me", headers=b["headers"]).json()
    assert ed_b["state"] == "ready", ed_b
    manifest = ed_b["manifest"]
    assert len(manifest["chapters"]) == 2
    assert manifest["cover"]["url"].startswith("/photos/")
    assert all(p["caption"] for c in manifest["chapters"] for p in c["photos"])
    assert client.get(manifest["cover"]["url"]).status_code == 401
    assert client.get(manifest["cover"]["url"], headers=b["headers"]).status_code == 200


def test_clustering_and_layout_helpers():
    from datetime import datetime
    from types import SimpleNamespace

    from app.geo import cluster_photos
    from app.pipelines import _layout

    def p(h, m, lat=9.96, lon=76.24, day=10):
        return SimpleNamespace(taken_at=datetime(2026, 1, day, h, m), lat=lat, lon=lon, place_name="")

    photos = [p(9, 0), p(9, 20), p(9, 40), p(15, 0), p(15, 10), p(10, 0, day=11), p(10, 5, day=11)]
    chapters = cluster_photos(photos)
    assert [len(c) for c in chapters] == [3, 2, 2]
    assert _layout(1) == ["hero"]
    assert _layout(4) == ["hero", "third", "third", "third"]
    assert _layout(5) == ["hero", "half", "half", "half", "half"]
    assert _layout(2) == ["hero", "wide"]
    assert _layout(6) == ["hero", "half", "half", "third", "third", "third"]
