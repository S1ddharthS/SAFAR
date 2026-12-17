"""Live trip: which day it is, and how far the group has got through each place."""

from __future__ import annotations

from datetime import date, timedelta
from hashlib import sha256
import json

from sqlalchemy.orm import Session

from app import coordination, policy, trip_state
from app.models import ChecklistItem, Photo, StopVisit, Trip, utcnow
from app.serializers import iso, media_url

STALE_MINUTES = 20
RANK = {"": 0, "on_way": 1, "reached": 2, "skipped": 3, "left": 4}


local_today = trip_state.local_today


def auto_end(db: Session, trip: Trip) -> None:
    """Close a live trip whose dates are well over. Caller commits."""
    if trip.status == "live" and trip_state.effective_status(trip) == "ended":
        trip.status = "ended"
        trip.ended_at = trip.ended_at or utcnow()


def plan_days(trip: Trip) -> list[dict]:
    return list((trip.plan_json or {}).get("days", []))


def today_day(trip: Trip, today: date | None = None) -> int:
    """Day number of the plan for today (1-based, clamped to the plan)."""
    days = plan_days(trip)
    if not days:
        return 1
    today = today or local_today()
    start = trip.start_date
    if start is None and trip.started_at is not None:
        start = trip.started_at.date()
    if start is None or today < start:
        return 1
    return max(1, min(len(days), (today - start).days + 1))


def can_start(trip: Trip, today: date | None = None) -> bool:
    """The Start button shows from the day before the trip (or any time if there are no dates)."""
    if trip.status != "planned" or not trip.plan_json:
        return False
    today = today or local_today()
    return trip.start_date is None or today >= trip.start_date - timedelta(days=1)


def journey_version(items, visits, user_id: str) -> str:
    # Only this traveller's actions and itinerary changes invalidate their screen.
    rows = sorted((v.item_index, v.id, v.status, iso(v.updated_at)) for v in visits if v.user_id == user_id)
    return sha256(json.dumps([items, rows], sort_keys=True).encode()).hexdigest()


def group_status(visits, member_count: int) -> str:
    states = {v.status for v in visits}
    if "reached" in states:
        return "reached"
    if "on_way" in states:
        return "on_way"
    if member_count and len(visits) == member_count and states <= {"skipped", "left"}:
        return "left" if "left" in states else "skipped"
    return ""


