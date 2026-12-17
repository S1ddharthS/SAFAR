from datetime import date, timedelta

from app import ai, nearby, weather
from app.seed import kerala_plan


def _trip(client, owner, **extra):
    start = date.today() + timedelta(days=20)
    body = {
        "title": "Kerala",
        "destination": "Kerala",
        "start_date": start.isoformat(),
        "end_date": (start + timedelta(days=3)).isoformat(),
        "plan": kerala_plan(start),
        **extra,
    }
    r = client.post("/trips", json=body, headers=owner["headers"])
    assert r.status_code == 201, r.text
    return r.json()


def _join(client, trip, owner, user):
    code = client.post(f"/trips/{trip['id']}/invites", headers=owner["headers"]).json()["code"]
    assert client.post(f"/invites/{code}/accept", headers=user["headers"]).status_code == 200


def test_notifications_on_join_request(client, make_user):
    host, guest = make_user("Host"), make_user("Guest")
    trip = _trip(client, host, is_public=True)
    client.post(f"/trips/{trip['id']}/join-requests", json={"message": "hi"}, headers=guest["headers"])
    inbox = client.get("/me/notifications", headers=host["headers"]).json()
    assert inbox["unread"] >= 1 and inbox["items"][0]["kind"] == "join_request"
    req = client.get(f"/trips/{trip['id']}/join-requests", headers=host["headers"]).json()[0]
    client.post(f"/join-requests/{req['id']}/approve", headers=host["headers"])
    g = client.get("/me/notifications", headers=guest["headers"]).json()
    assert g["items"][0]["kind"] == "join_approved"
    assert client.post("/me/notifications/read-all", headers=guest["headers"]).json()["unread"] == 0


def test_checklist_crud_and_suggest_fallback(client, make_user):
    a = make_user("A")
    trip = _trip(client, a)
    r = client.post(f"/trips/{trip['id']}/checklist", json={"text": "Sunscreen", "category": "packing"}, headers=a["headers"])
    item = r.json()
    r = client.patch(f"/checklist/{item['id']}", json={"done": True}, headers=a["headers"])
    assert r.json()["done"] and r.json()["done_by"]["name"] == "A"
    r = client.post(f"/trips/{trip['id']}/checklist/suggest", headers=a["headers"])
    assert r.status_code == 200 and r.json()["provider"] == "template" and r.json()["added"] > 0
    assert client.delete(f"/checklist/{item['id']}", headers=a["headers"]).status_code == 204


def test_expenses_balances_settlement_csv(client, make_user):
    a, b = make_user("Ann"), make_user("Ben")
    trip = _trip(client, a)
    _join(client, trip, a, b)
    tid = trip["id"]
    client.post(f"/trips/{tid}/expenses", json={"title": "Houseboat", "amount": 9000}, headers=a["headers"])
    bal = client.get(f"/trips/{tid}/expenses/balances", headers=b["headers"]).json()
    assert bal["total"] == 9000 and bal["my_share"] == 4500
    assert bal["transfers"] == [{"from": b["id"], "to": a["id"], "amount": 4500.0, "from_name": "Ben", "to_name": "Ann"}]
    assert any(n["kind"] == "expense" for n in client.get("/me/notifications", headers=b["headers"]).json()["items"])
    client.post(f"/trips/{tid}/settlements", json={"to_user": a["id"], "amount": 4500}, headers=b["headers"])
    bal = client.get(f"/trips/{tid}/expenses/balances", headers=a["headers"]).json()
    assert bal["transfers"] == [] and bal["total"] == 9000
    csv = client.get(f"/trips/{tid}/expenses/export", headers=a["headers"])
    assert csv.headers["content-type"].startswith("text/csv") and "Houseboat" in csv.text
    r = client.post(f"/trips/{tid}/expenses", json={"title": "x", "amount": 10, "shares": {a["id"]: 3}}, headers=a["headers"])
    assert r.status_code == 422


