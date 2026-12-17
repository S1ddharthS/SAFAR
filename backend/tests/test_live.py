from datetime import date, timedelta

from app import live
from app.models import Trip
from app.seed import kerala_plan


def _trip(client, owner, start_in=0):
    start = date.today() + timedelta(days=start_in)
    r = client.post("/trips", json={
        "title": "Kerala", "destination": "Kerala", "start_date": start.isoformat(),
        "end_date": (start + timedelta(days=2)).isoformat(), "plan": kerala_plan(start),
    }, headers=owner["headers"])
    assert r.status_code == 201, r.text
    return r.json()


def _join(client, trip, owner, user):
    code = client.post(f"/trips/{trip['id']}/invites", headers=owner["headers"]).json()["code"]
    client.post(f"/invites/{code}/accept", headers=user["headers"])


def test_today_day_and_start_window():
    t = Trip(plan_json=kerala_plan(date(2027, 1, 10)), start_date=date(2027, 1, 10), status="planned")
    assert live.today_day(t, date(2027, 1, 9)) == 1
    assert live.today_day(t, date(2027, 1, 11)) == 2
    assert live.today_day(t, date(2027, 3, 1)) == len(t.plan_json["days"])
    assert not live.can_start(t, date(2027, 1, 8))
    assert live.can_start(t, date(2027, 1, 9))  # day before is fine


def test_start_and_end_host_only(client, make_user):
    host, friend = make_user("Host"), make_user("Friend")
    trip = _trip(client, host)
    _join(client, trip, host, friend)
    assert client.post(f"/trips/{trip['id']}/stops/1/0/reach", headers=host["headers"]).status_code == 409
    assert client.post(f"/trips/{trip['id']}/start", headers=friend["headers"]).status_code == 403
    r = client.post(f"/trips/{trip['id']}/start", headers=host["headers"]).json()
    assert r["status"] == "live" and r["today_day"] == 1 and r["stops"]
    assert client.get(f"/trips/{trip['id']}", headers=friend["headers"]).json()["status"] == "live"
    msgs = client.get(f"/trips/{trip['id']}/messages", headers=friend["headers"]).json()
    assert any("started the trip" in m["text"] for m in (msgs if isinstance(msgs, list) else msgs["messages"]))
    assert client.post(f"/trips/{trip['id']}/end", headers=host["headers"]).json()["status"] == "ended"


def test_reach_leave_skip_flow(client, make_user):
    host, friend = make_user("Host"), make_user("Priya")
    trip = _trip(client, host)
    _join(client, trip, host, friend)
    tid = trip["id"]
    client.post(f"/trips/{tid}/start", headers=host["headers"])

    client.post(f"/trips/{tid}/live/1/mode/independent", headers=friend["headers"]).raise_for_status()
    r = client.post(f"/trips/{tid}/stops/1/0/reach", headers=friend["headers"]).json()
    assert r["stops"][0]["status"] == "reached" and r["current_index"] == 0 and r["next_index"] == 1
    # The host sees the group status, but their own is still empty.
    h = client.get(f"/trips/{tid}/live", headers=host["headers"]).json()
    assert h["stops"][0]["status"] == "reached" and h["stops"][0]["my_status"] == ""
    assert h["stops"][0]["people"][0]["name"] == "Priya"

    # Reaching the next place auto-leaves the previous one.
    r = client.post(f"/trips/{tid}/stops/1/1/reach", headers=friend["headers"]).json()
    assert r["stops"][0]["my_status"] == "left" and r["stops"][0]["left_at"]
    assert r["stops"][0]["status"] == "" and r["group_done"] == 0
    r = client.post(f"/trips/{tid}/stops/1/1/leave", headers=friend["headers"]).json()
    assert r["stops"][1]["my_status"] == "left" and r["progress"]["done"] == 2

    for i in range(2, len(r["stops"])):
        r = client.post(f"/trips/{tid}/stops/1/{i}/skip", headers=friend["headers"]).json()
    assert r["day_complete"] and r["next_index"] is None

    r = client.post(f"/trips/{tid}/stops/1/{len(r['stops']) - 1}/undo", headers=friend["headers"]).json()
    assert not r["day_complete"]

    # One chat line per place, from the first person to reach it.
    client.post(f"/trips/{tid}/stops/1/0/reach", headers=host["headers"])
    msgs = client.get(f"/trips/{tid}/messages", headers=host["headers"]).json()
    texts = [m["text"] for m in (msgs if isinstance(msgs, list) else msgs["messages"])]
    first = r["stops"][0]["name"]
    assert sum(1 for t in texts if t.endswith(f"reached {first}")) == 1


