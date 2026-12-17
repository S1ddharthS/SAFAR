"""Group decisions: AI plan changes are proposed, members vote, majority applies."""

import copy

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app import ai, pipelines
from app import trip_state
from app.auth import current_user, require_member
from app.db import get_db
from app.models import Proposal, Trip, User, Vote, utcnow
from app.notify import notify_trip, system_message
from app.schemas import DecideIn, ProposalIn, VoteIn
from app.serializers import iso, trip_detail

router = APIRouter(tags=["proposals"])


def change_summary(old: dict | None, new: dict) -> list[str]:
    """Human-readable list of what a new plan changes."""
    old = old or {}
    lines: list[str] = []
    old_days = {d.get("day"): d for d in old.get("days", [])}
    for day in new.get("days", []):
        n = day.get("day")
        before = old_days.pop(n, None)
        if before is None:
            lines.append(f"Day {n} added: {day.get('title', '')}")
            continue
        if before.get("title") != day.get("title"):
            lines.append(f"Day {n} is now \"{day.get('title')}\" (was \"{before.get('title')}\")")
        old_names = {i.get("name") for i in before.get("items", [])}
        new_names = {i.get("name") for i in day.get("items", [])}
        added, removed = sorted(new_names - old_names), sorted(old_names - new_names)
        if added:
            lines.append(f"Day {n} adds: {', '.join(added[:4])}")
        if removed:
            lines.append(f"Day {n} drops: {', '.join(removed[:4])}")
    for n in sorted(k for k in old_days if k is not None):
        lines.append(f"Day {n} removed")
    old_stays = {s.get("name") for s in old.get("stays", [])}
    new_stays = {s.get("name") for s in new.get("stays", [])}
    if old_stays != new_stays and new_stays:
        lines.append(f"Stays: {', '.join(sorted(new_stays)[:3])}")
    old_total = (old.get("budget_breakdown") or {}).get("total")
    new_total = (new.get("budget_breakdown") or {}).get("total")
    if old_total and new_total and old_total != new_total:
        diff = new_total - old_total
        lines.append(f"Budget {'+' if diff > 0 else '−'}₹{abs(diff):,} (now ₹{new_total:,})")
    return lines or ["Small wording changes only"]


