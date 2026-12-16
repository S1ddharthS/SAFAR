"""Personal album manifest builder, ranking engine, visual preset mapper, and live policy filter."""

from __future__ import annotations

import logging
from collections import Counter, defaultdict
from datetime import datetime
from typing import Iterable

from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app import ai, geo, policy, vision
from app.models import (
    AlbumEdition,
    Photo,
    PhotoGrant,
    PhotoPreference,
    StopVisit,
    Trip,
    TripMember,
    User,
)
from app.serializers import media_url

log = logging.getLogger("safar.album_engine")

LAYOUT_ALLOWLIST = {
    "hero",
    "wide",
    "diptych",
    "trio",
    "hero_details",
    "curated_strip",
    "comparison",
    "through_their_eyes",
    "together_frame",
    "film_strip",
    "postcard",
}

BOOK_STYLES = {
    "pine_paper": {
        "id": "pine_paper",
        "name": "Pine & Rust",
        "subtitle": "Hills, forests & quiet mornings",
        "paper": "#F5EFE2",
        "surface": "#FFFDF8",
        "ink": "#18362B",
        "muted": "#4F675C",
        "accent": "#B84A27",
        "secondary": "#2B6A56",
    },
    "ocean_sand": {
        "id": "ocean_sand",
        "name": "Ocean & Coral",
        "subtitle": "Coastlines, backwaters & golden hour",
        "paper": "#FAF3E6",
        "surface": "#FFFFFF",
        "ink": "#0E3B52",
        "muted": "#4B6E80",
        "accent": "#E05A47",
        "secondary": "#0E8A8D",
    },
    "ink_amber": {
        "id": "ink_amber",
        "name": "Ink & Amber",
        "subtitle": "Road trips, heritage & dusk",
        "paper": "#F4EFE6",
        "surface": "#FFFDF9",
        "ink": "#16181F",
        "muted": "#5E5B55",
        "accent": "#C97A16",
        "secondary": "#384B66",
    },
}

_PINE_HINTS = {"coorg", "munnar", "manali", "himachal", "forest", "tea plantation", "mountains", "waterfall", "hiking", "camping", "nature", "temple"}
_OCEAN_HINTS = {"beach", "goa", "andaman", "backwaters", "lake", "river", "boat", "swimming pool", "sunset", "kerala", "alleppey", "kochi", "island"}
_INK_HINTS = {"road trip", "fort", "palace", "museum", "street", "market", "desert", "night city lights", "rajasthan", "jaipur", "train"}


class SafeChapterCopy(BaseModel):
    title: str = Field(max_length=80)
    story: str = Field(max_length=400)


def choose_book_style(trip: Trip, photos: list[Photo], explicit_style: str = "") -> str:
    if explicit_style in BOOK_STYLES:
        return explicit_style
    tokens = {
        *(str(t).lower() for p in photos for t in (p.tags or [])),
        *(w.lower() for w in (trip.destination or "").replace(",", " ").split()),
        *(w.lower() for w in (trip.region or "").replace(",", " ").split()),
    }
    pine = sum(1 for t in tokens if t in _PINE_HINTS)
    ocean = sum(1 for t in tokens if t in _OCEAN_HINTS)
    ink = sum(1 for t in tokens if t in _INK_HINTS)
    if pine >= ocean and pine > ink and pine > 0:
        return "pine_paper"
    if ocean > pine and ocean >= ink and ocean > 0:
        return "ocean_sand"
    if ink > 0:
        return "ink_amber"
    # Deterministic default by destination keywords
    dest = (trip.destination or "").lower()
    if any(k in dest for k in ("coorg", "munnar", "manali", "shimla", "ladakh", "wayanad")):
        return "pine_paper"
    if any(k in dest for k in ("goa", "kerala", "alleppey", "kochi", "andaman", "varkala")):
        return "ocean_sand"
    return "ink_amber"