def test_chat_paging_and_unread(client, make_user):
    a, b = make_user("Ann"), make_user("Ben")
    trip = _trip(client, a)
    _join(client, trip, a, b)
    tid = trip["id"]
    first = client.post(f"/trips/{tid}/messages", json={"text": "hello"}, headers=a["headers"]).json()
    client.post(f"/trips/{tid}/messages", json={"text": "ready?"}, headers=a["headers"])
    summary = client.get(f"/trips/{tid}", headers=b["headers"]).json()
    assert summary["unread_messages"] == 2
    msgs = client.get(f"/trips/{tid}/messages", headers=b["headers"]).json()
    assert any(m["kind"] == "system" and "joined" in m["text"] for m in msgs)
    newer = client.get(f"/trips/{tid}/messages", params={"after": first["created_at"]}, headers=b["headers"]).json()
    assert [m["text"] for m in newer] == ["ready?"]
    client.post(f"/trips/{tid}/messages/read", headers=b["headers"])
    assert client.get(f"/trips/{tid}", headers=b["headers"]).json()["unread_messages"] == 0


def test_proposal_majority(client, make_user):
    a, b, c = make_user("Ann"), make_user("Ben"), make_user("Cy")
    trip = _trip(client, a)
    _join(client, trip, a, b)
    _join(client, trip, a, c)
    tid = trip["id"]
    plan = dict(trip["plan"])
    plan["days"] = plan["days"][:-1]
    r = client.post(f"/trips/{tid}/proposals", json={"instruction": "Make it shorter", "plan": plan}, headers=b["headers"])
    p = r.json()["proposal"]
    assert p["status"] == "open" and p["votes"]["yes"] == 1 and p["votes"]["needed"] == 2
    assert any("removed" in line for line in p["change_summary"])
    assert client.post(f"/proposals/{p['id']}/vote", json={"yes": True}, headers=c["headers"]).json()["status"] == "applied"
    assert len(client.get(f"/trips/{tid}", headers=a["headers"]).json()["plan"]["days"]) == len(plan["days"])
    # a second proposal rejected by two "no" votes
    p2 = client.post(f"/trips/{tid}/proposals", json={"instruction": "Same again", "plan": plan}, headers=b["headers"]).json()["proposal"]
    client.post(f"/proposals/{p2['id']}/vote", json={"yes": False}, headers=a["headers"])
    assert client.post(f"/proposals/{p2['id']}/vote", json={"yes": False}, headers=c["headers"]).json()["status"] == "rejected"


def test_solo_proposal_applies_immediately(client, make_user):
    a = make_user("Solo")
    trip = _trip(client, a)
    plan = dict(trip["plan"], title="New title")
    r = client.post(f"/trips/{trip['id']}/proposals", json={"instruction": "Rename", "plan": plan}, headers=a["headers"])
    assert r.json()["proposal"]["status"] == "applied"


def test_discoverable_matching_and_invitation(client, make_user):
    a, b = make_user("Ann"), make_user("Ben")
    mine = _trip(client, a)
    theirs = _trip(client, b, title="Munnar escape", destination="Munnar", discoverable=True)
    assert all(t["id"] != theirs["id"] for t in client.get("/explore", headers=a["headers"]).json())
    matches = client.get(f"/trips/{mine['id']}/matches", headers=a["headers"]).json()
    hit = next(m for m in matches if m["id"] == theirs["id"])
    assert hit["joinable"] is False and hit["has_plan"] is False
    assert any(n["kind"] == "match" for n in client.get("/me/notifications", headers=b["headers"]).json()["items"])
    inv = client.post(f"/trips/{mine['id']}/invitations", json={"user_id": b["id"]}, headers=a["headers"]).json()
    mine_list = client.get("/me/invitations", headers=b["headers"]).json()
    assert mine_list[0]["id"] == inv["id"]
    assert client.post(f"/invitations/{inv['id']}/accept", headers=b["headers"]).json()["status"] == "accepted"
    assert client.get(f"/trips/{mine['id']}", headers=b["headers"]).json()["my_role"] == "member"


