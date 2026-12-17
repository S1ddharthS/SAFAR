"""Background jobs: plan geo-verification, per-photo analysis, album generation."""

from __future__ import annotations

import copy
import logging
import threading

from sqlalchemy.exc import IntegrityError
from datetime import timedelta
from collections import Counter

from app import ai, geo, place_images, vision
from app.config import settings
from app.db import SessionLocal
from app.models import Album, PlaceImage, Photo, Trip, TripMember, utcnow
from app.storage import StorageError, storage

log = logging.getLogger("safar.pipelines")

MAX_PHOTOS_PER_CHAPTER = 10
MAX_CHAPTERS_WITH_AI = 12


# --------------------------------------------------------------------------- plan pins


def verify_plan_locations(trip_id: str) -> None:
    """Replace the AI's approximate coordinates with OpenStreetMap ones when they agree."""
    with SessionLocal() as db:
        trip = db.get(Trip, trip_id)
        if trip is None or not trip.plan_json:
            return
        plan = copy.deepcopy(trip.plan_json)
        destination = trip.destination

    if trip.lat is None:
        center = geo.geocode(destination)
        if center:
            with SessionLocal() as db:
                t = db.get(Trip, trip_id)
                if t is not None:
                    t.lat, t.lon = center
                    db.commit()

    changed = False
    for day in plan.get("days", []):
        for item in day.get("items", []):
            if item.get("geo_verified") or item.get("type") == "transport":
                continue
            found = geo.geocode(f"{item.get('name', '')}, {item.get('area', '')}")
            if not found:
                continue
            lat, lon = found
            guess_ok = item.get("lat") not in (None, 0) and item.get("lon") not in (None, 0)
            if not guess_ok or geo.haversine_km(item["lat"], item["lon"], lat, lon) <= 60:
                item["lat"], item["lon"], item["geo_verified"] = round(lat, 6), round(lon, 6), True
                changed = True

    if changed:
        with SessionLocal() as db:
            trip = db.get(Trip, trip_id)
            if trip is not None:
                # Do not replace new stops or photos saved while geocoding was running.
                db.refresh(trip, with_for_update=True)
                latest = copy.deepcopy(trip.plan_json or {})
                pins = {place_images.place_key(i): i for d in plan.get("days", []) for i in d.get("items", [])
                        if i.get("geo_verified")}
                for d in latest.get("days", []):
                    for item in d.get("items", []):
                        pin = pins.get(place_images.place_key(item))
                        if pin and not item.get("geo_verified"):
                            item.update(lat=pin["lat"], lon=pin["lon"], geo_verified=True)
                trip.plan_json = latest
                db.commit()
    # Pictures run after the coordinates are final, so the distance check uses them.
    add_plan_images(trip_id)


# --------------------------------------------------------------------------- plan pictures


MISS_RETRY = timedelta(days=1)
_image_lock = threading.Lock()
_loading_images: set[str] = set()


def preview_images(plan: dict) -> None:
    """Reuse cached pictures before saving, without blocking on remote image searches."""
    if not settings.enable_covers:
        return
    targets = []
    region = str(plan.get("region") or "")
    for day in plan.get("days", []):
        town = str(day.get("base") or "").strip()
        if town:
            targets.append((place_images.day_key(town, region), day))
        for item in day.get("items", []):
            if item.get("type") not in place_images.SKIP_TYPES:
                targets.append((place_images.place_key(item), item))
    if not targets:
        return
    with SessionLocal() as db:
        keys = {key for key, _ in targets}
        hits = {row.key: row for row in db.query(PlaceImage).filter(PlaceImage.key.in_(keys), PlaceImage.url != "")}
        for key, target in targets:
            hit = hits.get(key)
            if hit:
                target.update(image=hit.url, image_credit=hit.credit, image_title=hit.title)
    # Leave image_checked unset so normal enrichment can run after saving.


def _cached(key: str, fetch, cache_misses: bool = True) -> dict | None:
    """Look a picture up once. Hits are kept; misses are retried after MISS_RETRY."""
    key = key[:300]
    with SessionLocal() as db:
        row = db.get(PlaceImage, key)
        if row is not None and (row.url or (row.source == "miss_v2" and row.created_at > utcnow() - MISS_RETRY)):
            return {"url": row.url, "credit": row.credit, "title": row.title} if row.url else None
    try:
        hit = fetch()
    except Exception as exc:  # network trouble: try again next time, don't cache
        log.info("Picture lookup failed for %s: %s", key, exc)
        raise place_images.LookupUnavailable(str(exc)) from exc
    if not hit and not cache_misses:
        return None
    with SessionLocal() as db:
        old = db.get(PlaceImage, key)
        if old and old.url:
            return {"url": old.url, "credit": old.credit, "title": old.title}
        if old is not None:
            db.delete(old)
            db.flush()
        db.add(PlaceImage(
            key=key,
            url=(hit or {}).get("url", "")[:600],
            credit=(hit or {}).get("credit", "")[:200],
            title=(hit or {}).get("title", "")[:200],
            source=(hit or {}).get("source", "miss_v2")[:16],
        ))
        try:
            db.commit()
        except IntegrityError:
            db.rollback()
            existing = db.get(PlaceImage, key)
            if existing and existing.url:
                return {"url": existing.url, "credit": existing.credit, "title": existing.title}
            if not existing:
                raise
    return hit


