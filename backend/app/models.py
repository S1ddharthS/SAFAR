import uuid
from datetime import date, datetime, timezone

from sqlalchemy import (
    JSON,
    Boolean,
    Date,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    LargeBinary,
    String,
    Text,
    UniqueConstraint,
    false,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db import Base


def new_id() -> str:
    return uuid.uuid4().hex


def utcnow() -> datetime:
    return datetime.now(timezone.utc).replace(tzinfo=None)


class User(Base):
    __tablename__ = "users"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    name: Mapped[str] = mapped_column(String(80))
    email: Mapped[str] = mapped_column(String(160), unique=True, index=True)
    password_hash: Mapped[str] = mapped_column(String(100))
    bio: Mapped[str] = mapped_column(Text, default="")
    home_city: Mapped[str] = mapped_column(String(80), default="")
    interests: Mapped[list] = mapped_column(JSON, default=list)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)


class TravelDocument(Base):
    __tablename__ = "travel_documents"
    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"))
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    title: Mapped[str] = mapped_column(String(120))
    mime: Mapped[str] = mapped_column(String(32))
    shared: Mapped[bool] = mapped_column(Boolean, default=False)
    reminder: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)

    @property
    def path(self):
        return f"documents/{self.trip_id}/{self.id}"


class Trip(Base):
    coordination: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    __tablename__ = "trips"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    owner_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    title: Mapped[str] = mapped_column(String(140))
    destination: Mapped[str] = mapped_column(String(140), index=True)
    region: Mapped[str] = mapped_column(String(140), default="")
    start_date: Mapped[date | None] = mapped_column(Date, nullable=True)
    end_date: Mapped[date | None] = mapped_column(Date, nullable=True)
    budget: Mapped[int | None] = mapped_column(Integer, nullable=True)
    currency: Mapped[str] = mapped_column(String(8), default="INR")
    travellers: Mapped[int] = mapped_column(Integer, default=1)
    is_public: Mapped[bool] = mapped_column(Boolean, default=False, index=True)
    max_members: Mapped[int] = mapped_column(Integer, default=6)
    description: Mapped[str] = mapped_column(Text, default="")
    interests: Mapped[list] = mapped_column(JSON, default=list)
    plan_json: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    lon: Mapped[float | None] = mapped_column(Float, nullable=True)
    # Private trip that still shows up in other travellers' "going your way" matches.
    discoverable: Mapped[bool] = mapped_column(Boolean, default=False, server_default=false())
    # solo | friends | open. Drives the plan style and which tools the app shows.
    trip_type: Mapped[str] = mapped_column(String(10), default="friends", server_default="friends")
    # planned -> live (host taps "Start trip") -> ended
    status: Mapped[str] = mapped_column(String(8), default="planned", server_default="planned")
    started_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    ended_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    album_revision: Mapped[int] = mapped_column(Integer, default=1, server_default="1")
    # Stock cover (Unsplash / Wikipedia) shown until members have permitted photos.
    cover_image_url: Mapped[str] = mapped_column(String(600), default="", server_default="")
    cover_credit: Mapped[str] = mapped_column(String(200), default="", server_default="")
    cover_source: Mapped[str] = mapped_column(String(16), default="", server_default="")  # unsplash|wikipedia|none
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)

    owner: Mapped[User] = relationship()
    members: Mapped[list["TripMember"]] = relationship(
        back_populates="trip", cascade="all, delete-orphan"
    )


class TripMember(Base):
    __tablename__ = "trip_members"
    __table_args__ = (UniqueConstraint("trip_id", "user_id"),)

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    role: Mapped[str] = mapped_column(String(16), default="member")  # owner | member
    independent: Mapped[bool] = mapped_column(Boolean, default=False, server_default="false")
    joined_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)
    last_read_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)  # trip chat

    trip: Mapped[Trip] = relationship(back_populates="members")
    user: Mapped[User] = relationship()