def _score_photo(
    photo: Photo,
    grant: PhotoGrant | None,
    pref: PhotoPreference | None,
    viewer_id: str,
    selected_in_chapter: list[Photo],
) -> float:
    """Weighted heuristic: 35% technical quality, 30% viewer relevance, 20% visual appeal, 15% novelty.

    Missing terms redistribute weights proportionally across available terms.
    """
    weights: dict[str, float] = {}
    scores: dict[str, float] = {}

    # 1. Technical quality (0-1)
    if photo.sharpness > 0 or photo.brightness > 0:
        sharp = min(max(photo.sharpness, 0.0) / 300.0, 1.0)
        exposure = 1.0 - min(abs(photo.brightness - 128.0) / 128.0, 1.0)
        tech = 0.65 * sharp + 0.35 * exposure
        if photo.is_blurry:
            tech *= 0.45
        scores["tech"] = max(0.0, min(1.0, tech))
        weights["tech"] = 0.35

    # 2. Viewer relevance (0-1)
    rel = 0.35
    if grant and grant.reason in {"manual", "face_confirmed"}:
        rel += 0.30
    elif photo.category in {"people", "group"}:
        rel += 0.15
    if pref and pref.favorite:
        rel += 0.25
    if photo.user_id != viewer_id and grant and grant.reason in {"manual", "face_confirmed"}:
        rel += 0.10
    scores["relevance"] = max(0.0, min(1.0, rel))
    weights["relevance"] = 0.30

    # 3. Visual appeal (0-1)
    if photo.analyzed:
        appeal = (photo.aesthetic - 1.0) / 9.0
        scores["appeal"] = max(0.0, min(1.0, appeal))
        weights["appeal"] = 0.20

    # 4. Novelty within chapter (0-1)
    if not selected_in_chapter:
        novelty = 1.0
    else:
        vec = vision.to_vector(photo.embedding)
        other_vecs = [vision.to_vector(p.embedding) for p in selected_in_chapter]
        sims = [float(vec @ ov) for ov in other_vecs if vec is not None and ov is not None]
        if sims:
            novelty = max(0.0, min(1.0, 1.0 - max(0.0, max(sims))))
        else:
            # Time & contributor diversity fallback when embeddings unavailable
            min_gap_min = min(abs((photo.taken_at - p.taken_at).total_seconds()) / 60.0 for p in selected_in_chapter)
            diff_author = all(p.user_id != photo.user_id for p in selected_in_chapter)
            novelty = min(1.0, (0.35 if diff_author else 0.15) + min(min_gap_min / 30.0, 0.65))
    scores["novelty"] = novelty
    weights["novelty"] = 0.15

    total_w = sum(weights.values()) or 1.0
    return sum(scores[k] * (weights[k] / total_w) for k in scores)


def _rank_chapter_candidates(
    group: list[Photo],
    grants_by_photo: dict[str, PhotoGrant],
    prefs_by_photo: dict[str, PhotoPreference],
    viewer_id: str,
    max_items: int = 8,
) -> list[Photo]:
    """Select chapter photos without ever dropping the only visible shot."""
    if not group:
        return []
    # Filter blurry only if non-blurry photos exist; keep at least 1
    sharp = [p for p in group if not p.is_blurry]
    pool = sharp if sharp else list(group)

    # Deduplicate only within the already-authorized pool, keeping at least 1
    unique = vision.remove_near_duplicates(pool) or [pool[0]]

    # Greedily pick best scoring with live novelty term; reserve room for setting & group shot
    remaining = list(unique)
    selected: list[Photo] = []

    def pick_next(candidates: list[Photo]) -> Photo:
        scored = [
            (
                _score_photo(p, grants_by_photo.get(p.id), prefs_by_photo.get(p.id), viewer_id, selected),
                p,
            )
            for p in candidates
        ]
        scored.sort(key=lambda item: (-round(item[0], 6), item[1].taken_at, item[1].created_at, item[1].id))
        return scored[0][1]

    # Reserve up to 1 setting (scenery) and 1 group shot when max_items >= 3 and available
    if max_items >= 3:
        scenery_pool = [p for p in remaining if p.category == "scenery" or "landscape" in (p.tags or [])]
        group_pool = [p for p in remaining if p.category == "group" or "group photo" in (p.tags or [])]
        if scenery_pool:
            s = pick_next(scenery_pool)
            selected.append(s)
            remaining.remove(s)
        if group_pool and len(selected) < max_items:
            g = pick_next([p for p in group_pool if p in remaining] or group_pool)
            if g in remaining:
                selected.append(g)
                remaining.remove(g)

    while remaining and len(selected) < max_items:
        nxt = pick_next(remaining)
        selected.append(nxt)
        remaining.remove(nxt)

    # Order inside chapter: hero (best scored) first, rest chronological
    if len(selected) > 1:
        hero = max(
            selected,
            key=lambda p: (
                _score_photo(p, grants_by_photo.get(p.id), prefs_by_photo.get(p.id), viewer_id, []),
                p.id,
            ),
        )
        rest = sorted(
            [p for p in selected if p.id != hero.id],
            key=lambda p: (p.taken_at, p.created_at, p.id),
        )
        return [hero, *rest]
    return selected


