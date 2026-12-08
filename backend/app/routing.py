"""Getting from one place of the plan to the next: route, travel options, rides,
and good stops on the way. All free: OSRM for roads, OpenStreetMap for places."""

from __future__ import annotations

import logging
import math
import time
from urllib.parse import quote, urlencode

import httpx

from app import geo, nearby
from app.config import settings

log = logging.getLogger("safar.routing")

_OSRM = [
    "https://router.project-osrm.org/route/v1/driving/",
    "https://routing.openstreetmap.de/routed-car/route/v1/driving/",
]
_CACHE: dict[tuple, tuple[float, dict]] = {}
_TTL = 6 * 3600

# Rough Indian fares, shown as "approx."; (base, per km, minimum).
FARES = {
    "auto": (30, 15, 30),
    "cab": (50, 18, 80),
    "bike": (15, 7, 25),
    "bus": (0, 1.8, 10),
}
# OSRM gives free-flow car times; Indian roads are slower.
TRAFFIC = {"cab": 1.45, "auto": 1.5, "bike": 1.3}
WALK_KMH = 4.5
BUS_KMH = 17
BUS_WAIT_MIN = 10


def _osrm(a: tuple[float, float], b: tuple[float, float]) -> dict | None:
    path = f"{a[1]:.6f},{a[0]:.6f};{b[1]:.6f},{b[0]:.6f}"
    for base in _OSRM:
        try:
            resp = httpx.get(
                base + path,
                params={"overview": "simplified", "geometries": "geojson"},
                headers={"User-Agent": settings.nominatim_user_agent},
                timeout=6.0,
            )
            data = resp.json()
            if data.get("code") == "Ok" and data.get("routes"):
                r = data["routes"][0]
                return {
                    "km": r["distance"] / 1000,
                    "car_min": r["duration"] / 60,
                    "line": [(lat, lon) for lon, lat in r["geometry"]["coordinates"]],
                    "source": "osrm",
                }
        except (httpx.HTTPError, ValueError, KeyError) as exc:
            log.info("OSRM %s unavailable: %s", base, exc)
    return None


def road(a: tuple[float, float], b: tuple[float, float]) -> dict:
    """Road distance and car time, with a straight-line estimate if routing is down."""
    key = (round(a[0], 4), round(a[1], 4), round(b[0], 4), round(b[1], 4))
    hit = _CACHE.get(key)
    if hit and time.time() - hit[0] < _TTL:
        return hit[1]
    found = _osrm(a, b)
    if found is None:
        km = geo.haversine_km(a[0], a[1], b[0], b[1]) * 1.3
        found = {"km": km, "car_min": km / 30 * 60, "line": [a, b], "source": "estimate"}
    _CACHE[key] = (time.time(), found)
    return found


def fare(kind: str, km: float) -> int:
    base, per_km, minimum = FARES[kind]
    return int(round(max(minimum, base + per_km * km) / 10) * 10)


def gmaps(a, b, mode: str, to_name: str = "") -> str:
    q = {"api": 1, "origin": f"{a[0]},{a[1]}", "destination": f"{b[0]},{b[1]}", "travelmode": mode}
    return "https://www.google.com/maps/dir/?" + urlencode(q)


def travel_modes(a, b, km: float, car_min: float, to_name: str) -> list[dict]:
    modes = []
    if km <= 2.5:
        modes.append({"key": "walk", "emoji": "🚶", "label": "Walk", "minutes": round(km / WALK_KMH * 60),
                      "cost": 0, "maps_url": gmaps(a, b, "walking")})
    if km >= 0.6:
        modes += [
            {"key": "auto", "emoji": "🛺", "label": "Auto", "minutes": round(car_min * TRAFFIC["auto"]),
             "cost": fare("auto", km), "maps_url": gmaps(a, b, "driving")},
            {"key": "cab", "emoji": "🚕", "label": "Cab", "minutes": round(car_min * TRAFFIC["cab"]),
             "cost": fare("cab", km), "maps_url": gmaps(a, b, "driving")},
            {"key": "bike", "emoji": "🛵", "label": "Bike taxi", "minutes": round(car_min * TRAFFIC["bike"]),
             "cost": fare("bike", km), "maps_url": gmaps(a, b, "two-wheeler")},
        ]
    if km >= 3:
        modes.append({"key": "bus", "emoji": "🚌", "label": "Bus", "minutes": round(km / BUS_KMH * 60 + BUS_WAIT_MIN),
                      "cost": fare("bus", km), "maps_url": gmaps(a, b, "transit")})
    return modes