class JoinRequest(Base):
    __tablename__ = "join_requests"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    message: Mapped[str] = mapped_column(Text, default="")
    status: Mapped[str] = mapped_column(String(16), default="pending")  # pending|approved|declined
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)

    trip: Mapped[Trip] = relationship()
    user: Mapped[User] = relationship()


class Invite(Base):
    __tablename__ = "invites"

    code: Mapped[str] = mapped_column(String(12), primary_key=True)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    expires_at: Mapped[datetime] = mapped_column(DateTime)

    trip: Mapped[Trip] = relationship()


class Photo(Base):
    __tablename__ = "photos"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    file_path: Mapped[str] = mapped_column(String(255))  # private raw object key
    display_path: Mapped[str] = mapped_column(String(255), default="", server_default="")  # stripped display key
    thumb_path: Mapped[str] = mapped_column(String(255))  # stripped thumb key
    original_name: Mapped[str] = mapped_column(String(255), default="")
    taken_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow, index=True)
    time_source: Mapped[str] = mapped_column(String(16), default="upload")  # exif|client|upload
    lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    lon: Mapped[float | None] = mapped_column(Float, nullable=True)
    location_source: Mapped[str] = mapped_column(String(16), default="none")  # exif|device|trip|none
    place_name: Mapped[str] = mapped_column(String(160), default="")
    width: Mapped[int] = mapped_column(Integer, default=0)
    height: Mapped[int] = mapped_column(Integer, default=0)

    # Personal album access & review lifecycle
    state: Mapped[str] = mapped_column(String(16), default="pending", server_default="pending", index=True)
    # pending | approved | private | suspended | quarantined
    category: Mapped[str] = mapped_column(String(24), default="unreviewed", server_default="unreviewed")
    # people | group | scenery | document | private | unreviewed
    export_allowed: Mapped[bool] = mapped_column(Boolean, default=False, server_default=false())
    analysis_version: Mapped[int] = mapped_column(Integer, default=0, server_default="0")
    version: Mapped[int] = mapped_column(Integer, default=1, server_default="1")
    deleted_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    batch_id: Mapped[str] = mapped_column(String(32), default="", server_default="", index=True)
    suggested_audience: Mapped[list] = mapped_column(JSON, default=list)
    suggested_bucket: Mapped[str] = mapped_column(String(32), default="check_these", server_default="check_these")
    suspend_reason: Mapped[str] = mapped_column(String(200), default="", server_default="")

    # Local vision analysis
    analyzed: Mapped[bool] = mapped_column(Boolean, default=False)
    sharpness: Mapped[float] = mapped_column(Float, default=0.0)
    brightness: Mapped[float] = mapped_column(Float, default=0.0)
    is_blurry: Mapped[bool] = mapped_column(Boolean, default=False)
    aesthetic: Mapped[float] = mapped_column(Float, default=5.0)
    tags: Mapped[list] = mapped_column(JSON, default=list)
    embedding: Mapped[bytes | None] = mapped_column(LargeBinary, nullable=True)

    caption: Mapped[str] = mapped_column(Text, default="")
    # Set when the photo was added from a place on the live journey.
    stop_day: Mapped[int | None] = mapped_column(Integer, nullable=True)
    stop_index: Mapped[int | None] = mapped_column(Integer, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)

    user: Mapped[User] = relationship()
    grants: Mapped[list["PhotoGrant"]] = relationship(cascade="all, delete-orphan")

    @property
    def uploader_id(self) -> str:
        return self.user_id

    @property
    def deleted(self) -> bool:
        return self.deleted_at is not None


class PhotoGrant(Base):
    __tablename__ = "photo_grants"
    __table_args__ = (
        UniqueConstraint("photo_id", "member_id", name="uq_photo_grant"),
        Index("ix_photo_grants_member_photo", "member_id", "photo_id"),
    )

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    photo_id: Mapped[str] = mapped_column(ForeignKey("photos.id", ondelete="CASCADE"), index=True)
    member_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    reason: Mapped[str] = mapped_column(String(32), default="manual", server_default="manual")
    confirmed_by: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    confirmed_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)