def report(visit, now):
    if not visit or not visit.status:
        return {"status": "", "updated_at": None, "minutes_ago": None, "stale": False}
    minutes = max(0, int((now - visit.updated_at).total_seconds() // 60))
    return {"status": visit.status, "updated_at": iso(visit.updated_at) + "Z",
            "minutes_ago": minutes, "stale": minutes >= STALE_MINUTES}


def live_payload(db: Session, trip: Trip, user_id: str, day: int | None = None) -> dict:
    days = plan_days(trip)
    current_day = today_day(trip)
    day = day or current_day
    plan_day = next((d for d in days if d.get("day") == day), days[day - 1] if 0 < day <= len(days) else {})
    items = plan_day.get("items", [])

    visits = db.query(StopVisit).filter(StopVisit.trip_id == trip.id, StopVisit.day == day).all()
    independent = {m.user_id for m in trip.members if m.independent}
    team, lead, party, controls = coordination.party(trip, user_id)
    members = {m.user_id: m.user.name for m in trip.members}
    visits = [v for v in visits if v.user_id in members]
    now = utcnow()
    personal = {v.item_index: v for v in visits if v.user_id == user_id}
    latest = {}
    by_index: dict[int, list[StopVisit]] = {}
    for v in visits:
        if not v.status:
            continue
        by_index.setdefault(v.item_index, []).append(v)
        # Auto-departure and arrival can share a timestamp. Prefer the destination.
        key = (v.updated_at, v.status in ("reached", "on_way"))
        if v.user_id not in latest or key > latest[v.user_id][0]:
            latest[v.user_id] = (key, v)

    travellers = []
    for uid, name in members.items():
        v = latest[uid][1] if uid in latest else None
        travellers.append({"id": uid, "name": name, "is_me": uid == user_id,
                           "independent": uid in independent, "is_host": uid == trip.owner_id,
                           "via_host": bool(v and v.via_host),
                           "place": v.item_name if v else None, **report(v, now)})
    version = journey_version(items, visits, user_id)

    photos = (
        policy.permitted_photos_query(db, user_id, trip.id, "view")
        .filter(Photo.stop_day == day)
        .order_by(Photo.aesthetic.desc(), Photo.taken_at)
        .all()
    )
    photos_by_index: dict[int, list[Photo]] = {}
    for p in photos:
        photos_by_index.setdefault(p.stop_index, []).append(p)

    checklist = (
        db.query(ChecklistItem)
        .filter(ChecklistItem.trip_id == trip.id, ChecklistItem.stop_day == day)
        .all()
    )

    stops = []
    for index, item in enumerate(items):
        vs = by_index.get(index, [])
        mine = personal.get(index)
        stop_photos = photos_by_index.get(index, [])
        name = str(item.get("name", ""))
        stops.append({
            "index": index,
            **{k: item.get(k) for k in (
                "name", "type", "area", "time", "tip", "description", "lat", "lon", "maps_url",
                "image", "image_credit", "duration_min", "est_cost", "slot",
            )},
            "status": group_status(vs, len(members)),
            "journey_version": version,
            "via_host": bool(mine and mine.via_host),
            "my_status": mine.status if mine else "",
            "reached_at": iso(mine.reached_at) if mine else None,
            "left_at": iso(mine.left_at) if mine else None,
            "people": [
                {"id": v.user_id, "name": members[v.user_id], **report(v, now)}
                for v in sorted(vs, key=lambda v: v.updated_at)
            ],
            "my_rating": mine.rating if mine else None,
            "my_note": mine.note if mine else "",
            "photo_count": len(stop_photos),
            "photos": [media_url(p.id, "thumb") for p in stop_photos[:3]],
            "checklist": [
                {"id": c.id, "text": c.text, "done": c.done}
                for c in checklist if c.stop_name.strip().lower() == name.strip().lower()
            ],
        })

    current = next((s["index"] for s in stops if s["my_status"] == "reached"), None)
    upcoming = [s["index"] for s in stops if RANK.get(s["my_status"], 0) < RANK["reached"]]
    next_index = next((i for i in upcoming if i != current), None)
    done = sum(1 for s in stops if RANK.get(s["my_status"], 0) >= RANK["skipped"])
    return {
        "trip_id": trip.id,
        "title": trip.title,
        "trip_type": trip.trip_type,
        "status": trip_state.effective_status(trip),
        "started_at": iso(trip.started_at),
        "ended_at": iso(trip.ended_at),
        "can_start": can_start(trip),
        "can_resume": trip_state.can_resume(trip),
        "places_left_today": len(stops) - done,
        "days_left": max(0, len(days) - current_day),
        "is_owner": trip.owner_id == user_id,
        "traffic_available": bool(trip_state.settings.tomtom_api_key),
        "today_day": current_day,
        "total_days": len(days),
        "day": {
            "day": day,
            "title": plan_day.get("title", ""),
            "base": plan_day.get("base", ""),
            "date": plan_day.get("date", ""),
            "image": plan_day.get("image", ""),
            "image_credit": plan_day.get("image_credit", ""),
        },
        "stops": stops,
        "current_index": current,
        "next_index": next_index,
        "travellers": travellers,
        "following": user_id in party and not controls,
        "leading": controls and len(party) > 1,
        "is_leader": user_id == lead,
        "team": team,
        "together_count": len(party),
        "host_name": members.get(lead, "Leader"),
        "group_done": sum(s["status"] in ("left", "skipped") for s in stops),
        "progress": {"done": done, "total": len(stops)},
        "day_complete": bool(stops) and done == len(stops),
        "has_next_day": day < len(days),
    }
