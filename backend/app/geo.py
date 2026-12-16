"""Photo EXIF, thumbnails, OpenStreetMap Nominatim geocoding and photo clustering."""

from __future__ import annotations

import logging
import math
import threading
import time
from collections import Counter
from datetime import datetime
from pathlib import Path

import httpx
from PIL import Image, ImageOps

from app.config import settings
from app.db import SessionLocal
from app.models import GeoCache

log = logging.getLogger("safar.geo")

# --------------------------------------------------------------------------- EXIF

_EXIF_IFD = 0x8769
_GPS_IFD = 0x8825
_DATETIME_ORIGINAL = 36867
_DATETIME_DIGITIZED = 36868
_DATETIME = 306


def _to_degrees(value) -> float:
    d, m, s = (float(v) for v in value)
    return d + m / 60.0 + s / 3600.0


def _image_source(src: "Path | bytes"):
    """PIL accepts a path or a file object; photos may come from disk or storage."""
    from io import BytesIO

    return BytesIO(src) if isinstance(src, (bytes, bytearray)) else src


def read_exif(path: "Path | bytes") -> dict:
    """Return taken_at (naive local camera time), lat, lon, width, height."""
    out: dict = {"taken_at": None, "lat": None, "lon": None, "width": 0, "height": 0}
    try:
        with Image.open(_image_source(path)) as img:
            img = ImageOps.exif_transpose(img)
            out["width"], out["height"] = img.size
            exif = img.getexif()
    except Exception as exc:  # unreadable image
        log.warning("EXIF read failed for %s: %s", getattr(path, "name", "bytes"), exc)
        return out

    try:
        sub = exif.get_ifd(_EXIF_IFD)
        raw = sub.get(_DATETIME_ORIGINAL) or sub.get(_DATETIME_DIGITIZED) or exif.get(_DATETIME)
        if raw:
            out["taken_at"] = datetime.strptime(str(raw).strip()[:19], "%Y:%m:%d %H:%M:%S")
    except Exception:
        pass

    try:
        gps = exif.get_ifd(_GPS_IFD)
        if gps and 2 in gps and 4 in gps:
            lat = _to_degrees(gps[2])
            lon = _to_degrees(gps[4])
            if str(gps.get(1, "N")).upper().startswith("S"):
                lat = -lat
            if str(gps.get(3, "E")).upper().startswith("W"):
                lon = -lon
            if -90 <= lat <= 90 and -180 <= lon <= 180 and not (lat == 0 and lon == 0):
                out["lat"], out["lon"] = round(lat, 6), round(lon, 6)
    except Exception:
        pass
    return out


def _save_stripped_jpeg(img: Image.Image, quality: int = 86) -> bytes:
    """Re-encode pixel data only so EXIF, GPS, and device metadata are completely stripped."""
    from io import BytesIO

    clean = Image.new("RGB", img.size)
    clean.paste(img)
    buf = BytesIO()
    clean.save(buf, "JPEG", quality=quality, optimize=True)
    return buf.getvalue()


def thumbnail_bytes(src: "Path | bytes", max_side: int = 1024) -> bytes:
    with Image.open(_image_source(src)) as img:
        img = ImageOps.exif_transpose(img).convert("RGB")
        img.thumbnail((max_side, max_side), Image.Resampling.LANCZOS)
        return _save_stripped_jpeg(img, quality=85)


def stripped_display_bytes(src: "Path | bytes", max_side: int = 2048) -> bytes:
    with Image.open(_image_source(src)) as img:
        img = ImageOps.exif_transpose(img).convert("RGB")
        img.thumbnail((max_side, max_side), Image.Resampling.LANCZOS)
        return _save_stripped_jpeg(img, quality=90)


def make_thumbnail(src: Path, dst: Path, max_side: int = 1024) -> tuple[int, int]:
    with Image.open(src) as img:
        img = ImageOps.exif_transpose(img).convert("RGB")
        img.thumbnail((max_side, max_side))
        dst.parent.mkdir(parents=True, exist_ok=True)
        img.save(dst, "JPEG", quality=85, optimize=True)
        return img.size


def jpeg_bytes(path: "Path | bytes", max_side: int = 512) -> bytes:
    from io import BytesIO

    with Image.open(_image_source(path)) as img:
        img = ImageOps.exif_transpose(img).convert("RGB")
        img.thumbnail((max_side, max_side))
        buf = BytesIO()
        img.save(buf, "JPEG", quality=80)
        return buf.getvalue()


# --------------------------------------------------------------------------- distance


def haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    r = 6371.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(math.sqrt(a))


# --------------------------------------------------------------------------- Nominatim

_lock = threading.Lock()
_last_call = 0.0
_NOMINATIM = "https://nominatim.openstreetmap.org"