class PhotoPreference(Base):
    __tablename__ = "photo_preferences"
    __table_args__ = (UniqueConstraint("member_id", "photo_id", name="uq_photo_preference"),)

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    member_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    photo_id: Mapped[str] = mapped_column(ForeignKey("photos.id", ondelete="CASCADE"), index=True)
    hidden: Mapped[bool] = mapped_column(Boolean, default=False, server_default=false())
    favorite: Mapped[bool] = mapped_column(Boolean, default=False, server_default=false())
    updated_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)


class PhotoFeedback(Base):
    __tablename__ = "photo_feedback"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    photo_id: Mapped[str] = mapped_column(ForeignKey("photos.id", ondelete="CASCADE"), index=True)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    reporter_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    kind: Mapped[str] = mapped_column(String(24))  # hide | wrong_tag | request_review
    note: Mapped[str] = mapped_column(String(400), default="", server_default="")
    resolved_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)


class AlbumEdition(Base):
    __tablename__ = "album_editions"
    __table_args__ = (UniqueConstraint("trip_id", "member_id", name="uq_album_edition"),)

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    member_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    active_revision: Mapped[int] = mapped_column(Integer, default=0, server_default="0")
    state: Mapped[str] = mapped_column(String(20), default="queued", server_default="queued")
    # queued | working | ready | empty | stale | revoked | failed
    stage: Mapped[str] = mapped_column(String(120), default="Queued", server_default="Queued")
    progress: Mapped[int] = mapped_column(Integer, default=0, server_default="0")
    manifest_json: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    cover_override_id: Mapped[str | None] = mapped_column(String(32), nullable=True)
    style_choice: Mapped[str] = mapped_column(String(24), default="", server_default="")
    manual_order: Mapped[list | None] = mapped_column(JSON, nullable=True)
    error: Mapped[str] = mapped_column(Text, default="", server_default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)

    member: Mapped[User] = relationship()


class AlbumLink(Base):
    __tablename__ = "album_links"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    opaque_id: Mapped[str] = mapped_column(String(64), unique=True, index=True)
    edition_id: Mapped[str] = mapped_column(ForeignKey("album_editions.id", ondelete="CASCADE"), index=True)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    recipient_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    expires_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)


class AlbumJob(Base):
    __tablename__ = "album_jobs"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    job_key: Mapped[str] = mapped_column(String(128), unique=True, index=True)
    task: Mapped[str] = mapped_column(String(32), index=True)  # generate_edition | render_export | analyze_photo
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    member_id: Mapped[str | None] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=True, index=True)
    revision: Mapped[int] = mapped_column(Integer, default=1, server_default="1")
    payload_json: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    status: Mapped[str] = mapped_column(String(16), default="queued", server_default="queued", index=True)
    # queued | working | done | failed | cancelled
    attempts: Mapped[int] = mapped_column(Integer, default=0, server_default="0")
    max_attempts: Mapped[int] = mapped_column(Integer, default=3, server_default="3")
    available_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow, index=True)
    lease_until: Mapped[datetime | None] = mapped_column(DateTime, nullable=True, index=True)
    error_code: Mapped[str] = mapped_column(String(64), default="", server_default="")
    error_message: Mapped[str] = mapped_column(Text, default="", server_default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)


class AlbumExport(Base):
    __tablename__ = "album_exports"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    edition_id: Mapped[str] = mapped_column(ForeignKey("album_editions.id", ondelete="CASCADE"), index=True)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    member_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    revision: Mapped[int] = mapped_column(Integer)
    status: Mapped[str] = mapped_column(String(16), default="queued", server_default="queued")
    # queued | working | ready | failed | revoked
    file_path: Mapped[str] = mapped_column(String(255), default="", server_default="")
    manifest_json: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    error: Mapped[str] = mapped_column(Text, default="", server_default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)