def test_safety_check_in_notifies_members(client, make_user):
    a, b = make_user("Ann"), make_user("Ben")
    trip = _trip(client, a)
    _join(client, trip, a, b)
    r = client.post("/me/safety/contacts", json={"name": "Mom", "phone": "+91 98765 43210"}, headers=a["headers"])
    assert r.json()["phone"] == "+919876543210"
    r = client.post("/me/safety/check-ins", json={"trip_id": trip["id"], "lat": 9.9, "lon": 76.2, "status": "sos"}, headers=a["headers"])
    assert r.status_code == 201
    assert client.get("/me/notifications", headers=b["headers"]).json()["items"][0]["kind"] == "sos"
    latest = client.get(f"/trips/{trip['id']}/check-ins", headers=b["headers"]).json()
    assert latest[0]["status"] == "sos" and "maps" in latest[0]["maps_url"]
    safety = client.get("/me/safety", headers=a["headers"]).json()
    assert len(safety["contacts"]) == 1 and any(h["number"] == "112" for h in safety["helplines"])


def test_weather_assistant_backup_nearby(client, make_user, monkeypatch):
    a = make_user("Ann")
    trip = _trip(client, a)
    start = date.fromisoformat(trip["start_date"])

    def fake_fetch(lat, lon):
        return [{"date": (start + timedelta(days=i)).isoformat(), "label": "Rain", "icon": "rain", "wet": True,
                 "tmax": 29, "tmin": 23, "rain_prob": 80} for i in range(4)]

    monkeypatch.setattr(weather, "_fetch", fake_fetch)
    w = client.get(f"/trips/{trip['id']}/weather", headers=a["headers"]).json()
    assert w[0]["available"] and w[0]["rain_prob"] == 80

    monkeypatch.setattr(ai, "chat_about_trip", lambda ctx, plan, msgs: ({"reply": "Try Kayees", "suggestions": ["More?"]}, "test"))
    r = client.post(f"/trips/{trip['id']}/assistant", json={"messages": [{"role": "user", "text": "Biryani?"}]}, headers=a["headers"])
    assert r.json()["reply"] == "Try Kayees"

    r = client.post(f"/trips/{trip['id']}/days/1/backup", headers=a["headers"])
    assert r.status_code == 503  # no AI in tests

    monkeypatch.setattr(nearby, "search", lambda lat, lon, kind, radius_m=1500: [{"name": "Cafe", "distance_m": 10}])
    assert client.get("/nearby", params={"lat": 9.9, "lon": 76.2, "kind": "cafe"}, headers=a["headers"]).json()[0]["name"] == "Cafe"
    assert client.get("/nearby", params={"lat": 9.9, "lon": 76.2, "kind": "zoo"}, headers=a["headers"]).status_code == 422


def test_cached_preview_and_plan_cover(client, make_user, monkeypatch):
    from app.config import settings
    from app.db import SessionLocal
    from app.models import PlaceImage
    from app.place_images import place_key

    user = make_user()
    plan = kerala_plan(date.today())
    item = plan["days"][0]["items"][0]
    item.update(name="Preview Castle", type="sightseeing")
    url = "https://images.example/castle.jpg"
    with SessionLocal() as db:
        db.add(PlaceImage(key=place_key(item), url=url, credit="Castle photographer"))
        db.commit()
    monkeypatch.setattr(ai, "plan_trip", lambda *args: (plan, "test"))
    with monkeypatch.context() as enabled:
        enabled.setattr(settings, "enable_covers", True)
        preview = client.post("/ai/plan", json={"prompt": "Kerala"}, headers=user["headers"]).json()["plan"]
    shot = preview["days"][0]["items"][0]
    assert shot["image"] == url and "image_checked" not in shot
    trip = _trip(client, user, plan=preview)
    assert trip["cover_url"] == url and trip["cover_credit"] == "Castle photographer"


def test_cover_search_terms():
    from app.covers import search_terms

    assert search_terms("Munnar", "Kerala, India") == ["Munnar Kerala", "Munnar", "Tourism in Kerala"]
    assert search_terms("Manali, Himachal Pradesh") == ["Manali Himachal Pradesh", "Manali", "Tourism in Himachal Pradesh"]
    assert search_terms("Goa", "Goa, India") == ["Goa"]


def test_stock_cover_until_own_photos(client, make_user, monkeypatch):
    from app import covers

    monkeypatch.setattr(covers, "find_cover", lambda d, r="", p=None: {
        "url": "https://images.example/munnar.jpg", "credit": "Asha · Unsplash", "source": "unsplash", "title": d})
    a = make_user("Ann")
    trip = _trip(client, a, title="Hills", destination="Munnar")
    t = client.get(f"/trips/{trip['id']}", headers=a["headers"]).json()
    assert t["cover_url"] == "https://images.example/munnar.jpg" and t["cover_credit"] == "Asha · Unsplash"


