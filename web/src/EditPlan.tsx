import { useState } from "react";
import { base, maps, patch, useTask, type Data } from "./core";

const labels: Record<string, string> = {
  name: "Place or activity",
  time: "Start time",
  duration_min: "Duration (minutes)",
  est_cost: "Cost per person",
  area: "Area or town",
  description: "Description",
  tip: "Tip",
  lat: "Latitude",
  lon: "Longitude",
};
const numeric = ["duration_min", "est_cost", "lat", "lon"];
export function EditPlan({
  plan,
  trip,
  preview,
  onEditing,
}: {
  onEditing?: (v: boolean) => void;
  plan: Data;
  trip?: Data;
  preview?: (p: Data) => void;
}) {
  const [draft, set] = useState<Data>(),
    [review, show] = useState<Data[]>();
  const { busy, run } = useTask();
  if (trip && (trip.my_role !== "owner" || trip.is_over || trip.status === "ended")) return null;
  if (!draft)
    return (
      <button
        className="soft"
        onClick={() => {
          onEditing?.(true);
          set({ plan: structuredClone(plan), original: plan, version: trip?.plan_version });
        }}
      >
        Edit plan
      </button>
    );
  function change(item: Data, k: string, v: string) {
    item[k] = v;
    show(undefined);
    set({ ...draft });
  }
  function submit() {
    if (!draft) return;
    const copy = structuredClone(draft.plan);
    const edits: Data[] = [];
    copy.days.forEach((day: Data, d: number) =>
      day.items.forEach((s: Data, i: number) => {
        const old = draft.original.days[d].items[i];
        const changed = Object.keys(labels).filter((k) => String(s[k] ?? "").trim() !== String(old[k] ?? ""));
        if (!changed.length) return;
        const where = "Day " + day.day + ", stop " + (i + 1);
        for (const k of Object.keys(labels)) s[k] = String(s[k] ?? "").trim();
        for (const k of numeric) s[k] = s[k] === "" ? null : Number(s[k]);
        if (!s.name || !/^([01]\d|2[0-3]):[0-5]\d$/.test(s.time))
          throw Error(where + " needs a name and start time");
        if (
          !Number.isInteger(s.est_cost) ||
          s.est_cost < 0 ||
          s.est_cost > 100000000 ||
          !Number.isInteger(s.duration_min) ||
          s.duration_min < 1 ||
          s.duration_min > 1440
        )
          throw Error(where + " needs a valid duration and cost");
        if ((s.lat === null) !== (s.lon === null) || Math.abs(s.lat) > 90 || Math.abs(s.lon) > 180)
          throw Error(where + " needs a valid pair of coordinates");
        if (day.items[i - 1]?.time > s.time || day.items[i + 1]?.time < s.time)
          throw Error(where + " is out of time order");
        if (changed.some((k) => ["name", "area", "lat", "lon"].includes(k))) {
          for (const k in s) if (k.startsWith("image") || k === "geo_verified") delete s[k];
          if (s.lat === old.lat && s.lon === old.lon) s.lat = s.lon = null;
          if (s.lat != null) s.geo_verified = true;
          s.maps_url = maps(s);
        }
        edits.push({
          day: day.day,
          index: i,
          ...Object.fromEntries(Object.keys(labels).map((k) => [k, s[k]])),
        });
      }),
    );
    if (!edits.length) throw Error("No changes yet");
    if (!review) {
      show(edits);
      return;
    }
    return (async () => {
      if (trip) await patch(base(trip) + "/itinerary", { version: draft.version, edits });
      else preview?.(copy);
      set(undefined);
      onEditing?.(false);
      show(undefined);
    })();
  }
  return (
    <section className="panel stack">
      <h2>Edit itinerary</h2>
      <p>
        Edit multiple days before saving. A new place clears the previous photo and pin. Enter coordinates to
        choose a specific pin.
      </p>
      {review
        ? review.map((e) => (
            <p key={e.day + ":" + e.index}>
              Day {e.day} · {e.time} · {e.name} · {e.duration_min} min · {plan.currency} {e.est_cost}
              <br />
              {e.area} {e.description} {e.tip}
            </p>
          ))
        : draft.plan.days.map((day: Data, d: number) => (
            <div key={day.day} className="stack">
              <h3>
                Day {day.day} · {day.title}
              </h3>
              {day.items.map((s: Data, i: number) =>
                s.fixed || trip?.protected_stops?.includes(day.day + ":" + i) ? (
                  <p key={i}>
                    {s.name} · {s.fixed ? "Unlock in Adjust this day first" : "Has a visit or photo"}
                  </p>
                ) : (
                  <details key={i} open={d === 0 && i === 0}>
                    <summary>
                      {s.time} · {s.name}
                    </summary>
                    <div className="stack">
                      {Object.entries(labels).map(([k, label]) => (
                        <label key={k}>
                          {label}
                          <input
                            type={k === "time" ? "time" : numeric.includes(k) ? "number" : "text"}
                            step={k === "lat" || k === "lon" ? "any" : undefined}
                            value={s[k] ?? ""}
                            onChange={(e) => change(s, k, e.target.value)}
                          />
                        </label>
                      ))}
                    </div>
                  </details>
                ),
              )}
            </div>
          ))}
      <div className="line">
        <button
          disabled={busy}
          onClick={() => run(async () => submit(), review ? "Plan updated" : "", !!trip && !!review)}
        >
          {review ? (trip ? "Save for everyone" : "Update preview") : "Review changes"}
        </button>
        <button
          disabled={busy}
          className="soft"
          onClick={() => {
            if (review) show(undefined);
            else {
              set(undefined);
              onEditing?.(false);
            }
          }}
        >
          {review ? "Keep editing" : "Cancel"}
        </button>
      </div>
    </section>
  );
}
