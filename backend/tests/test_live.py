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

    r = client.post(f"/trips/{tid}/stops/1/0/reach", headers=friend["headers"]).json()
    assert r["stops"][0]["status"] == "reached" and r["current_index"] == 0 and r["next_index"] == 1
    # The host sees the group status, but their own is still empty.
    h = client.get(f"/trips/{tid}/live", headers=host["headers"]).json()
    assert h["stops"][0]["status"] == "reached" and h["stops"][0]["my_status"] == ""
    assert h["stops"][0]["people"][0]["name"] == "Priya"

    # Reaching the next place auto-leaves the previous one.
    r = client.post(f"/trips/{tid}/stops/1/1/reach", headers=friend["headers"]).json()
    assert r["stops"][0]["status"] == "left" and r["stops"][0]["left_at"]
    r = client.post(f"/trips/{tid}/stops/1/1/leave", headers=friend["headers"]).json()
    assert r["stops"][1]["status"] == "left" and r["progress"]["done"] == 2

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
