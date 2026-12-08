"""Open trips, join requests and travel-buddy matching."""

import re
from datetime import date

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session

from app.auth import current_user, get_trip, membership, require_member, require_owner
from app.db import get_db
from app.models import JoinRequest, Trip, TripMember, User
from app.schemas import JoinRequestIn
from app.serializers import join_request_out, member_count, trip_summary

router = APIRouter(tags=["social"])

# Small alias table so "Munnar" matches "Kerala", "Baga" matches "Goa", etc.
REGION_ALIASES = {
    "kerala": ["kochi", "cochin", "munnar", "alleppey", "alappuzha", "kumarakom", "varkala", "kovalam",
               "thekkady", "wayanad", "trivandrum", "thiruvananthapuram", "kozhikode", "calicut", "fort kochi"],
    "goa": ["panaji", "panjim", "baga", "calangute", "anjuna", "palolem", "vagator", "margao", "candolim"],
    "himachal": ["manali", "shimla", "kasol", "dharamshala", "mcleodganj", "spiti", "kullu", "dalhousie", "bir"],
    "rajasthan": ["jaipur", "udaipur", "jodhpur", "jaisalmer", "pushkar", "ajmer", "mount abu", "bikaner"],
    "uttarakhand": ["rishikesh", "haridwar", "mussoorie", "nainital", "auli", "dehradun", "kedarnath"],
    "kashmir": ["srinagar", "gulmarg", "pahalgam", "sonamarg"],
    "ladakh": ["leh", "nubra", "pangong"],
    "karnataka": ["bengaluru", "bangalore", "mysore", "mysuru", "coorg", "hampi", "gokarna", "chikmagalur"],
    "tamil nadu": ["chennai", "ooty", "kodaikanal", "pondicherry", "puducherry", "madurai", "rameswaram"],
    "northeast": ["meghalaya", "shillong", "cherrapunji", "sikkim", "gangtok", "assam", "tawang", "darjeeling"],
    "andaman": ["port blair", "havelock", "neil island", "swaraj dweep"],
}
_STOP = {"trip", "india", "the", "and", "tour", "days", "day", "with", "travel", "state", "city"}


def place_keys(*texts: str) -> set[str]:
    blob = " ".join(t or "" for t in texts).lower()
    keys = {w for w in re.findall(r"[a-z]+", blob) if len(w) >= 3 and w not in _STOP}
    for region, towns in REGION_ALIASES.items():
        if region in blob or any(town in blob for town in towns):
            keys.add(f"region:{region}")
    return keys


def same_place(a: Trip, b: Trip) -> bool:
    return bool(place_keys(a.destination, a.region) & place_keys(b.destination, b.region))


def overlap_days(a_start, a_end, b_start, b_end) -> int:
    if not (a_start and b_start):
        return 0
    a_end = a_end or a_start
    b_end = b_end or b_start
    start, end = max(a_start, b_start), min(a_end, b_end)
    return max((end - start).days + 1, 0)


# --------------------------------------------------------------------------- explore


