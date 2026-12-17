"""Single-device trip downloads and conflict-checked replay of offline edits."""
from datetime import datetime, timedelta, timezone
from hashlib import sha256
import json
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app import coordination, live, trip_state
from app.auth import current_user, require_member
from app.db import get_db
from app.models import ChecklistItem, StopVisit, User, utcnow
from app.notify import notify
from app.routers.checklist import list_items
from app.routers.expenses import get_balances, list_expenses
from app.routers.live import _apply_movement, _lock_journey, _stop

router = APIRouter(prefix="/trips/{trip_id}/offline", tags=["offline"])


def _audience(trip, uid):
    _, _, party, controls = coordination.party(trip, uid)
    if uid not in party:
        return {uid}
    return party if controls else set()


def _version(db, trip, uid, actors):
    # Ignore background photo enrichment, GPS pins, and other people's private notes.
    plan = [[d["day"], [[s.get(k) for k in ("name","area","time")] for s in d["items"]]]
            for d in live.plan_days(trip)]
    progress = sorted((v.user_id, v.day, v.item_index, v.status, str(v.updated_at))
                      for v in db.query(StopVisit).filter(StopVisit.trip_id == trip.id,
                      StopVisit.user_id.in_(actors | {uid})) if v.status)
    return sha256(json.dumps([plan, sorted(actors), progress, str(trip.started_at)]).encode()).hexdigest()


def _snapshot(db, trip, user):
    actors = _audience(trip, user.id)
    visits = db.query(StopVisit).filter_by(trip_id=trip.id, user_id=user.id)
    return {
        "id":trip.id, "title":trip.title, "plan":trip.plan_json, "currency":trip.currency,
        "status":"ended" if trip_state.is_over(trip) else trip.status,
        "members":[{"id":m.user_id,"name":m.user.name} for m in trip.members],
        "actors":len(actors), "version":_version(db, trip, user.id, actors),
        "visits":{f"{v.day}:{v.item_index}":{"status":v.status,"rating":v.rating,"note":v.note}
                  for v in visits},
        "checklist":list_items(trip.id, user, db),
        "balances":get_balances(trip.id, user, db),
        "expenses":list_expenses(trip.id, user, db)["items"][:100],
        "saved_at":utcnow().isoformat()+"Z",
    }


@router.get("")
def download(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    return _snapshot(db, require_member(db, trip_id, user), user)


class Change(BaseModel):
    action: Literal["reach","leave","skip","memory","check","add"]
    at: datetime
    day: int = Field(default=1, ge=1)
    index: int = Field(default=0, ge=0)
    name: str = Field(default="", max_length=300)
    item_id: str = Field(default="", max_length=32)
    done: bool = False
    note: str | None = Field(default=None, max_length=280)
    rating: int | None = Field(default=None, ge=1, le=5)
    old_note: str = Field(default="", max_length=280)
    old_rating: int | None = None


class Changes(BaseModel):
    request_id: str = Field(pattern=r"^[A-Za-z0-9_-]{8,64}$")
    version: str
    changes: list[Change] = Field(min_length=1, max_length=200)


@router.post("")
def sync(trip_id: str, body: Changes, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    _lock_journey(db, trip)
    require_member(db, trip_id, user)
    state = trip.coordination or {}
    key = user.id + ":" + body.request_id
    receipts = state.get("offline_receipts", [])
    for receipt in receipts:
        if receipt["key"] == key:
            return {**_snapshot(db, trip, user), "applied_version": receipt["version"]}
    actors = _audience(trip, user.id)
    movements = {"reach","leave","skip"}
    moving = any(c.action in movements for c in body.changes)
    if moving:
        if not actors or trip_state.effective_status(trip)!="live":
            raise HTTPException(409, "Group controls or trip status changed. Review your offline progress.")
        if body.version != _version(db, trip, user.id, actors):
            raise HTTPException(409, "The itinerary or group progress changed. Review your offline progress.")
    previous_time = None
    for c in body.changes:
        if c.action in ("check","add"):
            trip_state.require_active(trip)
            if c.action=="add":
                if not c.name.strip() or len(c.name)>200:
                    raise HTTPException(422, "Use 1 to 200 characters for a task.")
                db.add(ChecklistItem(trip_id=trip_id, created_by=user.id, text=c.name.strip(),
                                     done=c.done, done_by=user.id if c.done else None))
            else:
                task = db.query(ChecklistItem).filter_by(id=c.item_id, trip_id=trip_id).with_for_update().first()
                if not task or task.text!=c.name:
                    raise HTTPException(409, "A checklist item changed or was removed.")
                if task.done!=c.done:
                    task.done, task.done_by=c.done,user.id if c.done else None
        else:
            item = _stop(trip, c.day, c.index)
            if item.get("name")!=c.name:
                raise HTTPException(409, "A stop changed. Review before syncing.")
            visit = db.query(StopVisit).filter_by(trip_id=trip.id, user_id=user.id,
                                                    day=c.day, item_index=c.index).first()
            if c.action=="memory":
                if (visit.note if visit else "", visit.rating if visit else None)!=(c.old_note,c.old_rating):
                    raise HTTPException(409, "A stop memory changed on another device.")
                if visit is None:
                    visit=StopVisit(trip_id=trip.id,user_id=user.id,day=c.day,item_index=c.index,
                                    item_name=c.name[:200],status="")
                    db.add(visit)
                if c.note is not None:
                    visit.note=c.note.strip()
                if c.rating is not None:
                    visit.rating=c.rating
            else:
                at=c.at.astimezone(timezone.utc).replace(tzinfo=None) if c.at.tzinfo else c.at
                if (at>utcnow()+timedelta(minutes=5) or (trip.started_at and at<trip.started_at-timedelta(minutes=5))
                        or (previous_time and at<previous_time)):
                    raise HTTPException(409,"Check the phone clock and review your offline progress.")
                previous_time=at
                status=visit.status if visit else ""
                if (c.action=="leave" and status!="reached") or (c.action!="leave" and status not in ("","on_way")):
                    raise HTTPException(409, "This stop has already changed.")
                _apply_movement(db,trip,user,c.day,c.index,c.action,c.name[:200],actors,True,at,offline=True)
        db.flush()
    applied_version = _version(db, trip, user.id, actors)
    receipt = {"key": key, "version": applied_version}
    trip.coordination = {**state, "offline_receipts": [*receipts[-127:], receipt]}
    if moving and len(actors)>1:
        recipients = [uid for uid in actors if not state.get("quiet", {}).get(uid)]
        notify(db, recipients, "movement", "Offline progress synced",
               user.name + " updated the journey.", trip.id, f"/trip/{trip.id}/live", actor_id=user.id)
    db.commit()
    coordination.changed(trip.id)
    return {**_snapshot(db, trip, user), "applied_version": applied_version}
