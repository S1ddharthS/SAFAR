"""Expense splitting maths. Pure functions, no database."""

from collections import defaultdict


def split_equal(amount: float, user_ids: list[str]) -> dict[str, float]:
    """Split in paise so the shares always add up exactly to the amount."""
    if not user_ids:
        return {}
    paise = round(amount * 100)
    base, extra = divmod(paise, len(user_ids))
    return {uid: (base + (1 if i < extra else 0)) / 100 for i, uid in enumerate(user_ids)}


def balances(expenses: list[tuple[str, float, dict[str, float]]]) -> dict[str, float]:
    """expenses: (paid_by, amount, {user_id: share}). Positive = is owed money."""
    net: dict[str, float] = defaultdict(float)
    for paid_by, amount, shares in expenses:
        net[paid_by] += amount
        for uid, share in shares.items():
            net[uid] -= share
    return {uid: round(v, 2) for uid, v in net.items()}


def settle(net: dict[str, float]) -> list[dict]:
    """Fewest-ish transfers: repeatedly pay the biggest creditor from the biggest debtor."""
    creditors = sorted(((v, u) for u, v in net.items() if v > 0.009), reverse=True)
    debtors = sorted(((-v, u) for u, v in net.items() if v < -0.009), reverse=True)
    creditors = [[v, u] for v, u in creditors]
    debtors = [[v, u] for v, u in debtors]
    transfers = []
    i = j = 0
    while i < len(debtors) and j < len(creditors):
        pay = min(debtors[i][0], creditors[j][0])
        transfers.append({"from": debtors[i][1], "to": creditors[j][1], "amount": round(pay, 2)})
        debtors[i][0] -= pay
        creditors[j][0] -= pay
        if debtors[i][0] < 0.01:
            i += 1
        if creditors[j][0] < 0.01:
            j += 1
    return transfers