@router.get("/explore")
def explore(
    q: str = "",
    from_date: date | None = Query(default=None),
    to_date: date | None = Query(default=None),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Public trips by other people that still have seats, optionally filtered."""
    my_trip_ids = {m.trip_id for m in db.query(TripMember).filter(TripMember.user_id == user.id)}
    trips = db.query(Trip).filter(Trip.is_public.is_(True)).order_by(Trip.start_date.is_(None), Trip.start_date).all()
    today = date.today()
    wanted = place_keys(q) if q.strip() else set()
    results = []
    for trip in trips:
        if trip.id in my_trip_ids:
            continue
        if (trip.end_date or trip.start_date) and (trip.end_date or trip.start_date) < today:
            continue
        if wanted and not (wanted & place_keys(trip.destination, trip.region, trip.title)):
            continue
        overlap = overlap_days(from_date, to_date, trip.start_date, trip.end_date) if from_date else None
        if from_date and overlap == 0:
            continue
        summary = trip_summary(db, trip, user.id)
        if summary["seats_left"] <= 0:
            continue
        shared = sorted(set(user.interests or []) & set((trip.interests or []) + (trip.owner.interests or [])))
        summary["shared_interests"] = shared
        summary["overlap_days"] = overlap
        results.append(summary)
    return results


# --------------------------------------------------------------------------- join requests


@router.post("/trips/{trip_id}/join-requests", status_code=201)
def request_to_join(trip_id: str, body: JoinRequestIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = get_trip(db, trip_id)
    if not trip.is_public:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Trip not found")
    if membership(db, trip_id, user.id):
        raise HTTPException(status.HTTP_409_CONFLICT, "You are already in this trip")
    if member_count(db, trip_id) >= trip.max_members:
        raise HTTPException(status.HTTP_409_CONFLICT, "This trip is full")
    existing = (
        db.query(JoinRequest)
        .filter(JoinRequest.trip_id == trip_id, JoinRequest.user_id == user.id, JoinRequest.status == "pending")
        .first()
    )
    if existing:
        return join_request_out(existing)
    req = JoinRequest(trip_id=trip_id, user_id=user.id, message=body.message.strip())
    db.add(req)
    db.commit()
    db.refresh(req)
    return join_request_out(req)


@router.get("/trips/{trip_id}/join-requests")
def list_join_requests(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_owner(db, trip_id, user)
    reqs = (
        db.query(JoinRequest)
        .filter(JoinRequest.trip_id == trip_id)
        .order_by(JoinRequest.status != "pending", JoinRequest.created_at.desc())
        .all()
    )
    return [join_request_out(r) for r in reqs]


@router.get("/me/join-requests")
def my_join_requests(user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Requests I sent, plus pending requests waiting on trips I host."""
    sent = db.query(JoinRequest).filter(JoinRequest.user_id == user.id).order_by(JoinRequest.created_at.desc()).all()
    incoming = (
        db.query(JoinRequest)
        .join(Trip, Trip.id == JoinRequest.trip_id)
        .filter(Trip.owner_id == user.id, JoinRequest.status == "pending")
        .order_by(JoinRequest.created_at.desc())
        .all()
    )
    return {"sent": [join_request_out(r) for r in sent], "incoming": [join_request_out(r) for r in incoming]}


def _decide(req_id: str, approve: bool, user: User, db: Session) -> dict:
    req = db.get(JoinRequest, req_id)
    if req is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Request not found")
    trip = require_owner(db, req.trip_id, user)
    if req.status != "pending":
        raise HTTPException(status.HTTP_409_CONFLICT, f"Request already {req.status}")
    if approve:
        if member_count(db, trip.id) >= trip.max_members:
            raise HTTPException(status.HTTP_409_CONFLICT, "Trip is full; raise the member limit first")
        if membership(db, trip.id, req.user_id) is None:
            db.add(TripMember(trip_id=trip.id, user_id=req.user_id, role="member"))
    req.status = "approved" if approve else "declined"
    db.commit()
    db.refresh(req)
    return join_request_out(req)


@router.post("/join-requests/{req_id}/approve")
def approve(req_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    return _decide(req_id, True, user, db)


@router.post("/join-requests/{req_id}/decline")
def decline(req_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    return _decide(req_id, False, user, db)


# --------------------------------------------------------------------------- matching


@router.get("/trips/{trip_id}/matches")
def travel_buddies(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Public trips by others going to the same place on overlapping dates."""
    trip = require_member(db, trip_id, user)
    member_ids = {m.user_id for m in trip.members}
    my_interests = set(user.interests or []) | set(trip.interests or [])
    results = []
    for other in db.query(Trip).filter(Trip.is_public.is_(True), Trip.id != trip.id).all():
        if other.owner_id in member_ids or not same_place(trip, other):
            continue
        days = overlap_days(trip.start_date, trip.end_date, other.start_date, other.end_date)
        if trip.start_date and other.start_date and days == 0:
            continue
        shared = sorted(my_interests & (set(other.interests or []) | set(other.owner.interests or [])))
        score = days * 10 + len(shared) * 5 + 10
        summary = trip_summary(db, other, user.id)
        summary.update(overlap_days=days, shared_interests=shared, match_score=score)
        results.append(summary)
    results.sort(key=lambda r: r["match_score"], reverse=True)
    return results
