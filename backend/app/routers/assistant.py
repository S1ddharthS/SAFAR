"""Trip assistant chat, weather forecast and rainy-day backup plans."""

from datetime import date, timedelta

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app import ai, weather, live
from app.routers.expenses import get_balances
from app.auth import current_user, require_member
from app.db import get_db
from app.models import Trip, User
from app.schemas import AssistantIn

router = APIRouter(tags=["assistant"])


def trip_dates(trip: Trip) -> list[date]:
    """Dates of each plan day (from trip dates, else the plan's own dates)."""
    days = (trip.plan_json or {}).get("days", [])
    if trip.start_date:
        count = len(days) or ((trip.end_date - trip.start_date).days + 1 if trip.end_date else 1)
        return [trip.start_date + timedelta(days=i) for i in range(count)]
    out = []
    for d in days:
        try:
            out.append(date.fromisoformat(d.get("date") or ""))
        except ValueError:
            pass
    return out


def _day_centre(trip: Trip, day: dict | None) -> tuple[float | None, float | None]:
    for item in (day or {}).get("items", []):
        if item.get("lat") and item.get("lon"):
            return item["lat"], item["lon"]
    return trip.lat, trip.lon


def trip_weather(trip: Trip) -> list[dict]:
    days = (trip.plan_json or {}).get("days", [])
    out = []
    for i, d in enumerate(trip_dates(trip)):
        lat, lon = _day_centre(trip, days[i] if i < len(days) else None)
        out.append({"day": i + 1, **weather.forecast_for(lat, lon, [d])[0]})
    return out


def _weather_line(w: dict) -> str:
    if not w.get("available"):
        return "unknown"
    return f"{w['label']}, {w['tmin']}–{w['tmax']}°C, {w['rain_prob']}% chance of rain"


@router.get("/trips/{trip_id}/weather")
def get_weather(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    return trip_weather(trip)


@router.post("/trips/{trip_id}/days/{day_number}/backup")
def rain_backup(trip_id: str, day_number: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    days = (trip.plan_json or {}).get("days", [])
    day = next((d for d in days if d.get("day") == day_number), None)
    if day is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Day not found in the plan")
    forecast = next((w for w in trip_weather(trip) if w["day"] == day_number), {"available": False})
    line = _weather_line(forecast) if forecast.get("available") else "rain expected (forecast not available yet)"
    try:
        backup, provider = ai.day_backup(trip.destination, day, line, (trip.plan_json or {}).get("currency", "INR"))
    except ai.AIUnavailable as exc:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(exc))
    return {"day": day_number, "weather": forecast, "backup": backup, "provider": provider}


@router.post("/trips/{trip_id}/assistant")
def ask_assistant(trip_id: str, body: AssistantIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    interests = sorted({i for m in trip.members for i in (m.user.interests or [])})
    try:
        forecast = "; ".join(
            f"day {w['day']}: {_weather_line(w)}" for w in trip_weather(trip) if w.get("available")
        )
    except Exception:  # weather is optional context
        forecast = ""
    progress = live.live_payload(db, trip, user.id)
    balances = get_balances(trip_id, user, db)
    current = next((s["name"] for s in progress["stops"] if s["my_status"] == "reached"), "unconfirmed")
    pending = [s["name"] for s in progress["stops"] if s["my_status"] in ("", "on_way")]
    context = (
        f"Day {progress['day']['day']}. Last reported stop: {current}. Remaining stops: {pending}. "
        f"Group spend {balances['total']}, budget {trip.budget or balances['planned_budget']}, "
        f"personal share {balances['my_share']}. Use these facts. Do not claim to know live traffic, "
        "opening times, or bookings unless supplied. Suggest changes for approval only. "
        f"Trip '{trip.title}' to {trip.destination}. Dates: {trip.start_date or 'not fixed'} to {trip.end_date or ''}. "
        f"{len(trip.members)} traveller(s). Group interests: {', '.join(interests) or 'unknown'}. "
        f"The person asking is {user.name}. Weather: {forecast or 'not available'}."
    )
    try:
        reply, provider = ai.chat_about_trip(context, trip.plan_json, [m.model_dump() for m in body.messages])
    except ai.AIUnavailable as exc:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(exc))
    return {**reply, "provider": provider}