def _safe_layout_for(
    count: int,
    kind: str,
    has_group: bool,
    prev_layout: str | None,
) -> str:
    if kind == "comparison" and count >= 2:
        return "comparison"
    if kind == "through_their_eyes":
        if count == 1:
            return "hero"
        if count == 2:
            return "diptych"
        return "through_their_eyes"
    if kind == "shared":
        if count == 1:
            return "wide" if prev_layout != "wide" else "hero"
        if count == 2:
            return "diptych"
        return "film_strip" if prev_layout != "film_strip" else "curated_strip"
    if count <= 1:
        return "hero" if prev_layout != "hero" else "wide"
    if count == 2:
        return "diptych" if prev_layout != "diptych" else "wide"
    if count == 3:
        return "hero_details" if prev_layout != "hero_details" else "trio"
    if has_group and prev_layout != "together_frame":
        return "together_frame"
    return "curated_strip" if prev_layout != "curated_strip" else "film_strip"


def _local_chapter_copy(
    kind: str,
    title_hint: str,
    place: str,
    date_label: str,
    tags: list[str],
    count: int,
    note: str = "",
) -> tuple[str, str]:
    scene = ", ".join(tags[:2]) if tags else "captured moments"
    if kind == "shared":
        title = f"Shared along the way · {title_hint}" if title_hint else "Shared along the way"
        story = (
            f"{count} shared {'photo' if count == 1 else 'photos'} from the group"
            + (f" around {place}" if place else "")
            + "."
        )
        return title[:80], story
    if kind == "comparison":
        return "Same moment, different eyes", (
            f"Two perspectives of {place or 'the same stop'} taken minutes apart."
        )
    if kind == "through_their_eyes":
        return "Through their eyes", (
            f"Moments of you spotted by the group" + (f" at {place}" if place else "") + "."
        )
    title = title_hint or place or date_label or "On the trail"
    story = f"{count} {'moment' if count == 1 else 'moments'} ({scene})" + (
        f" around {place}." if place else "."
    )
    if note:
        story = f"{story} “{note}”"
    return title[:80], story


def _safe_ai_chapter_copy(
    kind: str,
    title_hint: str,
    place: str,
    when: str,
    tags: list[str],
    count: int,
    note: str = "",
    allow_cloud_text: bool = False,
) -> tuple[str, str]:
    """Build safe text from permitted metadata only. Never sends photos, selfies, or raw GPS."""
    local_title, local_story = _local_chapter_copy(kind, title_hint, place, when, tags, count, note)
    if kind in {"shared", "comparison"}:
        return local_title, local_story

    prompt = (
        f"Stop or chapter: {title_hint or place or 'Trip stop'}\n"
        f"Place name: {place or 'unspecified'}\n"
        f"When: {when}\n"
        f"Scene labels: {', '.join(tags[:4]) or 'travel'}\n"
        f"Traveller's own note: {note or 'none'}\n"
        "Write a concise warm title (max 6 words) and a 1-2 sentence memory caption. "
        "Do not invent people's names, exact coordinates, or unverified visits."
    )
    system = "You write short, factual, warm titles and captions for a personal travel album."
    if allow_cloud_text:
        try:
            parsed, _ = ai.generate(prompt, SafeChapterCopy, system, images=None, temperature=0.5)
            return parsed.title.strip() or local_title, parsed.story.strip() or local_story
        except ai.AIUnavailable:
            return local_title, local_story
    # Try local Ollama text only when available (no raw photos, no cloud call).
    try:
        parsed = ai._ollama(prompt, SafeChapterCopy, system, images=None, temperature=0.5)
        return parsed.title.strip() or local_title, parsed.story.strip() or local_story
    except ai.AIUnavailable:
        return local_title, local_story


