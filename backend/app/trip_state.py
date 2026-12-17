"""Whether a trip is planned, live or over, as the traveller sees it."""

from __future__ import annotations

from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

from app.config import settings

# A live trip nobody ended closes itself this long after its last day.
AUTO_END_AFTER = timedelta(days=1)


def local_today() -> date:
    return datetime.now(ZoneInfo(settings.trip_tz)).date()


def effective_status(trip, today: date | None = None) -> str:
    status = trip.status or "planned"
    if status == "live" and trip.end_date and (today or local_today()) > trip.end_date + AUTO_END_AFTER:
        return "ended"
    return status


def is_over(trip, today: date | None = None) -> bool:
    """Ended by the host, auto-ended, or its dates are in the past."""
    today = today or local_today()
    if effective_status(trip, today) == "ended":
        return True
    last = trip.end_date or trip.start_date
    return trip.status != "live" and last is not None and last < today


def can_resume(trip, today: date | None = None) -> bool:
    """An ended trip can be reopened while its dates are not over (ended by mistake)."""
    today = today or local_today()
    return (trip.status or "") == "ended" and (trip.end_date is None or today <= trip.end_date + AUTO_END_AFTER)


def require_active(trip):
    from fastapi import HTTPException
    if is_over(trip):
        raise HTTPException(409, "This trip has ended")


def plan_version(plan):
    import hashlib
    import json
    days = [(d["day"], [{k: v for k, v in i.items() if not k.startswith("image")}
                         for i in d["items"]]) for d in plan.get("days", [])]
    return hashlib.sha256(json.dumps(days, sort_keys=True).encode()).hexdigest()
