"""Turn ORM rows into JSON-friendly dicts."""

from sqlalchemy.orm import Session

from app import policy, trip_state
from app.models import JoinRequest, Message, Photo, PhotoGrant, Trip, TripMember, User


def media_url(photo_id: str, variant: str = "display", scope: str = "view") -> str:
    if not photo_id:
        return ""
    base = f"/photos/{photo_id}/media/{variant}"
    return f"{base}?scope=manage" if scope == "manage" else base


def user_public(user: User, trip_count: int | None = None) -> dict:
    data = {
        "id": user.id,
        "name": user.name,
        "bio": user.bio,
        "home_city": user.home_city,
        "interests": user.interests or [],
    }
    if trip_count is not None:
        data["trip_count"] = trip_count
    return data


def user_private(user: User) -> dict:
    return {**user_public(user), "email": user.email}


def member_count(db: Session, trip_id: str) -> int:
    return db.query(TripMember).filter(TripMember.trip_id == trip_id).count()


def trip_summary(db: Session, trip: Trip, viewer_id: str | None = None) -> dict:
    members = member_count(db, trip.id)
    is_member = viewer_id is not None and policy.current_member(db, viewer_id, trip.id) is not None
    cover = (
        policy.permitted_photos_query(db, viewer_id, trip.id, "view")
        .order_by(Photo.aesthetic.desc())
        .first()
        if is_member
        else None
    )
    data = {
        "id": trip.id,
        "title": trip.title,
        "destination": trip.destination,
        "region": trip.region,
        "start_date": trip.start_date.isoformat() if trip.start_date else None,
        "end_date": trip.end_date.isoformat() if trip.end_date else None,
        "budget": trip.budget,
        "currency": trip.currency,
        "travellers": trip.travellers,
        "is_public": trip.is_public,
        "discoverable": bool(trip.discoverable),
        "trip_type": "open" if trip.is_public else (trip.trip_type or "friends"),
        "status": trip_state.effective_status(trip),
        "is_over": trip_state.is_over(trip),
        "started_at": trip.started_at.isoformat() if trip.started_at else None,
        "ended_at": trip.ended_at.isoformat() if trip.ended_at else None,
        "album_revision": trip.album_revision,
        "max_members": trip.max_members,
        "member_count": members,
        "seats_left": max(trip.max_members - members, 0),
        "description": trip.description,
        "interests": trip.interests or [],
        "has_plan": bool(trip.plan_json),
        "lat": trip.lat,
        "lon": trip.lon,
        "cover_url": media_url(cover.id, "thumb") if cover else (trip.cover_image_url or ""),
        "cover_credit": "" if cover else (trip.cover_credit or ""),
        "host": user_public(trip.owner),
        "created_at": trip.created_at.isoformat(),
    }
    # List responses omit the plan. Keep its first available picture with its credit.
    if not data["cover_url"] and (trip.is_public or viewer_id == trip.owner_id or
                                  any(m.user_id == viewer_id for m in trip.members)):
        for day in (trip.plan_json or {}).get("days", []):
            shot = day if day.get("image") else next(
                (item for item in day.get("items", []) if item.get("image")), None
            )
            if shot:
                data["cover_url"] = shot["image"]
                data["cover_credit"] = shot.get("image_credit", "")
                break
    if viewer_id is not None:
        role = None
        if trip.owner_id == viewer_id and is_member:
            role = "owner"
        elif is_member:
            role = "member"
        data["my_role"] = role
        if role is not None:
            data["unread_messages"] = unread_messages(db, trip.id, viewer_id)
        if role is None:
            pending = (
                db.query(JoinRequest)
                .filter(
                    JoinRequest.trip_id == trip.id,
                    JoinRequest.user_id == viewer_id,
                )
                .order_by(JoinRequest.created_at.desc())
                .first()
            )
            data["my_request_status"] = pending.status if pending else None
    return data


def trip_detail(db: Session, trip: Trip, viewer_id: str) -> dict:
    data = trip_summary(db, trip, viewer_id)
    is_member = data.get("my_role") is not None
    # Non-members of a public trip can preview the plan, but not photos.
    data["plan"] = trip.plan_json if (is_member or trip.is_public) else None
    if data.get("my_role") == "owner" and trip.plan_json and not data["is_over"]:
        from app.models import StopVisit
        from app.trip_state import plan_version
        data["plan_version"] = plan_version(trip.plan_json)
        visits = db.query(StopVisit.day, StopVisit.item_index).filter_by(trip_id=trip.id)
        photos = db.query(Photo.stop_day, Photo.stop_index).filter_by(trip_id=trip.id)
        data["protected_stops"] = sorted({f"{d}:{i}" for d, i in visits.union(photos) if i is not None})
    data["members"] = [
        {**user_public(m.user), "role": m.role, "joined_at": m.joined_at.isoformat()}
        for m in sorted(trip.members, key=lambda m: (m.role != "owner", m.joined_at))
    ]
    if is_member:
        data["photo_count"] = policy.permitted_photos_query(db, viewer_id, trip.id, "view").count()
        manage_q = policy.permitted_photos_query(db, viewer_id, trip.id, "manage")
        data["my_upload_count"] = manage_q.count()
        data["pending_review_count"] = manage_q.filter(
            Photo.state.in_(["pending", "suspended", "quarantined"])
        ).count()
    else:
        data["photo_count"] = 0
        data["my_upload_count"] = 0
        data["pending_review_count"] = 0
    return data


