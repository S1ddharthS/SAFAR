import secrets
from datetime import timedelta

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app import ai, pipelines, place_images
from app.config import settings
from app import trip_state
from app.auth import current_user, get_trip, membership, require_member, require_owner
from app.db import get_db
from app.models import (
    TravelDocument,
    AlbumEdition,
    AlbumExport,
    AlbumJob,
    AlbumLink,
    Invite,
    Photo,
    PhotoGrant,
    Trip,
    TripFaceProfile,
    TripMember,
    User,
    utcnow,
)
from app.schemas import PlanRequest, ReplanIn, TripIn, TripPatch
from app.notify import notify_trip, system_message
from app.serializers import trip_detail, trip_summary
from app.storage import storage

router = APIRouter(tags=["trips"])


# --------------------------------------------------------------------------- AI planner


@router.post("/ai/plan")
def generate_plan(body: PlanRequest, _: User = Depends(current_user)):
    """Generate a full plan from a sentence. Not saved until the user creates a trip."""
    try:
        plan, provider = ai.plan_trip(
            body.prompt, body.days, body.budget, body.travellers, body.start_date, body.interests,
            body.trip_type,
        )
    except ai.AIUnavailable as exc:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(exc))
    pipelines.preview_images(plan)
    return {"plan": plan, "provider": provider}


# --------------------------------------------------------------------------- trips


def _apply_plan_fields(trip: Trip, plan: dict | None) -> None:
    if not plan:
        return
    trip.plan_json = plan
    if not trip.region and plan.get("region"):
        trip.region = str(plan["region"])[:140]
    # Use the first located item as a provisional map centre.
    if trip.lat is None:
        for day in plan.get("days", []):
            for item in day.get("items", []):
                if item.get("lat") and item.get("lon"):
                    trip.lat, trip.lon = item["lat"], item["lon"]
                    return


def _announce(db: Session, trip: Trip) -> None:
    from app.routers.social import announce_matches

    announce_matches(db, trip)


@router.get("/trips")
def my_trips(user: User = Depends(current_user), db: Session = Depends(get_db)):
    trips = (
        db.query(Trip)
        .join(TripMember, TripMember.trip_id == Trip.id)
        .filter(TripMember.user_id == user.id)
        .order_by(Trip.start_date.is_(None), Trip.start_date.desc(), Trip.created_at.desc())
        .all()
    )
    return [trip_summary(db, t, user.id) for t in trips]


@router.post("/trips", status_code=201)
def create_trip(
    body: TripIn,
    background: BackgroundTasks,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    if body.start_date and body.end_date and body.end_date < body.start_date:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "End date is before start date")
    trip = Trip(
        owner_id=user.id,
        title=body.title.strip(),
        destination=body.destination.strip(),
        start_date=body.start_date,
        end_date=body.end_date,
        budget=body.budget,
        currency=body.currency.upper()[:8],
        travellers=body.travellers,
        is_public=body.is_public or body.trip_type == "open",
        discoverable=body.discoverable,
        trip_type=body.trip_type,
        max_members=1 if body.trip_type == "solo" else max(body.max_members, 2),
        description=body.description.strip(),
        interests=[i.strip().lower() for i in body.interests if i.strip()],
    )
    _apply_plan_fields(trip, body.plan)
    db.add(trip)
    db.flush()
    db.add(TripMember(trip_id=trip.id, user_id=user.id, role="owner"))
    db.flush()
    db.refresh(trip)
    _announce(db, trip)
    db.commit()
    db.refresh(trip)
    if trip.plan_json or trip.lat is None:
        background.add_task(pipelines.verify_plan_locations, trip.id)
    background.add_task(pipelines.fetch_cover, trip.id)
    return trip_detail(db, trip, user.id)


