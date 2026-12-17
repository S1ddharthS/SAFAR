"""Request bodies. Responses are plain dicts built in serializers.py."""

from datetime import date
from typing import Literal

from pydantic import BaseModel, Field, field_validator


class RegisterIn(BaseModel):
    name: str = Field(min_length=1, max_length=80)
    email: str = Field(min_length=3, max_length=160)
    password: str = Field(min_length=6, max_length=128)

    @field_validator("email")
    @classmethod
    def _email(cls, value: str) -> str:
        value = value.strip().lower()
        if "@" not in value or "." not in value.split("@")[-1]:
            raise ValueError("Enter a valid email")
        return value


class LoginIn(BaseModel):
    email: str
    password: str


class ProfileIn(BaseModel):
    name: str | None = Field(default=None, max_length=80)
    bio: str | None = Field(default=None, max_length=500)
    home_city: str | None = Field(default=None, max_length=80)
    interests: list[str] | None = None


class PlanRequest(BaseModel):
    prompt: str = Field(min_length=3, max_length=1500)
    days: int | None = Field(default=None, ge=1, le=21)
    budget: int | None = Field(default=None, ge=0)
    travellers: int | None = Field(default=None, ge=1, le=30)
    start_date: date | None = None
    interests: list[str] = []
    trip_type: Literal["solo", "friends", "open"] | None = None


class TripIn(BaseModel):
    title: str = Field(min_length=1, max_length=140)
    destination: str = Field(min_length=1, max_length=140)
    start_date: date | None = None
    end_date: date | None = None
    budget: int | None = Field(default=None, ge=0)
    currency: str = "INR"
    travellers: int = Field(default=1, ge=1, le=30)
    is_public: bool = False
    discoverable: bool = False
    trip_type: Literal["solo", "friends", "open"] = "friends"
    max_members: int = Field(default=6, ge=1, le=30)
    description: str = Field(default="", max_length=2000)
    interests: list[str] = []
    plan: dict | None = None


class TripPatch(BaseModel):
    title: str | None = Field(default=None, max_length=140)
    destination: str | None = Field(default=None, max_length=140)
    start_date: date | None = None
    end_date: date | None = None
    budget: int | None = Field(default=None, ge=0)
    travellers: int | None = Field(default=None, ge=1, le=30)
    is_public: bool | None = None
    discoverable: bool | None = None
    trip_type: Literal["solo", "friends", "open"] | None = None
    max_members: int | None = Field(default=None, ge=1, le=30)
    description: str | None = Field(default=None, max_length=2000)
    interests: list[str] | None = None
    plan: dict | None = None


class ReplanIn(BaseModel):
    instruction: str = Field(min_length=2, max_length=800)


class JoinRequestIn(BaseModel):
    message: str = Field(default="", max_length=600)


class ReportIn(BaseModel):
    reason: str = Field(default="", max_length=600)


class CaptionIn(BaseModel):
    caption: str = Field(max_length=400)


class ChecklistIn(BaseModel):
    text: str = Field(min_length=1, max_length=200)
    category: str = Field(default="todo", pattern="^(packing|booking|todo)$")
    assignee_id: str | None = None
    stop_day: int | None = Field(default=None, ge=1, le=60)
    stop_name: str = Field(default="", max_length=200)


class ChecklistPatch(BaseModel):
    text: str | None = Field(default=None, min_length=1, max_length=200)
    category: str | None = Field(default=None, pattern="^(packing|booking|todo)$")
    assignee_id: str | None = None
    done: bool | None = None


class ExpenseIn(BaseModel):
    scope: Literal["group", "personal", "deposit", "withdrawal"] = "group"
    percentages: dict[str, float] | None = None
    request_id: str | None = Field(default=None, pattern=r"^[a-zA-Z0-9_-]{8,34}$")
    title: str = Field(min_length=1, max_length=140)
    amount: float = Field(gt=0, le=10_000_000)
    category: str = Field(default="other", max_length=24)
    paid_by: str | None = None  # defaults to the caller
    split_between: list[str] = []  # equal split; empty = all members
    shares: dict[str, float] | None = None  # custom split; must add up to amount


class SettlementIn(BaseModel):
    to_user: str
    amount: float = Field(gt=0, le=10_000_000)


class MessageIn(BaseModel):
    text: str = Field(min_length=1, max_length=2000)


class ProposalIn(BaseModel):
    instruction: str = Field(min_length=2, max_length=800)
    plan: dict | None = None  # ready-made plan (e.g. rain backup); skips the AI call


class VoteIn(BaseModel):
    yes: bool


class DecideIn(BaseModel):
    apply: bool


class InvitationIn(BaseModel):
    user_id: str
    message: str = Field(default="", max_length=600)


class ContactIn(BaseModel):
    name: str = Field(min_length=1, max_length=80)
    phone: str = Field(min_length=5, max_length=24)
    relation: str = Field(default="", max_length=40)


class CheckInIn(BaseModel):
    trip_id: str | None = None
    lat: float | None = None
    lon: float | None = None
    note: str = Field(default="", max_length=400)
    status: str = Field(default="ok", pattern="^(ok|sos)$")


class ChatTurn(BaseModel):
    role: str = Field(pattern="^(user|assistant)$")
    text: str = Field(min_length=1, max_length=2000)


class AssistantIn(BaseModel):
    messages: list[ChatTurn] = Field(min_length=1, max_length=30)


class StopActionIn(BaseModel):
    journey_version: str | None = Field(default=None, max_length=64)
    lat: float | None = None
    lon: float | None = None


class StopPatch(BaseModel):
    rating: int | None = Field(default=None, ge=1, le=5)
    note: str | None = Field(default=None, max_length=280)


class InsertStopIn(BaseModel):
    after_index: int = Field(ge=-1, le=60)
    name: str = Field(min_length=1, max_length=200)
    lat: float = Field(ge=-90, le=90)
    lon: float = Field(ge=-180, le=180)
    group: str = Field(default="worth", pattern="^(worth|food|practical)$")


class AudienceIn(BaseModel):
    recipient_ids: list[str] = Field(default_factory=list, max_length=100)
    category: Literal["people", "group", "scenery", "document", "private", "unreviewed"] = "people"
    export_allowed: bool = False
    expected_version: int | None = Field(default=None, ge=1)
    reason: str | None = Field(default=None, max_length=32)
    caption: str | None = Field(default=None, max_length=400)


class BulkAudienceIn(BaseModel):
    photo_ids: list[str] = Field(min_length=1, max_length=100)
    recipient_ids: list[str] = Field(default_factory=list, max_length=100)
    category: Literal["people", "group", "scenery", "document", "private", "unreviewed"] = "people"
    export_allowed: bool = False
    expected_versions: dict[str, int] = Field(default_factory=dict)
    reason: str | None = Field(default=None, max_length=32)


class FeedbackIn(BaseModel):
    action: Literal["hide", "unhide", "wrong_tag", "request_review", "favorite", "unfavorite"]
    note: str = Field(default="", max_length=400)


class AlbumPatchIn(BaseModel):
    style: Literal["", "pine_paper", "ocean_sand", "ink_amber"] | None = None
    cover_photo_id: str | None = None
    clear_cover: bool = False
    manual_order: list[str] | None = Field(default=None, max_length=500)


class AlbumLinkIn(BaseModel):
    rotate: bool = False


class AlbumExportIn(BaseModel):
    allow_cloud_text: bool = False
