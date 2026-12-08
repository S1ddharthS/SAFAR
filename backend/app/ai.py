"""All LLM calls live here: Gemini (free tier) first, Ollama on the laptop as a fallback.

Swap providers by editing only this file.
"""

from __future__ import annotations

import base64
import json
import logging
import time
from datetime import date, timedelta
from urllib.parse import quote_plus

import httpx
from pydantic import BaseModel, Field, ValidationError

from app.config import settings

log = logging.getLogger("safar.ai")


class AIUnavailable(RuntimeError):
    """No AI provider could answer. The message is safe to show to users."""


# --------------------------------------------------------------------------- schemas


class PlanItem(BaseModel):
    time: str = Field(description="Start time, 24h HH:MM")
    slot: str = Field(description="morning, afternoon, evening or night")
    name: str = Field(description="Real, specific place or activity name")
    type: str = Field(description="sight, food, stay, transport, activity, shopping or nature")
    area: str = Field(description="Neighbourhood / town of the place")
    description: str
    duration_min: int
    est_cost: int = Field(description="Estimated cost per person in the trip currency")
    tip: str = Field(description="One practical local tip")
    lat: float = Field(description="Approximate latitude")
    lon: float = Field(description="Approximate longitude")


class PlanDay(BaseModel):
    day: int
    date: str = Field(description="YYYY-MM-DD if dates are known, else empty")
    title: str = Field(description="Short theme for the day")
    base: str = Field(description="Town where the travellers sleep that night")
    items: list[PlanItem]


class Stay(BaseModel):
    name: str = Field(description="Real hotel / homestay / resort name, or a clearly generic type")
    area: str
    nights: int
    price_per_night: int
    category: str = Field(description="budget, mid-range or premium")
    why: str


class BudgetBreakdown(BaseModel):
    stay: int
    food: int
    transport: int
    activities: int
    total: int


class TripPlan(BaseModel):
    title: str
    destination: str
    region: str = Field(description="State / country, e.g. Kerala, India")
    summary: str
    currency: str
    travellers: int
    days: list[PlanDay]
    stays: list[Stay]
    getting_there: str = Field(description="How to reach the destination and move between towns")
    budget_breakdown: BudgetBreakdown
    transport_tips: list[str]
    packing_tips: list[str]
    best_time_note: str


class PhotoCaption(BaseModel):
    id: str
    caption: str


class ChapterText(BaseModel):
    title: str = Field(description="Evocative chapter title, max 6 words")
    story: str = Field(description="Two warm sentences about this part of the trip")
    captions: list[PhotoCaption]


class AlbumText(BaseModel):
    title: str = Field(description="Album title, max 7 words")
    subtitle: str = Field(description="One line, e.g. dates and who travelled")
    intro: str = Field(description="Three-sentence opening paragraph for the album")


# --------------------------------------------------------------------------- providers


def _gemini(prompt: str, schema: type[BaseModel], system: str, images: list[bytes] | None, temperature: float):
    if not settings.gemini_api_key:
        raise AIUnavailable("Gemini API key is not set")
    from google import genai
    from google.genai import errors, types

    client = genai.Client(api_key=settings.gemini_api_key)
    contents: list = [types.Part.from_bytes(data=img, mime_type="image/jpeg") for img in (images or [])]
    contents.append(prompt)
    config = types.GenerateContentConfig(
        system_instruction=system,
        response_mime_type="application/json",
        response_schema=schema,
        temperature=temperature,
    )
    delay = 4.0
    for attempt in range(4):
        try:
            resp = client.models.generate_content(
                model=settings.gemini_model, contents=contents, config=config
            )
            if resp.parsed is not None:
                return resp.parsed
            return schema.model_validate_json(resp.text or "")
        except errors.APIError as exc:
            code = getattr(exc, "code", 0) or 0
            if code in (429, 500, 503) and attempt < 3:
                log.info("Gemini busy (%s), retrying in %.0fs", code, delay)
                time.sleep(delay)
                delay *= 2
                continue
            raise AIUnavailable(f"Gemini error {code}: {getattr(exc, 'message', exc)}") from exc
        except ValidationError as exc:
            if attempt < 1:
                continue
            raise AIUnavailable("Gemini returned an unexpected format") from exc
    raise AIUnavailable("Gemini did not respond")


def _ollama(prompt: str, schema: type[BaseModel], system: str, images: list[bytes] | None, temperature: float):
    model = settings.ollama_vision_model if images else settings.ollama_text_model
    message: dict = {"role": "user", "content": prompt}
    if images:
        message["images"] = [base64.b64encode(img).decode() for img in images]
    try:
        resp = httpx.post(
            f"{settings.ollama_url}/api/chat",
            json={
                "model": model,
                "messages": [{"role": "system", "content": system}, message],
                "format": schema.model_json_schema(),
                "stream": False,
                "options": {"temperature": temperature},
            },
            timeout=300.0,
        )
        resp.raise_for_status()
        content = resp.json()["message"]["content"]
        return schema.model_validate_json(content)
    except (httpx.HTTPError, KeyError, ValidationError, json.JSONDecodeError) as exc:
        raise AIUnavailable(f"Ollama ({model}) unavailable: {exc}") from exc


