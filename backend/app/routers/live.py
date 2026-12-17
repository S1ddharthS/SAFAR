"""Live trip: start / end, reached / left / skipped for each place, and getting to the next one."""

import copy

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app import coordination, live, pipelines, routing, worker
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
    coordination.changed(trip.id)
    return live.live_payload(db, trip, user.id)


@router.post("/trips/{trip_id}/end")
def end_trip(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    _host(trip, user)
    _lock_journey(db, trip)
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
    trip.coordination = {**(trip.coordination or {}), "pins": {}, "reactions": {}}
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
    coordination.changed(trip.id)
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
    coordination.changed(trip.id)
    return live.live_payload(db, trip, user.id)


def _lock_journey(db: Session, trip: Trip) -> None:
    # Serialize the read/check/write sequence across FastAPI workers on Postgres.
    if db.get_bind().dialect.name == "sqlite":
        db.query(Trip).filter(Trip.id == trip.id).update({Trip.status: Trip.status}, synchronize_session=False)
    db.refresh(trip, with_for_update=True)


def _stop(trip: Trip, day: int, index: int) -> dict:
    for d in live.plan_days(trip):
        if d.get("day") == day:
            items = d.get("items", [])
            if 0 <= index < len(items):
                return items[index]
    raise HTTPException(status.HTTP_404_NOT_FOUND, "That place is not in the plan")


def _clear_movement(visit, now):
    visit.status = ""
    visit.went_at = visit.reached_at = visit.left_at = None
    visit.updated_at = now


def _close_other_stops(db, trip_id, actors, day, index, now, reporter):
    for other in db.query(StopVisit).filter(
        StopVisit.trip_id == trip_id, StopVisit.user_id.in_(actors),
        StopVisit.status.in_(["reached", "on_way"]),
        (StopVisit.day != day) | (StopVisit.item_index != index),
    ):
        if other.status == "on_way":
            _clear_movement(other, now)
        else:
            other.status, other.left_at, other.updated_at = "left", now, now
        other.via_host = other.user_id != reporter


@router.post("/trips/{trip_id}/live/{day}/mode/{mode}")
def travel_mode(trip_id: str, day: int, mode: str, user: User = Depends(current_user),
                db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    _lock_journey(db, trip)
    if mode not in ("together", "independent") or not any(d.get("day") == day for d in live.plan_days(trip)):
        raise HTTPException(422, "Invalid travel mode or day")
    if live.trip_state.effective_status(trip) != "live":
        raise HTTPException(409, "This trip is not live")
    _, lead, _, _ = coordination.party(trip, user.id)
    if user.id == lead and mode == "independent":
        raise HTTPException(403, "The leader stays with the group")
    member = next(m for m in trip.members if m.user_id == user.id)
    if mode == "together" and member.independent:
        # Catch up to the host without rewriting completed personal visits.
        rows = db.query(StopVisit).filter_by(trip_id=trip.id, day=day).all()
        mine = {v.item_index: v for v in rows if v.user_id == user.id}
        host = [v for v in rows if v.user_id == lead and v.status]
        for source in host:
            target = mine.get(source.item_index)
            if source.status in ("reached", "on_way"):
                _close_other_stops(db, trip.id, {user.id}, day, source.item_index, utcnow(), trip.owner_id)
            elif target and target.status in ("left", "skipped"):
                continue
            if target is None:
                target = StopVisit(trip_id=trip.id, user_id=user.id, day=day,
                                   item_index=source.item_index, item_name=source.item_name)
                db.add(target)
            target.status, target.via_host = source.status, True
            target.updated_at, target.went_at = source.updated_at, source.went_at
            target.reached_at, target.left_at = source.reached_at, source.left_at
    member.independent = mode == "independent"
    db.commit()
    coordination.changed(trip.id)
    return live.live_payload(db, trip, user.id, day)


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
    _lock_journey(db, trip)
    if trip.status != "live" or live.trip_state.effective_status(trip) != "live":
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "This trip has ended" if trip.status == "ended" or trip.status == "live" else "Start the trip first",
        )
    item = _stop(trip, day, index)
    if body and body.journey_version is not None:
        items = next(d["items"] for d in live.plan_days(trip) if d.get("day") == day)
        visits = db.query(StopVisit).filter_by(trip_id=trip.id, user_id=user.id, day=day).all()
        if live.journey_version(items, visits, user.id) != body.journey_version:
            raise HTTPException(409, "Your journey changed. Check the latest stop before trying again.")
    name = str(item.get("name", ""))[:200]
    _, lead, party, controls = coordination.party(trip, user.id)
    if not controls and user.id in party:
        raise HTTPException(409, "The host is moving the group. Choose Travel separately first.")
    actors = party if controls and user.id in party else {user.id}

    _apply_movement(db, trip, user, day, index, action, name, actors, controls, utcnow())
    db.commit()
    coordination.changed(trip.id)
    return live.live_payload(db, trip, user.id, day)



def _apply_movement(db, trip, user, day, index, action, name, actors, controls, now, offline=False):
    # Apply every movement in the same locked transaction. Notes and ratings stay personal.
    rows = db.query(StopVisit).filter_by(trip_id=trip.id, day=day, item_index=index).all()
    by_user = {v.user_id: v for v in rows}
    first = action == "reach" and not any(v.reached_at for v in rows)
    if action in ("go", "reach"):
        _close_other_stops(db, trip.id, actors, day, index, now, user.id)
    for uid in actors:
        visit = by_user.get(uid)
        if action == "undo":
            if visit and (uid == user.id or visit.via_host or controls):
                _clear_movement(visit, now)
            continue
        if visit is None:
            visit = StopVisit(trip_id=trip.id, user_id=uid, day=day, item_index=index, item_name=name)
            db.add(visit)
        elif visit.status == ACTIONS[action]:
            continue
        visit.status, visit.updated_at, visit.via_host = ACTIONS[action], now, uid != user.id
        visit.left_at = None
        if action == "go":
            visit.went_at, visit.reached_at = now, None
        elif action == "reach":
            visit.reached_at = now
        elif action == "leave":
            visit.reached_at = visit.reached_at or now
            visit.left_at = now
        elif action == "skip":
            visit.went_at = visit.reached_at = None

    if not offline and len(actors) > 1 and action in ("leave", "reach") and any(
        uid not in by_user or by_user[uid].updated_at == now for uid in actors
    ):
        from app.notify import notify
        recipients = [uid for uid in actors if not (trip.coordination or {}).get("quiet", {}).get(uid)]
        notify(db, recipients, "movement", ("Arrived at " if action == "reach" else "Leaving ") + name,
               trip.title, trip.id, f"/trip/{trip.id}/live", actor_id=user.id)
    if first and not offline:
        who = "The group" if len(actors) > 1 else user.name
        system_message(db, trip.id, f"📍 {who} reached {name}")


@router.patch("/trips/{trip_id}/stops/{day}/{index}")
def rate_stop(
    trip_id: str, day: int, index: int, body: StopPatch,
    user: User = Depends(current_user), db: Session = Depends(get_db),
):
    """Hearts and a one-line memory for a place."""
    trip = require_member(db, trip_id, user)
    _lock_journey(db, trip)
    item = _stop(trip, day, index)
    visit = (
        db.query(StopVisit)
        .filter_by(trip_id=trip.id, user_id=user.id, day=day, item_index=index)
        .one_or_none()
    )
    if visit is None:
        visit = StopVisit(trip_id=trip.id, user_id=user.id, day=day, item_index=index,
                          item_name=str(item.get("name", ""))[:200], status="")
        db.add(visit)
    if body.rating is not None:
        visit.rating = body.rating
    if body.note is not None:
        visit.note = body.note.strip()
    db.commit()
    coordination.changed(trip.id)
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
    _lock_journey(db, trip)
    if live.trip_state.effective_status(trip) == "ended":
        raise HTTPException(409, "The trip has ended")
    if user.id != trip.owner_id and not coordination.party(trip, user.id)[3]:
        raise HTTPException(403, "Ask the group leader to add this stop")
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
    # Shift in descending order to avoid transient unique-key collisions.
    for visit in db.query(StopVisit).filter(StopVisit.trip_id == trip.id, StopVisit.day == day,
            StopVisit.item_index >= at).order_by(StopVisit.item_index.desc()).all():
        visit.item_index += 1
        db.flush()
    db.query(Photo).filter(Photo.trip_id == trip.id, Photo.stop_day == day, Photo.stop_index >= at).update(
        {Photo.stop_index: Photo.stop_index + 1}, synchronize_session=False)
    system_message(db, trip.id, f"➕ {user.name} added {body.name.strip()} to today's plan")
    db.commit()
    coordination.changed(trip.id)
    background.add_task(pipelines.add_plan_images, trip.id)
    return live.live_payload(db, trip, user.id, day)
