import { useEffect, useRef, useState } from "react";
import { post, client, type Data } from "./core";

export function distance(lat: number, lon: number, target: Data) {
  const rad = Math.PI / 180;
  const x =
    Math.sin(((target.lat - lat) * rad) / 2) ** 2 +
    Math.cos(lat * rad) * Math.cos(target.lat * rad) * Math.sin(((target.lon - lon) * rad) / 2) ** 2;
  return 12742000 * Math.asin(Math.sqrt(Math.min(1, x)));
}

export function JourneyTools({ d, b, busy }: { d: Data; b: string; busy: boolean }) {
  const [sharing, share] = useState(false),
    [arrival, auto] = useState(false),
    [traffic, adjust] = useState(false);
  const [message, say] = useState(""),
    [result, report] = useState(""),
    [demo, simulate] = useState("");
  const current = useRef({ d, busy }),
    leg = useRef("");
  current.current = { d, busy };
  const day = d.day.day,
    i = d.next_index,
    s = d.stops[i],
    previous = d.stops[i - 1];
  const eligible = !d.following && day === d.today_day;
  useEffect(() => {
    if (!eligible) auto(false);
  }, [eligible]);
  useEffect(() => {
    report("");
    simulate("");
  }, [day, i]);
  useEffect(() => {
    if (!sharing && !arrival) return;
    if (!navigator.geolocation) {
      say("GPS unavailable. Use manual arrival.");
      auto(false);
      share(false);
      return;
    }
    let done = false,
      waiting = false,
      first = true,
      since = 0,
      key = "";
    const stream = Date.now().toString() + Math.random().toString(36).slice(2);
    const clear = () =>
      post(b + "/coordination", { action: "stop_pin", tracking: true, stream }).catch(() => {});
    function hidden() {
      if (document.hidden) {
        done = true;
        auto(false);
        share(false);
        say("GPS stopped when you left the tab.");
      }
    }
    function sample() {
      if (done || waiting || document.hidden) return;
      waiting = true;
      navigator.geolocation.getCurrentPosition(
        async (pos) => {
          if (done) return;
          try {
            const { latitude: lat, longitude: lon, accuracy, speed } = pos.coords;
            if (accuracy > 100 || accuracy <= 0 || Math.abs(Date.now() - pos.timestamp) > 20000) {
              since = 0;
              say("Waiting for a more accurate location…");
              return;
            }
            const { d: v, busy: working } = current.current;
            const target = v.stops[v.next_index];
            const metres = target?.lat != null && target.lon != null ? distance(lat, lon, target) : Infinity;
            say(
              Number.isFinite(metres)
                ? Math.round(metres) + " m to " + target.name + " · ±" + Math.round(accuracy) + " m"
                : "GPS active · No mapped next stop",
            );
            if (
              arrival &&
              !working &&
              !v.following &&
              v.today_day === v.day.day &&
              v.current_index == null &&
              metres <= 100 &&
              accuracy <= 40 &&
              (speed ?? 0) <= 4
            ) {
              const version = v.day.day + ":" + v.next_index + ":" + target.journey_version;
              if (key !== version || !since || pos.timestamp - since > 45000) {
                key = version;
                since = pos.timestamp;
              } else if (pos.timestamp - since >= 8000) {
                since = 0;
                await post(b + "/stops/" + v.day.day + "/" + v.next_index + "/reach", {
                  journey_version: target.journey_version,
                });
                void client.invalidateQueries();
              }
            } else since = 0;
            if (!done && sharing) {
              await post(b + "/coordination", {
                action: "pin",
                tracking: true,
                stream,
                start: first,
                lat,
                lon,
              });
              first = false;
              if (done) void clear();
            }
          } catch (e) {
            const reason = e instanceof Error ? e.message : "Location update failed";
            if (!done) {
              say(reason);
              if (reason.includes("sharing stopped")) share(false);
            }
          } finally {
            waiting = false;
          }
        },
        (error) => {
          waiting = false;
          since = 0;
          if (done) return;
          say("GPS unavailable. You can still mark arrival manually.");
          if (error.code === 1) {
            share(false);
            auto(false);
          }
        },
        { enableHighAccuracy: true, maximumAge: 0, timeout: 10000 },
      );
    }
    document.addEventListener("visibilitychange", hidden);
    sample();
    const timer = window.setInterval(sample, 12000);
    return () => {
      done = true;
      clearInterval(timer);
      document.removeEventListener("visibilitychange", hidden);
      if (sharing) void clear();
    };
  }, [b, sharing, arrival]);
  async function check(preview: boolean) {
    report("Checking…");
    try {
      const r = await post(b + "/days/" + day + "/traffic", { index: i, demo: preview });
      if (r.applied) void client.invalidateQueries();
      if (current.current.d.day.day === day && current.current.d.next_index === i)
        report(
          [r.message, ...(r.changes || []).map((c: Data) => c.name + " · " + c.before + " → " + c.time)].join(
            "\n",
          ),
        );
    } catch (e) {
      report(e instanceof Error ? e.message : "Traffic unavailable");
    }
  }
  useEffect(() => {
    if (
      !traffic ||
      !d.is_owner ||
      day !== d.today_day ||
      d.current_index != null ||
      !s ||
      previous?.my_status !== "left"
    )
      return;
    const marker = day + ":" + i + ":" + previous.left_at;
    if (leg.current === marker) return;
    leg.current = marker;
    void check(false);
  }, [traffic, day, i, d.current_index, d.today_day, d.is_owner, previous?.my_status, previous?.left_at]);
  return (
    <details className="panel">
      <summary>
        GPS & traffic {sharing ? "· Sharing live location" : ""} {arrival ? "· Auto-arrive" : ""}{" "}
        {traffic ? "· Auto traffic" : ""}
      </summary>
      <div className="stack">
        <label className="check">
          <input
            type="checkbox"
            checked={sharing}
            onChange={(e) => {
              share(e.target.checked);
              say("");
            }}
          />
          Share live GPS with trip members
        </label>
        <small>
          Updates about every 12 seconds on this tab. The latest pin expires in 75 seconds. See pins on
          Dashboard.
        </small>
        {eligible && (
          <>
            <label className="check">
              <input type="checkbox" checked={arrival} onChange={(e) => auto(e.target.checked)} />
              Auto-arrive {d.leading ? "for the group" : ""}
            </label>
            <small>
              Two accurate readings within 100 m at walking speed or slower. Works without sharing your GPS.
              Manual arrival remains available.
            </small>
          </>
        )}
        {message && <p>{message}</p>}
        {d.is_owner && (
          <>
            <label className="check">
              <input
                disabled={!d.traffic_available}
                type="checkbox"
                checked={traffic}
                onChange={(e) => adjust(e.target.checked)}
              />
              Auto-adjust for car traffic
            </label>
            <small>
              {d.traffic_available
                ? "Send stop coordinates to TomTom on departure today and shift unlocked stops for everyone. Undo in Dashboard."
                : "Configure TOMTOM_API_KEY on the server for real traffic. The demo works without a key."}
            </small>
          </>
        )}
        {s && (
          <div className="line">
            <button
              className="soft"
              onClick={() =>
                simulate("Demo · Arrival detected at " + s.name + " (75 m → 25 m). No check-in saved.")
              }
            >
              Demo arrival
            </button>
            {d.is_owner && (
              <button className="soft" onClick={() => check(true)}>
                Demo delay +20 min
              </button>
            )}
          </div>
        )}
        {demo && <p>{demo}</p>}
        {result && <p style={{ whiteSpace: "pre-line" }}>{result}</p>}
      </div>
    </details>
  );
}