def generate(prompt: str, schema: type[BaseModel], system: str, images: list[bytes] | None = None, temperature: float = 0.7):
    """Try Gemini, then Ollama. Returns (parsed_model, provider_name)."""
    errors: list[str] = []
    for name, fn in (("gemini", _gemini), ("ollama", _ollama)):
        try:
            return fn(prompt, schema, system, images, temperature), name
        except AIUnavailable as exc:
            errors.append(str(exc))
            log.warning("%s failed: %s", name, exc)
    raise AIUnavailable(
        "AI is unavailable right now. Add a GEMINI_API_KEY in backend/.env or start Ollama. "
        + " | ".join(errors)
    )


def status() -> dict:
    ollama_up = False
    try:
        ollama_up = httpx.get(f"{settings.ollama_url}/api/tags", timeout=1.5).status_code == 200
    except httpx.HTTPError:
        pass
    return {
        "gemini": bool(settings.gemini_api_key),
        "gemini_model": settings.gemini_model,
        "ollama": ollama_up,
        "ollama_models": [settings.ollama_text_model, settings.ollama_vision_model],
    }


# --------------------------------------------------------------------------- trip planning

PLANNER_SYSTEM = """You are SAFAR, an expert travel planner with deep local knowledge, especially of India.
Build realistic, end-to-end itineraries: where to stay, what to see, where to eat, and how to move.
Rules:
- Use real, well-known, currently operating places. Never invent attractions. If unsure of a specific
  hotel, name a well-known area and a generic type (e.g. "Riverside homestay in Kumarakom").
- Keep travel times realistic; group nearby places on the same day; include meals (breakfast/lunch/dinner
  spots, local dishes) and transfers between towns as 'transport' items.
- Prices are realistic estimates per person in the requested currency (default INR for India).
- Each day has 4-7 items in time order. Coordinates are approximate but must be in the right town.
- budget_breakdown is for the whole group for the whole trip, and total equals the sum of the parts.
- If a budget is given, the plan must fit inside it."""


TRIP_STYLE = {
    "solo": (
        "Trip style: SOLO traveller. Prefer well-reviewed hostels, homestays or safe central hotels; "
        "activities that work alone or let you meet people (walking tours, cafes, group treks, cooking classes); "
        "avoid isolated spots after dark; budget is for one person; add a short safety tip to stays and night items."
    ),
    "friends": (
        "Trip style: group of FRIENDS. Prefer group-friendly stays (villas, homestays, adjoining rooms), "
        "shared transport (one cab or tempo traveller), and activities that are fun together."
    ),
    "open": (
        "Trip style: OPEN trip with travellers who may not know each other yet. Day 1 starts with an easy, "
        "public meet-up point (a well-known cafe or landmark), prices are per person, "
        "and activities are social and easy to split."
    ),
}


def plan_trip(
    prompt: str,
    days: int | None = None,
    budget: int | None = None,
    travellers: int | None = None,
    start_date: date | None = None,
    interests: list[str] | None = None,
    trip_type: str | None = None,
) -> tuple[dict, str]:
    lines = [f"Traveller request: {prompt.strip()}"]
    if trip_type in TRIP_STYLE:
        lines.append(TRIP_STYLE[trip_type])
    if days:
        lines.append(f"Number of days: {days}")
    if travellers:
        lines.append(f"Travellers: {travellers}")
    if budget:
        lines.append(f"Total budget for the group: {budget}")
    if start_date:
        lines.append(
            f"Dates: {start_date.isoformat()} to {(start_date + timedelta(days=(days or 3) - 1)).isoformat()}"
        )
    if interests:
        lines.append(f"Interests: {', '.join(interests)}")
    lines.append("Create the complete trip plan.")
    plan, provider = generate("\n".join(lines), TripPlan, PLANNER_SYSTEM, temperature=0.6)
    return _finish_plan(plan.model_dump(), provider), provider


def replan_trip(current_plan: dict, instruction: str) -> tuple[dict, str]:
    slim = {k: v for k, v in current_plan.items() if not k.startswith("_")}
    prompt = (
        "Here is the current trip plan as JSON:\n"
        + json.dumps(slim, ensure_ascii=False)
        + f"\n\nChange it according to this request: {instruction.strip()}\n"
        "Keep everything that the request does not ask to change. Return the full updated plan."
    )
    plan, provider = generate(prompt, TripPlan, PLANNER_SYSTEM, temperature=0.5)
    return _finish_plan(plan.model_dump(), provider), provider


def _finish_plan(plan: dict, provider: str) -> dict:
    for day in plan.get("days", []):
        for item in day.get("items", []):
            item["maps_url"] = "https://www.google.com/maps/search/?api=1&query=" + quote_plus(
                f"{item['name']}, {item['area']}"
            )
            item["geo_verified"] = False
    plan["_meta"] = {
        "provider": provider,
        "generated_at": time.strftime("%Y-%m-%dT%H:%M:%S"),
        "disclaimer": "AI-suggested plan. Check opening hours, prices and bookings before you go.",
    }
    return plan


# --------------------------------------------------------------------------- album writing

