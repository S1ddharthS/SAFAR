import { JourneyTools } from "./JourneyTools";
import { useState } from "react";
import { Link } from "react-router-dom";
import {
  base,
  post,
  patch,
  useTask,
  useData,
  Wait,
  fields,
  money,
  maps,
  External,
  Dialog,
  type Data,
} from "./core";
import { UploadPhotos } from "./Photos";
import { DayPicture, PlacePicture, StopPhotos } from "./Pictures";
import { MapView } from "./Planner";
function reportText(m: Data) {
  if (m.minutes_ago == null) return "No update for this day";
  const age =
    m.minutes_ago === 0
      ? "just now"
      : m.minutes_ago < 60
        ? m.minutes_ago + " min ago"
        : Math.floor(m.minutes_ago / 60) + "h ago";
  const actions: Record<string, string> = {
    reached: "Arrived at",
    left: "Left",
    on_way: "Heading to",
    skipped: "Skipped",
  };
  return (m.stale ? "Last update: " : "") + actions[m.status] + " " + m.place + " - " + age;
}

function version(stop: Data) {
  return stop.journey_version ? { journey_version: stop.journey_version } : undefined;
}

function RouteDetails({
  t,
  day,
  from,
  to,
  close,
  live,
}: {
  t: Data;
  day: number;
  from: Data;
  to: Data;
  close: () => void;
  live: boolean;
}) {
  const [index, set] = useState(0),
    b = base(t),
    q = useData(b + "/route?day=" + day + "&from_index=" + from.index + "&to_index=" + to.index),
    r = q.data,
    { busy, run } = useTask(),
    mode = r?.modes[index];
  return (
    <Dialog title={"Next · " + to.name} close={close}>
      <p>
        From {from.name} {r && " · " + r.distance_km + " km"}
      </p>
      <PlacePicture place={to} />
      <Wait q={q} />
      {r && (
        <>
          <MapView items={[from, to, ...r.on_the_way]} line={r.line} />
          <div className="line">
            {r.modes.map((m: Data, i: number) => (
              <button key={i} className={index === i ? "" : "soft"} onClick={() => set(i)}>
                {m.label} · {m.minutes} min · {m.cost ? money(m.cost) : "Free"}
              </button>
            ))}
          </div>
          <small>Travel times and fares are estimates.</small>
        </>
      )}
      <div className="line">
        <External url={mode?.maps_url || maps(to)}>Google Maps ↗</External>
        {r?.rides?.ola && <External url={r.rides.ola}>Book Ola</External>}
        {r?.rides?.uber && <External url={r.rides.uber}>Book Uber</External>}
      </div>
      {!!r?.on_the_way.length && <h3>Good stops on the way</h3>}
      {r?.on_the_way.map((s: Data, i: number) => (
        <div className="spread" key={i}>
          <External url={maps(s)}>
            {s.name} · {s.km_from_start} km in
          </External>
          {live && (
            <button
              disabled={busy}
              onClick={() =>
                run(async () => {
                  await post(b + "/stops/" + day + "/insert", {
                    ...s,
                    after_index: from.index,
                  });
                  close();
                }, "Stop added")
              }
            >
              + Add
            </button>
          )}
        </div>
      ))}
      <div className="line">
        {live && (
          <button
            disabled={busy}
            onClick={() =>
              run(async () => {
                await post(b + "/stops/" + day + "/" + to.index + "/go", version(to));
                close();
              })
            }
          >
            {to.leading ? "Go together" : "I'm going"}
          </button>
        )}
        <button className="soft" onClick={close}>
          Later
        </button>
      </div>
    </Dialog>
  );
}
export default function Journey({ t }: { t: Data }) {
  const b = base(t),
    [day, set] = useState(0),
    q = useData(b + "/live" + (day ? "?day=" + day : ""), (data) =>
      data?.status === "live" ? 10000 : 20000,
    ),
    d = q.data,
    { busy, run } = useTask(),
    [route, show] = useState<{ from: Data; to: Data }>();
  if (!d) return <Wait q={q} />;
  const n = d.day.day,
    live = d.status === "live",
    ended = d.status === "ended",
    action = live ? "end" : ended ? "resume" : "start";
  return (
    <section className="stack">
      <div className="spread">
        <h2>{ended ? "Journey recap" : "Live journey"}</h2>
        {live && (
          <Link className="btn soft" to={b + "/expenses"}>
            Expenses & scan receipt
          </Link>
        )}
        {d.is_owner && (!ended || d.can_resume) && (
          <button
            className={live ? "soft" : "primary"}
            disabled={busy || (!live && !ended && !d.can_start)}
            onClick={() => {
              if (!live || confirm("End this trip for everyone?")) run(() => post(b + "/" + action));
            }}
          >
            {live ? "End" : ended ? "Resume" : "Start"} trip
          </button>
        )}
      </div>
      {live && <JourneyTools b={b} d={d} busy={busy} />}
      {!ended && !live && (
        <p>
          {!t.plan
            ? "Create an itinerary to start."
            : !d.is_owner
              ? "The host can start the journey."
              : !d.can_start
                ? "You can start from the day before your trip."
                : "Start the journey to check in at each stop."}
        </p>
      )}
      {ended && (
        <div className="line">
          <Link to={b + "/albums"} className="btn">
            Make an album
          </Link>
          <Link to={b + "/expenses"} className="btn soft">
            Settle up
          </Link>
        </div>
      )}
      <div className="line">
        {Array.from({ length: d.total_days }, (_, i) => (
          <button key={i} className={n === i + 1 ? "" : "soft"} onClick={() => set(i + 1)}>
            Day {i + 1}
          </button>
        ))}
      </div>
      <DayPicture day={{ ...d.day, stops: d.stops }} trip={t} />
      <h3>{d.day.title}</h3>
      <p>
        {d.day.date} · {d.progress.done} / {d.progress.total} stops complete
      </p>
      {q.isError && <p role="alert">Updates paused. Check your connection and refresh.</p>}
      {live && d.travellers?.length > 1 && (
        <div className="panel stack">
          {d.together_count != null && (
            <>
              <strong>
                {d.is_leader || d.leading
                  ? "You're leading"
                  : d.following
                    ? "Following " + d.host_name
                    : "Travelling separately"}
              </strong>
              <p>
                {d.is_leader || d.leading
                  ? "Your stop updates move " +
                    d.together_count +
                    " of " +
                    d.travellers.length +
                    " people, including you."
                  : d.following
                    ? "Your leader updates stops for you. Staying back?"
                    : "Only your own updates move you."}
              </p>
              {!d.is_leader && !d.leading && (
                <button
                  className="soft"
                  disabled={busy}
                  onClick={() =>
                    run(() => post(b + "/live/" + n + "/mode/" + (d.following ? "independent" : "together")))
                  }
                >
                  {d.following ? "Travel separately" : "Rejoin group"}
                </button>
              )}
            </>
          )}
          <details>
            <summary>Group check-ins ({d.travellers.length})</summary>
            <p>
              {d.group_done} of {d.progress.total} stops finished by everyone
            </p>
            {d.travellers.map((m: Data) => (
              <p key={m.id}>
                <strong>{m.is_me ? "You" : m.name}</strong> {m.independent && "Separate - "}
                {m.via_host && "Via leader - "}
                {reportText(m)}
              </p>
            ))}
          </details>
        </div>
      )}
      <progress value={d.progress.done} max={d.progress.total || 1} />
      {d.day_complete && (
        <div className="panel">
          Day complete · {d.stops.filter((x: Data) => x.my_status === "left").length} visited ·{" "}
          {d.stops.reduce((a: number, x: Data) => a + x.photo_count, 0)} photos{" "}
          {d.has_next_day && <button onClick={() => set(n + 1)}>Next day</button>}
        </div>
      )}
      <MapView items={d.stops} />
      <Link className="link" to="/nearby">
        Find nearby essentials →
      </Link>
      {d.stops.map((s: Data, i: number) => {
        const path = b + "/stops/" + n + "/" + i,
          status = s.my_status,
          visited = status === "reached" || status === "left";
        function act(a: string) {
          run(async () => {
            const result = await post(path + "/" + a, version(s)).catch((error) => {
              void q.refetch();
              throw error;
            });
            if (a === "leave" && result.next_index != null)
              show({ from: s, to: { ...result.stops[result.next_index], leading: d?.leading } });
          });
        }
        return (
          <article className="panel stack" key={n + "-" + i + "-" + s.name}>
            <div className="spread">
              <h3>
                {s.time} · {s.name}
              </h3>
              <span className="tag">{status || (ended ? "Not visited" : "Upcoming")}</span>
            </div>
            <PlacePicture place={s} />
            <p>{s.description}</p>
            <StopPhotos stop={s} />
            {s.tip && <p className="hint">{s.tip}</p>}
            {s.reached_at && (
              <small>
                {Math.max(
                  0,
                  Math.floor(
                    ((s.left_at ? Date.parse(s.left_at + "Z") : Date.now()) -
                      Date.parse(s.reached_at + "Z")) /
                      60000,
                  ),
                )}{" "}
                minutes at this stop
              </small>
            )}
            <small>
              {s.people
                .map(
                  (m: Data) =>
                    m.name +
                    " · " +
                    (m.stale ? "last update " + m.minutes_ago + " min ago" : m.status.replace("_", " ")),
                )
                .join(", ")}
            </small>
            <div className="line">
              <External url={maps(s)}>Map ↗</External>
              {!ended && i > 0 && (
                <button className="soft" onClick={() => show({ from: d.stops[i - 1], to: s })}>
                  Route here
                </button>
              )}
              {live && !d.following && (
                <>
                  {!visited && status !== "skipped" && (
                    <>
                      {!status && (
                        <button disabled={busy} onClick={() => act("go")}>
                          {d.leading ? "Go together" : "Heading there"}
                        </button>
                      )}
                      <button disabled={busy} onClick={() => act("reach")}>
                        {d.leading ? "Group arrived" : "I've reached"}
                      </button>
                      <button disabled={busy} className="soft" onClick={() => act("skip")}>
                        {d.leading ? "Skip for group" : "Skip"}
                      </button>
                    </>
                  )}
                  {status === "reached" && (
                    <button className="primary" disabled={busy} onClick={() => act("leave")}>
                      {d.leading ? "Leave together" : "Leaving \u2192"}
                    </button>
                  )}
                  {status && (
                    <button disabled={busy} className="soft" onClick={() => act("undo")}>
                      {d.leading ? "Undo for group" : "Undo"}
                    </button>
                  )}
                </>
              )}
            </div>
            <details>
              <summary>
                {ended ? "Photos & notes" : "Photos, notes & reminders"} · {s.photo_count} photos
              </summary>
              <div className="stack">
                <UploadPhotos t={t} day={n} index={i} />
                {visited && (
                  <form
                    className="line"
                    onSubmit={(e) => {
                      const v = fields(e);
                      run(
                        () =>
                          patch(path, {
                            rating: +v.rating || null,
                            note: v.note,
                          }),
                        "Memory saved",
                      );
                    }}
                  >
                    <select name="rating" aria-label="Rating" defaultValue={s.my_rating || ""}>
                      <option value="">Rate</option>
                      {[1, 2, 3, 4, 5].map((k) => (
                        <option key={k} value={k}>
                          {k} ★
                        </option>
                      ))}
                    </select>
                    <input
                      name="note"
                      maxLength={280}
                      defaultValue={s.my_note}
                      placeholder="A memory from this stop"
                    />
                    <button disabled={busy}>Save</button>
                  </form>
                )}
                {!ended && (
                  <>
                    {s.checklist.map((c: Data) => (
                      <label className="check" key={c.id}>
                        <input
                          type="checkbox"
                          checked={c.done}
                          onChange={() => run(() => patch("/checklist/" + c.id, { done: !c.done }))}
                        />
                        {c.text}
                      </label>
                    ))}
                    <form
                      className="line"
                      onSubmit={(e) => {
                        const f = e.currentTarget,
                          v = fields(e);
                        run(async () => {
                          await post(b + "/checklist", {
                            ...v,
                            stop_day: n,
                            stop_name: s.name,
                          });
                          f.reset();
                        });
                      }}
                    >
                      <input name="text" required placeholder="Remember to…" />
                      <button disabled={busy}>Add reminder</button>
                    </form>
                  </>
                )}
                <Link className="link" to={b + "/expenses"}>
                  Record an expense →
                </Link>
              </div>
            </details>
          </article>
        );
      })}
      {!ended && route && (
        <RouteDetails {...route} t={t} day={n} live={live && !d.following} close={() => show(undefined)} />
      )}
    </section>
  );
}
