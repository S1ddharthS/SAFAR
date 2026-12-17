import { useState } from "react";
import { Link, useNavigate, useSearchParams } from "react-router-dom";
import {
  ArrowRight,
  ArrowLeft,
  MapPin,
  CalendarDays,
  UsersRound,
  Sparkles,
  ArrowUpRight,
  Bookmark,
  Compass,
  Ticket,
} from "lucide-react";
import {
  base,
  dates,
  fields,
  money,
  post,
  token,
  useData,
  useTask,
  Wait,
  type Data,
  type Form,
  Dialog,
} from "./core";
const places = [
  [
    "Kashmir",
    "Dal Lake, Srinagar",
    "/kashmir.jpg",
    "Glide past floating gardens in a shikara, then head up to the meadows of Gulmarg.",
    "5",
    "Mountains",
  ],
  [
    "Kerala",
    "Alleppey, Kerala",
    "/trip0.jpg",
    "Drift through palm-lined backwaters and follow the spice trails into Munnar.",
    "5",
    "Backwaters",
  ],
  [
    "Jaipur",
    "Jaipur, Rajasthan",
    "/trip1.jpg",
    "Explore the Pink City’s courtyards, rooftop cafés and old bazaars.",
    "3",
    "Heritage",
  ],
  [
    "Goa",
    "South Goa",
    "/trip2.jpg",
    "Find a quiet stretch of sand, beachside seafood and colourful village lanes.",
    "4",
    "Beaches",
  ],
  [
    "Manali",
    "Manali, Himachal Pradesh",
    "/trip3.jpg",
    "Follow the Beas River through pine forests and mountain villages.",
    "4",
    "Mountains",
  ],
];
import { Cover } from "./Pictures";
export function Cards({ items }: { items: Data[] }) {
  return (
    <div className="grid">
      {items.map((t) => (
        <Link className="card trip" to={base(t)} key={t.id}>
          <Cover trip={t} />
          <div className="pad stack compact">
            <div className="spread">
              <small>{t.destination}</small>
              <span className="tag">{t.status === "planned" ? t.trip_type : t.status}</span>
            </div>
            <h3>{t.title}</h3>
            <span>{dates(t)}</span>
            <div className="spread">
              <span>
                {t.my_role ? t.member_count + " travelling" : t.seats_left + " seats left"}{" "}
                {t.unread_messages > 0 ? " · " + t.unread_messages + " unread" : ""}
              </span>
              <b>{t.budget ? money(t.budget) : t.host?.name}</b>
            </div>
            {t.shared_interests?.length > 0 && (
              <small>Shared interests · {t.shared_interests.join(", ")}</small>
            )}
          </div>
        </Link>
      ))}
    </div>
  );
}
function Join() {
  const [code, set] = useState(""),
    [preview, view] = useState(""),
    q = useData(preview ? "/invites/" + preview : ""),
    nav = useNavigate(),
    { run, busy } = useTask();
  return (
    <div className="panel stack">
      <form
        className="line"
        onSubmit={(e) => {
          e.preventDefault();
          view(code.trim().toUpperCase());
        }}
      >
        <Ticket />
        <input
          aria-label="Invite code"
          value={code}
          onChange={(e) => {
            set(e.target.value);
            view("");
          }}
          placeholder="6-letter invite code"
          required
          minLength={6}
          maxLength={6}
          pattern="[A-Za-z0-9]{6}"
        />
        <button>Preview invite</button>
      </form>
      <Wait q={q} />
      {q.data && (
        <div className="spread">
          {q.data.title} · {q.data.host.name}
          <button
            disabled={busy}
            onClick={() => run(async () => nav(base(await post("/invites/" + preview + "/accept"))))}
          >
            Join trip
          </button>
        </div>
      )}
    </div>
  );
}
import { Today } from "./Today";
export function Home() {
  const nav = useNavigate(),
    [slide, show] = useState(0),
    [selected, select] = useState<string[]>(),
    [saved, save] = useState<string[]>(() => JSON.parse(localStorage.safarSaved || "[]")),
    [only, filter] = useState(false);
  const me = useData(token() ? "/me" : ""),
    requests = useData(token() ? "/me/join-requests" : "");
  const trips = useData<Data[]>(token() ? "/trips" : ""),
    active = trips.data
      ?.filter((t) => !t.is_over)
      .sort(
        (a, b) =>
          Number(b.status === "live") - Number(a.status === "live") ||
          String(a.start_date || "z").localeCompare(b.start_date || "z"),
      );
  function start(e: Form) {
    const data = fields(e);
    nav("/plan?" + new URLSearchParams(data));
  }
  return (
    <>
      {trips.data?.length ? <div className="wrap"><Today compact trip={active?.[0] ?? trips.data[0]}/></div> : null}
      <section className="hero" style={{ backgroundImage: "url(" + places[slide][2] + ")" }}>
        <div className="wrap heroInner">
          <div className="kicker">
            <i /> {me.data ? "Welcome back, " + me.data.name.split(" ")[0] : "AI-powered travel planner"}
          </div>
          <h1>
            Your next adventure
            <br />
            <em>starts here.</em>
          </h1>
          <p>Plan your trip, find travel buddies and turn moments into memories.</p>
          <form className="finder" onSubmit={start}>
            <label>
              <MapPin />
              <span>
                Destination
                <input name="q" placeholder="Where to?" aria-label="Destination" />
              </span>
            </label>
            <label>
              <CalendarDays />
              <span>
                Start date
                <input name="date" type="date" aria-label="Start date" />
              </span>
            </label>
            <label>
              <UsersRound />
              <span>
                Travellers
                <select name="people" defaultValue="2">
                  {Array.from({ length: 30 }, (_, i) => (
                    <option value={i + 1} key={i}>
                      {i + 1} {i ? "people" : "person"}
                    </option>
                  ))}
                </select>
              </span>
            </label>
            <button className="primary">
              <Sparkles size={19} />
              Plan with AI
            </button>
          </form>
          <div className="spread heroBottom">
            <div className="line">
              <button
                className="circle"
                aria-label="Previous destination"
                onClick={() => show((slide + 4) % 5)}
              >
                <ArrowLeft />
              </button>
              <button className="circle" aria-label="Next destination" onClick={() => show((slide + 1) % 5)}>
                <ArrowRight />
              </button>
              <div className="ticks">
                {places.map((p, i) => (
                  <button
                    key={p[0]}
                    aria-label={p[0]}
                    className={i === slide ? "current" : ""}
                    onClick={() => show(i)}
                  />
                ))}
              </div>
            </div>
            <button className="bare" onClick={() => select(places[slide])}>
              <MapPin size={16} />
              {places[slide][1]}
            </button>
          </div>
        </div>
      </section>
      <div className="wrap sections">
        {token() && (
          <section className="stack">
            <div className="spread">
              <h2>Your journeys</h2>
              <Link className="link" to="/trips">
                All trips →
              </Link>
            </div>
            {!!requests.data?.incoming?.length && (
              <Link className="link" to="/profile">
                Review join requests ({requests.data.incoming.length}) →
              </Link>
            )}
            <Wait q={trips} />
            {active?.length ? <Cards items={active.slice(0, 3)} /> : <Join />}
          </section>
        )}
        <section className="stack" id="destinations">
          <div className="spread">
            <h2>{only ? "Saved destinations" : "Popular destinations"}</h2>
            <button className="bare link" onClick={() => filter(!only)}>
              <Bookmark size={17} />
              {only ? "Show all" : "Saved"} {!only && saved.length > 0 && "(" + saved.length + ")"}
            </button>
          </div>
          <div className="destGrid">
            {places
              .slice(1)
              .filter((p) => !only || saved.includes(p[0]))
              .map((p) => (
                <article key={p[0]} className="destination">
                  <button className="photoBtn" onClick={() => select(p)}>
                    <img src={p[2]} alt="" />
                    <span>
                      <small>{p[5]}</small>
                      <strong>
                        {p[0]} <ArrowUpRight />
                      </strong>
                    </span>
                  </button>
                  <button
                    aria-label={"Save " + p[0]}
                    aria-pressed={saved.includes(p[0])}
                    className="save"
                    onClick={() => {
                      const next = saved.includes(p[0]) ? saved.filter((s) => s !== p[0]) : [...saved, p[0]];
                      save(next);
                      localStorage.safarSaved = JSON.stringify(next);
                    }}
                  >
                    <Bookmark size={18} fill={saved.includes(p[0]) ? "currentColor" : "none"} />
                  </button>
                </article>
              ))}
          </div>
          {only && !saved.length && <p>Tap the bookmark on a destination to save it here.</p>}
        </section>
        <section className="features">
          <div className="stack">
            <div className="kicker">
              <i />
              How Safar works
            </div>
            <h2>From the first idea to the last photo</h2>
            <div>
              <h3>01 · Make a plan</h3>
              <p>Choose dates, interests and a budget. Review an AI itinerary day by day on the map.</p>
            </div>
            <div>
              <h3>02 · Travel together</h3>
              <p>Invite friends, vote on changes and split the costs as you go.</p>
            </div>
            <div>
              <h3>03 · Keep the memories</h3>
              <p>Add photos from each stop and turn them into a travel album with captions and stories.</p>
            </div>
            <Link className="link" to="/plan">
              Start planning →
            </Link>
          </div>
          <div className="postcards">
            <figure>
              <img src="/trip2.jpg" alt="Goa coast" />
              <figcaption>South Goa</figcaption>
            </figure>
            <figure>
              <img src="/trip0.jpg" alt="Kerala backwaters" />
              <figcaption>Alleppey</figcaption>
            </figure>
          </div>
        </section>
        <section className="panel spread">
          <div>
            <h2>Going the same way?</h2>
            <p>Meet travellers with overlapping dates and shared interests.</p>
          </div>
          <Link to="/explore" className="btn">
            <Compass />
            Explore open trips
          </Link>
        </section>
      </div>
      {selected && (
        <Dialog title={selected[0]} close={() => select(undefined)}>
          <img className="banner" src={selected[2]} alt={selected[1]} />
          <p>{selected[3]}</p>
          <Link className="primary btn" to={"/plan?q=" + selected[0] + "&days=" + selected[4]}>
            Plan {selected[4]} days in {selected[0]} <ArrowRight />
          </Link>
          <Link className="link" to={"/explore?q=" + selected[0]}>
            Find travel buddies
          </Link>
        </Dialog>
      )}
    </>
  );
}
export function Trips({ explore = false }: { explore?: boolean }) {
  const [params, search] = useSearchParams(),
    [tab, set] = useState("Upcoming");
  const query = new URLSearchParams(params);
  query.delete("interest");
  const q = useData<Data[]>(explore ? "/explore?" + query : "/trips");
  const items = q.data?.filter((t) =>
    explore
      ? !params.get("interest") ||
        t.interests?.some((s: string) => s.toLowerCase().includes(params.get("interest")!.toLowerCase()))
      : tab === "Hosting"
        ? t.my_role === "owner"
        : tab === "Live"
          ? t.status === "live"
          : tab === "Memories"
            ? t.is_over
            : !t.is_over && t.status !== "live",
  );
  return (
    <main className="wrap stack">
      <div className="spread">
        <h1>{explore ? "Explore open trips" : "My trips"}</h1>
        <Link to="/plan" className="btn primary">
          <Sparkles />
          Plan a trip
        </Link>
      </div>
      {explore ? (
        <form
          className="line panel"
          onSubmit={(e) => search(Object.fromEntries(Object.entries(fields(e)).filter(([, v]) => v)))}
        >
          <label>
            Destination
            <input name="q" defaultValue={params.get("q") || ""} placeholder="Anywhere" />
          </label>
          <label>
            From
            <input type="date" name="from_date" defaultValue={params.get("from_date") || ""} />
          </label>
          <label>
            Until
            <input type="date" name="to_date" defaultValue={params.get("to_date") || ""} />
          </label>
          <label>
            Interest
            <input name="interest" placeholder="e.g. Food" defaultValue={params.get("interest") || ""} />
          </label>
          <button>Search</button>
        </form>
      ) : (
        <>
          {tab!=="Memories"&&<Join />}
          <div className="line">
            {["Upcoming", "Live", "Memories", "Hosting"].map((x) => (
              <button className={tab === x ? "" : "soft"} key={x} onClick={() => set(x)}>
                {x}
              </button>
            ))}
          </div>
        </>
      )}
      <Wait q={q} />
      {items?.length === 0 && (
        <p>{explore ? "No open trips match. Try different dates or destinations." : "No trips here yet."}</p>
      )}
      <Cards items={items || []} />
    </main>
  );
}