def _photo_caption(photo: Photo, kind: str) -> str:
    if photo.caption:
        return photo.caption
    when = photo.taken_at.strftime("%d %b, %H:%M").lstrip("0")
    scene = photo.tags[0].capitalize() if photo.tags else "A moment"
    place = f" at {photo.place_name}" if photo.place_name else ""
    if kind == "through_their_eyes":
        return f"{scene}{place} · {when} · by {photo.user.name.split()[0]}"
    return f"{scene}{place} · {when}"


def _plan_stops_lookup(trip: Trip) -> dict[tuple[int, int], dict]:
    lookup: dict[tuple[int, int], dict] = {}
    for day in (trip.plan_json or {}).get("days", []):
        dnum = day.get("day")
        if not isinstance(dnum, int):
            continue
        for idx, item in enumerate(day.get("items", [])):
            lookup[(dnum, idx)] = {
                "name": str(item.get("name", "")),
                "area": str(item.get("area", "")),
                "date": str(day.get("date", "")),
                "day": dnum,
                "index": idx,
            }
    return lookup


def _trip_dates_label(trip: Trip, photos: list[Photo]) -> str:
    if trip.start_date:
        s = trip.start_date.strftime("%d %b %Y").lstrip("0")
        if trip.end_date and trip.end_date != trip.start_date:
            return f"{s} – {trip.end_date.strftime('%d %b %Y').lstrip('0')}"
        return s
    if photos:
        first = min(p.taken_at for p in photos)
        last = max(p.taken_at for p in photos)
        s = first.strftime("%d %b %Y").lstrip("0")
        if first.date() != last.date():
            return f"{s} – {last.strftime('%d %b %Y').lstrip('0')}"
        return s
    return ""


def _find_comparison_pair(
    photos: list[Photo],
    used_ids: set[str],
) -> tuple[Photo, Photo] | None:
    """Find two permitted photos from different contributors at a nearby time & same stop."""
    ordered = sorted(photos, key=lambda p: (p.taken_at, p.id))
    for i, a in enumerate(ordered):
        if a.id in used_ids:
            continue
        for b in ordered[i + 1 :]:
            if b.id in used_ids:
                continue
            if b.user_id == a.user_id:
                continue
            dt_min = abs((b.taken_at - a.taken_at).total_seconds()) / 60.0
            if dt_min > 45.0:
                break
            same_stop = (
                a.stop_day is not None
                and a.stop_index is not None
                and a.stop_day == b.stop_day
                and a.stop_index == b.stop_index
            )
            same_place = bool(a.place_name and b.place_name and a.place_name.lower() == b.place_name.lower())
            near_geo = (
                None not in (a.lat, a.lon, b.lat, b.lon)
                and geo.haversine_km(a.lat, a.lon, b.lat, b.lon) <= 1.0
            )
            if same_stop or same_place or near_geo:
                return a, b
    return None