@router.get("/trips/{trip_id}")
def read_trip(trip_id: str, background: BackgroundTasks, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = get_trip(db, trip_id)
    if not trip.is_public and membership(db, trip_id, user.id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Trip not found")
    detail = trip_detail(db, trip, user.id)
    detail["images_pending"] = settings.enable_covers and place_images.pending(trip.plan_json)
    if detail["images_pending"] and detail.get("my_role"):
        background.add_task(pipelines.add_plan_images, trip.id)
    return detail


@router.patch("/trips/{trip_id}")
def update_trip(
    trip_id: str,
    body: TripPatch,
    background: BackgroundTasks,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    trip = require_owner(db, trip_id, user)
    data = body.model_dump(exclude_unset=True)
    plan = data.pop("plan", None)
    if plan is not None:
        trip_state.require_active(trip)
    kind = data.get("trip_type")
    if kind == "open":
        data["is_public"] = True
    elif kind in ("solo", "friends") and "is_public" not in data:
        data["is_public"] = False
    if kind == "solo" and trip.max_members > 1 and len(trip.members) <= 1:
        data.setdefault("max_members", 1)
    elif kind in ("friends", "open") and trip.max_members < 2:
        data.setdefault("max_members", 6)
    if data.get("is_public") and trip.trip_type != "open" and "trip_type" not in data:
        data["trip_type"] = "open"
    elif data.get("is_public") is False and trip.trip_type == "open" and "trip_type" not in data:
        data["trip_type"] = "friends"
    for key, value in data.items():
        if isinstance(value, str):
            value = value.strip()
        setattr(trip, key, value)
    if trip.start_date and trip.end_date and trip.end_date < trip.start_date:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "End date is before start date")
    if plan is not None:
        _apply_plan_fields(trip, plan)
        background.add_task(pipelines.verify_plan_locations, trip.id)
    if "destination" in data:
        background.add_task(pipelines.fetch_cover, trip.id, True)
    if {"is_public", "trip_type", "discoverable", "start_date", "end_date", "destination"} & data.keys():
        db.flush()
        _announce(db, trip)
    db.commit()
    return trip_detail(db, trip, user.id)


@router.delete("/trips/{trip_id}", status_code=204)
def delete_trip(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_owner(db, trip_id, user)
    files = [
        p
        for ph in db.query(Photo).filter(Photo.trip_id == trip_id)
        for p in (ph.file_path, ph.display_path, ph.thumb_path)
        if p
    ]
    files.extend(
        exp.file_path
        for exp in db.query(AlbumExport).filter(AlbumExport.trip_id == trip_id)
        if exp.file_path
    )
    files.extend(doc.path for doc in db.query(TravelDocument).filter_by(trip_id=trip.id))
    db.delete(trip)
    db.commit()
    storage.delete(files)


@router.post("/trips/{trip_id}/plan")
def plan_existing_trip(
    trip_id: str,
    body: PlanRequest,
    background: BackgroundTasks,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Generate (or regenerate) a plan for a trip that already exists."""
    trip = require_member(db, trip_id, user)
    trip_state.require_active(trip)
    days = body.days
    if days is None and trip.start_date and trip.end_date:
        days = (trip.end_date - trip.start_date).days + 1
    try:
        plan, provider = ai.plan_trip(
            body.prompt,
            days,
            body.budget or trip.budget,
            body.travellers or trip.travellers,
            body.start_date or trip.start_date,
            body.interests or trip.interests,
            body.trip_type or trip.trip_type,
        )
    except ai.AIUnavailable as exc:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(exc))
    _apply_plan_fields(trip, plan)
    db.commit()
    background.add_task(pipelines.verify_plan_locations, trip.id)
    return {"trip": trip_detail(db, trip, user.id), "provider": provider}


@router.post("/trips/{trip_id}/replan")
def replan(
    trip_id: str,
    body: ReplanIn,
    background: BackgroundTasks,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    trip = require_member(db, trip_id, user)
    trip_state.require_active(trip)
    if not trip.plan_json:
        raise HTTPException(status.HTTP_409_CONFLICT, "This trip has no plan yet")
    try:
        plan, provider = ai.replan_trip(trip.plan_json, body.instruction)
    except ai.AIUnavailable as exc:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(exc))
    trip.plan_json = plan
    system_message(db, trip.id, f"✏️ {user.name} changed the plan: {body.instruction.strip()}")
    db.commit()
    background.add_task(pipelines.verify_plan_locations, trip.id)
    return {"trip": trip_detail(db, trip, user.id), "provider": provider}


# --------------------------------------------------------------------------- members


@router.delete("/trips/{trip_id}/members/{user_id}", status_code=204)
def remove_member(trip_id: str, user_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = get_trip(db, trip_id)
    if user_id == trip.owner_id:
        raise HTTPException(status.HTTP_409_CONFLICT, "The host can't leave; delete the trip instead")
    if user.id != user_id and user.id != trip.owner_id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only the host can remove members")
    member = membership(db, trip_id, user_id)
    if member is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Not a member")
    name = member.user.name
    now = utcnow()
    # Revoke active grants, personal album links, editions, exports, pending jobs, and face profile.
    db.query(PhotoGrant).filter(
        PhotoGrant.trip_id == trip_id,
        PhotoGrant.member_id == user_id,
        PhotoGrant.revoked_at.is_(None),
    ).update({PhotoGrant.revoked_at: now}, synchronize_session=False)
    db.query(AlbumLink).filter(
        AlbumLink.trip_id == trip_id,
        AlbumLink.recipient_id == user_id,
        AlbumLink.revoked_at.is_(None),
    ).update({AlbumLink.revoked_at: now}, synchronize_session=False)
    db.query(AlbumEdition).filter(
        AlbumEdition.trip_id == trip_id,
        AlbumEdition.member_id == user_id,
    ).update(
        {
            AlbumEdition.state: "revoked",
            AlbumEdition.manifest_json: None,
            AlbumEdition.updated_at: now,
        },
        synchronize_session=False,
    )
    export_files = [
        exp.file_path
        for exp in db.query(AlbumExport).filter(
            AlbumExport.trip_id == trip_id,
            AlbumExport.member_id == user_id,
        ).all()
        if exp.file_path
    ]
    db.query(AlbumExport).filter(
        AlbumExport.trip_id == trip_id,
        AlbumExport.member_id == user_id,
    ).update({AlbumExport.status: "revoked", AlbumExport.updated_at: now}, synchronize_session=False)
    db.query(AlbumJob).filter(
        AlbumJob.trip_id == trip_id,
        AlbumJob.member_id == user_id,
        AlbumJob.status.in_(["queued", "working"]),
    ).update({AlbumJob.status: "cancelled", AlbumJob.updated_at: now}, synchronize_session=False)
    db.query(TripFaceProfile).filter(
        TripFaceProfile.trip_id == trip_id,
        TripFaceProfile.member_id == user_id,
    ).delete(synchronize_session=False)

    trip.album_revision = (trip.album_revision or 1) + 1
    db.delete(member)
    system_message(db, trip_id, f"{name} left the trip" if user.id == user_id else f"{name} was removed from the trip")
    db.commit()
    if export_files:
        storage.delete(export_files)


# --------------------------------------------------------------------------- invites

_CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"


def _invite_out(invite: Invite, trip: Trip) -> dict:
    return {
        "code": invite.code,
        "expires_at": invite.expires_at.isoformat(),
        "share_text": f"Join my trip \"{trip.title}\" on SAFAR!\nInvite code: {invite.code}\n\n"
        "Open SAFAR → Trips → Join with code.",
    }


def _current_invite(db: Session, trip: Trip, user: User, fresh: bool = False) -> Invite:
    """One shared code per trip, reused until it has less than a day left."""
    trip_state.require_active(trip)
    if not fresh:
        invite = (
            db.query(Invite)
            .filter(Invite.trip_id == trip.id, Invite.expires_at > utcnow() + timedelta(days=1))
            .order_by(Invite.expires_at.desc())
            .first()
        )
        if invite is not None:
            return invite
    while True:
        code = "".join(secrets.choice(_CODE_ALPHABET) for _ in range(6))
        if db.get(Invite, code) is None:
            break
    invite = Invite(code=code, trip_id=trip.id, created_by=user.id, expires_at=utcnow() + timedelta(days=7))
    db.add(invite)
    db.commit()
    return invite


@router.get("/trips/{trip_id}/invite")
def current_invite(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    return _invite_out(_current_invite(db, trip, user), trip)


@router.post("/trips/{trip_id}/invites")
def create_invite(trip_id: str, fresh: bool = False, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Returns the trip's current code; ?fresh=true makes a new one (old codes keep working until they expire)."""
    trip = require_member(db, trip_id, user)
    return _invite_out(_current_invite(db, trip, user, fresh), trip)


def _valid_invite(db: Session, code: str) -> Invite:
    invite = db.get(Invite, code.strip().upper())
    if invite is None or invite.expires_at < utcnow():
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Invite code is invalid or expired")
    trip_state.require_active(invite.trip)
    return invite


@router.get("/invites/{code}")
def preview_invite(code: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    invite = _valid_invite(db, code)
    return trip_summary(db, invite.trip, user.id)


@router.post("/invites/{code}/accept")
def accept_invite(code: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    invite = _valid_invite(db, code)
    trip = invite.trip
    if membership(db, trip.id, user.id) is None:
        db.add(TripMember(trip_id=trip.id, user_id=user.id, role="member"))
        db.flush()
        db.refresh(trip)
        system_message(db, trip.id, f"👋 {user.name} joined the trip")
        notify_trip(db, trip, "member_joined", f"{user.name} joined {trip.title}", "Joined with an invite code.",
                    actor_id=user.id)
        db.commit()
        db.refresh(trip)
    return trip_detail(db, trip, user.id)
