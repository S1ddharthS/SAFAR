"""Photos for the places and days of a trip plan.

Places use Wikipedia and nearby Wikimedia Commons photographs: for named sights it returns the real
place, and every match is checked by name and, when both sides have
coordinates, by distance. Day pictures show the night's town and use Unsplash
first, falling back to Wikipedia. Lookups are cached in the place_images table.
"""

from __future__ import annotations

import logging
import re
import time
from typing import Callable

from app import covers, geo
from app.covers import LookupUnavailable, MIN_GAP_S, _SKIP, _WIKI, _polite_get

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
# Transfers describe a journey, not a single venue.
SKIP_TYPES = {"transport"}


def due(target: dict) -> bool:
    # Older plans marked even failed searches as checked forever.
    return not target.get("image") and (target.get("image_retry_at") or 0) <= time.time()


def pending(plan: dict | None) -> bool:
    return any(due(d) or any(i.get("type") not in SKIP_TYPES and due(i) for i in d.get("items", []))
               for d in (plan or {}).get("days", []))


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


def _search(term: str) -> dict:
    return _polite_get(_WIKI, {
        "action": "query", "format": "json", "generator": "search", "gsrsearch": term, "gsrlimit": 5,
        "prop": "pageimages|coordinates", "piprop": "thumbnail|original", "pithumbsize": 800, "colimit": 5,
    })


def _credit(file_url: str) -> str:
    """Author credit from Commons, through the same polite queue."""
    return covers._commons_credit(file_url)


def nearby_photo(name: str, area: str, lat: float | None, lon: float | None) -> dict | None:
    """Only accept nearby Commons photos whose filenames identify the venue."""
    wanted = distinctive(name) - _words(area) - {"nearby", "stop", "stay", "exploring", "hotel"}
    if not wanted or not lat or not lon:
        return None
    data = _polite_get(covers._COMMONS, {
        "action": "query", "format": "json", "generator": "geosearch",
        "ggscoord": f"{lat}|{lon}", "ggsradius": 650, "ggslimit": 24, "ggsnamespace": 6,
        "prop": "imageinfo", "iiprop": "url|mime", "iiurlwidth": 800,
    })
    for page in data.get("query", {}).get("pages", {}).values():
        title = page.get("title", "").removeprefix("File:")
        info = (page.get("imageinfo") or [{}])[0]
        url = info.get("thumburl")
        if not url or _SKIP.search(url) or info.get("mime") not in {"image/jpeg", "image/png", "image/webp"}:
            continue
        if wanted <= _words(title):
            return {"url": url, "title": title, "credit": _credit(url), "source": "commons"}
    return None


def wiki_place(name: str, area: str, lat: float | None, lon: float | None) -> dict | None:
    """Wikipedia photo of a specific place, with Commons credit."""
    if not distinctive(name):
        return None
    terms = [f"{name} {area}".strip(), name] if area and area.lower() not in name.lower() else [name]
    for term in terms:
        data = _search(term)
        found = pick_page(list(data.get("query", {}).get("pages", {}).values()), name, lat, lon)
        if found:
            return {**found, "credit": _credit(found["url"]), "source": "wikipedia"}
    return nearby_photo(name, area, lat, lon)


def day_picture(town: str, region: str) -> dict | None:
    """Scenic photo of the town where the day ends: Unsplash, then Wikipedia."""
    terms = [f"{town} {region}".strip(), town] if region else [town]
    return covers._unsplash(terms) or covers._wikipedia(terms)


def place_key(item: dict) -> str:
    return f"place:{item.get('name', '')}|{item.get('area', '')}".lower()[:300]


def day_key(town: str, region: str) -> str:
    return f"day:{town}|{region}".lower()[:300]


def _record(target: dict, hit: dict | None, transient: bool = False) -> None:
    target["image_checked"] = True
    target["image_retry_at"] = 0 if hit else int(time.time()) + (600 if transient else 86400)
    if hit:
        target.update(image=hit["url"], image_credit=hit.get("credit", ""), image_title=hit.get("title", ""))


def enrich_plan(plan: dict, place: Lookup, day: Lookup, save_day=None) -> bool:
    """Fill missing pictures, publishing each completed day without waiting for later days."""
    region = str(plan.get("region") or "")
    changed = False
    used_towns: set[str] = set()
    for d in plan.get("days", []):
        dirty = False
        for item in d.get("items", []):
            if not due(item) or item.get("type") in SKIP_TYPES:
                continue
            try:
                _record(item, place(place_key(item), item))
            except LookupUnavailable:
                _record(item, None, transient=True)
            dirty = True
        town = str(d.get("base") or "").strip()
        if due(d) or (dirty and not d.get("image")):
            hit = None
            transient = False
            try:
                if town and town.lower() not in used_towns:
                    hit = day(day_key(town, region), {"town": town, "region": region})
            except LookupUnavailable:
                transient = True
            hit = hit or next(({"url": i["image"], "credit": i.get("image_credit", "")}
                               for i in d.get("items", []) if i.get("image")), None)
            _record(d, hit, transient)
            dirty = True
        used_towns.add(town.lower())
        if dirty and save_day:
            save_day(d)
        changed |= dirty
    return changed