def test_rating_note_and_stop_checklist(client, make_user):
    host = make_user("Host")
    trip = _trip(client, host)
    tid = trip["id"]
    client.post(f"/trips/{tid}/start", headers=host["headers"])
    live_now = client.get(f"/trips/{tid}/live", headers=host["headers"]).json()
    name = live_now["stops"][0]["name"]
    client.post(f"/trips/{tid}/checklist", json={"text": "Carry ID", "stop_day": 1, "stop_name": name}, headers=host["headers"])
    r = client.patch(f"/trips/{tid}/stops/1/0", json={"rating": 5, "note": "best view"}, headers=host["headers"]).json()
    s = r["stops"][0]
    assert s["my_rating"] == 5 and s["my_note"] == "best view"
    assert [c["text"] for c in s["checklist"]] == ["Carry ID"]
    assert client.post(f"/trips/{tid}/stops/1/99/reach", headers=host["headers"]).status_code == 404


def test_end_early_resume_and_memories(client, make_user):
    host, friend, stranger = make_user("Host"), make_user("Friend"), make_user("Stranger")
    trip = _trip(client, host)
    tid = trip["id"]
    client.patch(f"/trips/{tid}", json={"trip_type": "open"}, headers=host["headers"])
    _join(client, trip, host, friend)
    client.post(f"/trips/{tid}/start", headers=host["headers"])

    assert client.post(f"/trips/{tid}/end", headers=friend["headers"]).status_code == 403
    r = client.post(f"/trips/{tid}/end", headers=host["headers"]).json()
    assert r["status"] == "ended" and r["can_resume"]
    msgs = client.get(f"/trips/{tid}/messages", headers=host["headers"]).json()
    texts = [m["text"] for m in (msgs if isinstance(msgs, list) else msgs["messages"])]
    assert any("ended the trip early" in t for t in texts)

    # Ended trips are memories: no restart, no stop changes, not on Explore, no join requests.
    assert client.post(f"/trips/{tid}/start", headers=host["headers"]).status_code == 409
    assert client.post(f"/trips/{tid}/stops/1/0/reach", headers=host["headers"]).status_code == 409
    assert all(t["id"] != tid for t in client.get("/explore", headers=stranger["headers"]).json())
    assert client.post(f"/trips/{tid}/join-requests", json={"message": "hi"}, headers=stranger["headers"]).status_code == 409
    summary = next(t for t in client.get("/trips", headers=friend["headers"]).json() if t["id"] == tid)
    assert summary["status"] == "ended" and summary["is_over"]

    # Ended by mistake: the host can resume while the dates are on.
    assert client.post(f"/trips/{tid}/resume", headers=host["headers"]).json()["status"] == "live"


def test_live_trip_auto_ends_after_dates():
    from app import trip_state

    t = Trip(status="live", start_date=date(2027, 1, 10), end_date=date(2027, 1, 12))
    assert trip_state.effective_status(t, date(2027, 1, 13)) == "live"  # grace day
    assert trip_state.effective_status(t, date(2027, 1, 14)) == "ended"
    assert trip_state.is_over(t, date(2027, 1, 14))
    t.status = "ended"
    assert trip_state.can_resume(t, date(2027, 1, 12)) and not trip_state.can_resume(t, date(2027, 1, 20))
    # A planned trip whose dates passed is over too.
    assert trip_state.is_over(Trip(status="planned", end_date=date(2027, 1, 12)), date(2027, 1, 13))


