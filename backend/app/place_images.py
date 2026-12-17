"""Photos for the places and days of a trip plan.

Places inside a day use Wikipedia only: for named sights it returns the real
place, and every match is checked by name and, when both sides have
coordinates, by distance. Day pictures show the night's town and use Unsplash
first, falling back to Wikipedia. Lookups are cached in the place_images table.
"""

from __future__ import annotations

import logging
import re
import threading
import time
from typing import Callable

import httpx

from app import covers, geo
from app.covers import _COMMONS, _SKIP, _WIKI, _clean, _headers

log = logging.getLogger("safar.place_images")

# Words that say what a place is, not which one it is.
_GENERIC = {
    "the", "and", "of", "at", "in", "to", "for", "with", "near", "visit", "walk", "tour", "trip", "explore",
    "beach", "temple", "fort", "palace", "lake", "falls", "waterfall", "market", "museum", "church", "mosque",
    "park", "garden", "hill", "hills", "view", "point", "viewpoint", "sunset", "sunrise", "cafe", "restaurant",
    "hotel", "resort", "homestay", "hostel", "street", "road", "old", "new", "city", "town", "village", "area",
    "dinner", "lunch", "breakfast", "local", "famous", "boat", "ride", "cruise", "shopping", "evening", "morning",
    "day", "night", "check", "food", "trek", "camp", "national", "sanctuary", "wildlife", "island", "dam", "river",
    "sri", "shri", "lord", "great", "big", "little", "house", "centre", "center", "art", "arts",
}
MAX_KM = 25.0
# Restaurants, hotels and transfers almost never have a Wikipedia photo: keep their icon.
SKIP_TYPES = {"transport", "food", "stay"}
MIN_GAP_S = 1.0  # Wikimedia asks API clients to send requests one at a time, without bursts

Lookup = Callable[[str, dict], dict | None]


def _words(text: str) -> set[str]:
    return {w for w in re.findall(r"[a-z]{3,}", text.lower())}


def distinctive(name: str) -> set[str]:
    return _words(name) - _GENERIC


def pick_page(pages: list[dict], name: str, lat: float | None, lon: float | None) -> dict | None:
    """Choose the Wikipedia page that really is this place, or None.

    A page must share a distinctive word with the place name (so "Mattancherry Palace"
    never matches some other palace). If both have coordinates they must be within
    MAX_KM; without coordinates, most of the distinctive words must be in the title.
    """
    wanted = distinctive(name)
    if not wanted:
        return None
    for page in sorted(pages, key=lambda p: p.get("index", 99)):
        src = (page.get("thumbnail") or {}).get("source") or (page.get("original") or {}).get("source")
        if not src or _SKIP.search(src):
            continue
        title_words = _words(page.get("title", ""))
        hits = wanted & title_words
        if not hits:
            continue
        coords = (page.get("coordinates") or [{}])[0]
        has_page_pos = coords.get("lat") is not None
        has_item_pos = lat not in (None, 0) and lon not in (None, 0)
        if has_item_pos:
            # Real places on Wikipedia carry coordinates; people, films and books don't.
            if not has_page_pos or geo.haversine_km(lat, lon, coords["lat"], coords["lon"]) > MAX_KM:
                continue
        elif len(hits) / len(wanted) < 0.6:
            continue
        return {"url": src, "title": page["title"]}
    return None


class LookupUnavailable(Exception):
    """The photo source could not be reached; try again later rather than caching a miss."""


_lock = threading.Lock()
_last_call = 0.0


def _polite_get(url: str, params: dict) -> dict:
    """One Wikimedia request at a time, MIN_GAP_S apart, honouring Retry-After."""
    global _last_call
    with _lock:
        for attempt in range(3):
            wait = MIN_GAP_S - (time.monotonic() - _last_call)
            if wait > 0:
                time.sleep(wait)
            try:
                resp = httpx.get(url, params=params, headers=_headers(), timeout=10.0)
            except httpx.HTTPError as exc:
                _last_call = time.monotonic()
                if attempt == 2:
                    raise LookupUnavailable(str(exc)) from exc
                continue
            _last_call = time.monotonic()
            if resp.status_code == 429 or resp.status_code >= 500:
                if attempt == 2:
                    raise LookupUnavailable(f"HTTP {resp.status_code}")
                time.sleep(min(float(resp.headers.get("retry-after") or 5), 30))
                continue
            try:
                return resp.json()
            except ValueError as exc:
                raise LookupUnavailable("bad response") from exc
    return {}


