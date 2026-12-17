"""Trip-specific leadership and lightweight refresh signals. No private payloads on the socket."""
import asyncio
import threading
from collections import defaultdict

from app.models import utcnow

_channels = defaultdict(set)
_guard = threading.Lock()


def listen(trip_id):
    channel = (asyncio.get_running_loop(), asyncio.Event())
    with _guard:
        _channels[trip_id].add(channel)
    return channel


def unsubscribe(trip_id, channel):
    with _guard:
        _channels[trip_id].discard(channel)
        if not _channels[trip_id]:
            del _channels[trip_id]


def changed(trip_id):
    with _guard:
        for loop, event in _channels.get(trip_id, ()):
            if not loop.is_closed():
                loop.call_soon_threadsafe(event.set)


def groups(trip):
    state = trip.coordination or {}
    members = {m.user_id: m for m in trip.members}
    teams = {uid: state.get("teams", {}).get(uid, "Main") for uid in members}
    leaders = {}
    for team in set(teams.values()):
        ids = sorted((uid for uid in members if teams[uid] == team),
                     key=lambda uid: (uid != trip.owner_id, members[uid].joined_at, uid))
        selected = state.get("leaders", {}).get(team)
        leaders[team] = selected if selected in ids and not members[selected].independent else next(
            (uid for uid in ids if not members[uid].independent), ids[0])
    return teams, leaders


def party(trip, uid):
    teams, leaders = groups(trip)
    team = teams[uid]
    lead = leaders[team]
    ids = {m.user_id for m in trip.members if teams[m.user_id] == team and not m.independent}
    deputies = (trip.coordination or {}).get("deputies", [])
    controls = uid == lead or uid in deputies and uid in ids
    return team, lead, ids, controls


def roster(trip):
    state = trip.coordination or {}
    teams, leaders = groups(trip)
    now = utcnow()
    out = []
    for m in trip.members:
        uid = m.user_id
        status = state.get("reactions", {}).get(uid, {})
        pin = state.get("pins", {}).get(uid)
        out.append(dict(id=uid, name=m.user.name, team=teams[uid],
                        leader=leaders[teams[uid]] == uid, independent=m.independent,
                        coordinator=uid in state.get("deputies", []),
                        reaction=status.get("value") if status.get("until", "") > now.isoformat() else None,
                        pin={k:v for k,v in pin.items() if k!="stream"} if trip.status == "live" and pin and pin["until"] > now.isoformat() else None))
    return out
