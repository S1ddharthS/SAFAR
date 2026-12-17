"""In-app notifications and trip chat system messages."""

from collections.abc import Iterable

from sqlalchemy.orm import Session

from app.models import Message, Notification, Trip


def notify(
    db: Session,
    user_ids: Iterable[str],
    kind: str,
    title: str,
    body: str = "",
    trip_id: str | None = None,
    link: str = "",
    actor_id: str | None = None,
    dedupe_prefix: str | None = None,
) -> None:
    """Queue a notification for each user (except the actor). Caller commits."""
    for uid in dict.fromkeys(user_ids):
        if not uid or uid == actor_id:
            continue
        dedupe_key = f"{dedupe_prefix}:{uid}"[:128] if dedupe_prefix else None
        if dedupe_key and db.query(Notification.id).filter(Notification.dedupe_key == dedupe_key).first():
            continue
        db.add(
            Notification(
                user_id=uid,
                trip_id=trip_id,
                kind=kind,
                title=title[:160],
                body=body,
                link=link,
                dedupe_key=dedupe_key,
            )
        )


def notify_trip(
    db: Session,
    trip: Trip,
    kind: str,
    title: str,
    body: str = "",
    link: str = "",
    actor_id: str | None = None,
    dedupe_prefix: str | None = None,
):
    notify(
        db,
        [m.user_id for m in trip.members if kind == "sos" or
         not (trip.coordination or {}).get("quiet", {}).get(m.user_id)],
        kind,
        title,
        body,
        trip.id,
        link or f"/trip/{trip.id}",
        actor_id,
        dedupe_prefix=dedupe_prefix,
    )


def system_message(db: Session, trip_id: str, text: str) -> None:
    """Grey line in the trip chat, e.g. 'Priya joined the trip'. Caller commits."""
    db.add(Message(trip_id=trip_id, user_id=None, text=text, kind="system"))