def test_invite_code_is_reused_and_visible(client, make_user):
    a = make_user("Ann")
    trip = _trip(client, a)
    first = client.get(f"/trips/{trip['id']}/invite", headers=a["headers"]).json()
    again = client.post(f"/trips/{trip['id']}/invites", headers=a["headers"]).json()
    assert first["code"] == again["code"] and len(first["code"]) == 6
    fresh = client.post(f"/trips/{trip['id']}/invites", params={"fresh": True}, headers=a["headers"]).json()
    assert fresh["code"] != first["code"]


def test_trip_types(client, make_user):
    from app import ai

    a = make_user("Ann")
    solo = _trip(client, a, trip_type="solo")
    assert solo["trip_type"] == "solo" and solo["max_members"] == 1 and not solo["is_public"]
    open_trip = _trip(client, a, trip_type="open")
    assert open_trip["trip_type"] == "open" and open_trip["is_public"]
    assert _trip(client, a)["trip_type"] == "friends"

    # Switching a solo trip to open lists it and makes room for others.
    r = client.patch(f"/trips/{solo['id']}", json={"trip_type": "open"}, headers=a["headers"]).json()
    assert r["is_public"] and r["max_members"] >= 2
    # Turning off "open" from settings makes it a friends trip.
    r = client.patch(f"/trips/{open_trip['id']}", json={"trip_type": "friends"}, headers=a["headers"]).json()
    assert not r["is_public"] and r["trip_type"] == "friends"
    assert "SOLO" in ai.TRIP_STYLE["solo"]


def test_place_picture_matching():
    from app.place_images import pick_page

    kochi = (9.958, 76.259)
    pages = [
        {"index": 1, "title": "Mysore Palace", "thumbnail": {"source": "https://x/mysore.jpg"},
         "coordinates": [{"lat": 12.30, "lon": 76.65}]},
        {"index": 2, "title": "Mattancherry Palace", "thumbnail": {"source": "https://x/mattancherry.jpg"},
         "coordinates": [{"lat": 9.958, "lon": 76.259}]},
    ]
    assert pick_page(pages, "Mattancherry Palace", *kochi)["url"].endswith("mattancherry.jpg")
    # Right name but 300 km away: rejected.
    far = [{**pages[1], "coordinates": [{"lat": 12.3, "lon": 76.6}]}]
    assert pick_page(far, "Mattancherry Palace", *kochi) is None
    # Only generic words ("beach", "sunset"): never guess.
    assert pick_page(pages, "Sunset at the beach", *kochi) is None
    # Maps and logos are skipped.
    logo = [{"index": 1, "title": "Mattancherry", "thumbnail": {"source": "https://x/Mattancherry_map.svg"}}]
    assert pick_page(logo, "Mattancherry Palace", None, None) is None


def test_enrich_plan_days_and_places():
    from app.place_images import enrich_plan

    plan = {"region": "Kerala", "days": [
        {"day": 1, "base": "Kochi", "items": [
            {"name": "Mattancherry Palace", "area": "Kochi", "type": "sight"},
            {"name": "Cab to hotel", "area": "Kochi", "type": "transport"},
            {"name": "Kashi Art Cafe", "area": "Fort Kochi", "type": "food"},
        ]},
        {"day": 2, "base": "Kochi", "items": [{"name": "Chinese Fishing Nets", "area": "Fort Kochi", "type": "sight"}]},
    ]}
    calls = []

    def place(key, item):
        calls.append(key)
        return {"url": f"https://img/{item['name']}.jpg", "credit": "Wikimedia"} if "cafe" not in key else None

    def day(key, info):
        return {"url": "https://img/kochi-town.jpg", "credit": "Someone · Unsplash"}

    assert enrich_plan(plan, place, day)
    d1, d2 = plan["days"]
    assert d1["image"].endswith("kochi-town.jpg")
    assert d1["items"][0]["image"].endswith("Mattancherry Palace.jpg")
    assert "image" not in d1["items"][1] and "image" not in d1["items"][2]  # transport skipped, cafe not found
    assert d2["image"].endswith("Chinese Fishing Nets.jpg")  # same town again: uses its own place photo
    assert not any("transport" in c or "cab" in c for c in calls)
    assert not enrich_plan(plan, place, day)  # already checked: no new lookups


