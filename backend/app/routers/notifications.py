"""In-app notification inbox."""

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.auth import current_user
from app.db import get_db
from app.models import Notification, User, utcnow
from app.serializers import iso

router = APIRouter(tags=["notifications"])


def _out(n: Notification) -> dict:
    return {
        "id": n.id,
        "kind": n.kind,
        "title": n.title,
        "body": n.body,
        "link": n.link,
        "trip_id": n.trip_id,
        "read": n.read_at is not None,
        "created_at": iso(n.created_at),
    }


@router.get("/me/notifications")
def my_notifications(user: User = Depends(current_user), db: Session = Depends(get_db)):
    q = db.query(Notification).filter(Notification.user_id == user.id)
    items = q.order_by(Notification.created_at.desc()).limit(60).all()
    unread = q.filter(Notification.read_at.is_(None)).count()
    return {"items": [_out(n) for n in items], "unread": unread}


@router.post("/me/notifications/read-all")
def read_all(user: User = Depends(current_user), db: Session = Depends(get_db)):
    now = utcnow()
    db.query(Notification).filter(Notification.user_id == user.id, Notification.read_at.is_(None)).update(
        {Notification.read_at: now}
    )
    db.commit()
    return {"unread": 0}


@router.post("/notifications/{notification_id}/read")
def read_one(notification_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    n = db.get(Notification, notification_id)
    if n is None or n.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Notification not found")
    if n.read_at is None:
        n.read_at = utcnow()
        db.commit()
    return _out(n)