def ride_links(a, b, to_name: str) -> dict:
    name = quote(to_name[:60])
    return {
        "uber": (
            "https://m.uber.com/ul/?action=setPickup"
            f"&pickup[latitude]={a[0]}&pickup[longitude]={a[1]}"
            f"&dropoff[latitude]={b[0]}&dropoff[longitude]={b[1]}&dropoff[nickname]={name}"
        ),
        "ola": (
            f"https://book.olacabs.com/?pickup_lat={a[0]}&pickup_lng={a[1]}"
            f"&drop_lat={b[0]}&drop_lng={b[1]}&drop_name={name}"
        ),
    }


# ------------------------------------------------------------------ good stops on the way

# group, emoji, Overpass filter
STOP_KINDS = [
    ("worth", "📸", '["tourism"="viewpoint"]'),
    ("worth", "💦", '["natural"="waterfall"]'),
    ("worth", "🏛️", '["historic"~"^(monument|memorial|fort|castle|ruins|archaeological_site)$"]["name"]'),
    ("worth", "⭐", '["tourism"="attraction"]["name"]'),
    ("food", "☕", '["amenity"="cafe"]["name"]'),
    ("food", "🍛", '["amenity"~"^(restaurant|fast_food)$"]["name"]'),
    ("practical", "⛽", '["amenity"="fuel"]'),
    ("practical", "🏧", '["amenity"="atm"]'),
    ("practical", "🚻", '["amenity"="toilets"]'),
    ("practical", "💊", '["amenity"="pharmacy"]'),
]
QUOTA = {"worth": 4, "food": 3, "practical": 3}


def _sample(line: list[tuple[float, float]], every_km: float) -> list[tuple[float, float]]:
    """Points along the route roughly every_km apart, to keep the Overpass query short."""
    if len(line) <= 2:
        return line
    out, acc = [line[0]], 0.0
    for p, q in zip(line, line[1:]):
        acc += geo.haversine_km(p[0], p[1], q[0], q[1])
        if acc >= every_km:
            out.append(q)
            acc = 0.0
    if out[-1] != line[-1]:
        out.append(line[-1])
    return out[:40]


def _position_along(line: list[tuple[float, float]], lat: float, lon: float) -> tuple[float, float]:
    """(km from the start along the route, km off the route), measured to the nearest point
    on each segment (flat-earth maths is fine at these distances)."""
    kx = 111.32 * math.cos(math.radians(lat))  # km per degree of longitude here
    ky = 110.57
    best, along, at = 1e9, 0.0, 0.0
    for p, q in zip(line, line[1:]):
        ax, ay = (p[1] - lon) * kx, (p[0] - lat) * ky
        bx, by = (q[1] - lon) * kx, (q[0] - lat) * ky
        dx, dy = bx - ax, by - ay
        seg = math.hypot(dx, dy)
        t = 0.0 if seg == 0 else max(0.0, min(1.0, -(ax * dx + ay * dy) / (seg * seg)))
        d = math.hypot(ax + t * dx, ay + t * dy)
        if d < best:
            best, along = d, at + t * seg
        at += seg
    if len(line) == 1:
        best = geo.haversine_km(lat, lon, line[0][0], line[0][1])
    return along, best