ALBUM_SYSTEM = """You write captions for a travel photo album. Be warm, specific and short.
Only describe what is visible in the photos or given in the context. Never invent names of people.
Captions: max 14 words each. No hashtags, no emojis."""


def write_chapter(photos: list[tuple[str, bytes]], place: str, when: str, tags: list[str], destination: str) -> tuple[dict, str]:
    ids = [pid for pid, _ in photos]
    prompt = (
        f"Trip destination: {destination}\nChapter place: {place or 'unknown'}\nWhen: {when}\n"
        f"Detected scenes: {', '.join(tags) or 'none'}\n"
        f"The {len(ids)} photos are attached in this order with these ids: {', '.join(ids)}.\n"
        "Write the chapter title, a two-sentence story and one caption per photo id."
    )
    text, provider = generate(prompt, ChapterText, ALBUM_SYSTEM, images=[img for _, img in photos], temperature=0.8)
    return text.model_dump(), provider


def write_album_intro(destination: str, dates: str, members: list[str], chapters: list[dict]) -> tuple[dict, str]:
    outline = "\n".join(f"- {c['title']}: {c['story']}" for c in chapters)
    prompt = (
        f"Destination: {destination}\nDates: {dates}\nTravellers: {', '.join(members)}\n"
        f"Chapters:\n{outline}\nWrite the album title, subtitle and intro."
    )
    text, provider = generate(prompt, AlbumText, ALBUM_SYSTEM, temperature=0.8)
    return text.model_dump(), provider


# --------------------------------------------------------------------------- checklist, assistant, rain plan


class ChecklistEntry(BaseModel):
    text: str = Field(description="Short checklist item, max 8 words")
    category: str = Field(description="packing, booking or todo")


class ChecklistSuggestion(BaseModel):
    items: list[ChecklistEntry]


class AssistantReply(BaseModel):
    reply: str = Field(description="Helpful, specific answer in 2-6 short sentences or a short list")
    suggestions: list[str] = Field(description="2-3 short follow-up questions the traveller might ask next")


class DayBackup(BaseModel):
    reason: str = Field(description="One sentence on why this backup works for the weather")
    title: str = Field(description="Short theme for the backup day")
    items: list[PlanItem]


ASSISTANT_SYSTEM = """You are SAFAR's travel assistant for one specific trip.
Use the trip plan and context given. Be practical and specific to the places in the plan.
If you are not sure about prices, timings or availability, say so and suggest checking.
Never invent bookings, phone numbers or people. Keep answers short and friendly."""


def _plan_brief(plan: dict | None) -> str:
    if not plan:
        return "No plan yet."
    slim = {
        "title": plan.get("title"),
        "destination": plan.get("destination"),
        "days": [
            {
                "day": d.get("day"),
                "date": d.get("date"),
                "title": d.get("title"),
                "base": d.get("base"),
                "items": [f"{i.get('time')} {i.get('name')} ({i.get('type')}, {i.get('area')})" for i in d.get("items", [])],
            }
            for d in plan.get("days", [])
        ],
        "stays": [f"{s.get('name')} in {s.get('area')}" for s in plan.get("stays", [])],
    }
    return json.dumps(slim, ensure_ascii=False)


def suggest_checklist(destination: str, plan: dict | None, dates: str) -> tuple[list[dict], str]:
    prompt = (
        f"Destination: {destination}\nDates: {dates or 'not fixed'}\nPlan: {_plan_brief(plan)}\n"
        "Write a practical shared checklist of 10-16 items for this group: things to pack (category packing), "
        "things to book in advance (category booking) and other to-dos like documents or cash (category todo)."
    )
    result, provider = generate(prompt, ChecklistSuggestion, ASSISTANT_SYSTEM, temperature=0.4)
    return [i.model_dump() for i in result.items], provider


def chat_about_trip(context: str, plan: dict | None, messages: list[dict]) -> tuple[dict, str]:
    history = "\n".join(f"{m['role'].upper()}: {m['text']}" for m in messages[-12:])
    prompt = (
        f"Trip context: {context}\nTrip plan: {_plan_brief(plan)}\n\nConversation so far:\n{history}\n\n"
        "Answer the traveller's last message."
    )
    reply, provider = generate(prompt, AssistantReply, ASSISTANT_SYSTEM, temperature=0.6)
    return reply.model_dump(), provider


def day_backup(destination: str, day: dict, weather: str, currency: str) -> tuple[dict, str]:
    prompt = (
        f"Destination: {destination}\nCurrency: {currency}\nWeather forecast for this day: {weather}\n"
        f"Original day plan: {json.dumps(day, ensure_ascii=False)}\n"
        "Make a backup plan for this day that works in this weather (mostly indoor or covered places, "
        "short transfers, same town as the original). Keep meals. 4-6 items in time order."
    )
    backup, provider = generate(prompt, DayBackup, PLANNER_SYSTEM, temperature=0.5)
    data = backup.model_dump()
    for item in data["items"]:
        item["maps_url"] = "https://www.google.com/maps/search/?api=1&query=" + quote_plus(f"{item['name']}, {item['area']}")
    return data, provider