def build_personal_manifest(
    db: Session,
    trip: Trip,
    member: User,
    edition: AlbumEdition,
    revision: int,
    allow_cloud_text: bool = False,
) -> tuple[str, dict]:
    """Build deterministic personal manifest for (trip, member, revision).

    Returns (edition_state, manifest_dict) where state is 'ready' or 'empty'.
    """
    permitted = (
        policy.permitted_photos_query(db, member.id, trip.id, "view")
        .order_by(Photo.taken_at, Photo.created_at, Photo.id)
        .all()
    )
    dates_label = _trip_dates_label(trip, permitted)
    style = choose_book_style(trip, permitted, edition.style_choice)
    title_base = trip.destination or trip.title

    if not permitted:
        return "empty", {
            "version": 1,
            "revision": revision,
            "empty": True,
            "style": style,
            "cover": {
                "photo_id": None,
                "title": title_base,
                "subtitle": f"Through {member.name}'s eyes",
                "dates": dates_label,
            },
            "chapters": [],
            "postcard": None,
            "message": "No shared photos yet",
        }

    # Load member's own grants, preferences, and stop visits.
    photo_ids = [p.id for p in permitted]
    grants_by_photo = {
        g.photo_id: g
        for g in db.query(PhotoGrant)
        .filter(
            PhotoGrant.photo_id.in_(photo_ids),
            PhotoGrant.member_id == member.id,
            PhotoGrant.revoked_at.is_(None),
        )
        .all()
    }
    prefs_by_photo = {
        pr.photo_id: pr
        for pr in db.query(PhotoPreference)
        .filter(PhotoPreference.member_id == member.id, PhotoPreference.photo_id.in_(photo_ids))
        .all()
    }
    visits = (
        db.query(StopVisit)
        .filter(StopVisit.trip_id == trip.id, StopVisit.user_id == member.id)
        .all()
    )
    skipped_stops = {(v.day, v.item_index) for v in visits if v.status == "skipped"}
    stop_notes = {
        (v.day, v.item_index): v.note.strip()
        for v in visits
        if v.status != "skipped" and v.note and v.note.strip()
    }
    plan_stops = _plan_stops_lookup(trip)

    # Separate photos at stops this member explicitly skipped so we never claim they visited them.
    normal_photos: list[Photo] = []
    skipped_stop_photos: list[Photo] = []
    for p in permitted:
        if p.stop_day is not None and p.stop_index is not None and (p.stop_day, p.stop_index) in skipped_stops:
            skipped_stop_photos.append(p)
        else:
            normal_photos.append(p)

    # Determine cover photo (respect permitted manual cover override if valid).
    cover_photo: Photo | None = None
    if edition.cover_override_id:
        override = next((p for p in permitted if p.id == edition.cover_override_id), None)
        if override is not None:
            cover_photo = override
    if cover_photo is None:
        scored_cover = sorted(
            permitted,
            key=lambda p: (
                -_score_photo(p, grants_by_photo.get(p.id), prefs_by_photo.get(p.id), member.id, []),
                p.taken_at,
                p.id,
            ),
        )
        cover_photo = scored_cover[0]

    # Group normal photos by confirmed stop first, then time/location clustering.
    by_stop: dict[tuple[int, int], list[Photo]] = defaultdict(list)
    untagged: list[Photo] = []
    for p in normal_photos:
        if p.stop_day is not None and p.stop_index is not None and (p.stop_day, p.stop_index) in plan_stops:
            by_stop[(p.stop_day, p.stop_index)].append(p)
        else:
            untagged.append(p)

    raw_sections: list[dict] = []
    for (sday, sidx), grp in sorted(by_stop.items()):
        info = plan_stops[(sday, sidx)]
        raw_sections.append({
            "kind": "stop",
            "title_hint": info["name"],
            "place": info["name"] or geo.dominant_place(grp),
            "note": stop_notes.get((sday, sidx), ""),
            "photos": grp,
            "sort_key": (grp[0].taken_at, sday, sidx),
        })

    if untagged:
        for grp in geo.cluster_photos(untagged):
            raw_sections.append({
                "kind": "moment",
                "title_hint": geo.dominant_place(grp),
                "place": geo.dominant_place(grp),
                "note": "",
                "photos": grp,
                "sort_key": (grp[0].taken_at, 999, 0),
            })

    raw_sections.sort(key=lambda s: s["sort_key"])

    if skipped_stop_photos:
        raw_sections.append({
            "kind": "shared",
            "title_hint": "",
            "place": "",
            "note": "",
            "photos": skipped_stop_photos,
            "sort_key": (skipped_stop_photos[-1].taken_at, 1000, 0),
        })

    # Optional special chapters: "Through their eyes" and "Same moment, different eyes".
    through_eyes_candidates = [
        p
        for p in normal_photos
        if p.user_id != member.id
        and grants_by_photo.get(p.id) is not None
        and grants_by_photo[p.id].reason in {"manual", "face_confirmed"}
    ]
    chapters: list[dict] = []
    used_hero_ids: set[str] = {cover_photo.id} if len(permitted) > 1 else set()
    prev_layout: str | None = None
    route_stops: list[str] = []

    def append_chapter(
        kind: str,
        title_hint: str,
        place: str,
        note: str,
        chosen: list[Photo],
    ) -> None:
        nonlocal prev_layout
        if not chosen:
            return
        # Avoid repeating the cover hero as a chapter hero when alternatives exist.
        if len(chosen) > 1 and chosen[0].id in used_hero_ids:
            alt = next((p for p in chosen[1:] if p.id not in used_hero_ids), None)
            if alt is not None:
                chosen = [alt, *[p for p in chosen if p.id != alt.id]]
        used_hero_ids.add(chosen[0].id)

        tags = [t for t, _ in Counter(t for p in chosen for t in (p.tags or [])).most_common(4)]
        has_group = any(p.category == "group" or "group photo" in (p.tags or []) for p in chosen)
        layout = _safe_layout_for(len(chosen), kind, has_group, prev_layout)
        if layout not in LAYOUT_ALLOWLIST:
            layout = "curated_strip"
        prev_layout = layout

        d0 = chosen[0].taken_at.date()
        when_label = d0.strftime("%d %b").lstrip("0")
        title, story = _safe_ai_chapter_copy(
            kind, title_hint, place, when_label, tags, len(chosen), note=note, allow_cloud_text=allow_cloud_text
        )
        if place and kind != "shared" and place not in route_stops:
            route_stops.append(place)

        chapters.append({
            "id": f"ch_{len(chapters) + 1}",
            "kind": kind,
            "is_shared_section": kind == "shared",
            "title": title,
            "place": place if kind != "shared" else "",
            "date": d0.isoformat(),
            "caption": f"{when_label} · {chosen[0].taken_at.strftime('%H:%M')}",
            "story": story,
            "note": note,
            "layout": layout,
            "photo_ids": [p.id for p in chosen],
            "photos": [
                {
                    "photo_id": p.id,
                    "caption": _photo_caption(p, kind),
                    "by": p.user.name,
                    "export_allowed": bool(p.export_allowed),
                }
                for p in chosen
            ],
        })

    for sec in raw_sections:
        ranked = _rank_chapter_candidates(
            sec["photos"],
            grants_by_photo,
            prefs_by_photo,
            member.id,
            max_items=8,
        )
        append_chapter(sec["kind"], sec["title_hint"], sec["place"], sec["note"], ranked)

    # Add "Same moment, different eyes" spread when two contributors shot the same moment.
    pair = _find_comparison_pair(normal_photos, set())
    if pair is not None and len(permitted) >= 3:
        a, b = pair
        append_chapter(
            "comparison",
            "Same moment, different eyes",
            a.place_name or b.place_name or title_base,
            "",
            [a, b],
        )

    # Add "Through their eyes" spread if member has confirmed personal photos taken by others.
    if through_eyes_candidates and len(permitted) >= 2:
        picked = _rank_chapter_candidates(
            through_eyes_candidates,
            grants_by_photo,
            prefs_by_photo,
            member.id,
            max_items=4,
        )
        append_chapter(
            "through_their_eyes",
            "Through their eyes",
            geo.dominant_place(picked) or title_base,
            "",
            picked,
        )

    # Preserve manual photo ordering across regenerations for still-eligible IDs.
    if edition.manual_order:
        eligible_set = {p.id for p in permitted}
        kept_order = [pid for pid in edition.manual_order if pid in eligible_set]
        if kept_order:
            order_rank = {pid: idx for idx, pid in enumerate(kept_order)}
            for ch in chapters:
                if ch["kind"] not in {"comparison", "shared"}:
                    ch["photos"].sort(key=lambda item: order_rank.get(item["photo_id"], 999999))
                    ch["photo_ids"] = [item["photo_id"] for item in ch["photos"]]

    # Postcard: favour member's favorite or top-scored photo not equal to cover when possible.
    favs = [p for p in permitted if prefs_by_photo.get(p.id) and prefs_by_photo[p.id].favorite]
    postcard_pool = favs or [p for p in permitted if p.id != cover_photo.id] or permitted
    postcard_photo = sorted(
        postcard_pool,
        key=lambda p: (
            -_score_photo(p, grants_by_photo.get(p.id), prefs_by_photo.get(p.id), member.id, []),
            p.id,
        ),
    )[0]

    manifest = {
        "version": 1,
        "revision": revision,
        "empty": False,
        "style": style,
        "cover": {
            "photo_id": cover_photo.id,
            "title": title_base,
            "subtitle": f"Through {member.name}'s eyes",
            "dates": dates_label,
        },
        "chapters": chapters,
        "postcard": {
            "photo_id": postcard_photo.id,
            "closing_line": f"Until the next journey · {title_base}",
            "stops": route_stops[:10],
        },
        "stats": {
            "visible_photos": len(permitted),
            "exportable_photos": sum(1 for p in permitted if p.export_allowed),
            "chapters": len(chapters),
        },
    }
    return "ready", manifest