def photo_viewer_out(photo: Photo, viewer_id: str = "", favorite: bool = False) -> dict:
    """Authorized gallery/viewer projection without raw GPS coordinates or storage keys."""
    return {
        "id": photo.id,
        "trip_id": photo.trip_id,
        "user": {"id": photo.user.id, "name": photo.user.name},
        "url": media_url(photo.id, "display"),
        "thumb_url": media_url(photo.id, "thumb"),
        "taken_at": photo.taken_at.isoformat(),
        "place_name": photo.place_name,
        "width": photo.width,
        "height": photo.height,
        "analyzed": photo.analyzed,
        "is_blurry": photo.is_blurry,
        "aesthetic": round(photo.aesthetic, 2),
        "tags": photo.tags or [],
        "caption": photo.caption,
        "category": photo.category,
        "export_allowed": bool(photo.export_allowed),
        "is_favorite": bool(favorite),
        "is_mine": photo.user_id == viewer_id,
        "stop_day": photo.stop_day,
        "stop_index": photo.stop_index,
    }


def photo_manage_out(
    photo: Photo,
    grants: list[PhotoGrant],
    members_by_id: dict[str, str],
) -> dict:
    """Uploader-only management/review projection (separate from album/gallery access)."""
    active_ids = [g.member_id for g in grants if g.revoked_at is None and g.member_id in members_by_id]
    raw_suggestions = photo.suggested_audience or []
    suggestions = []
    for item in raw_suggestions:
        if isinstance(item, dict):
            mid = str(item.get("member_id", ""))
            if mid in members_by_id:
                suggestions.append({
                    "member_id": mid,
                    "name": members_by_id[mid],
                    "score": item.get("score"),
                    "source": item.get("source", "face"),
                })
        elif isinstance(item, str) and item in members_by_id:
            suggestions.append({"member_id": item, "name": members_by_id[item], "source": "face"})

    return {
        "id": photo.id,
        "trip_id": photo.trip_id,
        "user": {"id": photo.user.id, "name": photo.user.name},
        "url": media_url(photo.id, "display", scope="manage"),
        "thumb_url": media_url(photo.id, "thumb", scope="manage"),
        "state": photo.state,
        "category": photo.category,
        "export_allowed": bool(photo.export_allowed),
        "version": photo.version,
        "batch_id": photo.batch_id,
        "recipient_ids": active_ids,
        "recipients": [{"id": mid, "name": members_by_id[mid]} for mid in active_ids],
        "suggestions": suggestions,
        "suggested_bucket": photo.suggested_bucket,
        "suspend_reason": photo.suspend_reason,
        "taken_at": photo.taken_at.isoformat(),
        "time_source": photo.time_source,
        "lat": photo.lat,
        "lon": photo.lon,
        "location_source": photo.location_source,
        "place_name": photo.place_name,
        "width": photo.width,
        "height": photo.height,
        "analyzed": photo.analyzed,
        "is_blurry": photo.is_blurry,
        "aesthetic": round(photo.aesthetic, 2),
        "tags": photo.tags or [],
        "caption": photo.caption,
        "stop_day": photo.stop_day,
        "stop_index": photo.stop_index,
        "created_at": photo.created_at.isoformat(),
    }


def join_request_out(req: JoinRequest) -> dict:
    return {
        "id": req.id,
        "trip_id": req.trip_id,
        "trip_title": req.trip.title,
        "user": user_public(req.user),
        "message": req.message,
        "status": req.status,
        "created_at": req.created_at.isoformat(),
    }


def unread_messages(db: Session, trip_id: str, user_id: str) -> int:
    member = db.query(TripMember).filter(TripMember.trip_id == trip_id, TripMember.user_id == user_id).first()
    q = db.query(Message).filter(Message.trip_id == trip_id, Message.kind == "text")
    q = q.filter((Message.user_id.is_(None)) | (Message.user_id != user_id))
    if member is not None and member.last_read_at is not None:
        q = q.filter(Message.created_at > member.last_read_at)
    elif member is not None:
        q = q.filter(Message.created_at > member.joined_at)
    return q.count()


def iso(dt) -> str | None:
    return dt.isoformat() if dt else None
