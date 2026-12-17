import { useEffect, useState } from "react";
import { Today, save } from "./Today";
import {
  base,
  client,
  del,
  http,
  maps,
  position,
  post,
  token,
  useData,
  useTask,
  Wait,
  type Data,
  type Form,
} from "./core";
import { MapView } from "./Planner";
import "./travel.css";

export function useUpdates(b: string) {
  useEffect(() => {
    if (!b || !token() || !window.WebSocket) return;
    let stopped = false,
      socket: WebSocket | undefined,
      timer: number;
    function connect() {
      if (stopped) return;
      const url = new URL("/api" + b + "/updates", location.href);
      url.protocol = location.protocol === "https:" ? "wss:" : "ws:";
      const ws = new WebSocket(url);
      socket = ws;
      ws.onopen = () => {
        if (!stopped) ws.send(token() || "");
      };
      ws.onmessage = (e) => {
        if (e.data === "refresh")
          void client.invalidateQueries({ predicate: (q) => String(q.queryKey[0]).startsWith(b) });
      };
      ws.onclose = () => {
        if (!stopped) timer = window.setTimeout(connect, 12000);
      };
    }
    connect();
    return () => {
      stopped = true;
      clearTimeout(timer);
      socket?.close();
    };
  }, [b]);
}

function Schedule({ d, b }: { d: Data; b: string }) {
  const [order, setOrder] = useState<number[]>(d.stops.map((x: Data) => x.index)),
    [fixed, lock] = useState<number[]>(d.stops.filter((x: Data) => x.fixed).map((x: Data) => x.index)),
    [delay, shift] = useState(0),
    [preview, show] = useState<Data>(),
    [options, setOptions] = useState<Data[]>([]),
    [swaps, swap] = useState<number[]>([]),
    { busy, run } = useTask();
  function move(from: number, to: number) {
    if (!Number.isInteger(from) || to < 0 || to >= order.length || from < 0 || from >= order.length) return;
    const ids = [...order];
    ids.splice(to, 0, ids.splice(from, 1)[0]);
    setOrder(ids);
    show(undefined);
  }
  function submit(apply: boolean) {
    run(
      async () => {
        const result = await post(b + "/days/" + d.day.day + "/schedule", {
          delay,
          order,
          fixed,
          replacements: Object.fromEntries(
            swaps.filter((id) => !fixed.includes(id)).map((id) => [id, options[id]]),
          ),
          version: d.revision,
          apply,
        });
        show(apply ? undefined : result);
        if (apply) shift(0);
      },
      apply ? "Itinerary updated" : "",
      apply,
    );
  }
  return (
    <details className="panel">
      <summary>Adjust this day</summary>
      <div className="stack">
        <p>
          Move stops before visits begin. Keep bookings fixed. Positive minutes move upcoming stops later.
        </p>
        <label>
          Delay in minutes
          <input
            type="number"
            min="-240"
            max="480"
            value={delay}
            onChange={(e) => {
              shift(+e.target.value);
              show(undefined);
            }}
          />
        </label>
        <div className="line">
          {d.suggested_delay >= 10 && (
            <button
              className="soft"
              onClick={() => {
                shift(d.suggested_delay);
                show(undefined);
              }}
            >
              Use current delay
            </button>
          )}
          <button
            disabled={busy}
            className="soft"
            onClick={() =>
              run(
                async () => {
                  const result = await post(b + "/days/" + d.day.day + "/alternative");
                  setOptions(result.items);
                  swap([]);
                  show(undefined);
                },
                "",
                false,
              )
            }
          >
            AI alternatives
          </button>
          {options.length > 0 && (
            <button
              className="soft"
              onClick={() => {
                swap(order.filter((i) => !fixed.includes(i)));
                show(undefined);
              }}
            >
              Replace unlocked stops
            </button>
          )}
          {d.can_undo && (
            <button
              className="soft"
              onClick={() => {
                if (confirm("Restore the previous schedule?"))
                  run(() =>
                    post(b + "/days/" + d.day.day + "/schedule", { version: d.revision, undo: true }),
                  );
              }}
            >
              Undo edit
            </button>
          )}
        </div>
        {order.map((id, i) => (
          <div
            key={id}
            className="spread"
            draggable
            onDragStart={(e) => e.dataTransfer.setData("text/plain", String(i))}
            onDragOver={(e) => e.preventDefault()}
            onDrop={(e) => move(+e.dataTransfer.getData("text/plain"), i)}
          >
            <label className="check">
              <input
                type="checkbox"
                checked={fixed.includes(id)}
                onChange={() => {
                  lock(fixed.includes(id) ? fixed.filter((x) => x !== id) : [...fixed, id]);
                  show(undefined);
                }}
              />
              Fixed · {d.stops[id].name}
            </label>
            {options[id] && !fixed.includes(id) && (
              <label className="check">
                <input
                  type="checkbox"
                  checked={swaps.includes(id)}
                  onChange={() => {
                    swap(swaps.includes(id) ? swaps.filter((i) => i !== id) : [...swaps, id]);
                    show(undefined);
                  }}
                />
                Try {options[id].name}
              </label>
            )}
            <div className="line">
              <button
                className="soft"
                aria-label="Move earlier"
                disabled={i === 0}
                onClick={() => move(i, i - 1)}
              >
                ↑
              </button>
              <button
                className="soft"
                aria-label="Move later"
                disabled={i === order.length - 1}
                onClick={() => move(i, i + 1)}
              >
                ↓
              </button>
            </div>
          </div>
        ))}
        <button disabled={busy} onClick={() => submit(false)}>
          Review times
        </button>
        {preview && (
          <>
            <ol>
              {preview.items.map((i: Data, n: number) => (
                <li key={n}>
                  {i.time} · {i.name}
                </li>
              ))}
            </ol>
            {preview.warnings.map((x: string) => (
              <strong key={x}>{x}</strong>
            ))}
            <button disabled={busy} onClick={() => submit(true)}>
              Apply for everyone
            </button>
          </>
        )}
      </div>
    </details>
  );
}