def add_plan_images(trip_id: str) -> None:
    with _image_lock:
        if trip_id in _loading_images:
            return
        _loading_images.add(trip_id)
    try:
        _add_plan_images(trip_id)
    finally:
        with _image_lock:
            _loading_images.discard(trip_id)


def _add_plan_images(trip_id: str) -> None:
    if not settings.enable_covers:
        return
    with SessionLocal() as db:
        trip = db.get(Trip, trip_id)
        if trip is None or not trip.plan_json:
            return
        plan = copy.deepcopy(trip.plan_json)

    def place(key: str, item: dict):
        return _cached(key, lambda: place_images.wiki_place(
            str(item.get("name", "")), str(item.get("area", "")), item.get("lat"), item.get("lon")))

    def day(key: str, info: dict):
        return _cached(key, lambda: place_images.day_picture(info["town"], info["region"]), cache_misses=False)

    def save_day(completed):
        with SessionLocal() as db:
            current = db.get(Trip, trip_id, with_for_update=True)
            if current and current.plan_json:
                current.plan_json = _merge_images(current.plan_json, {"days": [completed]})
                db.commit()

    place_images.enrich_plan(plan, place, day, save_day)


_IMAGE_KEYS = ("image", "image_credit", "image_title", "image_checked", "image_retry_at")


def _merge_images(current: dict, enriched: dict) -> dict:
    """Copy picture fields onto the latest plan, matching days by number and items by name,
    so a plan edited while pictures were loading keeps the edit."""
    out = copy.deepcopy(current)
    by_day = {d.get("day"): d for d in enriched.get("days", [])}
    for d in out.get("days", []):
        src = by_day.get(d.get("day"))
        if not src:
            continue
        if src.get("base") == d.get("base") and not d.get("image"):
            d.update({k: src[k] for k in _IMAGE_KEYS if k in src})
        items = {place_images.place_key(i): i for i in src.get("items", [])}
        for item in d.get("items", []):
            match = items.get(place_images.place_key(item))
            if match and not item.get("image"):
                item.update({k: match[k] for k in _IMAGE_KEYS if k in match})
    return out


def backfill_plan_images(limit: int = 25) -> None:
    """Pictures for plans saved before this feature. Runs in the background at startup."""
    with SessionLocal() as db:
        ids = [
            t.id for t in db.query(Trip).filter(Trip.plan_json.isnot(None)).limit(200)
            if place_images.pending(t.plan_json)
        ][:limit]
    for trip_id in ids:
        add_plan_images(trip_id)


# --------------------------------------------------------------------------- photos


def analyze_photos(photo_ids: list[str]) -> None:
    for photo_id in photo_ids:
        with SessionLocal() as db:
            photo = db.get(Photo, photo_id)
            if photo is None or photo.analyzed:
                continue
            rel = photo.file_path
            lat, lon, has_place = photo.lat, photo.lon, bool(photo.place_name)
        try:
            data = storage.read(rel)
        except StorageError as exc:
            log.warning("Photo %s unreadable: %s", photo_id, exc)
            continue
        result = vision.analyze(data)
        place = ""
        if lat is not None and lon is not None and not has_place:
            place = geo.reverse_geocode(lat, lon)
        with SessionLocal() as db:
            photo = db.get(Photo, photo_id)
            if photo is None:
                continue
            photo.sharpness = result["sharpness"]
            photo.brightness = result["brightness"]
            photo.is_blurry = result["is_blurry"]
            photo.aesthetic = result["aesthetic"]
            photo.tags = result["tags"]
            photo.embedding = result["embedding"]
            if place:
                photo.place_name = place
            photo.analyzed = True
            db.commit()


# --------------------------------------------------------------------------- album


def _set(album_id: str, **fields) -> None:
    with SessionLocal() as db:
        album = db.get(Album, album_id)
        if album is None:
            return
        for key, value in fields.items():
            setattr(album, key, value)
        db.commit()


