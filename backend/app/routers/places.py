"""Nearby essentials from OpenStreetMap."""

from fastapi import APIRouter, Depends, HTTPException, Query, status

from app import nearby
from app.auth import current_user
from app.models import User

router = APIRouter(tags=["places"])


@router.get("/nearby/kinds")
def kinds():
    return [{"kind": k, "label": v[0]} for k, v in nearby.KINDS.items()]


@router.get("/nearby")
def search_nearby(
    lat: float = Query(ge=-90, le=90),
    lon: float = Query(ge=-180, le=180),
    kind: str = "food",
    radius: int = Query(default=1500, ge=200, le=5000),
    _: User = Depends(current_user),
):
    if kind not in nearby.KINDS:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Unknown place type")
    try:
        return nearby.search(lat, lon, kind, radius)
    except nearby.NearbyUnavailable as exc:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(exc))