function Documents({ d, b }: { d: Data; b: string }) {
  const { busy, run } = useTask();
  function upload(e: Form) {
    e.preventDefault();
    const form = e.currentTarget,
      body = new FormData(form);
    const when = body.get("reminder");
    if (when) body.set("reminder", new Date(String(when)).toISOString());
    else body.delete("reminder");
    run(async () => {
      await post(b + "/documents", body);
      form.reset();
    }, "File saved");
  }
  return (
    <details className="panel">
      <summary>Travel documents ({d.documents.length})</summary>
      <div className="stack">
        {d.documents.map((doc: Data) => (
          <div key={doc.id} className="spread">
            <span>
              {doc.title} · {doc.shared ? "Shared" : "Private"}{" "}
              {doc.reminder && new Date(doc.reminder).toLocaleString()}
            </span>
            <button
              className="soft"
              onClick={() =>
                run(
                  async () =>
                    save(
                      (await http.get(b + "/documents/" + doc.id, { responseType: "blob" })).data,
                      "booking." + doc.mime.split("/")[1],
                    ),
                  "",
                  false,
                )
              }
            >
              Download
            </button>
            {doc.mine && (
              <button
                className="soft"
                onClick={() => {
                  if (confirm("Delete this file?")) run(() => del(b + "/documents/" + doc.id));
                }}
              >
                Delete
              </button>
            )}
          </div>
        ))}
        {d.status !== "ended" && (
          <form onSubmit={upload} className="stack">
            <label>
              Booking name
              <input name="title" required maxLength={120} />
            </label>
            <label>
              Booking time (optional)
              <input type="datetime-local" name="reminder" />
            </label>
            <input type="file" name="file" required accept=".pdf,.jpeg,.jpg,.png" />
            <label className="check">
              <input type="checkbox" name="shared" value="true" />
              Share with all trip members
            </label>
            <small>Private by default · PDF, PNG or JPEG up to 10 MB</small>
            <button disabled={busy}>Save document</button>
          </form>
        )}
      </div>
    </details>
  );
}

