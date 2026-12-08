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
) -> None:
    """Queue a notification for each user (except the actor). Caller commits."""
    for uid in dict.fromkeys(user_ids):
        if uid and uid != actor_id:
            db.add(Notification(user_id=uid, trip_id=trip_id, kind=kind, title=title[:160], body=body, link=link))


def notify_trip(db: Session, trip: Trip, kind: str, title: str, body: str = "", link: str = "", actor_id: str | None = None):
    notify(db, [m.user_id for m in trip.members], kind, title, body, trip.id, link or f"/trip/{trip.id}", actor_id)


def system_message(db: Session, trip_id: str, text: str) -> None:
    """Grey line in the trip chat, e.g. 'Priya joined the trip'. Caller commits."""
    db.add(Message(trip_id=trip_id, user_id=None, text=text, kind="system"))
