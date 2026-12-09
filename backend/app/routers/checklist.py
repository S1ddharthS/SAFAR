"""Shared trip checklist: packing, bookings and to-dos."""

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app import ai
from app.auth import current_user, membership, require_member
from app.db import get_db
from app.models import ChecklistItem, User
from app.schemas import ChecklistIn, ChecklistPatch
from app.serializers import iso

router = APIRouter(tags=["checklist"])


def _out(db: Session, item: ChecklistItem) -> dict:
    assignee = db.get(User, item.assignee_id) if item.assignee_id else None
    done_by = db.get(User, item.done_by) if item.done_by else None
    return {
        "id": item.id,
        "text": item.text,
        "category": item.category,
        "done": item.done,
        "assignee": {"id": assignee.id, "name": assignee.name} if assignee else None,
        "done_by": {"id": done_by.id, "name": done_by.name} if done_by else None,
        "created_at": iso(item.created_at),
        "stop_day": item.stop_day,
        "stop_name": item.stop_name or "",
    }


def _check_assignee(db: Session, trip_id: str, assignee_id: str | None) -> None:
    if assignee_id and membership(db, trip_id, assignee_id) is None:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Assignee must be in the trip")


@router.get("/trips/{trip_id}/checklist")
def list_items(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, trip_id, user)
    items = (
        db.query(ChecklistItem)
        .filter(ChecklistItem.trip_id == trip_id)
        .order_by(ChecklistItem.done, ChecklistItem.created_at)
        .all()
    )
    return [_out(db, i) for i in items]


@router.post("/trips/{trip_id}/checklist", status_code=201)
def add_item(trip_id: str, body: ChecklistIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, trip_id, user)
    _check_assignee(db, trip_id, body.assignee_id)
    item = ChecklistItem(
        trip_id=trip_id, text=body.text.strip(), category=body.category, assignee_id=body.assignee_id, created_by=user.id,
        stop_day=body.stop_day, stop_name=body.stop_name.strip(),
    )
    db.add(item)
    db.commit()
    return _out(db, item)


@router.post("/trips/{trip_id}/checklist/suggest")
def suggest(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Add an AI-written checklist (falls back to the plan's packing tips)."""
    trip = require_member(db, trip_id, user)
    dates = f"{trip.start_date} to {trip.end_date}" if trip.start_date else ""
    try:
        suggestions, provider = ai.suggest_checklist(trip.destination, trip.plan_json, dates)
    except ai.AIUnavailable:
        tips = (trip.plan_json or {}).get("packing_tips", [])
        suggestions = [{"text": t, "category": "packing"} for t in tips]
        suggestions += [
            {"text": "Book stays", "category": "booking"},
            {"text": "Book travel tickets", "category": "booking"},
            {"text": "Carry ID cards", "category": "todo"},
            {"text": "Keep some cash", "category": "todo"},
        ]
        provider = "template"
    existing = {i.text.lower() for i in db.query(ChecklistItem).filter(ChecklistItem.trip_id == trip_id)}
    added = []
    for s in suggestions:
        text = str(s.get("text", "")).strip()[:200]
        category = s.get("category") if s.get("category") in ("packing", "booking", "todo") else "todo"
        if not text or text.lower() in existing:
            continue
        existing.add(text.lower())
        item = ChecklistItem(trip_id=trip_id, text=text, category=category, created_by=user.id)
        db.add(item)
        added.append(item)
    db.commit()
    return {"added": len(added), "provider": provider, "items": list_items(trip_id, user, db)}


def _item_for(db: Session, item_id: str, user: User) -> ChecklistItem:
    item = db.get(ChecklistItem, item_id)
    if item is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Item not found")
    require_member(db, item.trip_id, user)
    return item


@router.patch("/checklist/{item_id}")
def update_item(item_id: str, body: ChecklistPatch, user: User = Depends(current_user), db: Session = Depends(get_db)):
    item = _item_for(db, item_id, user)
    data = body.model_dump(exclude_unset=True)
    if "assignee_id" in data:
        _check_assignee(db, item.trip_id, data["assignee_id"])
        item.assignee_id = data["assignee_id"]
    if data.get("text"):
        item.text = data["text"].strip()
    if data.get("category"):
        item.category = data["category"]
    if "done" in data and data["done"] is not None:
        item.done = data["done"]
        item.done_by = user.id if data["done"] else None
    db.commit()
    return _out(db, item)


@router.delete("/checklist/{item_id}", status_code=204)
def delete_item(item_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    item = _item_for(db, item_id, user)
    db.delete(item)
    db.commit()
