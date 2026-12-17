"""Turn ORM rows into JSON-friendly dicts."""

from sqlalchemy.orm import Session

from app.models import Album, JoinRequest, Message, Photo, Trip, TripMember, User
from app import trip_state


def upload_url(rel_path: str) -> str:
    return f"/uploads/{rel_path}" if rel_path else ""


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
    cover = (
        db.query(Photo)
        .filter(Photo.trip_id == trip.id)
        .order_by(Photo.aesthetic.desc())
        .first()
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
        "max_members": trip.max_members,
        "member_count": members,
        "seats_left": max(trip.max_members - members, 0),
        "description": trip.description,
        "interests": trip.interests or [],
        "has_plan": bool(trip.plan_json),
        "lat": trip.lat,
        "lon": trip.lon,
        "cover_url": upload_url(cover.thumb_path) if cover else (trip.cover_image_url or ""),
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
        if trip.owner_id == viewer_id:
            role = "owner"
        elif any(m.user_id == viewer_id for m in trip.members):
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
    data["members"] = [
        {**user_public(m.user), "role": m.role, "joined_at": m.joined_at.isoformat()}
        for m in sorted(trip.members, key=lambda m: (m.role != "owner", m.joined_at))
    ]
    data["photo_count"] = (
        db.query(Photo).filter(Photo.trip_id == trip.id).count() if is_member else 0
    )
    return data


def photo_out(photo: Photo) -> dict:
    return {
        "id": photo.id,
        "trip_id": photo.trip_id,
        "user": {"id": photo.user.id, "name": photo.user.name},
        "url": upload_url(photo.file_path),
        "thumb_url": upload_url(photo.thumb_path),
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


def album_out(db: Session, album: Album) -> dict:
    data = {
        "id": album.id,
        "trip_id": album.trip_id,
        "status": album.status,
        "stage": album.stage,
        "progress": album.progress,
        "title": album.title,
        "subtitle": album.subtitle,
        "error": album.error,
        "created_at": album.created_at.isoformat(),
        "album": None,
    }
    if album.album_json:
        content = dict(album.album_json)
        ids = {content.get("cover_photo_id")}
        for chapter in content.get("chapters", []):
            ids.update(p["id"] for p in chapter.get("photos", []))
        ids.discard(None)
        photos = {p.id: p for p in db.query(Photo).filter(Photo.id.in_(ids)).all()} if ids else {}

        def resolve(pid: str | None) -> dict | None:
            photo = photos.get(pid) if pid else None
            if photo is None:
                return None
            return {
                "id": photo.id,
                "url": upload_url(photo.file_path),
                "thumb_url": upload_url(photo.thumb_path),
                "width": photo.width,
                "height": photo.height,
                "taken_at": photo.taken_at.isoformat(),
                "place_name": photo.place_name,
                "by": photo.user.name,
            }

        content["cover"] = resolve(content.get("cover_photo_id"))
        chapters = []
        for chapter in content.get("chapters", []):
            items = []
            for item in chapter.get("photos", []):
                resolved = resolve(item["id"])
                if resolved:
                    items.append({**resolved, "caption": item.get("caption", ""), "layout": item.get("layout", "half")})
            chapters.append({**chapter, "photos": items})
        content["chapters"] = chapters
        data["album"] = content
    return data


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
