"""Shared expenses, balances and 'who owes whom'."""

import csv
import io

from fastapi import APIRouter, Depends, HTTPException, Response, status
from sqlalchemy.orm import Session

from app import money, coordination
from app.auth import current_user, membership, require_member
from app.db import get_db
from app.models import Expense, ExpenseShare, Trip, User
from app.notify import notify
from app.schemas import ExpenseIn, SettlementIn
from app.serializers import iso

router = APIRouter(tags=["expenses"])

CATEGORIES = ["food", "stay", "transport", "activities", "shopping", "other"]


def _names(trip: Trip) -> dict[str, str]:
    return {m.user_id: m.user.name for m in trip.members}


def _out(e: Expense, names: dict[str, str]) -> dict:
    return {
        "id": e.id,
        "scope": e.scope,
        "title": e.title,
        "amount": e.amount,
        "category": e.category,
        "is_settlement": e.is_settlement,
        "paid_by": {"id": e.paid_by, "name": names.get(e.paid_by, "Former member")},
        "shares": [{"user_id": s.user_id, "name": names.get(s.user_id, "Former member"), "amount": s.amount} for s in e.shares],
        "spent_at": iso(e.spent_at),
        "created_by": e.created_by,
    }


def _expenses(db: Session, trip_id: str) -> list[Expense]:
    return db.query(Expense).filter(Expense.trip_id == trip_id, Expense.scope == "group").order_by(Expense.spent_at.desc()).all()


