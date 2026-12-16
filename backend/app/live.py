"""Live trip: which day it is, and how far the group has got through each place."""

from __future__ import annotations

from datetime import date, timedelta

from sqlalchemy.orm import Session

from app import policy, trip_state
from app.models import ChecklistItem, Photo, StopVisit, Trip, utcnow
from app.serializers import iso, media_url

# How far along a place is. The group shows the furthest any member has got.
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


def group_status(visits: list[StopVisit]) -> str:
    return max((v.status for v in visits), key=lambda s: RANK.get(s, 0), default="")


def live_payload(db: Session, trip: Trip, user_id: str, day: int | None = None) -> dict:
    days = plan_days(trip)
    current_day = today_day(trip)
    day = day or current_day
    plan_day = next((d for d in days if d.get("day") == day), days[day - 1] if 0 < day <= len(days) else {})
    items = plan_day.get("items", [])

    visits = db.query(StopVisit).filter(StopVisit.trip_id == trip.id, StopVisit.day == day).all()
    by_index: dict[int, list[StopVisit]] = {}
    for v in visits:
        by_index.setdefault(v.item_index, []).append(v)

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
        mine = next((v for v in vs if v.user_id == user_id), None)
        reached = [v.reached_at for v in vs if v.reached_at]
        left = [v.left_at for v in vs if v.left_at]
        stop_photos = photos_by_index.get(index, [])
        name = str(item.get("name", ""))
        stops.append({
            "index": index,
            **{k: item.get(k) for k in (
                "name", "type", "area", "time", "tip", "description", "lat", "lon", "maps_url",
                "image", "image_credit", "duration_min", "est_cost", "slot",
            )},
            "status": group_status(vs),
            "my_status": mine.status if mine else "",
            "reached_at": iso(min(reached)) if reached else None,
            "left_at": iso(max(left)) if left else None,
            "people": [
                {"id": v.user_id, "name": v.user.name, "status": v.status}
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

    current = next((s["index"] for s in stops if s["status"] == "reached"), None)
    upcoming = [s["index"] for s in stops if RANK.get(s["status"], 0) < RANK["reached"]]
    next_index = next((i for i in upcoming if i != current), None)
    done = sum(1 for s in stops if RANK.get(s["status"], 0) >= RANK["skipped"])
    return {
        "trip_id": trip.id,
        "title": trip.title,
        "trip_type": trip.trip_type,
        "status": trip_state.effective_status(trip),
        "started_at": iso(trip.started_at),
        "ended_at": iso(trip.ended_at),
        "can_start": can_start(trip),
        "can_resume": trip_state.can_resume(trip),
        "places_left_today": sum(1 for s in stops if RANK.get(s["status"], 0) < RANK["skipped"]),
        "days_left": max(0, len(days) - current_day),
        "is_owner": trip.owner_id == user_id,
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
        "progress": {"done": done, "total": len(stops)},
        "day_complete": bool(stops) and done == len(stops),
        "has_next_day": day < len(days),
    }