def test_travel_modes_and_fares():
    from app import routing

    a, b = (29.954, 78.179), (29.9578, 78.1755)
    short = {m["key"] for m in routing.travel_modes(a, b, 1.2, 4, "Har Ki Pauri")}
    assert "walk" in short and "bus" not in short
    far = {m["key"]: m for m in routing.travel_modes(a, b, 12, 20, "Rishikesh")}
    assert "walk" not in far and far["bus"]["cost"] < far["auto"]["cost"] < far["cab"]["cost"]
    assert far["cab"]["minutes"] > 20  # traffic factor on top of free-flow time
    assert "travelmode=two-wheeler" in far["bike"]["maps_url"]
    links = routing.ride_links(a, b, "Har Ki Pauri")
    assert "dropoff[latitude]=29.9578" in links["uber"] and "drop_lat=29.9578" in links["ola"]


def test_pick_stops_keeps_places_near_the_route():
    from app import routing

    line = [(29.90, 78.10), (29.92, 78.10), (29.94, 78.10), (29.96, 78.10)]  # ~6.7 km north
    el = lambda i, lat, lon, **tags: {"type": "node", "id": i, "lat": lat, "lon": lon, "tags": tags}
    elements = [
        el(1, 29.93, 78.101, tourism="viewpoint", name="Ganga View"),
        el(2, 29.93, 78.20, tourism="viewpoint", name="Far Away Point"),       # ~10 km off route
        el(3, 29.9001, 78.1, amenity="cafe", name="Start Cafe"),              # at the start
        el(4, 29.945, 78.1005, amenity="cafe", name="Chai Point"),
        el(5, 29.935, 78.1002, amenity="fuel"),                               # unnamed fuel is fine
        el(6, 29.925, 78.1002, amenity="cafe"),                               # unnamed cafe is not
    ]
    stops = routing.pick_stops(elements, line, 6.7, 0.6)
    names = [s["name"] for s in stops]
    assert names == sorted(names, key=lambda n: next(s["km_from_start"] for s in stops if s["name"] == n))
    assert set(names) == {"Ganga View", "Fuel station", "Chai Point"}
    assert {s["group"] for s in stops} == {"worth", "food", "practical"}


def test_route_endpoint_and_insert_shifts_progress(client, make_user, monkeypatch):
    from app import routing

    monkeypatch.setattr(routing, "road", lambda a, b: {"km": 4.0, "car_min": 10, "line": [a, b], "source": "osrm"})
    monkeypatch.setattr(routing, "on_the_way", lambda line, km, name="": [])
    host = make_user("Host")
    trip = _trip(client, host)
    tid = trip["id"]
    client.post(f"/trips/{tid}/start", headers=host["headers"])
    r = client.get(f"/trips/{tid}/route", params={"day": 1, "from_index": 0, "to_index": 1}, headers=host["headers"])
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["distance_km"] == 4.0 and {m["key"] for m in body["modes"]} >= {"auto", "cab", "bus"}
    assert body["rides"]["uber"].startswith("https://m.uber.com/")

    client.post(f"/trips/{tid}/stops/1/0/reach", headers=host["headers"])
    client.post(f"/trips/{tid}/stops/1/0/leave", headers=host["headers"])
    client.post(f"/trips/{tid}/stops/1/1/reach", headers=host["headers"])
    before = client.get(f"/trips/{tid}/live", headers=host["headers"]).json()["stops"]
    second = before[1]["name"]
    r = client.post(f"/trips/{tid}/stops/1/insert", json={"after_index": 0, "name": "Chai Point", "lat": 9.9, "lon": 76.2,
                                                          "group": "food"}, headers=host["headers"]).json()
    names = [s["name"] for s in r["stops"]]
    assert names[1] == "Chai Point" and names[2] == second
    # The place I was at moved down one position, and kept its "reached" status.
    assert r["stops"][2]["status"] == "reached" and r["stops"][1]["status"] == ""
    assert r["stops"][0]["status"] == "left"

