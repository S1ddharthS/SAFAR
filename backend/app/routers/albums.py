"""Legacy shared trip albums are retired in SAFAR Yaadein.

Personal editions live under /trips/{trip_id}/album/me and /album-links/{opaque_id}.
Keeping explicit 410 responses prevents accidental fallback to shared unauthenticated albums.
"""

from fastapi import APIRouter, Depends, HTTPException, status

from app.auth import current_user
from app.models import User

router = APIRouter(tags=["albums-retired"])

_MSG = "Shared trip albums have been retired in favour of personal SAFAR Yaadein editions."


@router.post("/trips/{trip_id}/albums")
def retired_create_album(trip_id: str, _: User = Depends(current_user)):
    raise HTTPException(status.HTTP_410_GONE, _MSG)


@router.get("/trips/{trip_id}/albums")
def retired_list_albums(trip_id: str, _: User = Depends(current_user)):
    raise HTTPException(status.HTTP_410_GONE, _MSG)


@router.get("/albums/{album_id}")
def retired_get_album(album_id: str, _: User = Depends(current_user)):
    raise HTTPException(status.HTTP_410_GONE, _MSG)


@router.delete("/albums/{album_id}")
def retired_delete_album(album_id: str, _: User = Depends(current_user)):
    raise HTTPException(status.HTTP_410_GONE, _MSG)
