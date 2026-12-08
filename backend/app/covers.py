"""Cover photo for a trip before anyone has uploaded photos.

Unsplash is used when UNSPLASH_ACCESS_KEY is set; otherwise (or if it finds
nothing) the lead photo of the matching Wikipedia article, which needs no key.
Each result carries a credit line, as both sources ask for attribution.
"""

from __future__ import annotations

import logging
import re

import httpx

from app.config import settings

log = logging.getLogger("safar.covers")

_WIKI = "https://en.wikipedia.org/w/api.php"
_COMMONS = "https://commons.wikimedia.org/w/api.php"
# Lead images that are not scenery.
_SKIP = re.compile(r"(map|flag|logo|locator|emblem|seal|coat_of_arms|airport|\.svg|\.gif|signature|portrait)", re.I)


def _headers() -> dict:
    return {"User-Agent": settings.nominatim_user_agent}


def search_terms(destination: str, region: str = "", plan: dict | None = None) -> list[str]:
    """Most specific first: 'Munnar Kerala', 'Munnar', 'Tourism in Kerala'."""
    dest = (destination or "").split(",")[0].strip()
    state = ""
    for part in [p.strip() for p in (region or "").split(",")] + [p.strip() for p in (destination or "").split(",")[1:]]:
        if part and part.lower() not in {"india", dest.lower()}:
            state = part
            break
    if not state and plan:
        state = str(plan.get("region", "")).split(",")[0].strip()
    terms = []
    if dest and state and state.lower() != dest.lower():
        terms.append(f"{dest} {state}")
    if dest:
        terms.append(dest)
    if state:
        terms.append(f"Tourism in {state}")
    return list(dict.fromkeys(terms))


def _clean(html: str) -> str:
    return re.sub(r"\s+", " ", re.sub(r"<[^>]+>", "", html or "")).strip()


def _commons_credit(file_url: str) -> str:
    name = file_url.split("/")[-1].split("?")[0]
    if name[:4].isdigit() and "px-" in name:  # thumbnail url: 1280px-Name.jpg
        name = name.split("px-", 1)[1]
    try:
        data = httpx.get(
            _COMMONS,
            params={"action": "query", "titles": f"File:{httpx.URL('x/' + name).path[2:]}", "prop": "imageinfo",
                    "iiprop": "extmetadata", "format": "json"},
            headers=_headers(),
            timeout=10.0,
        ).json()
        page = next(iter(data["query"]["pages"].values()))
        meta = page["imageinfo"][0]["extmetadata"]
        artist = _clean(meta.get("Artist", {}).get("value", ""))[:80]
        lic = _clean(meta.get("LicenseShortName", {}).get("value", ""))
        return " · ".join(x for x in (artist, lic, "Wikimedia Commons") if x)
    except Exception:  # credit is best effort
        return "Wikimedia Commons"


def _wikipedia(terms: list[str]) -> dict | None:
    wanted = {w for t in terms[:2] for w in re.findall(r"[a-z]{3,}", t.lower())} - {"tourism"}
    for term in terms:
        try:
            data = httpx.get(
                _WIKI,
                params={"action": "query", "generator": "search", "gsrsearch": term, "gsrlimit": 5,
                        "prop": "pageimages", "piprop": "thumbnail|original", "pithumbsize": 1280, "format": "json"},
                headers=_headers(),
                timeout=10.0,
            ).json()
        except (httpx.HTTPError, ValueError) as exc:
            log.info("Wikipedia unavailable: %s", exc)
            return None
        pages = sorted(data.get("query", {}).get("pages", {}).values(), key=lambda p: p.get("index", 99))
        best, best_score = None, -1.0
        for page in pages:
            orig, thumb = page.get("original") or {}, page.get("thumbnail") or {}
            src = thumb.get("source") or orig.get("source")
            if not src or _SKIP.search(src):
                continue
            w, h = orig.get("width") or thumb.get("width") or 0, orig.get("height") or thumb.get("height") or 1
            title_words = set(re.findall(r"[a-z]{3,}", page["title"].lower()))
            score = (3 if title_words & wanted else 0) + (2 if w >= h else 0) + (1 if w >= 1200 else 0) - page.get("index", 9) * 0.3
            if score > best_score:
                best, best_score = (src, page["title"]), score
        if best and best_score >= 2:
            src, title = best
            return {"url": src, "credit": _commons_credit(src), "source": "wikipedia", "title": title}
    return None


def _unsplash(terms: list[str]) -> dict | None:
    key = settings.unsplash_access_key
    if not key:
        return None
    for term in terms:
        try:
            resp = httpx.get(
                "https://api.unsplash.com/search/photos",
                params={"query": term, "orientation": "landscape", "per_page": 5, "content_filter": "high"},
                headers={"Authorization": f"Client-ID {key}", "Accept-Version": "v1"},
                timeout=10.0,
            )
            resp.raise_for_status()
            results = resp.json().get("results", [])
        except (httpx.HTTPError, ValueError) as exc:
            log.info("Unsplash unavailable: %s", exc)
            return None
        if results:
            photo = results[0]
            try:  # Unsplash guidelines: register a "download" when a photo is used
                httpx.get(photo["links"]["download_location"], headers={"Authorization": f"Client-ID {key}"}, timeout=5.0)
            except httpx.HTTPError:
                pass
            return {
                "url": photo["urls"]["regular"],
                "credit": f"{photo['user']['name']} · Unsplash",
                "source": "unsplash",
                "title": photo.get("alt_description") or term,
            }
    return None


def find_cover(destination: str, region: str = "", plan: dict | None = None) -> dict | None:
    if not settings.enable_covers:
        return None
    terms = search_terms(destination, region, plan)
    if not terms:
        return None
    return _unsplash(terms) or _wikipedia(terms)
