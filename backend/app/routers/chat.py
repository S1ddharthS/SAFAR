"""Trip group chat (polling-based)."""

from datetime import datetime

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session

from app.auth import current_user, membership, require_member
from app.db import get_db
from app.models import Message, User, utcnow
from app.schemas import MessageIn
from app.serializers import iso

router = APIRouter(tags=["chat"])


def _out(m: Message) -> dict:
    return {
        "id": m.id,
        "kind": m.kind,
        "text": m.text,
        "user": {"id": m.user.id, "name": m.user.name} if m.user else None,
        "created_at": iso(m.created_at),
    }


@router.get("/trips/{trip_id}/messages")
def list_messages(
    trip_id: str,
    after: datetime | None = Query(default=None),
    limit: int = Query(default=60, ge=1, le=200),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    require_member(db, trip_id, user)
    q = db.query(Message).filter(Message.trip_id == trip_id)
    if after is not None:
        rows = q.filter(Message.created_at > after.replace(tzinfo=None)).order_by(Message.created_at).limit(limit).all()
    else:
        rows = list(reversed(q.order_by(Message.created_at.desc()).limit(limit).all()))
    return [_out(m) for m in rows]


@router.post("/trips/{trip_id}/messages", status_code=201)
def send_message(trip_id: str, body: MessageIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, trip_id, user)
    text = body.text.strip()
    if not text:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Message is empty")
    msg = Message(trip_id=trip_id, user_id=user.id, text=text)
    db.add(msg)
    member = membership(db, trip_id, user.id)
    member.last_read_at = utcnow()
    db.commit()
    db.refresh(msg)
    return _out(msg)


@router.post("/trips/{trip_id}/messages/read")
def mark_read(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    require_member(db, trip_id, user)
    membership(db, trip_id, user.id).last_read_at = utcnow()
    db.commit()
    return {"unread": 0}
