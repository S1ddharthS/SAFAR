import { Link } from "react-router-dom";
import { base, useData, Wait, maps, type Data } from "./core";
import "./travel.css";
export function save(blob: Blob, name: string) {
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = name;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 3000);
}

function downloadPlan(t: Data) {
  const lines = [t.title, t.start_date + " - " + t.end_date, "Saved " + new Date().toLocaleString()];
  for (const d of t.plan?.days || []) {
    lines.push("", "Day " + d.day + " · " + (d.title || d.base || ""));
    for (const s of d.items)
      lines.push(
        [s.time, s.name, s.area, s.description, s.tip, s.lat && s.lon ? s.lat + ", " + s.lon : ""]
          .filter(Boolean)
          .join(" · "),
      );
  }
  save(new Blob([lines.join("\n")], { type: "text/plain;charset=utf-8" }), "SAFAR-itinerary.txt");
}

export function Today({ trip: t, compact = false }: { trip: Data; compact?: boolean }) {
  const b = base(t),
    q = useData(b + "/dashboard", t.status === "live" ? 30000 : 0),
    d = q.data;
  if (!d) return compact ? null : <Wait q={q} />;
  const now = d.stops[d.current_index],
    next = d.stops[d.next_index],
    over = d.status === "ended",
    live = d.status === "live";
  const focus = now || next;
  return (
    <section className="travelToday stack">
      <div className="spread">
        <strong>
          {live ? "On the road" : over ? "Trip recap" : "Before you go"} · {t.title}
        </strong>
        <span>
          Day {d.day.day} / {d.total_days || 1}
        </span>
      </div>
      <h2>{over ? "Your memories" : now?.name || next?.name || t.destination}</h2>
      {over && (
        <p>
          {d.visited} stops visited · {d.planned_km} km planned in straight lines
        </p>
      )}
      {live && (
        <p>
          {now ? "Next · " + (next?.name || "Last stop") : next ? "Next stop" : "No stops remaining"} ·{" "}
          {d.together_count} travelling together
        </p>
      )}
      {!live && !over && (
        <p>
          {t.start_date || "Dates open"} · {d.todo} checklist items left
        </p>
      )}
      <div className="travelStats">
        <div>
          <b>
            {d.progress.done}/{d.progress.total}
          </b>
          Stops today
        </div>
        <div>
          <b>
            {d.currency} {d.spent}
          </b>
          Group spend
        </div>
        <div>
          <b>{d.remaining == null ? "—" : d.currency + " " + d.remaining}</b>Remaining
        </div>
      </div>
      {d.meetup && !over && <p>Meet at {d.meetup}</p>}
      {d.alerts.map((a: string) => (
        <strong key={a}>{a}</strong>
      ))}
      <div className="line">
        <Link className="btn" to={b + (live ? "/live" : over ? "/albums" : "/plan")}>
          {live ? "Open journey" : over ? "My album" : "Itinerary"}
        </Link>
        {compact && (
          <Link className="btn soft" to={b + "/today"}>
            Trip dashboard
          </Link>
        )}
        {focus && live && (
          <a className="btn soft" target="_blank" rel="noreferrer" href={maps(next || focus)}>
            Navigate
          </a>
        )}
        <Link className="btn soft" to={b + "/expenses"}>
          {over ? "Settle up" : "Expenses"}
        </Link>
        {!compact && (
          <>
            <Link className="btn soft" to={b + "/chat"}>
              Chat
            </Link>
            <Link className="btn soft" to={b + "/photos"}>
              Photos
            </Link>
            {!over && (
              <>
                <Link className="btn soft" to={b + "/assistant"}>
                  Ask SAFAR
                </Link>
                <Link className="btn soft" to={"/nearby?trip=" + encodeURIComponent(t.id)}>
                  Nearby
                </Link>
              </>
            )}
            <button className="soft" onClick={() => downloadPlan(t)}>
              Save offline itinerary
            </button>
          </>
        )}
      </div>
    </section>
  );
}
