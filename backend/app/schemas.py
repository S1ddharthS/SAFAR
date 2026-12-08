"""Request bodies. Responses are plain dicts built in serializers.py."""

from datetime import date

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


class TripIn(BaseModel):
    title: str = Field(min_length=1, max_length=140)
    destination: str = Field(min_length=1, max_length=140)
    start_date: date | None = None
    end_date: date | None = None
    budget: int | None = Field(default=None, ge=0)
    currency: str = "INR"
    travellers: int = Field(default=1, ge=1, le=30)
    is_public: bool = False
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