class TripFaceProfile(Base):
    __tablename__ = "trip_face_profiles"
    __table_args__ = (UniqueConstraint("trip_id", "member_id", name="uq_trip_face_profile"),)

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    member_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    consent_version: Mapped[str] = mapped_column(String(32), default="v1")
    encrypted_template: Mapped[bytes] = mapped_column(LargeBinary)
    model_version: Mapped[str] = mapped_column(String(64))
    expires_at: Mapped[datetime] = mapped_column(DateTime)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)


class Album(Base):
    """Legacy shared album table (kept only for migration/retirement compatibility)."""

    __tablename__ = "albums"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    status: Mapped[str] = mapped_column(String(16), default="retired")
    stage: Mapped[str] = mapped_column(String(120), default="Retired")
    progress: Mapped[int] = mapped_column(Integer, default=0)
    title: Mapped[str] = mapped_column(String(160), default="")
    subtitle: Mapped[str] = mapped_column(String(240), default="")
    album_json: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    error: Mapped[str] = mapped_column(Text, default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)


class GeoCache(Base):
    __tablename__ = "geo_cache"

    key: Mapped[str] = mapped_column(String(255), primary_key=True)
    lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    lon: Mapped[float | None] = mapped_column(Float, nullable=True)
    label: Mapped[str] = mapped_column(String(255), default="")


class Report(Base):
    __tablename__ = "reports"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    reporter_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    reported_user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    reason: Mapped[str] = mapped_column(Text, default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)


# --------------------------------------------------------------------------- notifications & checklist


class Notification(Base):
    __tablename__ = "notifications"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    trip_id: Mapped[str | None] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), nullable=True)
    kind: Mapped[str] = mapped_column(String(32))
    title: Mapped[str] = mapped_column(String(160))
    body: Mapped[str] = mapped_column(Text, default="")
    link: Mapped[str] = mapped_column(String(200), default="")
    dedupe_key: Mapped[str | None] = mapped_column(String(128), unique=True, nullable=True)
    read_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow, index=True)


class ChecklistItem(Base):
    __tablename__ = "checklist_items"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    text: Mapped[str] = mapped_column(String(200))
    category: Mapped[str] = mapped_column(String(16), default="todo")  # packing|booking|todo
    assignee_id: Mapped[str | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"), nullable=True)
    done: Mapped[bool] = mapped_column(Boolean, default=False)
    done_by: Mapped[str | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"), nullable=True)
    # Optional: show this item when the group is at a given place of the plan.
    stop_day: Mapped[int | None] = mapped_column(Integer, nullable=True)
    stop_name: Mapped[str] = mapped_column(String(200), default="", server_default="")
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)


# --------------------------------------------------------------------------- expenses


class Expense(Base):
    scope: Mapped[str] = mapped_column(String(16), default="group", server_default="group")
    request_key: Mapped[str | None] = mapped_column(String(100), nullable=True, unique=True)
    __tablename__ = "expenses"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    paid_by: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    amount: Mapped[float] = mapped_column(Float)
    title: Mapped[str] = mapped_column(String(140))
    category: Mapped[str] = mapped_column(String(24), default="other")
    is_settlement: Mapped[bool] = mapped_column(Boolean, default=False)
    spent_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)

    shares: Mapped[list["ExpenseShare"]] = relationship(cascade="all, delete-orphan")