def test_personal_progress_and_stale_actions(client, make_user):
    host, friend = make_user("Host"), make_user("Priya")
    trip = _trip(client, host)
    _join(client, trip, host, friend)
    base = "/trips/" + trip["id"]
    client.post(base + "/start", headers=host["headers"]).raise_for_status()

    def view(who):
        return client.get(base + "/live", headers=who["headers"]).json()

    def act(who, screen, index, action):
        return client.post(f"{base}/stops/1/{index}/{action}", headers=who["headers"],
                           json={"journey_version": screen["stops"][index]["journey_version"]})

    client.post(base + "/live/1/mode/independent", headers=friend["headers"]).raise_for_status()
    mine, theirs = view(host), view(friend)
    assert len(mine["travellers"]) == 2
    assert all(t["updated_at"] is None for t in mine["travellers"])
    reached = act(host, mine, 0, "reach").json()
    assert act(friend, theirs, 0, "reach").status_code == 200
    assert act(host, mine, 0, "skip").status_code == 409
    moved = act(host, reached, 1, "go").json()
    assert moved["progress"]["done"] == 1 and moved["group_done"] == 0
    assert moved["stops"][0]["my_status"] == "left"
    assert moved["stops"][0]["status"] == "reached"
    assert next(t for t in moved["travellers"] if t["is_me"])["status"] == "on_way"
    still_here = view(friend)
    assert still_here["current_index"] == 0 and still_here["progress"]["done"] == 0
    assert act(friend, still_here, 0, "leave").json()["group_done"] == 1
    assert act(host, reached, 0, "undo").status_code == 409


def test_old_report_is_not_fresh_and_notes_are_not_arrivals(client, make_user):
    from app.models import StopVisit, utcnow
    now = utcnow()
    old = StopVisit(status="reached", updated_at=now - timedelta(minutes=21))
    assert live.report(old, now)["stale"]
    host = make_user("Host")
    base = "/trips/" + _trip(client, host)["id"]
    client.post(base + "/start", headers=host["headers"])
    result = client.patch(base + "/stops/1/0", json={"note": "Try tea"}, headers=host["headers"]).json()
    assert result["current_index"] is None
    assert result["travellers"][0]["updated_at"] is None


def test_simultaneous_updates_from_two_devices(client, make_user):
    from concurrent.futures import ThreadPoolExecutor
    from threading import Barrier

    owner = make_user("Two devices")
    base = "/trips/" + _trip(client, owner)["id"]
    screen = client.post(base + "/start", headers=owner["headers"]).json()
    version = screen["stops"][0]["journey_version"]
    gate = Barrier(2, timeout=10)

    def send(action):
        gate.wait()
        return client.post(base + "/stops/1/0/" + action, headers=owner["headers"],
                           json={"journey_version": version})

    with ThreadPoolExecutor(max_workers=2) as pool:
        results = list(pool.map(send, ["reach", "skip"]))
    assert sorted(r.status_code for r in results) == [200, 409]
    winner = next(r.json() for r in results if r.status_code == 200)
    current = client.get(base + "/live", headers=owner["headers"]).json()
    assert current["stops"][0]["my_status"] == winner["stops"][0]["my_status"]


def test_together_by_default_stay_back_and_rejoin(client, make_user):
    host, follower, friend = make_user("Host"), make_user("Ravi"), make_user("Uma")
    trip = _trip(client, host)
    for person in (follower, friend):
        _join(client, trip, host, person)
    base = "/trips/" + trip["id"]

    def post(path, who=host):
        r = client.post(base + path, headers=who["headers"])
        r.raise_for_status()
        return r.json()

    def view(who):
        return client.get(base + "/live", headers=who["headers"]).json()

    assert post("/start")["leading"]
    assert view(follower)["following"]
    assert client.post(base + "/stops/1/0/reach", headers=friend["headers"]).status_code == 409
    assert client.post(base + "/live/1/mode/independent", headers=host["headers"]).status_code == 403
    assert post("/stops/1/0/reach")["together_count"] == 3
    assert view(follower)["stops"][0]["via_host"]
    assert post("/live/1/mode/independent", friend)["current_index"] == 0
    assert post("/stops/1/0/leave")["together_count"] == 2
    assert view(follower)["next_index"] == 1
    assert view(follower)["stops"][0]["my_status"] == "left"
    post("/stops/1/1/go")
    assert view(follower)["stops"][1]["my_status"] == "on_way"
    post("/stops/1/1/reach")
    assert view(friend)["current_index"] == 0
    assert view(follower)["current_index"] == 1
    assert post("/live/1/mode/together", friend)["current_index"] == 1
    assert post("/stops/1/1/leave")["group_done"] == 2
    post("/stops/1/2/skip")
    assert view(friend)["stops"][2]["my_status"] == "skipped"
    post("/stops/1/2/undo")
    assert view(friend)["stops"][2]["my_status"] == ""