def _layout(count: int) -> list[str]:
    """First photo is the hero; the rest go in pairs, with a trio when it evens out."""
    if count == 0:
        return []
    layouts = ["hero"]
    rest = count - 1
    while rest > 0:
        if rest == 3:
            layouts += ["third"] * 3
            rest = 0
        elif rest == 1:
            layouts.append("wide")
            rest = 0
        else:
            layouts += ["half", "half"]
            rest -= 2
    return layouts


def _template_caption(photo: Photo) -> str:
    when = photo.taken_at.strftime("%d %b, %H:%M").lstrip("0")
    scene = photo.tags[0].capitalize() if photo.tags else "A moment"
    place = f" at {photo.place_name}" if photo.place_name else ""
    return f"{scene}{place} · {when}"


def generate_album(album_id: str) -> None:
    try:
        _generate_album(album_id)
    except Exception as exc:  # never leave an album stuck in "working"
        log.exception("Album %s failed", album_id)
        _set(album_id, status="failed", stage="Failed", error=str(exc)[:500])


def _generate_album(album_id: str) -> None:
    with SessionLocal() as db:
        album = db.get(Album, album_id)
        trip = db.get(Trip, album.trip_id)
        trip_id, destination = trip.id, trip.destination
        dates = ""
        if trip.start_date:
            dates = trip.start_date.strftime("%d %b %Y")
            if trip.end_date and trip.end_date != trip.start_date:
                dates += " – " + trip.end_date.strftime("%d %b %Y")
        members = [
            m.user.name
            for m in db.query(TripMember).filter(TripMember.trip_id == trip_id).all()
        ]
        photo_ids = [p.id for p in db.query(Photo).filter(Photo.trip_id == trip_id).all()]

    if not photo_ids:
        _set(album_id, status="failed", stage="No photos", error="Upload some photos first.")
        return

    _set(album_id, status="working", stage="Analysing photos on the GPU", progress=5)
    analyze_photos(photo_ids)

    with SessionLocal() as db:
        photos = db.query(Photo).filter(Photo.trip_id == trip_id).all()
        db.expunge_all()

    if not dates:
        first, last = min(p.taken_at for p in photos), max(p.taken_at for p in photos)
        dates = first.strftime("%d %b %Y") + (
            "" if first.date() == last.date() else " – " + last.strftime("%d %b %Y")
        )

    _set(album_id, stage="Grouping photos into chapters", progress=25)
    raw_chapters = geo.cluster_photos(photos)

    chapters: list[dict] = []
    dropped = {"blurry": 0, "duplicates": 0, "extra": 0}
    for group in raw_chapters:
        sharp = [p for p in group if not p.is_blurry]
        if len(sharp) < max(1, len(group) // 3):
            sharp = sorted(group, key=lambda p: p.sharpness, reverse=True)[: max(1, len(group) // 2)]
        dropped["blurry"] += len(group) - len(sharp)
        unique = vision.remove_near_duplicates(sharp)
        dropped["duplicates"] += len(sharp) - len(unique)
        best = sorted(unique, key=lambda p: p.aesthetic, reverse=True)[:MAX_PHOTOS_PER_CHAPTER]
        dropped["extra"] += len(unique) - len(best)
        if not best:
            continue
        hero = best[0]
        others = sorted(best[1:], key=lambda p: p.taken_at)
        ordered = [hero] + others
        tags = [t for t, _ in Counter(t for p in group for t in (p.tags or [])).most_common(4)]
        chapters.append(
            {
                "photos": ordered,
                "place": geo.dominant_place(group),
                "date": group[0].taken_at.date().isoformat(),
                "start": group[0].taken_at.strftime("%H:%M"),
                "end": group[-1].taken_at.strftime("%H:%M"),
                "tags": tags,
                "total": len(group),
            }
        )

    providers: set[str] = set()
    out_chapters: list[dict] = []
    for index, chapter in enumerate(chapters):
        _set(
            album_id,
            stage=f"Writing chapter {index + 1} of {len(chapters)}",
            progress=30 + int(55 * index / max(len(chapters), 1)),
        )
        photos_c: list[Photo] = chapter["photos"]
        when = f"{chapter['date']} {chapter['start']}–{chapter['end']}"
        text = None
        if index < MAX_CHAPTERS_WITH_AI:
            try:
                images = [(p.id, geo.jpeg_bytes(storage.read(p.file_path))) for p in photos_c]
                text, provider = ai.write_chapter(images, chapter["place"], when, chapter["tags"], destination)
                providers.add(provider)
            except (ai.AIUnavailable, StorageError) as exc:
                log.info("Chapter text fallback: %s", exc)
        captions = {c["id"]: c["caption"] for c in (text or {}).get("captions", [])}
        title = (text or {}).get("title") or chapter["place"] or f"Day of {chapter['date']}"
        story = (text or {}).get("story") or (
            f"{chapter['total']} moments captured"
            + (f" around {chapter['place']}" if chapter["place"] else "")
            + (f" — {', '.join(chapter['tags'][:2])}." if chapter["tags"] else ".")
        )
        layouts = _layout(len(photos_c))
        items = []
        with SessionLocal() as db:
            for photo, layout in zip(photos_c, layouts):
                caption = captions.get(photo.id) or _template_caption(photo)
                row = db.get(Photo, photo.id)
                if row is not None:
                    row.caption = caption
                items.append({"id": photo.id, "caption": caption, "layout": layout})
            db.commit()
        lat_lon = next(((p.lat, p.lon) for p in photos_c if p.lat is not None), (None, None))
        out_chapters.append(
            {
                "title": title,
                "story": story,
                "place": chapter["place"],
                "date": chapter["date"],
                "time_range": f"{chapter['start']}–{chapter['end']}",
                "tags": chapter["tags"],
                "lat": lat_lon[0],
                "lon": lat_lon[1],
                "photos": items,
            }
        )

    _set(album_id, stage="Writing the album intro", progress=90)
    intro = None
    try:
        intro, provider = ai.write_album_intro(destination, dates, members, out_chapters)
        providers.add(provider)
    except ai.AIUnavailable as exc:
        log.info("Intro fallback: %s", exc)
    intro = intro or {
        "title": f"{destination} Diaries",
        "subtitle": f"{dates} · {', '.join(members)}",
        "intro": f"{len(photos)} photos, {len(out_chapters)} chapters, one journey through {destination}.",
    }

    cover = max(
        (p for c in chapters for p in c["photos"]), key=lambda p: p.aesthetic, default=None
    )
    content = {
        "title": intro["title"],
        "subtitle": intro["subtitle"],
        "intro": intro["intro"],
        "destination": destination,
        "dates": dates,
        "members": members,
        "cover_photo_id": cover.id if cover else None,
        "chapters": out_chapters,
        "stats": {
            "uploaded": len(photos),
            "selected": sum(len(c["photos"]) for c in out_chapters),
            "dropped_blurry": dropped["blurry"],
            "dropped_duplicates": dropped["duplicates"],
            "dropped_extra": dropped["extra"],
            "contributors": len({p.user_id for p in photos}),
        },
        "ai": {
            "writing": sorted(providers) or ["templates"],
            "vision": vision.status(),
        },
    }
    _set(
        album_id,
        status="ready",
        stage="Ready",
        progress=100,
        title=content["title"],
        subtitle=content["subtitle"],
        album_json=content,
        error="",
    )
    _announce_album(album_id, trip_id, content["title"])


def _announce_album(album_id: str, trip_id: str, title: str) -> None:
    from app.notify import notify_trip, system_message

    with SessionLocal() as db:
        trip = db.get(Trip, trip_id)
        if trip is None:
            return
        notify_trip(db, trip, "album_ready", f"Album ready: {title}", "Your AI album is ready to view and share.",
                    link=f"/album/{album_id}")
        system_message(db, trip_id, f"📖 New album ready: {title}")
        db.commit()


# --------------------------------------------------------------------------- cover photos


def fetch_cover(trip_id: str, force: bool = False) -> None:
    """Find a stock cover for a trip (Unsplash, else Wikipedia). Never raises."""
    from app import covers

    with SessionLocal() as db:
        trip = db.get(Trip, trip_id)
        if trip is None or (trip.cover_image_url and not force):
            return
        destination, region, plan = trip.destination, trip.region, trip.plan_json
    try:
        found = covers.find_cover(destination, region, plan)
    except Exception:  # pragma: no cover - network edge cases
        log.exception("Cover lookup failed for %s", trip_id)
        return
    with SessionLocal() as db:
        trip = db.get(Trip, trip_id)
        if trip is None:
            return
        if found:
            trip.cover_image_url = found["url"][:600]
            trip.cover_credit = found["credit"][:200]
            trip.cover_source = found["source"]
        else:
            trip.cover_source = "none"
        db.commit()


def backfill_covers(limit: int = 25) -> None:
    """Give existing trips a cover. Runs in the background at startup."""
    with SessionLocal() as db:
        ids = [t.id for t in db.query(Trip).filter(Trip.cover_source == "").limit(limit)]
    for trip_id in ids:
        fetch_cover(trip_id)
    backfill_plan_images()