def pick_stops(
    elements: list[dict], line: list[tuple[float, float]], total_km: float, corridor_km: float, to_name: str = ""
) -> list[dict]:
    """Keep named places near the route, away from both ends, spread out, a few per group."""
    import re

    dest_words = {w for w in re.findall(r"[a-z]{3,}", to_name.lower())} - {"the", "and", "temple", "beach", "road"}
    end = line[-1]
    found: dict[str, dict] = {}
    for el in elements:
        lat = el.get("lat") or (el.get("center") or {}).get("lat")
        lon = el.get("lon") or (el.get("center") or {}).get("lon")
        tags = el.get("tags") or {}
        if lat is None or lon is None:
            continue
        kind = next(((g, e) for g, e, flt in STOP_KINDS if _matches(tags, flt)), None)
        if kind is None:
            continue
        group, emoji = kind
        name = tags.get("name:en") or tags.get("name") or ""
        if not name and group != "practical":
            continue
        along, off = _position_along(line, lat, lon)
        if off > corridor_km or along < 0.25 or along > total_km - 0.25:
            continue
        # The destination itself (or something right at it) is not a stop "on the way".
        if geo.haversine_km(lat, lon, end[0], end[1]) < 0.35:
            continue
        if dest_words and dest_words & set(re.findall(r"[a-z]{3,}", name.lower())):
            continue
        label = name or {"⛽": "Fuel station", "🏧": "ATM", "🚻": "Toilets", "💊": "Pharmacy"}.get(emoji, "Stop")
        key = f"{label.lower()}|{round(along, 1)}"
        found.setdefault(key, {
            "name": label, "group": group, "emoji": emoji, "lat": lat, "lon": lon,
            "km_from_start": round(along, 1), "off_route_m": round(off * 1000),
            "maps_url": f"https://www.google.com/maps/search/?api=1&query={lat},{lon}",
            "named": bool(name),
        })
    picked: list[dict] = []
    for group, quota in QUOTA.items():
        items = sorted((p for p in found.values() if p["group"] == group),
                       key=lambda p: (not p["named"], p["off_route_m"]))
        chosen: list[dict] = []
        # First one of each kind (fuel, ATM, toilets...), then fill up, keeping them spread out.
        for one_per_kind in (True, False):
            for p in items:
                if len(chosen) >= quota:
                    break
                if p in chosen or (one_per_kind and any(c["emoji"] == p["emoji"] for c in chosen)):
                    continue
                if all(abs(p["km_from_start"] - c["km_from_start"]) > 0.4 for c in chosen):
                    chosen.append(p)
        picked += chosen
    for p in picked:
        p.pop("named", None)
    return sorted(picked, key=lambda p: p["km_from_start"])


def _matches(tags: dict, flt: str) -> bool:
    """Tiny evaluator for the Overpass filters above (equality, regex alternatives, presence)."""
    import re

    for key, op, value in re.findall(r'\["([^"]+)"(?:(=|~)"([^"]*)")?\]', flt):
        actual = tags.get(key)
        if actual is None:
            return False
        if op == "=" and actual != value:
            return False
        if op == "~" and not re.search(value, actual):
            return False
    return True


def on_the_way(line: list[tuple[float, float]], total_km: float, to_name: str = "") -> list[dict]:
    if total_km < 0.5:
        return []
    corridor_km = 0.6 if total_km < 8 else 1.2
    pts = _sample(line, max(0.4, total_km / 25))
    coords = ",".join(f"{lat:.5f},{lon:.5f}" for lat, lon in pts)
    radius = int(corridor_km * 1000)
    parts = "".join(
        f"node{flt}(around:{radius},{coords});way{flt}(around:{radius},{coords});" for _, _, flt in STOP_KINDS
    )
    query = f"[out:json][timeout:20];({parts});out center 150;"
    try:
        elements = nearby._query(query, timeout=12.0)
    except nearby.NearbyUnavailable:
        return []
    return pick_stops(elements, line, total_km, corridor_km, to_name)


def route_between(a: tuple[float, float], b: tuple[float, float], to_name: str, with_stops: bool = True) -> dict:
    r = road(a, b)
    km, car_min = r["km"], r["car_min"]
    line = r["line"]
    step = max(1, len(line) // 60)
    return {
        "distance_km": round(km, 1),
        "car_minutes": round(car_min),
        "source": r["source"],
        "line": [[round(lat, 5), round(lon, 5)] for lat, lon in line[::step]] + ([list(line[-1])] if len(line) > 1 else []),
        "modes": travel_modes(a, b, km, car_min, to_name),
        "rides": ride_links(a, b, to_name) if km >= 0.6 else {},
        "on_the_way": on_the_way(line, km, to_name) if with_stops else [],
    }


def straight_km(a, b) -> float:
    return geo.haversine_km(a[0], a[1], b[0], b[1]) if a and b else math.inf
