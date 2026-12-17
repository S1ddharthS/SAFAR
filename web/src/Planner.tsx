import { EditPlan } from "./EditPlan";
import { DayPicture, PlacePicture } from "./Pictures";
import { useState, useEffect } from "react";
import { useNavigate, useSearchParams } from "react-router-dom";
import { MapContainer, TileLayer, Polyline, Popup, Marker, useMap } from "react-leaflet";
import { divIcon, latLngBounds, type LatLngTuple } from "leaflet";
import { Sparkles, CloudRain } from "lucide-react";
import {
  base,
  fields,
  useTask,
  post,
  useData,
  maps,
  External,
  money,
  endDate,
  tags,
  Bars,
  type Form,
  type Data,
} from "./core";
function Fit({ points }: { points: LatLngTuple[] }) {
  const map = useMap(),
    key = JSON.stringify(points);
  useEffect(() => {
    map.fitBounds(latLngBounds(points), { padding: [30, 30], maxZoom: 15 });
  }, [map, key]);
  return null;
}
export function MapView({
  items,
  line = [],
  connect = true,
}: {
  connect?: boolean;
  items: Data[];
  line?: LatLngTuple[];
}) {
  const places = items.filter((x) => Number.isFinite(x.lat) && Number.isFinite(x.lon) && (x.lat || x.lon)),
    coords: LatLngTuple[] = places.map((p) => [p.lat, p.lon]);
  const points = line.length ? line : coords;
  if (!points.length) return null;
  return (
    <MapContainer className="map" center={points[0]} zoom={10} scrollWheelZoom={false}>
      <Fit points={points} />
      <TileLayer
        url="https://tile.openstreetmap.org/{z}/{x}/{y}.png"
        attribution="© OpenStreetMap contributors"
      />
      {connect && <Polyline positions={points} color="#dc5721" dashArray={line.length ? undefined : "6 8"} />}
      {places.map((p, i) => (
        <Marker
          key={i}
          position={coords[i]}
          icon={divIcon({ html: String(i + 1), className: "pin", iconSize: [28, 28] })}
        >
          <Popup>
            <External url={maps(p)}>{p.name}</External>
          </Popup>
        </Marker>
      ))}
    </MapContainer>
  );
}
export function Items({ items }: { items: Data[] }) {
  return (
    <div className="stack">
      {items.map((p, i) => (
        <article className="stop" key={i}>
          <b>{p.time || i + 1}</b>
          <div className="stack compact">
            <h3>{p.name}</h3>
            <small>
              {[p.area, p.duration_min && p.duration_min + " min", p.est_cost && money(p.est_cost)]
                .filter(Boolean)
                .join(" · ")}
            </small>
            <PlacePicture place={p} />
            <p>{p.description}</p>
            {p.tip && <p className="hint">{p.tip}</p>}
            <External url={p.maps_url || maps(p)}>Open in Maps ↗</External>
          </div>
        </article>
      ))}
    </div>
  );
}
export function Plan({ plan: p, trip: t }: { plan: Data; trip?: Data }) {
  const [search, updateSearch] = useSearchParams();
  const [previewIndex, selectPreview] = useState(0);
  const index = t
    ? Math.max(0, p.days?.findIndex((day: Data) => day.day === Number(search.get("day"))) ?? 0)
    : previewIndex;
  const set = (i: number) => (t ? updateSearch({ day: String(p.days[i].day) }) : selectPreview(i));
  const [backup, change] = useState<Data>(),
    { busy, run } = useTask();
  const d = p.days?.[index] || p.days?.[0],
    items = d?.items || [],
    q = useData<Data[]>(t?.my_role && !t.is_over && t.status !== "ended" ? base(t) + "/weather" : ""),
    w = q.data?.find((x) => x.day === d?.day);
  return (
    <div className="stack">
      <h2>{p.title}</h2>
      <p>{p.summary}</p>
      <details className="panel">
        <summary>Budget, stays & travel tips · {money(p.budget_breakdown?.total)}</summary>
        <div className="stack">
          <Bars values={p.budget_breakdown || {}} />
          {p.stays?.map((s: Data, i: number) => (
            <div key={i}>
              <External url={maps(s)}>{s.name} ↗</External> · {s.area} · {s.nights} nights ·{" "}
              {money(s.price_per_night)} per night<p>{s.why}</p>
            </div>
          ))}
          <p>
            {p.getting_there} {p.best_time_note}
          </p>
          {[...(p.transport_tips || []), ...(p.packing_tips || [])].map((tip, i) => (
            <span key={i}>• {tip}</span>
          ))}
          <small>Check prices, timings and availability before booking.</small>
        </div>
      </details>
      <div className="line">
        {p.days?.map((x: Data, i: number) => (
          <button
            className={d === x ? "" : "soft"}
            key={i}
            onClick={() => {
              set(i);
              change(undefined);
            }}
          >
            Day {x.day}
          </button>
        ))}
      </div>
      {d && (
        <>
          <DayPicture day={d} trip={t || p} />
          <h3>
            {d.title} · {d.base}
          </h3>
          <small>{d.date}</small>
          {t?.my_role && !t.is_over && t.status !== "ended" && (
            <div className="line">
              {w?.available
                ? w.label + " · " + w.tmin + "–" + w.tmax + "°C · " + w.rain_prob + "% rain"
                : q.isLoading
                  ? "Checking forecast…"
                  : "Forecast unavailable"}
              <button
                disabled={busy}
                className="soft"
                onClick={() =>
                  run(
                    async () => change((await post(base(t) + "/days/" + d.day + "/backup")).backup),
                    "",
                    false,
                  )
                }
              >
                <CloudRain />
                Rain backup
              </button>
            </div>
          )}
          {t && !t.is_over && t.status !== "ended" && backup && (
            <div className="panel stack">
              <h3>{backup.title}</h3>
              <Items items={backup.items} />
              <button
                disabled={busy}
                onClick={() =>
                  run(async () => {
                    await post(base(t) + "/proposals", {
                      instruction: "Rain backup for day " + d.day,
                      plan: {
                        ...p,
                        days: p.days.map((x: Data) =>
                          x === d ? { ...x, items: backup.items, title: backup.title } : x,
                        ),
                      },
                    });
                    change(undefined);
                  }, "Rain plan submitted")
                }
              >
                Submit rain plan
              </button>
            </div>
          )}
          <div className="split">
            <Items items={items} />
            <MapView items={items} />
          </div>
        </>
      )}
    </div>
  );
}
export function TripOptions({ t = {} }: { t?: Data }) {
  const [kind, set] = useState(t.trip_type || "friends");
  return (
    <>
      <label>
        Trip type
        <select name="trip_type" value={kind} onChange={(e) => set(e.target.value)}>
          <option disabled={t.member_count > 1} value="solo">
            Solo
          </option>
          <option value="friends">Friends · invitation only</option>
          <option value="open">Open · listed in Explore</option>
        </select>
      </label>
      {kind !== "solo" && (
        <label>
          Group capacity
          <input
            type="number"
            min={Math.max(2, t.member_count || 2)}
            max={30}
            name="max_members"
            defaultValue={t.max_members > 1 ? t.max_members : Math.max(6, t.travellers || 1)}
            required
          />
        </label>
      )}
      <label className="check">
        <input type="checkbox" name="discoverable" defaultChecked={t.discoverable} />
        Show in traveller matches
      </label>
      <label>
        Description
        <textarea
          name="description"
          defaultValue={t.description}
          maxLength={2000}
          placeholder="Tell people about your trip"
        />
      </label>
    </>
  );
}
export function visibility(v: Record<string, string>) {
  return {
    trip_type: v.trip_type,
    is_public: v.trip_type === "open",
    discoverable: !!v.discoverable,
    max_members: Number(v.max_members || 1),
    description: v.description,
  };
}
export default function Planner() {
  const [params] = useSearchParams(),
    nav = useNavigate(),
    { run, busy } = useTask(),
    [preferences, showPreferences] = useState(false),
    [editing, setEditing] = useState(false),
    [result, set] = useState<Data>(),
    me = useData("/me");
  function generate(e: Form) {
    const v = fields(e),
      options = visibility(v),
      request = {
        prompt: v.pace ? v.prompt + ". Travel pace: " + v.pace : v.prompt,
        start_date: v.start_date || null,
        days: +v.days,
        budget: +v.budget || null,
        travellers: v.trip_type === "solo" ? 1 : +v.travellers,
        interests: tags(v.interests),
        trip_type: v.trip_type,
      };
    run(
      async () => {
        if (v.prompt.trim().length < 3) throw new Error("Enter a destination or describe your trip.");
        if (request.travellers > options.max_members)
          throw new Error("Increase the group capacity to fit your travellers.");
        const { plan } = await post("/ai/plan", request);
        set({ plan, request, options });
        showPreferences(false);
        window.scrollTo(0, 0);
      },
      "",
      false,
    );
  }
  return (
    <main className="wrap stack">
      <h1>Plan with AI</h1>
      <form className="panel stack" hidden={!!result && !preferences} onSubmit={generate}>
        <label>
          What kind of trip are you imagining?
          <textarea
            name="prompt"
            defaultValue={params.get("q") || sessionStorage.getItem("safar-plan-draft") || ""}
            onChange={(e) => sessionStorage.setItem("safar-plan-draft", e.target.value)}
            minLength={3}
            required
            maxLength={1500}
            placeholder="A road trip through Kerala with tea gardens, waterfalls and local food…"
          />
        </label>
        <div className="grid">
          <label>
            Start date
            <input name="start_date" type="date" defaultValue={params.get("date") || ""} />
          </label>
          <label>
            Travel pace
            <select name="pace" defaultValue="">
              <option value="">Flexible</option>
              <option>Relaxed</option>
              <option>Balanced</option>
              <option>Packed</option>
            </select>
          </label>
          <label>
            Days
            <input
              required
              type="number"
              name="days"
              min={1}
              max={21}
              defaultValue={params.get("days") || 4}
            />
          </label>
          <label>
            Travellers
            <input
              required
              type="number"
              min={1}
              max={30}
              name="travellers"
              defaultValue={params.get("people") || 2}
            />
          </label>
          <label>
            Budget (₹)
            <input type="number" name="budget" min={0} placeholder="Flexible" />
          </label>
          <label>
            Interests
            <input
              name="interests"
              key={me.data?.id}
              defaultValue={me.data?.interests.join(", ")}
              placeholder="Nature, food, art"
            />
          </label>
          <TripOptions t={{ travellers: +(params.get("people") || 2) }} />
        </div>
        <button className="primary" disabled={busy}>
          <Sparkles />
          {busy ? "Building your itinerary…" : "Generate itinerary"}
        </button>
      </form>
      {result && preferences && (
        <button className="soft" onClick={() => showPreferences(false)}>
          Return to existing plan
        </button>
      )}
      {result && !preferences && (
        <>
          <EditPlan plan={result.plan} onEditing={setEditing} preview={(plan) => set({ ...result, plan })} />
          {!editing && (
            <div className="line">
              <button className="soft" onClick={() => showPreferences(true)}>
                Edit preferences
              </button>
              <button
                className="primary"
                disabled={busy}
                onClick={() =>
                  run(async () => {
                    const { plan: p, request: r, options: o } = result;
                    const start =
                      r.start_date || (/^\d{4}-\d\d-\d\d$/.test(p.days?.[0]?.date) ? p.days[0].date : null);
                    const t = await post("/trips", {
                      ...o,
                      title: p.title || p.destination,
                      destination: p.destination || p.region || r.prompt.slice(0, 140),
                      start_date: start,
                      end_date: endDate(start, p.days.length),
                      travellers: r.travellers,
                      budget: r.budget || p.budget_breakdown?.total,
                      interests: r.interests,
                      plan: p,
                    });
                    nav(base(t));
                  }, "Trip saved")
                }
              >
                Save trip
              </button>
            </div>
          )}
          {!editing && <Plan plan={result.plan} />}
        </>
      )}
    </main>
  );
}