def _search(term: str) -> dict:
    return _polite_get(_WIKI, {
        "action": "query", "format": "json", "generator": "search", "gsrsearch": term, "gsrlimit": 5,
        "prop": "pageimages|coordinates", "piprop": "thumbnail|original", "pithumbsize": 800, "colimit": 5,
    })


def _credit(file_url: str) -> str:
    """Author credit from Commons, through the same polite queue."""
    name = file_url.split("/")[-1].split("?")[0]
    if re.match(r"^\d+px-", name):  # thumbnail url: 800px-Name.jpg
        name = name.split("px-", 1)[1]
    try:
        data = _polite_get(_COMMONS, {
            "action": "query", "format": "json", "titles": f"File:{httpx.URL('x/' + name).path[2:]}",
            "prop": "imageinfo", "iiprop": "extmetadata", "iiextmetadatafilter": "Artist|LicenseShortName",
        })
    except LookupUnavailable:
        return "Wikimedia Commons"
    for page in data.get("query", {}).get("pages", {}).values():
        meta = ((page.get("imageinfo") or [{}])[0]).get("extmetadata", {})
        artist = _clean(meta.get("Artist", {}).get("value", ""))[:80]
        licence = _clean(meta.get("LicenseShortName", {}).get("value", ""))
        return " · ".join(x for x in (artist, licence, "Wikimedia Commons") if x)
    return "Wikimedia Commons"


def wiki_place(name: str, area: str, lat: float | None, lon: float | None) -> dict | None:
    """Wikipedia photo of a specific place, with Commons credit."""
    terms = [f"{name} {area}".strip(), name] if area and area.lower() not in name.lower() else [name]
    for term in terms:
        data = _search(term)
        found = pick_page(list(data.get("query", {}).get("pages", {}).values()), name, lat, lon)
        if found:
            return {**found, "credit": _credit(found["url"]), "source": "wikipedia"}
    return None


def day_picture(town: str, region: str) -> dict | None:
    """Scenic photo of the town where the day ends: Unsplash, then Wikipedia."""
    terms = [f"{town} {region}".strip(), town] if region else [town]
    return covers._unsplash(terms) or covers._wikipedia(terms)


def place_key(item: dict) -> str:
    return f"place:{item.get('name', '')}|{item.get('area', '')}".lower()[:300]


def day_key(town: str, region: str) -> str:
    return f"day:{town}|{region}".lower()[:300]


def enrich_plan(plan: dict, place: Lookup, day: Lookup) -> bool:
    """Fill image / image_credit on days and items that were not looked up yet.

    `place` and `day` do the (cached) lookups, so this stays testable offline.
    Returns True if anything changed.
    """
    region = str(plan.get("region") or "")
    changed = False
    used_towns: set[str] = set()
    for d in plan.get("days", []):
        for item in d.get("items", []):
            if "image_checked" in item:
                continue
            if item.get("type") not in SKIP_TYPES:
                try:
                    hit = place(place_key(item), item)
                except LookupUnavailable:
                    continue  # leave unchecked so the next run tries again
                if hit:
                    item["image"], item["image_credit"] = hit["url"], hit.get("credit", "")
                    item["image_title"] = hit.get("title", "")
            item["image_checked"] = True
            changed = True
        town = str(d.get("base") or "").strip()
        if "image_checked" not in d:
            hit = None
            try:
                if town and town.lower() not in used_towns:
                    hit = day(day_key(town, region), {"town": town, "region": region})
            except LookupUnavailable:
                hit = None
            if not hit:  # same town as an earlier day, or nothing found: use the day's best place photo
                hit = next(({"url": i["image"], "credit": i.get("image_credit", "")}
                            for i in d.get("items", []) if i.get("image")), None)
            if hit:
                d["image"], d["image_credit"] = hit["url"], hit.get("credit", "")
            d["image_checked"] = True
            changed = True
        used_towns.add(town.lower())
    return changed