def test_cover_429_does_not_mark_none(client, make_user, monkeypatch):
    from app import covers, pipelines
    from app.config import settings

    a = make_user("Ann")
    trip = _trip(client, a, title="Hills", destination="Munnar")

    def rate_limited(*args, **kwargs):
        raise covers.LookupUnavailable("HTTP 429")

    monkeypatch.setattr(settings, "enable_covers", True)
    monkeypatch.setattr(covers, "_polite_get", rate_limited)
    pipelines.fetch_cover(trip["id"])

    # Still retryable (cover_source was not persisted as "none").
    monkeypatch.setattr(covers, "find_cover", lambda *args, **kwargs: {
        "url": "https://images.example/munnar.jpg", "credit": "Wiki", "source": "wikipedia", "title": "Munnar",
    })
    pipelines.fetch_cover(trip["id"])
    monkeypatch.setattr(settings, "enable_covers", False)
    t = client.get(f"/trips/{trip['id']}", headers=a["headers"]).json()
    assert t["cover_url"] == "https://images.example/munnar.jpg"


def test_missing_venue_photo_recovers_on_read(client, make_user, monkeypatch):
    from app import place_images
    from app.config import settings
    from app.models import PlaceImage
    from app.db import SessionLocal

    owner = make_user("Mina")
    plan = kerala_plan(date.today())
    plan["days"] = plan["days"][:1]
    day = plan["days"][0]
    day.update(image="existing-day", image_checked=True)
    item = day["items"][0]
    item.update(name="Saffron Cafe", type="food", image_checked=True)
    item.pop("image", None)
    day["items"] = [item]
    trip = _trip(client, owner, plan=plan)
    with SessionLocal() as db:
        db.add(PlaceImage(key=place_images.place_key(item), url="", source="none"))
        db.commit()
    calls = []
    def lookup(name, *_):
        calls.append(name)
        return {"url": "https://images.example/cafe.jpg", "credit": "Photographer", "source": "commons"}

    monkeypatch.setattr(settings, "enable_covers", True)
    monkeypatch.setattr(place_images, "wiki_place", lookup)
    url = "/trips/" + trip["id"]
    assert client.get(url, headers=owner["headers"]).json()["images_pending"]
    result = client.get(url, headers=owner["headers"]).json()
    assert not result["images_pending"] and calls == ["Saffron Cafe"]
    restored = result["plan"]["days"][0]
    assert restored["image"] == "existing-day"
    assert restored["items"][0]["image_credit"] == "Photographer"


def test_commons_nearby_requires_matching_name(monkeypatch):
    from app import place_images as p
    def search(*args):
        return {"query": {"pages": {"1": {"title": "File:Lotus Cafe Mumbai.jpg",
                "imageinfo": [{"mime": "image/jpeg", "thumburl": "https://example.com/cafe.jpg"}]}}}}
    monkeypatch.setattr(p, "_polite_get", search)
    monkeypatch.setattr(p, "_credit", lambda url: "Commons")
    assert p.nearby_photo("Lotus Cafe", "Mumbai", 19, 72)["source"] == "commons"
    assert not p.nearby_photo("Sunrise bakery", "Mumbai", 19, 72)


def test_temporary_image_failure_backs_off_then_recovers(monkeypatch):
    from app import place_images as p
    item = {"name": "Hilltown Inn", "type": "stay", "image_checked": True}
    plan = {"days": [{"image": "keep", "items": [item]}]}
    def fail(*_):
        raise p.LookupUnavailable()
    assert p.enrich_plan(plan, fail, fail)
    assert not p.pending(plan)
    item["image_retry_at"] = 1
    assert p.pending(plan)
    assert p.enrich_plan(plan, lambda *_: {"url": "new"}, fail)
    assert item["image"] == "new" and not p.pending(plan)
