"""Solo safety centre: emergency contacts and location check-ins."""

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.auth import current_user, require_member
from app.db import get_db
from app.models import CheckIn, EmergencyContact, Trip, User
from app.notify import notify_trip
from app.schemas import CheckInIn, ContactIn
from app.serializers import iso

router = APIRouter(tags=["safety"])

HELPLINES = [
    {"number": "112", "label": "Emergency (all services)"},
    {"number": "100", "label": "Police"},
    {"number": "108", "label": "Ambulance"},
    {"number": "1091", "label": "Women helpline"},
    {"number": "1363", "label": "Tourist helpline"},
]


def _contact(c: EmergencyContact) -> dict:
    return {"id": c.id, "name": c.name, "phone": c.phone, "relation": c.relation}


def _checkin(c: CheckIn) -> dict:
    return {
        "id": c.id,
        "user": {"id": c.user.id, "name": c.user.name},
        "trip_id": c.trip_id,
        "lat": c.lat,
        "lon": c.lon,
        "note": c.note,
        "status": c.status,
        "maps_url": f"https://maps.google.com/?q={c.lat},{c.lon}" if c.lat is not None else "",
        "created_at": iso(c.created_at),
    }


@router.get("/me/safety")
def my_safety(user: User = Depends(current_user), db: Session = Depends(get_db)):
    contacts = db.query(EmergencyContact).filter(EmergencyContact.user_id == user.id).all()
    last = db.query(CheckIn).filter(CheckIn.user_id == user.id).order_by(CheckIn.created_at.desc()).first()
    return {
        "contacts": [_contact(c) for c in contacts],
        "helplines": HELPLINES,
        "last_check_in": _checkin(last) if last else None,
    }


@router.post("/me/safety/contacts", status_code=201)
def add_contact(body: ContactIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    if db.query(EmergencyContact).filter(EmergencyContact.user_id == user.id).count() >= 5:
        raise HTTPException(status.HTTP_409_CONFLICT, "You can keep up to 5 emergency contacts")
    phone = "".join(ch for ch in body.phone if ch.isdigit() or ch == "+")
    c = EmergencyContact(user_id=user.id, name=body.name.strip(), phone=phone, relation=body.relation.strip())
    db.add(c)
    db.commit()
    return _contact(c)


@router.delete("/me/safety/contacts/{contact_id}", status_code=204)
def delete_contact(contact_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    c = db.get(EmergencyContact, contact_id)
    if c is None or c.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Contact not found")
    db.delete(c)
    db.commit()


@router.post("/me/safety/check-ins", status_code=201)
def check_in(body: CheckInIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip: Trip | None = None
    if body.trip_id:
        trip = require_member(db, body.trip_id, user)
    c = CheckIn(user_id=user.id, trip_id=body.trip_id, lat=body.lat, lon=body.lon, note=body.note.strip(), status=body.status)
    db.add(c)
    db.flush()
    if trip is not None:
        sos = body.status == "sos"
        notify_trip(
            db,
            trip,
            "sos" if sos else "check_in",
            f"🆘 {user.name} needs help" if sos else f"{user.name} checked in: safe",
            body.note or ("Tap to see their location" if body.lat is not None else ""),
            link=f"/trip/{trip.id}/safety",
            actor_id=user.id,
        )
    db.commit()
    db.refresh(c)
    return _checkin(c)


@router.get("/trips/{trip_id}/check-ins")
def trip_check_ins(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Latest check-in of each member of the trip."""
    trip = require_member(db, trip_id, user)
    latest = []
    for m in trip.members:
        c = (
            db.query(CheckIn)
            .filter(CheckIn.trip_id == trip_id, CheckIn.user_id == m.user_id)
            .order_by(CheckIn.created_at.desc())
            .first()
        )
        if c:
            latest.append(_checkin(c))
    latest.sort(key=lambda c: c["created_at"], reverse=True)
    return latest


