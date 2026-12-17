"""Useful places around a point from OpenStreetMap (Overpass API, free). Cached 10 min."""

from __future__ import annotations

import logging
import time

import httpx

from app.config import settings
from app import geo
from app.geo import haversine_km

log = logging.getLogger("safar.nearby")

# Nominatim fallback search words per kind (amenity "special phrases").
_NOMINATIM_WORDS = {
    "food": ["restaurant"],
    "cafe": ["cafe"],
    "atm": ["atm", "bank"],
    "hospital": ["hospital", "clinic"],
    "pharmacy": ["pharmacy"],
    "police": ["police"],
    "fuel": ["fuel"],
    "parking": ["parking"], "charging": ["charging station"], "stay": ["hotel"],
    "shopping": ["marketplace"], "sights": ["attraction"],
    "toilets": ["toilets"],
}

KINDS: dict[str, tuple[str, str]] = {
    # kind: (label, overpass filter)
    "food": ("Food", '["amenity"~"^(restaurant|fast_food|food_court)$"]'),
    "cafe": ("Cafés", '["amenity"="cafe"]'),
    "atm": ("ATMs", '["amenity"~"^(atm|bank)$"]'),
    "hospital": ("Hospitals", '["amenity"~"^(hospital|clinic|doctors)$"]'),
    "pharmacy": ("Pharmacies", '["amenity"="pharmacy"]'),
    "police": ("Police", '["amenity"="police"]'),
    "fuel": ("Fuel", '["amenity"="fuel"]'),
    "parking": ("Parking", '["amenity"="parking"]'),
    "charging": ("EV charging", '["amenity"="charging_station"]'),
    "shopping": ("Markets", '["amenity"="marketplace"]'),
    "stay": ("Stays", '["tourism"~"^(hotel|hostel|guest_house)$"]'),
    "sights": ("Local sights", '["tourism"~"^(attraction|viewpoint|museum|artwork)$"]'),
    "toilets": ("Toilets", '["amenity"="toilets"]'),
}

_CACHE: dict[tuple, tuple[float, list[dict]]] = {}
_TTL = 600
_overpass_down_until = 0.0
_MIRRORS = [
    "https://overpass.openstreetmap.fr/api/interpreter",
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
]
_mirror_down_until: dict[str, float] = {}


class NearbyUnavailable(RuntimeError):
    pass


def _query(query: str, timeout: float = 6.0) -> list[dict]:
    """Public Overpass servers are often busy; try each mirror until one answers with JSON.
    A mirror that fails is skipped for 15 minutes."""
    global _overpass_down_until
    now = time.time()
    if now < _overpass_down_until:
        raise NearbyUnavailable("Overpass recently failed")
    for url in _MIRRORS:
        if now < _mirror_down_until.get(url, 0):
            continue
        try:
            resp = httpx.post(url, data={"data": query}, headers={"User-Agent": settings.nominatim_user_agent}, timeout=timeout)
            if resp.status_code == 200 and resp.headers.get("content-type", "").startswith("application/json"):
                return resp.json().get("elements", [])
            log.info("Overpass %s answered %s", url, resp.status_code)
        except (httpx.HTTPError, ValueError) as exc:
            log.info("Overpass %s unavailable: %s", url, exc)
        _mirror_down_until[url] = time.time() + 900
    _overpass_down_until = time.time() + 120
    raise NearbyUnavailable("Nearby search is busy right now. Try again in a minute.")


def _nominatim_elements(lat: float, lon: float, kind: str, radius_m: int) -> list[dict]:
    """Same shape as Overpass elements, from Nominatim's bounded amenity search."""
    d = radius_m / 111_000
    out: list[dict] = []
    for word in _NOMINATIM_WORDS[kind]:
        rows = geo._nominatim(
            "search",
            {"q": word, "viewbox": f"{lon - d},{lat + d},{lon + d},{lat - d}", "bounded": 1, "limit": 25, "extratags": 1},
        )
        if rows is None:
            raise NearbyUnavailable("Nearby search is busy right now. Try again in a minute.")
        for r in rows:
            tags = dict(r.get("extratags") or {})
            if r.get("name"):
                tags["name"] = r["name"]
            out.append({"type": r.get("osm_type", "node"), "id": r.get("osm_id"), "lat": float(r["lat"]),
                        "lon": float(r["lon"]), "tags": tags})
    return out


def search(lat: float, lon: float, kind: str, radius_m: int = 1500) -> list[dict]:
    if kind not in KINDS:
        raise ValueError(f"Unknown kind {kind}")
    key = (round(lat, 3), round(lon, 3), kind, radius_m)
    hit = _CACHE.get(key)
    if hit and time.time() - hit[0] < _TTL:
        return hit[1]
    flt = KINDS[kind][1]
    query = (
        f"[out:json][timeout:15];(node{flt}(around:{radius_m},{lat},{lon});"
        f"way{flt}(around:{radius_m},{lat},{lon}););out center 40;"
    )
    try:
        elements = _query(query)
    except NearbyUnavailable:
        elements = _nominatim_elements(lat, lon, kind, radius_m)
    places = []
    for el in elements:
        plat = el.get("lat") or (el.get("center") or {}).get("lat")
        plon = el.get("lon") or (el.get("center") or {}).get("lon")
        if plat is None or plon is None:
            continue
        tags = el.get("tags", {})
        name = tags.get("name:en") or tags.get("name") or KINDS[kind][0].rstrip("s")
        addr = ", ".join(v for v in (tags.get("addr:street"), tags.get("addr:suburb") or tags.get("addr:city")) if v)
        places.append(
            {
                "id": f"{el.get('type')}/{el.get('id')}",
                "name": name,
                "kind": kind,
                "lat": plat,
                "lon": plon,
                "distance_m": round(haversine_km(lat, lon, plat, plon) * 1000),
                "address": addr,
                "phone": tags.get("phone") or tags.get("contact:phone") or "",
                "opening_hours": tags.get("opening_hours", ""),
                "maps_url": f"https://www.google.com/maps/search/?api=1&query={plat},{plon}",
            }
        )
    places.sort(key=lambda p: p["distance_m"])
    _CACHE[key] = (time.time(), places[:30])
    return places[:30]