def _nominatim(path: str, params: dict) -> dict | list | None:
    """One polite Nominatim request: max 1 per second, identifying User-Agent."""
    global _last_call
    if not settings.enable_geocoding:
        return None
    with _lock:
        wait = 1.1 - (time.monotonic() - _last_call)
        if wait > 0:
            time.sleep(wait)
        try:
            resp = httpx.get(
                f"{_NOMINATIM}/{path}",
                params={**params, "format": "jsonv2"},
                headers={"User-Agent": settings.nominatim_user_agent, "Accept-Language": "en"},
                timeout=10.0,
            )
            _last_call = time.monotonic()
            if resp.status_code != 200:
                return None
            return resp.json()
        except httpx.HTTPError as exc:
            _last_call = time.monotonic()
            log.info("Nominatim unavailable: %s", exc)
            return None


def _cache_get(key: str) -> GeoCache | None:
    with SessionLocal() as db:
        return db.get(GeoCache, key)


def _cache_put(key: str, lat: float | None, lon: float | None, label: str) -> None:
    with SessionLocal() as db:
        db.merge(GeoCache(key=key, lat=lat, lon=lon, label=label[:255]))
        db.commit()


def geocode(query: str) -> tuple[float, float] | None:
    query = " ".join(query.split())[:250]
    if not query:
        return None
    key = f"fwd:{query.lower()}"
    cached = _cache_get(key)
    if cached is not None:
        return (cached.lat, cached.lon) if cached.lat is not None else None
    data = _nominatim("search", {"q": query, "limit": 1})
    if data is None:
        return None  # network problem: don't cache, try again later
    if isinstance(data, list) and data:
        lat, lon = float(data[0]["lat"]), float(data[0]["lon"])
        _cache_put(key, lat, lon, data[0].get("display_name", ""))
        return lat, lon
    _cache_put(key, None, None, "")
    return None


def reverse_geocode(lat: float, lon: float) -> str:
    key = f"rev:{lat:.3f},{lon:.3f}"
    cached = _cache_get(key)
    if cached is not None:
        return cached.label
    data = _nominatim("reverse", {"lat": lat, "lon": lon, "zoom": 16, "addressdetails": 1})
    if not isinstance(data, dict):
        return ""
    label = place_label(data)
    _cache_put(key, lat, lon, label)
    return label


def place_label(data: dict) -> str:
    addr = data.get("address", {}) or {}
    spot = data.get("name") or ""
    for field in ("tourism", "attraction", "historic", "leisure", "amenity", "natural"):
        if addr.get(field):
            spot = addr[field]
            break
    area = next(
        (addr[f] for f in ("neighbourhood", "suburb", "village", "hamlet", "quarter") if addr.get(f)),
        "",
    )
    town = next(
        (addr[f] for f in ("city", "town", "municipality", "county", "state_district", "state") if addr.get(f)),
        "",
    )
    parts: list[str] = []
    for part in (spot, area, town):
        if part and part not in parts:
            parts.append(part)
    return ", ".join(parts[:2]) or data.get("display_name", "")[:80]


# --------------------------------------------------------------------------- clustering


def cluster_photos(photos: list, max_gap_hours: float = 2.0, max_km: float = 2.0) -> list[list]:
    """Group photos into chapters: new chapter on a new day, a long time gap or a big move."""
    ordered = sorted(photos, key=lambda p: p.taken_at)
    chapters: list[list] = []
    for photo in ordered:
        if not chapters:
            chapters.append([photo])
            continue
        prev = chapters[-1][-1]
        new_day = photo.taken_at.date() != prev.taken_at.date()
        gap_h = (photo.taken_at - prev.taken_at).total_seconds() / 3600.0
        moved = False
        if None not in (photo.lat, photo.lon, prev.lat, prev.lon):
            moved = haversine_km(prev.lat, prev.lon, photo.lat, photo.lon) > max_km
        if new_day or gap_h > max_gap_hours or moved:
            chapters.append([photo])
        else:
            chapters[-1].append(photo)
    return merge_tiny_chapters(chapters)


def merge_tiny_chapters(chapters: list[list], min_size: int = 2) -> list[list]:
    """Fold single-photo chapters into a same-day neighbour so the album isn't choppy."""
    merged: list[list] = []
    for chapter in chapters:
        if (
            merged
            and len(chapter) < min_size
            and chapter[0].taken_at.date() == merged[-1][-1].taken_at.date()
        ):
            merged[-1].extend(chapter)
        else:
            merged.append(chapter)
    if len(merged) > 1 and len(merged[0]) < min_size and merged[0][0].taken_at.date() == merged[1][0].taken_at.date():
        merged[1] = merged[0] + merged[1]
        merged.pop(0)
    return merged


def dominant_place(photos: list) -> str:
    names = [p.place_name for p in photos if p.place_name]
    return Counter(names).most_common(1)[0][0] if names else ""