def filter_manifest_for_viewer(
    db: Session,
    viewer_id: str,
    manifest: dict | None,
    action: str = "view",
) -> dict | None:
    """Re-verify every photo reference in a manifest against current policy before serving/exporting."""
    if not manifest:
        return None
    if manifest.get("empty"):
        return None if action == "export" else dict(manifest)

    # Gather all referenced photo IDs in one lookup.
    ref_ids: set[str] = set()
    cover = manifest.get("cover") or {}
    if cover.get("photo_id"):
        ref_ids.add(cover["photo_id"])
    for ch in manifest.get("chapters") or []:
        for pid in ch.get("photo_ids") or []:
            ref_ids.add(pid)
        for item in ch.get("photos") or []:
            if item.get("photo_id"):
                ref_ids.add(item["photo_id"])
    postcard = manifest.get("postcard") or {}
    if postcard.get("photo_id"):
        ref_ids.add(postcard["photo_id"])

    photos_by_id = (
        {p.id: p for p in db.query(Photo).filter(Photo.id.in_(ref_ids)).all()}
        if ref_ids
        else {}
    )
    allowed_ids = {
        pid
        for pid, photo in photos_by_id.items()
        if policy.allowed(db, viewer_id, photo, action)
    }

    variant = "display"
    new_chapters: list[dict] = []
    prev_layout: str | None = None
    remaining_ordered_ids: list[str] = []

    for ch in manifest.get("chapters") or []:
        filtered_items = []
        for item in ch.get("photos") or []:
            pid = item.get("photo_id")
            if pid not in allowed_ids:
                continue
            photo = photos_by_id[pid]
            filtered_items.append({
                "photo_id": pid,
                "caption": _photo_caption(photo, ch.get("kind", "stop")) if action == "export" else item.get("caption", ""),
                "by": photo.user.name,
                "export_allowed": bool(photo.export_allowed),
                "url": media_url(pid, variant),
                "thumb_url": media_url(pid, "thumb"),
                "place_name": photo.place_name,
                "taken_at": photo.taken_at.isoformat(),
                "width": photo.width,
                "height": photo.height,
            })
            remaining_ordered_ids.append(pid)

        if not filtered_items:
            continue

        kind = ch.get("kind", "stop")
        # If a comparison lost one of its two photos, downgrade cleanly to hero.
        if kind == "comparison" and len(filtered_items) < 2:
            kind = "moment"
        has_group = any(
            photos_by_id[it["photo_id"]].category == "group"
            for it in filtered_items
            if it["photo_id"] in photos_by_id
        )
        layout = ch.get("layout", "hero")
        if len(filtered_items) != len(ch.get("photos") or []) or layout not in LAYOUT_ALLOWLIST:
            layout = _safe_layout_for(len(filtered_items), kind, has_group, prev_layout)
        prev_layout = layout

        title = ch.get("title", "")
        story = ch.get("story", "")
        if action == "export" and len(filtered_items) != len(ch.get("photos") or []):
            # Recompose title and story cleanly when view-only photos were omitted.
            tags = [
                t
                for t, _ in Counter(
                    t for it in filtered_items for t in (photos_by_id[it["photo_id"]].tags or [])
                ).most_common(3)
            ]
            title, story = _local_chapter_copy(
                kind,
                ch.get("place", "") or ch.get("title", ""),
                ch.get("place", ""),
                ch.get("caption", ""),
                tags,
                len(filtered_items),
                note=ch.get("note", ""),
            )

        new_chapters.append({
            **ch,
            "kind": kind,
            "title": title,
            "layout": layout,
            "story": story,
            "photo_ids": [it["photo_id"] for it in filtered_items],
            "photos": filtered_items,
        })

    if action == "export" and not remaining_ordered_ids:
        return None

    cover_pid = cover.get("photo_id") if cover.get("photo_id") in allowed_ids else (
        remaining_ordered_ids[0] if remaining_ordered_ids else None
    )
    new_cover = {
        **cover,
        "photo_id": cover_pid,
        "url": media_url(cover_pid, "display") if cover_pid else "",
        "thumb_url": media_url(cover_pid, "thumb") if cover_pid else "",
    }

    post_pid = postcard.get("photo_id") if postcard.get("photo_id") in allowed_ids else (
        remaining_ordered_ids[-1] if remaining_ordered_ids else None
    )
    new_postcard = (
        {
            **postcard,
            "photo_id": post_pid,
            "url": media_url(post_pid, "display") if post_pid else "",
            "thumb_url": media_url(post_pid, "thumb") if post_pid else "",
        }
        if post_pid
        else None
    )

    if not new_chapters and cover_pid is None:
        if action == "export":
            return None
        return {
            **manifest,
            "empty": True,
            "cover": new_cover,
            "chapters": [],
            "postcard": None,
            "message": "No shared photos yet",
        }

    return {
        **manifest,
        "empty": False,
        "style_palette": BOOK_STYLES.get(manifest.get("style", ""), BOOK_STYLES["ink_amber"]),
        "cover": new_cover,
        "chapters": new_chapters,
        "postcard": new_postcard,
    }


