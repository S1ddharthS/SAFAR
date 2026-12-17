import { useState } from "react";
import { Link } from "react-router-dom";
import {
  fields,
  tags,
  post,
  patch,
  del,
  dates,
  base,
  logout,
  position,
  maps,
  External,
  useTask,
  useData,
  Wait,
  type Data,
} from "./core";
export function Requests({ rows = [] }: { rows?: Data[] }) {
  const { run, busy } = useTask();
  return (
    <>
      {rows.map((r) => (
        <div key={r.id} className="panel stack">
          <h3>
            {r.user.name} · {r.trip_title}
          </h3>
          <p>
            {r.user.home_city} {r.user.bio}
          </p>
          <p>{r.message}</p>
          {r.status === "pending" ? (
            <div className="line">
              {["approve", "decline"].map((a) => (
                <button
                  key={a}
                  disabled={busy}
                  onClick={() => run(() => post("/join-requests/" + r.id + "/" + a))}
                >
                  {a}
                </button>
              ))}
            </div>
          ) : (
            r.status
          )}
        </div>
      ))}
    </>
  );
}
export function Profile() {
  const me = useData("/me"),
    health = useData("/health"),
    requests = useData("/me/join-requests"),
    inv = useData<Data[]>("/me/invitations"),
    { run, busy } = useTask();
  const u = me.data;
  return (
    <main className="wrap stack">
      <div className="spread">
        <h1>My profile</h1>
        <button className="soft" onClick={logout}>
          Sign out
        </button>
      </div>
      <Wait q={me} />
      <div className="split">
        <section className="stack">
          {u && (
            <form
              className="panel stack"
              onSubmit={(e) => {
                const v = fields(e);
                run(() => patch("/me", { ...v, interests: tags(v.interests) }), "Profile saved");
              }}
            >
              <h3>{u.email}</h3>
              <label>
                Name
                <input required name="name" defaultValue={u.name} />
              </label>
              <label>
                Home city
                <input name="home_city" defaultValue={u.home_city} />
              </label>
              <label>
                Bio
                <textarea name="bio" defaultValue={u.bio} />
              </label>
              <label>
                Interests
                <input name="interests" defaultValue={u.interests.join(", ")} />
              </label>
              <button disabled={busy}>Save profile</button>
            </form>
          )}
          <div className="line">
            <Link className="btn" to="/safety">
              Safety centre
            </Link>
            <Link className="btn soft" to="/nearby">
              Nearby essentials
            </Link>
          </div>
          <Wait q={health} />
          {health.data && (
            <small>
              Database · {health.data.database} / Photos · {health.data.storage} / Gemini ·{" "}
              {health.data.ai.gemini ? "configured" : "unconfigured"} / Vision ·{" "}
              {health.data.vision.loaded ? "ready" : "offline"}
            </small>
          )}
        </section>
        <section className="stack">
          <h2>Invitations</h2>
          <Wait q={inv} />
          {inv.data?.length === 0 && <p>No invitations yet.</p>}
          {inv.data?.map((i) => (
            <div className="panel stack" key={i.id}>
              <h3>{i.trip.title}</h3>
              <span>
                {i.from.name} · {dates(i.trip)}
              </span>
              {i.message}
              {i.status === "pending" ? (
                <div className="line">
                  {["accept", "decline"].map((a) => (
                    <button
                      disabled={busy}
                      key={a}
                      onClick={() => run(() => post("/invitations/" + i.id + "/" + a))}
                    >
                      {a}
                    </button>
                  ))}
                </div>
              ) : i.status === "accepted" ? (
                <Link className="link" to={base(i.trip)}>
                  Open trip
                </Link>
              ) : (
                i.status
              )}
            </div>
          ))}
          <h2>Join requests</h2>
          <Wait q={requests} />
          <Requests rows={requests.data?.incoming} />
          {requests.data?.sent.map((r: Data) => (
            <div key={r.id} className="spread">
              {r.trip_title}
              <span className="tag">{r.status}</span>
            </div>
          ))}
          {requests.data && !requests.data.sent.length && !requests.data.incoming.length && (
            <p>No requests yet.</p>
          )}
        </section>
      </div>
    </main>
  );
}
function destination(n: Data) {
  if (!n.trip_id || n.kind === "invitation") return "/profile";
  const page = String(n.link || "").split("/")[3];
  const tabs: Record<string, string> = {
    proposals: "changes",
    expenses: "expenses",
    people: "people",
    live: "live",
    photos: "photos",
    album: "albums",
    albums: "albums",
    chat: "chat",
    safety: "safety",
    checklist: "checklist",
  };
  return "/trips/" + n.trip_id + (Object.hasOwn(tabs, page) ? "/" + tabs[page] : "");
}
export function Inbox() {
  const q = useData("/me/notifications"),
    { run, busy } = useTask();
  return (
    <main className="wrap stack">
      <div className="spread">
        <h1>Notifications</h1>
        <button disabled={busy} onClick={() => run(() => post("/me/notifications/read-all"))}>
          Mark all read
        </button>
      </div>
      <Wait q={q} />
      {q.data?.items.length === 0 && <p>You're all caught up.</p>}
      {q.data?.items.map((n: Data) => (
        <article key={n.id} className="panel stack compact">
          <div className="spread">
            <h3>{n.title}</h3>
            {!n.read && (
              <button disabled={busy} onClick={() => run(() => post("/notifications/" + n.id + "/read"))}>
                Mark read
              </button>
            )}
          </div>
          <p>{n.body}</p>
          <Link className="link" to={destination(n)}>
            View details →
          </Link>
        </article>
      ))}
    </main>
  );
}
export function Nearby() {
  const trip = new URLSearchParams(location.search).get("trip");
  const b = trip && /^[a-zA-Z0-9_-]+$/.test(trip) ? "/trips/" + trip : "";
  const live = useData(b ? b + "/live" : "");
  const [loc, set] = useState(""),
    [kind, choose] = useState("food"),
    [radius, range] = useState("1500"),
    kinds = useData<Data[]>("/nearby/kinds"),
    q = useData<Data[]>(loc ? "/nearby?" + loc + "&kind=" + kind + "&radius=" + radius : ""),
    { run, busy } = useTask();
  return (
    <main className="wrap stack">
      <h1>Nearby essentials</h1>
      <div className="line">
        <button
          disabled={busy}
          onClick={() =>
            run(
              async () => {
                const p = await position();
                set("lat=" + p.lat + "&lon=" + p.lon);
              },
              "",
              false,
            )
          }
        >
          {busy ? "Locating…" : "Use my location"}
        </button>
        <select aria-label="Search radius" value={radius} onChange={(e) => range(e.target.value)}>
          {[500, 1500, 3000, 5000].map((x) => (
            <option key={x} value={x}>
              {x} m
            </option>
          ))}
        </select>
      </div>
      <Wait q={kinds} />
      <div className="line">
        {kinds.data?.map((k) => (
          <button key={k.kind} className={kind === k.kind ? "" : "soft"} onClick={() => choose(k.kind)}>
            {k.label}
          </button>
        ))}
      </div>
      <Wait q={q} />
      {q.data?.length === 0 && <p>No results. Try a wider radius.</p>}
      <div className="grid">
        {q.data?.map((p, i) => (
          <div className="panel stack" key={i}>
            <h3>{p.name}</h3>
            {p.opening_hours && <small>{p.opening_hours}</small>}
            {live.data?.is_owner && live.data?.status !== "ended" && (
              <button
                disabled={busy}
                onClick={() => {
                  const d = live.data!;
                  if (confirm("Add " + p.name + " to day " + d.day.day + " for the group?"))
                    run(
                      () =>
                        post(b + "/stops/" + d.day.day + "/insert", {
                          name: p.name,
                          lat: p.lat,
                          lon: p.lon,
                          after_index: d.current_index ?? (d.next_index ?? d.stops.length) - 1,
                          group: ["food", "cafe"].includes(kind) ? "food" : "worth",
                        }),
                      "Stop added",
                    );
                }}
              >
                Add to itinerary
              </button>
            )}
            {p.distance_m} metres away<External url={maps(p)}>Directions ↗</External>
          </div>
        ))}
      </div>
    </main>
  );
}
export function Safety({ t }: { t?: Data }) {
  const q = useData("/me/safety"),
    checks = useData<Data[]>(t ? base(t) + "/check-ins" : "", 30000),
    { run, busy } = useTask(),
    [msg, set] = useState("");
  return (
    <div className="stack">
      <h2>Safety centre</h2>
      <Wait q={q} />
      <form
        className="panel stack"
        onSubmit={(e) => {
          const status = ((e.nativeEvent as SubmitEvent).submitter as HTMLButtonElement).value,
            v = fields(e);
          if (status === "sos" && !confirm("Record an SOS" + (t ? " and alert your trip members" : "") + "?"))
            return;
          run(async () => {
            const coords = v.loc ? await position() : {};
            const c = await post("/me/safety/check-ins", { status, trip_id: t?.id, note: v.note, ...coords });
            set(
              encodeURIComponent(
                [status === "ok" ? "I’m safe" : "SOS! I need help.", v.note, c.maps_url].join(" "),
              ),
            );
          }, "Check-in recorded");
        }}
      >
        <p>
          {t ? "Your trip members can see this check-in." : "This check-in is private."} Use the contact links
          after checking in to send your message. Emergency services are not contacted automatically.
        </p>
        <input aria-label="Check-in note" name="note" placeholder="Add a note" />
        <label className="check">
          <input type="checkbox" name="loc" />
          Include my current location
        </label>
        <div className="line">
          <button disabled={busy} value="ok">
            I’m safe
          </button>
          <button className="danger" value="sos" disabled={busy}>
            SOS
          </button>
        </div>
      </form>
      <h3>Emergency contacts</h3>
      {q.data?.contacts.map((c: Data) => {
        const number = c.phone.replace(/\D/g, "");
        return (
          <div key={c.id} className="spread">
            <a href={"tel:" + c.phone}>
              {c.name} · {c.phone}
            </a>
            {msg && (
              <>
                <a className="link" href={"sms:" + c.phone + "?body=" + msg}>
                  SMS
                </a>
                <External
                  url={"https://wa.me/" + (number.length === 10 ? "91" : "") + number + "?text=" + msg}
                >
                  WhatsApp
                </External>
              </>
            )}
            <button
              className="soft"
              onClick={() => confirm("Remove contact?") && run(() => del("/me/safety/contacts/" + c.id))}
            >
              Remove
            </button>
          </div>
        );
      })}
      <form
        className="line"
        onSubmit={(e) => {
          const f = e.currentTarget,
            v = fields(e);
          run(async () => {
            await post("/me/safety/contacts", v);
            f.reset();
          });
        }}
      >
        <input required placeholder="Name" name="name" />
        <input type="tel" required minLength={5} placeholder="Phone" name="phone" />
        <input name="relation" placeholder="Relationship" />
        <button disabled={busy}>Add contact</button>
      </form>
      <h3>India helplines</h3>
      <div className="line">
        {q.data?.helplines.map((h: Data) => (
          <a key={h.number} className="btn soft" href={"tel:" + h.number}>
            {h.label} · {h.number}
          </a>
        ))}
      </div>
      <h3>Latest check-ins</h3>
      <Wait q={checks} />
      {(t ? checks.data : [q.data?.last_check_in])?.map(
        (c) =>
          c && (
            <div key={c.id} className="panel">
              {c.user.name} · {c.status} · {c.note} · {c.created_at.slice(0, 16)} UTC{" "}
              <External url={c.maps_url}>Location</External>
            </div>
          ),
      )}
    </div>
  );
}