export function Travel({ t }: { t: Data }) {
  const b = base(t),
    [day, setDay] = useState(0),
    q = useData(b + "/dashboard" + (day ? "?day=" + day : ""), 15000),
    d = q.data,
    { busy, run } = useTask();
  const weather = useData<Data[]>(b + "/weather", 1800000);
  if (!d) return <Wait q={q} />;
  const own = d.is_owner,
    live = d.status === "live",
    w = weather.data?.find((x) => x.day === d.day.day);
  function update(action: string, value = "", target = "") {
    run(() => post(b + "/coordination", { action, value, target }));
  }
  function edit(action: string, title: string, target = "", initial = "") {
    const value = prompt(title, initial);
    if (value !== null) update(action, value, target);
  }
  if (d.status === "ended")
    return (
      <section className="stack">
        <Today trip={t} />
        {d.documents.length > 0 && <Documents d={d} b={b} />}
      </section>
    );
  const pins = d.members.filter((m: Data) => m.pin).map((m: Data) => ({ ...m.pin, name: m.name }));
  const me = d.members.find((m: Data) => d.travellers.find((x: Data) => x.is_me && x.id === m.id));
  return (
    <section className="stack">
      <Today trip={t} />
      <div className="line">
        {Array.from({ length: d.total_days }, (_, i) => (
          <button className={d.day.day === i + 1 ? "" : "soft"} key={i} onClick={() => setDay(i + 1)}>
            Day {i + 1}
          </button>
        ))}
      </div>
      {d.stops.length > 0 && (
        <button
          className="soft"
          disabled={busy}
          onClick={() =>
            run(
              async () => {
                const map = (await http.get(b + "/days/" + d.day.day + "/offline-map")).data;
                const bytes = Uint8Array.from(atob(map.png), (c) => c.charCodeAt(0));
                save(
                  new Blob([bytes], { type: "image/png" }),
                  "SAFAR-Day-" + d.day.day + "-" + map.covered + "-of-" + map.count + "-stops.png",
                );
              },
              "Street map saved. Check coverage in the downloaded file.",
              false,
            )
          }
        >
          Download Day {d.day.day} street maps
        </button>
      )}
      {w?.available && (
        <p>
          {w.label} · {w.tmin}–{w.tmax}°C · {w.rain_prob}% chance of rain
        </p>
      )}
      {own && d.stops.length > 0 && d.status !== "ended" && (
        <Schedule key={d.day.day + d.revision} d={d} b={b} />
      )}
      <section className="panel stack">
        <h3>Group coordination</h3>
        {own && (
          <button
            className="soft"
            onClick={() => edit("meetup", "Meeting point and time", "", d.meetup || "")}
          >
            Set meetup
          </button>
        )}
        <div className="line">
          {["Ready", "Waiting", "On my way", "Need 5 min", "Running late"].map((value) => (
            <button
              disabled={busy}
              key={value}
              className={me?.reaction === value ? "" : "soft"}
              onClick={() => update("reaction", value)}
            >
              {value}
            </button>
          ))}
        </div>
        {d.members.map((m: Data) => (
          <div className="stack" key={m.id}>
            <strong>
              {m.name} · {m.team}
              {m.leader ? " · Leader" : m.coordinator ? " · Coordinator" : ""}
            </strong>
            <small>
              {[
                m.independent ? "Separate" : "",
                m.reaction,
                m.pin
                  ? (m.pin.tracking ? "Live GPS · " : "Position shared at ") +
                    new Date(m.pin.at).toLocaleTimeString()
                  : "",
              ]
                .filter(Boolean)
                .join(" · ")}
            </small>
            {own && (
              <div className="line">
                <button
                  className="soft"
                  onClick={() => edit("team", "Subgroup name (same names travel together)", m.id, m.team)}
                >
                  Change group
                </button>
                {!m.leader && (
                  <>
                    <button className="soft" onClick={() => update("leader", "", m.id)}>
                      Make leader
                    </button>
                    <button
                      className="soft"
                      onClick={() => update("deputy", m.coordinator ? "no" : "yes", m.id)}
                    >
                      {m.coordinator ? "Remove coordinator" : "Make coordinator"}
                    </button>
                  </>
                )}
              </div>
            )}
          </div>
        ))}
        {live && (
          <button
            disabled={busy}
            onClick={() =>
              me?.pin
                ? update("stop_pin")
                : run(async () => post(b + "/coordination", { action: "pin", ...(await position()) }))
            }
          >
            {me?.pin ? "Stop sharing" : "Share current pin with group for 15 min"}
          </button>
        )}
        {pins.length > 0 && (
          <>
            <MapView items={pins} connect={false} />
            {pins.map((p: Data) => (
              <a className="link" key={p.name} href={maps(p)} target="_blank" rel="noreferrer">
                {p.name} · Open pin
              </a>
            ))}
          </>
        )}
        <label className="check">
          <input type="checkbox" checked={d.quiet} onChange={() => update("quiet", d.quiet ? "no" : "yes")} />
          Mute routine group updates for this trip
        </label>
      </section>
      <Documents d={d} b={b} />
      <h3>Day {d.day.day} map</h3>
      <RoadMap key={d.day.day + d.revision} d={d} b={b} />
      {d.stops.map((s: Data) => (
        <a key={s.index} className="link" href={maps(s)} rel="noreferrer" target="_blank">
          {s.index + 1}. {s.name} · {s.my_status || s.time}
        </a>
      ))}
    </section>
  );
}

function RoadMap({ d, b }: { d: Data; b: string }) {
  const [leg, setLeg] = useState(-1);
  const q = useData(
    leg < 0
      ? ""
      : b + "/route?day=" + d.day.day + "&from_index=" + leg + "&to_index=" + (leg + 1) + "&stops=false",
  );
  const road = q.data;
  return (
    <>
      {d.stops.length > 1 && (
        <label>
          Preview route
          <select value={leg} onChange={(e) => setLeg(Number(e.target.value))}>
            <option value={-1}>Whole day</option>
            {d.stops.slice(1).map((s: Data, i: number) => (
              <option key={i} value={i}>
                {d.stops[i].name} → {s.name}
              </option>
            ))}
          </select>
        </label>
      )}
      <MapView
        items={leg < 0 ? d.stops : d.stops.slice(leg, leg + 2)}
        line={road?.source === "osrm" ? road.line : []}
      />
      {leg < 0 ? (
        <p>Dashed lines connect stops. Select a leg for road directions.</p>
      ) : road ? (
        <p>
          {road.source === "osrm" ? "Road route" : "Straight-line estimate"} · {road.distance_km} km · about{" "}
          {road.car_minutes} min by car
        </p>
      ) : (
        <Wait q={q} />
      )}
    </>
  );
}