def build_export_manifest(
    db: Session,
    trip: Trip,
    member: User,
    edition: AlbumEdition,
    revision: int,
) -> dict | None:
    """Build export-safe manifest from exportable photos only (export_allowed=True)."""
    exportable = (
        policy.permitted_photos_query(db, member.id, trip.id, "export")
        .order_by(Photo.taken_at, Photo.created_at, Photo.id)
        .all()
    )
    if not exportable:
        return None
    if edition.manifest_json and not edition.manifest_json.get("empty"):
        filtered = filter_manifest_for_viewer(db, member.id, edition.manifest_json, action="export")
        if filtered and filtered.get("chapters"):
            return filtered
    # Fallback: build directly from exportable permitted set if story omitted them.
    exportable_ids = {p.id for p in exportable}
    style = choose_book_style(trip, exportable, edition.style_choice)
    dates_label = _trip_dates_label(trip, exportable)
    title_base = trip.destination or trip.title
    cover = exportable[0]
    if edition.cover_override_id in exportable_ids:
        cover = next(p for p in exportable if p.id == edition.cover_override_id)
    chapters = []
    for idx, grp in enumerate(geo.cluster_photos(exportable), start=1):
        place = geo.dominant_place(grp)
        tags = [t for t, _ in Counter(t for p in grp for t in (p.tags or [])).most_common(3)]
        when = grp[0].taken_at.date().strftime("%d %b").lstrip("0")
        t_text, s_text = _local_chapter_copy("moment", place, place, when, tags, len(grp))
        chapters.append({
            "id": f"exp_ch_{idx}",
            "kind": "moment",
            "is_shared_section": False,
            "title": t_text,
            "place": place,
            "date": grp[0].taken_at.date().isoformat(),
            "caption": f"{when} · {grp[0].taken_at.strftime('%H:%M')}",
            "story": s_text,
            "note": "",
            "layout": _safe_layout_for(len(grp), "moment", False, None),
            "photo_ids": [p.id for p in grp],
            "photos": [
                {
                    "photo_id": p.id,
                    "caption": _photo_caption(p, "moment"),
                    "by": p.user.name,
                    "export_allowed": True,
                    "url": media_url(p.id, "display"),
                    "thumb_url": media_url(p.id, "thumb"),
                }
                for p in grp
            ],
        })
    return {
        "version": 1,
        "revision": revision,
        "empty": False,
        "style": style,
        "style_palette": BOOK_STYLES[style],
        "cover": {
            "photo_id": cover.id,
            "title": title_base,
            "subtitle": f"Through {member.name}'s eyes",
            "dates": dates_label,
            "url": media_url(cover.id, "display"),
            "thumb_url": media_url(cover.id, "thumb"),
        },
        "chapters": chapters,
        "postcard": {
            "photo_id": exportable[-1].id,
            "closing_line": f"Until the next journey · {title_base}",
            "stops": [c["place"] for c in chapters if c["place"]][:10],
            "url": media_url(exportable[-1].id, "display"),
            "thumb_url": media_url(exportable[-1].id, "thumb"),
        },
    }
