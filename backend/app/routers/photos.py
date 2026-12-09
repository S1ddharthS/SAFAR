import json
import logging
import uuid
from datetime import datetime
from io import BytesIO

from fastapi import APIRouter, BackgroundTasks, Depends, File, Form, HTTPException, UploadFile, status
from PIL import Image
from sqlalchemy.orm import Session

from app import geo, pipelines
from app.auth import current_user, require_member
from app.db import get_db
from app.models import Photo, User, utcnow
from app.schemas import CaptionIn
from app.serializers import photo_out
from app.storage import StorageError, storage

router = APIRouter(tags=["photos"])
log = logging.getLogger("safar.photos")

MAX_BYTES = 25 * 1024 * 1024
ALLOWED = {"JPEG": ".jpg", "PNG": ".png", "WEBP": ".webp", "MPO": ".jpg"}
_MIME = {"JPEG": "image/jpeg", "PNG": "image/png", "WEBP": "image/webp", "MPO": "image/jpeg"}


def _plan_stop(trip, day: int | None, index: int | None) -> dict | None:
    """The plan item a photo was added from, if the tags point at a real one."""
    if day is None or index is None or not trip.plan_json:
        return None
    for d in trip.plan_json.get("days", []):
        if d.get("day") == day:
            items = d.get("items", [])
            return items[index] if 0 <= index < len(items) else None
    return None


@router.post("/trips/{trip_id}/photos", status_code=201)
async def upload_photos(
    trip_id: str,
    background: BackgroundTasks,
    files: list[UploadFile] = File(...),
    device_lat: float | None = Form(default=None),
    device_lon: float | None = Form(default=None),
    meta: str | None = Form(default=None),
    stop_day: int | None = Form(default=None),
    stop_index: int | None = Form(default=None),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Upload photos. EXIF is read on the server. Optional `meta` is a JSON list aligned
    with `files` of {"lat", "lon", "taken_at"} hints from the phone's gallery, used when
    the file itself has no EXIF (Android often strips it). device_lat/lon is the phone's
    current position, the last resort before the trip's own location."""
    trip = require_member(db, trip_id, user)
    stop = _plan_stop(trip, stop_day, stop_index)
    if len(files) > 100:
        raise HTTPException(status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, "Upload at most 100 photos at a time")
    hints: list[dict] = []
    if meta:
        try:
            parsed = json.loads(meta)
            hints = [h if isinstance(h, dict) else {} for h in parsed] if isinstance(parsed, list) else []
        except json.JSONDecodeError:
            hints = []

    saved: list[Photo] = []
    skipped: list[dict] = []

    for index, upload in enumerate(files):
        hint = hints[index] if index < len(hints) else {}
        data = await upload.read()
        name = upload.filename or "photo"
        if len(data) > MAX_BYTES:
            skipped.append({"file": name, "reason": "Larger than 25 MB"})
            continue
        try:
            with Image.open(BytesIO(data)) as img:
                fmt = img.format or ""
            if fmt not in ALLOWED:
                raise ValueError(f"unsupported format {fmt or 'unknown'}")
            thumb_data = geo.thumbnail_bytes(data)
        except Exception as exc:
            skipped.append({"file": name, "reason": f"Not a supported image ({exc}). Use JPEG/PNG/WebP."})
            continue

        stem = uuid.uuid4().hex
        original = f"{trip.id}/{stem}{ALLOWED[fmt]}"
        thumb = f"{trip.id}/thumbs/{stem}.jpg"
        try:
            storage.put(original, data, _MIME[fmt])
            storage.put(thumb, thumb_data, "image/jpeg")
        except StorageError as exc:
            log.warning("Storage upload failed: %s", exc)
            storage.delete([original, thumb])
            skipped.append({"file": name, "reason": "Could not save the photo right now. Try again."})
            continue

        exif = geo.read_exif(data)
        taken_at, time_source = exif["taken_at"], "exif"
        if taken_at is None:
            taken_at, time_source = _parse_time(hint.get("taken_at")), "client"
        if taken_at is None:
            taken_at, time_source = utcnow(), "upload"

        lat, lon, loc_source = exif["lat"], exif["lon"], "exif"
        if lat is None and _valid_coord(hint.get("lat"), hint.get("lon")):
            lat, lon, loc_source = float(hint["lat"]), float(hint["lon"]), "gallery"
        if lat is None and stop and stop.get("lat") and stop.get("lon"):
            lat, lon, loc_source = float(stop["lat"]), float(stop["lon"]), "stop"
        if lat is None and device_lat is not None and device_lon is not None:
            lat, lon, loc_source = device_lat, device_lon, "device"
        if lat is None and trip.lat is not None:
            lat, lon, loc_source = trip.lat, trip.lon, "trip"
        if lat is None:
            loc_source = "none"

        photo = Photo(
            trip_id=trip.id,
            user_id=user.id,
            file_path=original,
            thumb_path=thumb,
            original_name=name[:255],
            taken_at=taken_at,
            time_source=time_source,
            lat=lat,
            lon=lon,
            location_source=loc_source,
            width=exif["width"],
            height=exif["height"],
            stop_day=stop_day if stop else None,
            stop_index=stop_index if stop else None,
            place_name=str(stop.get("name", ""))[:160] if stop else "",
        )
        db.add(photo)
        saved.append(photo)

    db.commit()
    for photo in saved:
        db.refresh(photo)
    if saved:
        background.add_task(pipelines.analyze_photos, [p.id for p in saved])
    return {
        "uploaded": [photo_out(p) for p in saved],
        "skipped": skipped,
        "with_gps": sum(1 for p in saved if p.location_source in ("exif", "gallery")),
        "with_time": sum(1 for p in saved if p.time_source in ("exif", "client")),
    }


def _parse_time(value) -> datetime | None:
    if not value:
        return None
    try:
        parsed = datetime.fromisoformat(str(value).replace("Z", "+00:00"))
    except ValueError:
        return None
    # Store camera-local wall-clock time, like EXIF does.
    return parsed.replace(tzinfo=None)


def _valid_coord(lat, lon) -> bool:
    try:
        lat, lon = float(lat), float(lon)
    except (TypeError, ValueError):
        return False
    return -90 <= lat <= 90 and -180 <= lon <= 180 and not (lat == 0 and lon == 0)


@router.get("/trips/{trip_id}/photos")
def list_photos(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, trip_id, user)
    photos = db.query(Photo).filter(Photo.trip_id == trip_id).order_by(Photo.taken_at).all()
    return [photo_out(p) for p in photos]


@router.patch("/photos/{photo_id}")
def edit_caption(photo_id: str, body: CaptionIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    photo = db.get(Photo, photo_id)
    if photo is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Photo not found")
    require_member(db, photo.trip_id, user)
    photo.caption = body.caption.strip()
    db.commit()
    return photo_out(photo)


@router.delete("/photos/{photo_id}", status_code=204)
def delete_photo(photo_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    photo = db.get(Photo, photo_id)
    if photo is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Photo not found")
    trip = require_member(db, photo.trip_id, user)
    if photo.user_id != user.id and trip.owner_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only the uploader or the host can delete this")
    storage.delete([photo.file_path, photo.thumb_path])
    db.delete(photo)
    db.commit()
