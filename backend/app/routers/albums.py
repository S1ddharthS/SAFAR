from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app import pipelines
from app.auth import current_user, require_member
from app.db import get_db
from app.models import Album, Photo, User
from app.serializers import album_out

router = APIRouter(tags=["albums"])


@router.post("/trips/{trip_id}/albums", status_code=202)
def create_album(
    trip_id: str,
    background: BackgroundTasks,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    require_member(db, trip_id, user)
    if db.query(Photo).filter(Photo.trip_id == trip_id).count() == 0:
        raise HTTPException(status.HTTP_409_CONFLICT, "Upload some photos before generating an album")
    running = (
        db.query(Album)
        .filter(Album.trip_id == trip_id, Album.status.in_(["queued", "working"]))
        .first()
    )
    if running:
        return album_out(db, running)
    album = Album(trip_id=trip_id, created_by=user.id)
    db.add(album)
    db.commit()
    background.add_task(pipelines.generate_album, album.id)
    return album_out(db, album)


@router.get("/trips/{trip_id}/albums")
def list_albums(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, trip_id, user)
    albums = db.query(Album).filter(Album.trip_id == trip_id).order_by(Album.created_at.desc()).all()
    out = []
    for album in albums:
        data = album_out(db, album)
        content = data.pop("album") or {}
        data["cover"] = content.get("cover")
        data["chapter_count"] = len(content.get("chapters", []))
        out.append(data)
    return out


@router.get("/albums/{album_id}")
def get_album(album_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    album = db.get(Album, album_id)
    if album is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Album not found")
    require_member(db, album.trip_id, user)
    return album_out(db, album)


@router.delete("/albums/{album_id}", status_code=204)
def delete_album(album_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    album = db.get(Album, album_id)
    if album is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Album not found")
    require_member(db, album.trip_id, user)
    db.delete(album)
    db.commit()
