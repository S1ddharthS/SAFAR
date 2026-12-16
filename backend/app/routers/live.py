"""Live trip: start / end, reached / left / skipped for each place, and getting to the next one."""

import copy

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app import live, pipelines, routing, worker
from app.auth import current_user, require_member
from app.db import get_db
from app.models import Photo, StopVisit, Trip, User, utcnow
from app.notify import notify_trip, system_message
from app.schemas import InsertStopIn, StopActionIn, StopPatch

router = APIRouter(tags=["live"])

ACTIONS = {"go": "on_way", "reach": "reached", "leave": "left", "skip": "skipped"}


def _host(trip: Trip, user: User) -> None:
    if trip.owner_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only the host can do this")


@router.get("/trips/{trip_id}/live")
def get_live(trip_id: str, day: int | None = None, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    if trip.status == "live" and live.trip_state.effective_status(trip) == "ended":
        live.auto_end(db, trip)
        trip.album_revision = (trip.album_revision or 1) + 1
        worker.queue_trip_editions(db, trip, reason="auto_end")
        system_message(db, trip.id, "🏁 The trip dates are over, so the trip was ended. Time for the album!")
        db.commit()
        worker.wake()
    return live.live_payload(db, trip, user.id, day)


@router.post("/trips/{trip_id}/start")
def start_trip(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    _host(trip, user)
    if not trip.plan_json:
        raise HTTPException(status.HTTP_409_CONFLICT, "Make a plan first, then start the trip")
    if trip.status == "ended":
        raise HTTPException(status.HTTP_409_CONFLICT, "This trip has ended. The host can resume it instead.")
    if trip.status != "live":
        trip.status, trip.started_at, trip.ended_at = "live", utcnow(), None
        system_message(db, trip.id, f"🚀 {user.name} started the trip. Have fun!")
        notify_trip(db, trip, "trip_started", f"🚀 {trip.title} has started",
                    "Open the journey to follow the plan place by place.", f"/trip/{trip.id}/live", user.id)
        db.commit()
    return live.live_payload(db, trip, user.id)


@router.post("/trips/{trip_id}/end")
def end_trip(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    _host(trip, user)
    if trip.status == "planned":
        raise HTTPException(status.HTTP_409_CONFLICT, "Only a trip that is on can be ended")
    if trip.status == "ended":
        # Idempotent repeated End Trip: keep the existing revision & edition jobs in place.
        worker.queue_trip_editions(db, trip, reason="trip_ended")
        db.commit()
        worker.wake()
        return live.live_payload(db, trip, user.id)
    days_left = max(0, len(live.plan_days(trip)) - live.today_day(trip))
    early = days_left > 0 or (trip.end_date is not None and live.local_today() < trip.end_date)
    trip.status, trip.ended_at = "ended", utcnow()
    trip.album_revision = (trip.album_revision or 1) + 1
    worker.queue_trip_editions(db, trip, reason="trip_ended")
    system_message(
        db, trip.id,
        f"🏁 {user.name} ended the trip{' early' if early else ''}. Time to settle up and make the album!",
    )
    notify_trip(
        db,
        trip,
        "trip_ended",
        f"🏁 {trip.title} is over",
        "Settle up and see your personal album take shape.",
        f"/trip/{trip.id}/album",
        user.id,
        dedupe_prefix=f"trip_ended:{trip.id}:{trip.album_revision}",
    )
    db.commit()
    worker.wake()
    return live.live_payload(db, trip, user.id)


@router.post("/trips/{trip_id}/resume")
def resume_trip(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Undo "End trip" (ended by mistake) while the trip dates are not over."""
    trip = require_member(db, trip_id, user)
    _host(trip, user)
    if not live.trip_state.can_resume(trip):
        raise HTTPException(status.HTTP_409_CONFLICT, "This trip's dates are over, so it stays a memory")
    trip.status, trip.ended_at = "live", None
    trip.album_revision = (trip.album_revision or 1) + 1
    worker.invalidate_stale_work(db, trip, mark_editions_stale=True)
    system_message(db, trip.id, f"▶️ {user.name} resumed the trip")
    db.commit()
    return live.live_payload(db, trip, user.id)


def _stop(trip: Trip, day: int, index: int) -> dict:
    for d in live.plan_days(trip):
        if d.get("day") == day:
            items = d.get("items", [])
            if 0 <= index < len(items):
                return items[index]
    raise HTTPException(status.HTTP_404_NOT_FOUND, "That place is not in the plan")


@router.post("/trips/{trip_id}/stops/{day}/{index}/{action}")
def stop_action(
    trip_id: str,
    day: int,
    index: int,
    action: str,
    body: StopActionIn | None = None,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    trip = require_member(db, trip_id, user)
    if action not in ACTIONS and action != "undo":
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Unknown action")
    if trip.status != "live" or live.trip_state.effective_status(trip) != "live":
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "This trip has ended" if trip.status == "ended" or trip.status == "live" else "Start the trip first",
        )
    item = _stop(trip, day, index)
    name = str(item.get("name", ""))[:200]
    visit = (
        db.query(StopVisit)
        .filter_by(trip_id=trip.id, user_id=user.id, day=day, item_index=index)
        .one_or_none()
    )

    if action == "undo":
        if visit is not None:
            db.delete(visit)
            db.commit()
        return live.live_payload(db, trip, user.id, day)

    now = utcnow()
    new_status = ACTIONS[action]
    first_to_reach = new_status == "reached" and not (
        db.query(StopVisit)
        .filter(StopVisit.trip_id == trip.id, StopVisit.day == day, StopVisit.item_index == index,
                StopVisit.reached_at.isnot(None), StopVisit.user_id != user.id)
        .count()
    )
    if visit is None:
        visit = StopVisit(trip_id=trip.id, user_id=user.id, day=day, item_index=index, item_name=name)
        db.add(visit)
    visit.status, visit.updated_at = new_status, now
    if new_status == "on_way":
        visit.went_at = visit.went_at or now
    elif new_status == "reached":
        already_reached = visit.reached_at is not None
        visit.reached_at = visit.reached_at or now
        first_to_reach = first_to_reach and not already_reached
        # Reaching a new place means you left the one you were at.
        for other in db.query(StopVisit).filter(
            StopVisit.trip_id == trip.id, StopVisit.user_id == user.id, StopVisit.status == "reached",
            StopVisit.id != visit.id,
        ):
            other.status, other.left_at, other.updated_at = "left", other.left_at or now, now
    elif new_status == "left":
        visit.reached_at = visit.reached_at or now
        visit.left_at = now

    if first_to_reach:
        system_message(db, trip.id, f"📍 {user.name} reached {name}")
    db.commit()
    return live.live_payload(db, trip, user.id, day)


@router.patch("/trips/{trip_id}/stops/{day}/{index}")
def rate_stop(
    trip_id: str, day: int, index: int, body: StopPatch,
    user: User = Depends(current_user), db: Session = Depends(get_db),
):
    """Hearts and a one-line memory for a place."""
    trip = require_member(db, trip_id, user)
    item = _stop(trip, day, index)
    visit = (
        db.query(StopVisit)
        .filter_by(trip_id=trip.id, user_id=user.id, day=day, item_index=index)
        .one_or_none()
    )
    if visit is None:
        visit = StopVisit(trip_id=trip.id, user_id=user.id, day=day, item_index=index,
                          item_name=str(item.get("name", ""))[:200], status="reached", reached_at=utcnow())
        db.add(visit)
    if body.rating is not None:
        visit.rating = body.rating
    if body.note is not None:
        visit.note = body.note.strip()
    visit.updated_at = utcnow()
    db.commit()
    return live.live_payload(db, trip, user.id, day)


# --------------------------------------------------------------------------- getting there


def _pos(item: dict) -> tuple[float, float] | None:
    lat, lon = item.get("lat"), item.get("lon")
    return (float(lat), float(lon)) if isinstance(lat, (int, float)) and isinstance(lon, (int, float)) and lat else None


@router.get("/trips/{trip_id}/route")
def route(
    trip_id: str,
    day: int,
    to_index: int,
    from_index: int | None = None,
    lat: float | None = None,
    lon: float | None = None,
    stops: bool = True,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """How to get to a place of the plan, from the previous place (or from where you are)."""
    trip = require_member(db, trip_id, user)
    to_item = _stop(trip, day, to_index)
    b = _pos(to_item)
    a = (lat, lon) if lat is not None and lon is not None else (
        _pos(_stop(trip, day, from_index)) if from_index is not None else None
    )
    if a is None or b is None:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "These places have no map location yet")
    return {"from": {"lat": a[0], "lon": a[1]}, "to": {"lat": b[0], "lon": b[1], "name": to_item.get("name", "")},
            **routing.route_between(a, b, str(to_item.get("name", "")), with_stops=stops)}


_GROUP_TYPE = {"worth": ("sight", 30), "food": ("food", 30), "practical": ("activity", 15)}


def _add_minutes(hhmm: str, minutes: int) -> str:
    try:
        h, m = (int(x) for x in str(hhmm).split(":")[:2])
    except ValueError:
        return ""
    total = (h * 60 + m + minutes) % (24 * 60)
    return f"{total // 60:02d}:{total % 60:02d}"


@router.post("/trips/{trip_id}/stops/{day}/insert")
def insert_stop(
    trip_id: str, day: int, body: InsertStopIn, background: BackgroundTasks,
    user: User = Depends(current_user), db: Session = Depends(get_db),
):
    """Add a stop found on the way into today's plan, right after the place you left."""
    trip = require_member(db, trip_id, user)
    plan = copy.deepcopy(trip.plan_json or {})
    plan_day = next((d for d in plan.get("days", []) if d.get("day") == day), None)
    if plan_day is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "That day is not in the plan")
    items = plan_day.setdefault("items", [])
    at = min(body.after_index + 1, len(items))
    before = items[at - 1] if at > 0 else {}
    kind, minutes = _GROUP_TYPE[body.group]
    items.insert(at, {
        "time": _add_minutes(before.get("time", ""), int(before.get("duration_min") or 45)) if before else "",
        "slot": before.get("slot", ""),
        "name": body.name.strip()[:200],
        "type": kind,
        "area": before.get("area", ""),
        "description": "A stop you added on the way.",
        "duration_min": minutes,
        "est_cost": 0,
        "tip": "",
        "lat": body.lat,
        "lon": body.lon,
        "maps_url": f"https://www.google.com/maps/search/?api=1&query={body.lat},{body.lon}",
        "added_on_the_way": True,
    })
    trip.plan_json = plan
    # Progress and photos are stored by position, so move the later ones down one place.
    for model, col, day_col in ((StopVisit, StopVisit.item_index, StopVisit.day), (Photo, Photo.stop_index, Photo.stop_day)):
        db.query(model).filter(model.trip_id == trip.id, day_col == day, col >= at).update(
            {col: col + 1}, synchronize_session=False
        )
    system_message(db, trip.id, f"➕ {user.name} added {body.name.strip()} to today's plan")
    db.commit()
    background.add_task(pipelines.add_plan_images, trip.id)
    return live.live_payload(db, trip, user.id, day)
