"""Daily forecast from Open-Meteo (free, no key). Cached for an hour."""

from __future__ import annotations

import logging
import time
from datetime import date

import httpx

log = logging.getLogger("safar.weather")

_CACHE: dict[tuple, tuple[float, list[dict]]] = {}
_TTL = 3600
FORECAST_DAYS = 16

# WMO weather codes -> (label, icon key, is_wet)
_CODES = {
    0: ("Clear", "sunny", False),
    1: ("Mostly clear", "sunny", False),
    2: ("Partly cloudy", "partly", False),
    3: ("Cloudy", "cloudy", False),
    45: ("Fog", "fog", False),
    48: ("Fog", "fog", False),
    51: ("Light drizzle", "rain", True),
    53: ("Drizzle", "rain", True),
    55: ("Heavy drizzle", "rain", True),
    61: ("Light rain", "rain", True),
    63: ("Rain", "rain", True),
    65: ("Heavy rain", "rain", True),
    71: ("Light snow", "snow", True),
    73: ("Snow", "snow", True),
    75: ("Heavy snow", "snow", True),
    80: ("Showers", "rain", True),
    81: ("Showers", "rain", True),
    82: ("Violent showers", "storm", True),
    95: ("Thunderstorm", "storm", True),
    96: ("Thunderstorm", "storm", True),
    99: ("Thunderstorm", "storm", True),
}


def describe(code: int) -> tuple[str, str, bool]:
    return _CODES.get(int(code), ("Mixed", "partly", False))


def _fetch(lat: float, lon: float) -> list[dict]:
    key = (round(lat, 2), round(lon, 2))
    hit = _CACHE.get(key)
    if hit and time.time() - hit[0] < _TTL:
        return hit[1]
    resp = httpx.get(
        "https://api.open-meteo.com/v1/forecast",
        params={
            "latitude": lat,
            "longitude": lon,
            "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max",
            "timezone": "auto",
            "forecast_days": FORECAST_DAYS,
        },
        timeout=10.0,
    )
    resp.raise_for_status()
    daily = resp.json()["daily"]
    days = []
    for i, day in enumerate(daily["time"]):
        label, icon, wet = describe(daily["weather_code"][i] or 0)
        days.append(
            {
                "date": day,
                "label": label,
                "icon": icon,
                "wet": wet,
                "tmax": round(daily["temperature_2m_max"][i] or 0),
                "tmin": round(daily["temperature_2m_min"][i] or 0),
                "rain_prob": daily["precipitation_probability_max"][i] or 0,
            }
        )
    _CACHE[key] = (time.time(), days)
    return days


def forecast_for(lat: float | None, lon: float | None, dates: list[date]) -> list[dict]:
    """One entry per requested date; 'available' is False when too far ahead or offline."""
    if lat is None or lon is None:
        return [{"date": d.isoformat(), "available": False, "reason": "Location unknown"} for d in dates]
    try:
        by_date = {d["date"]: d for d in _fetch(lat, lon)}
    except (httpx.HTTPError, KeyError, ValueError) as exc:
        log.info("Weather unavailable: %s", exc)
        by_date = {}
    out = []
    for d in dates:
        hit = by_date.get(d.isoformat())
        if hit:
            out.append({**hit, "available": True})
        else:
            far = (d - date.today()).days >= FORECAST_DAYS
            out.append(
                {
                    "date": d.isoformat(),
                    "available": False,
                    "reason": "Forecast opens 16 days before" if far else "No forecast right now",
                }
            )
    return out