def _tally(p: Proposal, members: int) -> dict:
    yes = sum(1 for v in p.votes if v.yes)
    no = sum(1 for v in p.votes if not v.yes)
    return {"yes": yes, "no": no, "members": members, "needed": members // 2 + 1}


def _out(p: Proposal, trip: Trip, viewer_id: str, with_plan: bool = False) -> dict:
    mine = next((v.yes for v in p.votes if v.user_id == viewer_id), None)
    data = {
        "id": p.id,
        "trip_id": p.trip_id,
        "instruction": p.instruction,
        "change_summary": p.change_summary or [],
        "status": p.status,
        "author": {"id": p.author.id, "name": p.author.name},
        "votes": _tally(p, len(trip.members)),
        "my_vote": mine,
        "created_at": iso(p.created_at),
        "decided_at": iso(p.decided_at),
    }
    if with_plan:
        data["proposed_plan"] = p.proposed_plan
    return data


def _apply(db: Session, trip: Trip, p: Proposal, background: BackgroundTasks) -> None:
    trip.plan_json = p.proposed_plan
    p.status = "applied"
    p.decided_at = utcnow()
    system_message(db, trip.id, f"✅ Plan updated: {p.instruction}")
    notify_trip(db, trip, "proposal_applied", "Plan updated", p.instruction, link=f"/trip/{trip.id}/plan")
    background.add_task(pipelines.verify_plan_locations, trip.id)


def _reject(db: Session, trip: Trip, p: Proposal) -> None:
    p.status = "rejected"
    p.decided_at = utcnow()
    system_message(db, trip.id, f"❌ Change not accepted: {p.instruction}")


def _resolve(db: Session, trip: Trip, p: Proposal, background: BackgroundTasks) -> None:
    t = _tally(p, len(trip.members))
    if t["yes"] >= t["needed"]:
        _apply(db, trip, p, background)
    elif t["members"] - t["no"] < t["needed"]:  # can no longer pass
        _reject(db, trip, p)


@router.get("/trips/{trip_id}/proposals")
def list_proposals(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    rows = db.query(Proposal).filter(Proposal.trip_id == trip_id).order_by(Proposal.created_at.desc()).limit(30).all()
    rows.sort(key=lambda p: p.status != "open")
    return [_out(p, trip, user.id) for p in rows]


@router.get("/proposals/{proposal_id}")
def read_proposal(proposal_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    p = db.get(Proposal, proposal_id)
    if p is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Proposal not found")
    trip = require_member(db, p.trip_id, user)
    return _out(p, trip, user.id, with_plan=True)


@router.post("/trips/{trip_id}/proposals", status_code=201)
def create_proposal(
    trip_id: str,
    body: ProposalIn,
    background: BackgroundTasks,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    trip = require_member(db, trip_id, user)
    trip_state.require_active(trip)
    if not trip.plan_json:
        raise HTTPException(status.HTTP_409_CONFLICT, "This trip has no plan yet")
    if body.plan is not None:
        new_plan = copy.deepcopy(body.plan)
        new_plan["_meta"] = trip.plan_json.get("_meta", {})
    else:
        try:
            new_plan, _ = ai.replan_trip(trip.plan_json, body.instruction)
        except ai.AIUnavailable as exc:
            raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(exc))
    p = Proposal(
        trip_id=trip_id,
        created_by=user.id,
        instruction=body.instruction.strip(),
        change_summary=change_summary(trip.plan_json, new_plan),
        proposed_plan=new_plan,
    )
    p.votes = [Vote(user_id=user.id, yes=True)]
    db.add(p)
    db.flush()
    if len(trip.members) <= 1:
        _apply(db, trip, p, background)
    else:
        system_message(db, trip.id, f"🗳️ {user.name} proposed: {p.instruction}")
        notify_trip(db, trip, "proposal", f"{user.name} proposed a plan change", p.instruction,
                    link=f"/trip/{trip.id}/proposals", actor_id=user.id)
    db.commit()
    db.refresh(p)
    return {"proposal": _out(p, trip, user.id), "trip": trip_detail(db, trip, user.id)}


@router.post("/proposals/{proposal_id}/vote")
def vote(
    proposal_id: str,
    body: VoteIn,
    background: BackgroundTasks,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    p = db.get(Proposal, proposal_id)
    if p is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Proposal not found")
    trip = require_member(db, p.trip_id, user)
    trip_state.require_active(trip)
    if p.status != "open":
        raise HTTPException(status.HTTP_409_CONFLICT, f"This proposal is already {p.status}")
    existing = next((v for v in p.votes if v.user_id == user.id), None)
    if existing:
        existing.yes = body.yes
    else:
        p.votes.append(Vote(user_id=user.id, yes=body.yes))
    db.flush()
    _resolve(db, trip, p, background)
    db.commit()
    db.refresh(p)
    return _out(p, trip, user.id)


@router.post("/proposals/{proposal_id}/decide")
def decide(
    proposal_id: str,
    body: DecideIn,
    background: BackgroundTasks,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Host override: apply or close an open proposal."""
    p = db.get(Proposal, proposal_id)
    if p is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Proposal not found")
    trip = require_member(db, p.trip_id, user)
    trip_state.require_active(trip)
    if trip.owner_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only the host can decide")
    if p.status != "open":
        raise HTTPException(status.HTTP_409_CONFLICT, f"This proposal is already {p.status}")
    if body.apply:
        _apply(db, trip, p, background)
    else:
        _reject(db, trip, p)
    db.commit()
    db.refresh(p)
    return _out(p, trip, user.id)
