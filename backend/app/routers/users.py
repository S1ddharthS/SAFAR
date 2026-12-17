from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.auth import create_token, current_user, hash_password, verify_password
from app.config import settings
from app.db import get_db
from app.models import Report, TripMember, User
from app.schemas import LoginIn, ProfileIn, RegisterIn, ReportIn
from app.serializers import user_private, user_public

router = APIRouter(tags=["users"])


@router.post("/auth/register")
def register(body: RegisterIn, db: Session = Depends(get_db)):
    if db.query(User).filter(User.email == body.email).first():
        raise HTTPException(status.HTTP_409_CONFLICT, "An account with this email already exists")
    user = User(name=body.name.strip(), email=body.email, password_hash=hash_password(body.password))
    db.add(user)
    db.commit()
    return {"token": create_token(user.id), "user": user_private(user)}


_DEMO_EMAILS = {"arjun@safar.app", "priya@safar.app", "rohan@safar.app", "ananya@safar.app"}


@router.post("/auth/login")
def login(body: LoginIn, db: Session = Depends(get_db)):
    email = body.email.strip().lower()
    if email in _DEMO_EMAILS and not settings.allow_demo_accounts:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Demo accounts are disabled in this environment")
    user = db.query(User).filter(User.email == email).first()
    if user is None or not verify_password(body.password, user.password_hash):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Wrong email or password")
    return {"token": create_token(user.id), "user": user_private(user)}


@router.get("/me")
def me(user: User = Depends(current_user)):
    return user_private(user)


@router.patch("/me")
def update_me(body: ProfileIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    if body.name is not None and body.name.strip():
        user.name = body.name.strip()
    if body.bio is not None:
        user.bio = body.bio.strip()
    if body.home_city is not None:
        user.home_city = body.home_city.strip()
    if body.interests is not None:
        user.interests = [i.strip().lower() for i in body.interests if i.strip()][:20]
    db.add(user)
    db.commit()
    return user_private(user)


@router.get("/users/{user_id}")
def public_profile(user_id: str, _: User = Depends(current_user), db: Session = Depends(get_db)):
    user = db.get(User, user_id)
    if user is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "User not found")
    trips = db.query(TripMember).filter(TripMember.user_id == user_id).count()
    return user_public(user, trip_count=trips)


@router.post("/users/{user_id}/report")
def report_user(user_id: str, body: ReportIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    if db.get(User, user_id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "User not found")
    db.add(Report(reporter_id=user.id, reported_user_id=user_id, reason=body.reason))
    db.commit()
    return {"ok": True, "message": "Thanks. The report has been recorded."}