@router.get("/trips/{trip_id}/expenses")
def list_expenses(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    names = _names(trip)
    rows = db.query(Expense).filter(Expense.trip_id == trip_id,
            (Expense.scope != "personal") | (Expense.created_by == user.id)).order_by(Expense.spent_at.desc())
    return {"categories": CATEGORIES, "items": [_out(e, names) for e in rows]}


@router.post("/trips/{trip_id}/expenses", status_code=201)
def add_expense(trip_id: str, body: ExpenseIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    key = f"{trip_id}:{user.id}:{body.request_id}" if body.request_id else None
    from app.routers.live import _lock_journey
    _lock_journey(db, trip)
    if key:
        previous = db.query(Expense).filter_by(request_key=key).first()
        if previous:
            return _out(previous, _names(trip))
    member_ids = [m.user_id for m in trip.members]
    paid_by = body.paid_by or user.id
    if paid_by not in member_ids:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Payer must be in the trip")
    if body.scope != "group":
        paid_by = user.id
        shares = {}
        if body.scope == "withdrawal":
            if user.id != trip.owner_id:
                raise HTTPException(403, "Only the organiser can spend group funds")
            if round(body.amount, 2) > _funds(db, trip_id):
                raise HTTPException(409, "Insufficient shared funds")
    elif body.percentages is not None:
        pct = body.percentages
        if (not pct or any(k not in member_ids or not 0 <= v <= 100 for k,v in pct.items())
                or abs(sum(pct.values()) - 100) > 0.0001):
            raise HTTPException(422, "Percentages must total 100")
        cents = round(body.amount * 100)
        parts = {uid: int(cents * share / 100) for uid, share in pct.items()}
        for uid in sorted(pct, key=lambda u: parts[u] - cents * pct[u] / 100)[:cents-sum(parts.values())]:
            parts[uid] += 1
        shares = {uid: n/100 for uid,n in parts.items() if n}
    elif body.shares:
        if any(uid not in member_ids for uid in body.shares):
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Everyone in the split must be in the trip")
        if any(v < 0 or not 0 <= v <= body.amount for v in body.shares.values()) or round(sum(round(v, 2) for v in body.shares.values()), 2) != round(body.amount, 2):
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Custom shares must add up to the amount")
        shares = {uid: round(v, 2) for uid, v in body.shares.items() if v > 0}
    else:
        between = body.split_between or member_ids
        if any(uid not in member_ids for uid in between):
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Everyone in the split must be in the trip")
        shares = money.split_equal(body.amount, list(dict.fromkeys(between)))
    expense = Expense(
        request_key=key,
        scope=body.scope,
        trip_id=trip_id,
        paid_by=paid_by,
        amount=round(body.amount, 2),
        title=body.title.strip(),
        category=body.category if body.category in CATEGORIES else "other",
        created_by=user.id,
    )
    expense.shares = [ExpenseShare(user_id=uid, amount=amt) for uid, amt in shares.items()]
    db.add(expense)
    names = _names(trip)
    notify(
        db,
        shares.keys(),
        "expense",
        f"{names[paid_by]} added {expense.title}",
        f"₹{expense.amount:,.0f} in {trip.title}",
        trip_id,
        f"/trip/{trip_id}/expenses",
        actor_id=user.id,
    )
    db.commit()
    db.refresh(expense)
    if body.scope != "personal":
        coordination.changed(trip_id)
    return _out(expense, names)


@router.delete("/expenses/{expense_id}", status_code=204)
def delete_expense(expense_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    expense = db.get(Expense, expense_id)
    if expense is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Expense not found")
    trip = require_member(db, expense.trip_id, user)
    if expense.scope == "personal" and user.id != expense.created_by:
        raise HTTPException(404, "Expense not found")
    if expense.scope in ("deposit", "withdrawal"):
        from app.routers.live import _lock_journey
        _lock_journey(db, trip)
        if expense.scope == "deposit" and _funds(db, trip.id) < expense.amount:
            raise HTTPException(409, "This contribution is already in use")
    if user.id not in (expense.created_by, trip.owner_id):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only whoever added it, or the host, can delete it")
    db.delete(expense)
    db.commit()


def _funds(db, trip_id):
    rows = db.query(Expense).filter(Expense.trip_id == trip_id, Expense.scope.in_(["deposit","withdrawal"]))
    return round(sum(e.amount if e.scope == "deposit" else -e.amount for e in rows), 2)


@router.get("/trips/{trip_id}/expenses/balances")
def get_balances(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    names = _names(trip)
    expenses = _expenses(db, trip_id)
    rows = [(e.paid_by, e.amount, {s.user_id: s.amount for s in e.shares}) for e in expenses]
    net = money.balances(rows)
    spent = [e for e in expenses if not e.is_settlement]
    spent.extend(db.query(Expense).filter_by(trip_id=trip_id, scope="withdrawal").all())
    total = round(sum(e.amount for e in spent), 2)
    my_share = round(sum(s.amount for e in spent for s in e.shares if s.user_id == user.id), 2)
    by_category: dict[str, float] = {}
    for e in spent:
        by_category[e.category] = round(by_category.get(e.category, 0) + e.amount, 2)
    planned = ((trip.plan_json or {}).get("budget_breakdown") or {}).get("total") or trip.budget
    return {
        "total": total,
        "wallet": _funds(db, trip_id),
        "personal": round(sum(e.amount for e in db.query(Expense).filter_by(
            trip_id=trip_id, scope="personal", created_by=user.id)), 2),
        "my_share": my_share,
        "planned_budget": planned,
        "by_category": by_category,
        "per_member": [
            {"user_id": uid, "name": name, "net": net.get(uid, 0.0)} for uid, name in names.items()
        ],
        "transfers": [
            {**t, "from_name": names.get(t["from"], "?"), "to_name": names.get(t["to"], "?")}
            for t in money.settle(net)
        ],
    }


@router.post("/trips/{trip_id}/settlements", status_code=201)
def settle_up(trip_id: str, body: SettlementIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Record that the caller paid `to_user` back."""
    trip = require_member(db, trip_id, user)
    if body.to_user == user.id or membership(db, trip_id, body.to_user) is None:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Pick another member of the trip")
    names = _names(trip)
    expense = Expense(
        trip_id=trip_id,
        paid_by=user.id,
        amount=round(body.amount, 2),
        title=f"{names[user.id]} paid {names[body.to_user]}",
        category="settlement",
        is_settlement=True,
        created_by=user.id,
    )
    expense.shares = [ExpenseShare(user_id=body.to_user, amount=round(body.amount, 2))]
    db.add(expense)
    notify(db, [body.to_user], "settlement", f"{names[user.id]} paid you back ₹{body.amount:,.0f}", trip.title,
           trip_id, f"/trip/{trip_id}/expenses")
    db.commit()
    return _out(expense, names)


@router.get("/trips/{trip_id}/expenses/export")
def export_csv(trip_id: str, user: User = Depends(current_user), db: Session = Depends(get_db)):
    trip = require_member(db, trip_id, user)
    names = _names(trip)
    buf = io.StringIO()
    writer = csv.writer(buf)
    writer.writerow(["date", "title", "category", "amount", "paid_by", "split_between"])
    for e in reversed(_expenses(db, trip_id)):
        writer.writerow([
            e.spent_at.strftime("%Y-%m-%d %H:%M"),
            e.title,
            e.category,
            f"{e.amount:.2f}",
            names.get(e.paid_by, "?"),
            "; ".join(f"{names.get(s.user_id, '?')} {s.amount:.2f}" for s in e.shares),
        ])
    return Response(
        content=buf.getvalue(),
        media_type="text/csv",
        headers={"Content-Disposition": f'attachment; filename="safar-expenses-{trip_id[:6]}.csv"'},
    )