class ExpenseShare(Base):
    __tablename__ = "expense_shares"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    expense_id: Mapped[str] = mapped_column(ForeignKey("expenses.id", ondelete="CASCADE"), index=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    amount: Mapped[float] = mapped_column(Float)


# --------------------------------------------------------------------------- chat & proposals


class Message(Base):
    __tablename__ = "messages"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    user_id: Mapped[str | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"), nullable=True)
    text: Mapped[str] = mapped_column(Text)
    kind: Mapped[str] = mapped_column(String(16), default="text")  # text|system
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow, index=True)

    user: Mapped[User | None] = relationship()


class Proposal(Base):
    __tablename__ = "proposals"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    instruction: Mapped[str] = mapped_column(Text)
    change_summary: Mapped[list] = mapped_column(JSON, default=list)
    proposed_plan: Mapped[dict] = mapped_column(JSON)
    status: Mapped[str] = mapped_column(String(16), default="open")  # open|applied|rejected
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)
    decided_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)

    author: Mapped[User] = relationship()
    votes: Mapped[list["Vote"]] = relationship(cascade="all, delete-orphan")


class Vote(Base):
    __tablename__ = "votes"
    __table_args__ = (UniqueConstraint("proposal_id", "user_id"),)

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    proposal_id: Mapped[str] = mapped_column(ForeignKey("proposals.id", ondelete="CASCADE"), index=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    yes: Mapped[bool] = mapped_column(Boolean)


# --------------------------------------------------------------------------- matching invitations


class TripInvitation(Base):
    __tablename__ = "trip_invitations"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    from_user: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    to_user: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    message: Mapped[str] = mapped_column(Text, default="")
    status: Mapped[str] = mapped_column(String(16), default="pending")  # pending|accepted|declined
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)

    trip: Mapped[Trip] = relationship()
    sender: Mapped[User] = relationship(foreign_keys=[from_user])


class MatchNotice(Base):
    """Remembers which trip pairs were already announced to each other."""

    __tablename__ = "match_notices"
    __table_args__ = (UniqueConstraint("trip_a", "trip_b"),)

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    trip_a: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"))
    trip_b: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"))


# --------------------------------------------------------------------------- safety


class EmergencyContact(Base):
    __tablename__ = "emergency_contacts"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    name: Mapped[str] = mapped_column(String(80))
    phone: Mapped[str] = mapped_column(String(24))
    relation: Mapped[str] = mapped_column(String(40), default="")


class CheckIn(Base):
    __tablename__ = "check_ins"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    trip_id: Mapped[str | None] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), nullable=True, index=True)
    lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    lon: Mapped[float | None] = mapped_column(Float, nullable=True)
    note: Mapped[str] = mapped_column(Text, default="")
    status: Mapped[str] = mapped_column(String(8), default="ok")  # ok|sos
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)

    user: Mapped[User] = relationship()


class PlaceImage(Base):
    """Cached photo lookup for a plan place or day town. An empty url means "nothing found"."""

    __tablename__ = "place_images"

    key: Mapped[str] = mapped_column(String(300), primary_key=True)
    url: Mapped[str] = mapped_column(String(600), default="")
    credit: Mapped[str] = mapped_column(String(200), default="")
    title: Mapped[str] = mapped_column(String(200), default="")
    source: Mapped[str] = mapped_column(String(16), default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)


class StopVisit(Base):
    """One traveller's progress at one place of the plan during a live trip."""

    __tablename__ = "stop_visits"
    __table_args__ = (UniqueConstraint("trip_id", "user_id", "day", "item_index", name="uq_stop_visit"),)

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=new_id)
    trip_id: Mapped[str] = mapped_column(ForeignKey("trips.id", ondelete="CASCADE"), index=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    day: Mapped[int] = mapped_column(Integer)
    item_index: Mapped[int] = mapped_column(Integer)
    item_name: Mapped[str] = mapped_column(String(200), default="")
    status: Mapped[str] = mapped_column(String(8), default="on_way")  # on_way|reached|left|skipped
    via_host: Mapped[bool] = mapped_column(Boolean, default=False, server_default="false")
    went_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    reached_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    left_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    rating: Mapped[int | None] = mapped_column(Integer, nullable=True)
    note: Mapped[str] = mapped_column(String(280), default="")
    updated_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)

    user: Mapped[User] = relationship()
