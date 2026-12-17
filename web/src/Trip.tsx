import { EditPlan } from "./EditPlan";
import { useEffect, useRef, useState } from "react";
import { Link, NavLink, useParams, useNavigate } from "react-router-dom";
import {
  Map,
  Route,
  Users,
  MessagesSquare,
  Wallet,
  CheckSquare,
  Images,
  BookOpen,
  Sparkles,
  Shield,
  Settings,
  Vote,
  LayoutDashboard,
} from "lucide-react";
import {
  client,
  Wait,
  base,
  fields,
  dates,
  del,
  patch,
  post,
  useTask,
  useData,
  type Data,
  Dialog,
  notify,
  money,
} from "./core";
import { Cover, TripPreview, useTripImages } from "./Pictures";
import { Requests, Safety } from "./Account";
import { Plan, TripOptions, visibility } from "./Planner";
import { Expenses, Checklist } from "./Organise";
import { Photos, Albums } from "./Photos";
import Journey from "./Journey";
function SettingsPage({ t }: { t: Data }) {
  const nav = useNavigate(),
    me = useData("/me"),
    host = t.my_role === "owner",
    { run, busy } = useTask();
  return (
    <div className="stack">
      <h2>Trip settings</h2>
      {host && (
        <form
          className="stack panel"
          onSubmit={(e) => {
            const v = fields(e);
            run(
              () =>
                patch(base(t), {
                  ...visibility(v),
                  title: v.title,
                  start_date: v.start_date || null,
                  end_date: v.end_date || null,
                  budget: +v.budget || null,
                }),
              "Trip updated",
            );
          }}
        >
          <label>
            Title
            <input defaultValue={t.title} name="title" required />
          </label>
          <div className="grid">
            <label>
              From
              <input type="date" name="start_date" defaultValue={t.start_date} />
            </label>
            <label>
              Until
              <input type="date" name="end_date" defaultValue={t.end_date} />
            </label>
            <label>
              Budget
              <input type="number" name="budget" min={0} defaultValue={t.budget} />
            </label>
            <TripOptions t={t} />
          </div>
          <button disabled={busy}>Save changes</button>
        </form>
      )}
      <button
        className="danger"
        disabled={!me.data || busy}
        onClick={() =>
          confirm(host ? "Permanently delete this trip for all members?" : "Leave this trip?") &&
          run(async () => {
            await del(base(t) + (host ? "" : "/members/" + me.data!.id));
            nav("/trips", { replace: true });
          })
        }
      >
        {host ? "Delete trip" : "Leave trip"}
      </button>
    </div>
  );
}
function Traveller({ id }: { id: string }) {
  const [open, set] = useState(false),
    q = useData(open ? "/users/" + id : "");
  return (
    <>
      <button className="bare link" onClick={() => set(true)}>
        View profile
      </button>
      {open && (
        <Dialog title={q.data?.name || "Traveller"} close={() => set(false)}>
          <Wait q={q} />
          {q.data && (
            <>
              <p>
                {q.data.home_city} · {q.data.trip_count} trips
              </p>
              <p>{q.data.bio}</p>
              <div className="line">
                {q.data.interests.map((s: string) => (
                  <span key={s} className="tag">
                    {s}
                  </span>
                ))}
              </div>
            </>
          )}
        </Dialog>
      )}
    </>
  );
}
function over(t: Data) {
  return t.status === "ended" || t.is_over;
}
function People({ t }: { t: Data }) {
  const b = base(t),
    host = t.my_role === "owner",
    requests = useData<Data[]>(host && !over(t) ? b + "/join-requests" : ""),
    matches = useData<Data[]>(over(t) ? "" : b + "/matches"),
    { run, busy } = useTask();
  const [code, set] = useState<Data>();
  if (over(t))
    return (
      <section className="stack">
        <h2>Travellers</h2>
        {t.members.map((m: Data) => (
          <div className="panel" key={m.id}>
            {m.name} · {m.role}
          </div>
        ))}
      </section>
    );
  return (
    <div className="stack">
      <h2>Travellers</h2>
      {t.trip_type === "solo" ? (
        <Link to={b + "/settings"} className="link">
          Switch to a group trip to invite friends →
        </Link>
      ) : (
        <div className="panel stack">
          <p>Anyone with the code can join while seats remain.</p>
          <div className="line">
            <button
              disabled={busy}
              onClick={() =>
                run(async () => set(await post(b + "/invites" + (code ? "?fresh=true" : ""))), "", false)
              }
            >
              {code ? "Generate another code" : "Get invite code"}
            </button>
            {code && (
              <>
                <h3>{code.code}</h3>
                <button
                  className="soft"
                  onClick={() =>
                    run(() => navigator.clipboard.writeText(code.share_text), "Invitation copied", false)
                  }
                >
                  Copy invitation
                </button>
                {!!navigator.share && (
                  <button onClick={() => run(() => navigator.share({ text: code.share_text }), "", false)}>
                    Share
                  </button>
                )}
              </>
            )}
          </div>
        </div>
      )}
      {t.members.map((m: Data) => (
        <div className="panel spread" key={m.id}>
          <div>
            <h3>
              {m.name} · {m.role}
            </h3>
            <Traveller id={m.id} />
            <p>
              {m.home_city} {m.bio}
            </p>
            <small>{m.interests.join(" · ")}</small>
          </div>
          {host && m.id !== t.host.id && (
            <button
              className="soft"
              onClick={() => confirm("Remove " + m.name + "?") && run(() => del(b + "/members/" + m.id))}
            >
              Remove
            </button>
          )}
        </div>
      ))}
      <Wait q={requests} />
      <Requests rows={requests.data} />
      <h3>Travellers going your way</h3>
      <Wait q={matches} />
      {matches.data?.length === 0 && <p>No overlapping trips right now.</p>}
      {matches.data?.map((m) => (
        <div className="panel stack compact" key={m.id}>
          <Cover trip={m} expand />
          <h3>
            {m.host.name} · {m.destination}
          </h3>
          <Traveller id={m.host_id} />
          <p>
            {m.host.bio} · {m.overlap_days} days in common
          </p>
          <small>{m.shared_interests.join(", ")}</small>
          <div className="line">
            {m.joinable && (
              <Link className="link" to={base(m)}>
                View trip
              </Link>
            )}
            {host && t.trip_type !== "solo" && (
              <button
                disabled={busy}
                onClick={() => {
                  const message = prompt("Invite " + m.host.name + " to join. Add an optional message.");
                  if (message !== null)
                    run(() => post(b + "/invitations", { message, user_id: m.host_id }), "Invitation sent");
                }}
              >
                Invite traveller
              </button>
            )}
          </div>
        </div>
      ))}
    </div>
  );
}
function Conversation({ t, ai = false }: { t: Data; ai?: boolean }) {
  const b = base(t),
    q = useData<Data[]>(ai ? "" : b + "/messages?limit=200", 7000),
    { run, busy } = useTask();
  const [thread, set] = useState<Data[]>([]),
    [suggestions, suggest] = useState<string[]>([
      "What should I pack?",
      "How can we save money?",
      "What if it rains?",
    ]),
    [text, edit] = useState("");
  const log = useRef<HTMLDivElement>(null),
    rows = ai ? thread : q.data || [];
  useEffect(() => {
    if (log.current) log.current.scrollTop = log.current.scrollHeight;
    if (!ai && rows.length)
      post(b + "/messages/read")
        .then(() => {
          if (t.unread_messages) void client.invalidateQueries({ queryKey: [b] });
        })
        .catch((e) => notify(e.message));
  }, [rows.at(-1)?.id, rows.length, b, ai]);
  return (
    <div className="stack">
      <h2>{ai ? "AI travel assistant" : "Group chat"}</h2>
      <Wait q={q} />
      <div className="stack messages" ref={log}>
        {!rows.length && (
          <p>
            {ai
              ? "Ask about the itinerary, forecast or your travel group."
              : "Start a conversation with your group."}
          </p>
        )}
        {rows.map((m, i) => (
          <div className="panel" key={m.id || i}>
            <small>
              {m.user?.name || m.role || "Safar"}{" "}
              {m.created_at && new Date(m.created_at + "Z").toLocaleString()}
            </small>
            <p>{m.text}</p>
          </div>
        ))}
      </div>
      {ai && (
        <div className="line">
          {suggestions.map((x) => (
            <button key={x} className="soft" onClick={() => edit(x)}>
              {x}
            </button>
          ))}
        </div>
      )}
      <form
        className="line"
        onSubmit={(e) => {
          e.preventDefault();
          run(
            async () => {
              if (ai) {
                const messages = [...thread, { role: "user", text }];
                const r = await post(b + "/assistant", { messages: messages.slice(-29) });
                set([...messages, { role: "assistant", text: r.reply }]);
                suggest(r.suggestions || []);
              } else await post(b + "/messages", { text });
              edit("");
            },
            "",
            !ai,
          );
        }}
      >
        <input
          required
          value={text}
          maxLength={2000}
          onChange={(e) => edit(e.target.value)}
          placeholder={ai ? "Ask about the trip" : "Message your group"}
        />
        <button disabled={busy || !text.trim()}>{busy ? "Sending…" : "Send"}</button>
      </form>
    </div>
  );
}
function Proposals({ t }: { t: Data }) {
  const b = base(t),
    q = useData<Data[]>(b + "/proposals", 20000),
    { run, busy } = useTask(),
    [id, set] = useState(""),
    detail = useData(id ? "/proposals/" + id : "");
  return (
    <section className="stack">
      <h2>Plan changes</h2>
      <form
        className="panel stack"
        onSubmit={(e) => {
          const f = e.currentTarget,
            v = fields(e);
          run(async () => {
            await post(b + "/proposals", v);
            f.reset();
          }, "Change submitted");
        }}
      >
        <label>
          Ask AI to change your itinerary
          <textarea
            name="instruction"
            required
            minLength={2}
            maxLength={800}
            placeholder="Make day two more relaxed…"
          />
        </label>
        <p>Solo changes apply immediately. Group members can vote on proposals.</p>
        <button disabled={busy || !t.plan}>{busy ? "Working…" : "Submit change"}</button>
      </form>
      <Wait q={q} />
      {q.data?.map((p) => (
        <div key={p.id} className="stack panel">
          <h3>{p.instruction}</h3>
          <small>
            {p.author.name} · {p.status} · {p.votes.yes} yes / {p.votes.no} no · {p.votes.needed} needed
          </small>
          {p.change_summary.map((s: string, i: number) => (
            <p key={i}>{s}</p>
          ))}
          <button className="soft" onClick={() => set(p.id)}>
            Preview itinerary
          </button>
          {p.status === "open" && (
            <div className="line">
              {[true, false].map((yes) => (
                <button
                  key={String(yes)}
                  disabled={busy || yes === p.my_vote}
                  onClick={() => run(() => post("/proposals/" + p.id + "/vote", { yes }))}
                >
                  Vote {yes ? "yes" : "no"}
                </button>
              ))}
              {t.my_role === "owner" &&
                [true, false].map((apply) => (
                  <button
                    className="soft"
                    key={String(apply)}
                    onClick={() =>
                      confirm("Override voting and " + (apply ? "apply" : "reject") + "?") &&
                      run(() => post("/proposals/" + p.id + "/decide", { apply }))
                    }
                  >
                    {apply ? "Apply now" : "Reject"}
                  </button>
                ))}
            </div>
          )}
        </div>
      ))}
      {id && (
        <Dialog title="Proposed changes" close={() => set("")}>
          <Wait q={detail} />
          {detail.data?.proposed_plan && <Plan plan={detail.data.proposed_plan} />}
        </Dialog>
      )}
    </section>
  );
}
function Overview({ t }: { t: Data }) {
  const { run, busy } = useTask();
  return (
    <section className="stack">
      <div className="card">
        <div className="cover">
          <Cover trip={t} expand />
        </div>
        <div className="pad stack">
          <h2>{t.destination}</h2>
          <p>{t.description || t.plan?.summary}</p>
          <div className="line">
            {[t.trip_type, t.member_count + " travellers", t.budget && money(t.budget), ...t.interests]
              .filter(Boolean)
              .map((x, i) => (
                <span className="tag" key={i}>
                  {x}
                </span>
              ))}
          </div>
          <Traveller id={t.host.id} />
          <p>
            Hosted by {t.host.name} · {t.host.home_city} {t.host.bio}
          </p>
        </div>
      </div>
      {t.my_role ? (
        <>
          <div className="line">
            <Link className="btn primary" to={base(t) + "/plan"}>
              View itinerary
            </Link>
            {(!over(t) || t.started_at) && (
              <Link className="btn" to={base(t) + "/live"}>
                {over(t) ? "Journey recap" : "Live journey"}
              </Link>
            )}
            <Link to={base(t) + "/photos"} className="link">
              {t.photo_count} photos
            </Link>
          </div>
          {over(t) ? (
            <div className="line">
              <Link to={base(t) + "/albums"} className="btn">
                Memories
              </Link>
              <Link to={base(t) + "/expenses"} className="btn soft">
                Settle up
              </Link>
            </div>
          ) : (
            <p>{t.plan?.getting_there}</p>
          )}
          <TripPreview t={t} />
        </>
      ) : (
        <>
          {over(t) ? (
            <p>Trip complete</p>
          ) : (
            <form
              className="panel stack"
              onSubmit={(e) => {
                const v = fields(e);
                run(() => post(base(t) + "/join-requests", v), "Request sent");
              }}
            >
              <label>
                Introduce yourself
                <textarea name="message" maxLength={600} />
              </label>
              <button disabled={busy || t.my_request_status === "pending" || !t.seats_left}>
                {t.my_request_status === "pending" ? "Request pending" : "Request to join"}
              </button>
            </form>
          )}
          <button
            className="soft"
            onClick={() => {
              const reason = prompt("Reason for reporting this host");
              if (reason) run(() => post("/users/" + t.host.id + "/report", { reason }), "Report submitted");
            }}
          >
            Report host
          </button>
          {t.plan && <Plan plan={t.plan} />}
        </>
      )}
    </section>
  );
}
import { Travel, useUpdates } from "./Travel";
const tabs = [
  ["", "Overview", LayoutDashboard],
  ["today", "Dashboard", LayoutDashboard],
  ["plan", "Itinerary", Map],
  ["live", "Live journey", Route],
  ["people", "Travellers", Users],
  ["chat", "Group chat", MessagesSquare],
  ["changes", "Plan changes", Vote],
  ["expenses", "Expenses", Wallet],
  ["checklist", "Checklist", CheckSquare],
  ["photos", "Photos", Images],
  ["albums", "AI albums", BookOpen],
  ["assistant", "AI assistant", Sparkles],
  ["safety", "Safety", Shield],
  ["settings", "Settings", Settings],
] as const;
export default function Trip() {
  const { id, tab = "" } = useParams(),
    q = useTripImages(id!),
    t = q.data,
    { run, busy } = useTask();
  useUpdates(t?.my_role ? base(t) : "");
  if (!t)
    return (
      <main className="wrap">
        <Wait q={q} />
      </main>
    );
  const hidden = (path: string) =>
    over(t) &&
    (["changes", "settings", "checklist", "assistant", "safety"].includes(path) ||
      (path === "live" && !t.started_at));
  const screens: Record<string, React.ReactNode> = {
    plan: t.plan ? (
      <>
        <EditPlan plan={t.plan} trip={t} />
        {!over(t) && (
          <Link className="link" to={base(t) + "/changes"}>
            Ask AI for changes →
          </Link>
        )}
        <Plan plan={t.plan} trip={t} />
      </>
    ) : over(t) ? (
      <p>No saved itinerary</p>
    ) : t.my_role === "owner" ? (
      <button
        disabled={busy}
        onClick={() => run(() => post(base(t) + "/plan", { prompt: "Plan a trip to " + t.destination }))}
      >
        Generate itinerary
      </button>
    ) : (
      <p>Waiting for the host to add a plan.</p>
    ),
    today: <Travel t={t} />,
    people: <People t={t} />,
    live: <Journey t={t} />,
    chat: <Conversation t={t} />,
    assistant: <Conversation ai t={t} />,
    changes: <Proposals t={t} />,
    settings: <SettingsPage t={t} />,
    expenses: <Expenses t={t} />,
    checklist: <Checklist t={t} />,
    photos: <Photos t={t} />,
    albums: <Albums t={t} />,
    safety: <Safety t={t} />,
  };
  return (
    <main className="wrap stack">
      <Link to={t.my_role ? "/trips" : "/explore"} className="link">
        ← {t.my_role ? "My trips" : "Explore"}
      </Link>
      <h1>{t.title}</h1>
      <p>
        {dates(t)} · {t.status}
      </p>
      <div className={t.my_role ? "workspace" : ""}>
        {t.my_role && (
          <aside>
            {tabs
              .filter(([path]) => !hidden(path))
              .map(([path, label, Icon]) => (
                <NavLink end key={path} to={base(t) + (path ? "/" + path : "")}>
                  <Icon size={18} />
                  {over(t) && path === "live"
                    ? "Journey recap"
                    : over(t) && path === "today"
                      ? "Trip recap"
                      : label}
                  {path === "chat" && !!t.unread_messages && tab !== "chat"
                    ? " (" + t.unread_messages + ")"
                    : ""}
                </NavLink>
              ))}
          </aside>
        )}
        <div key={id + ":" + tab} className="stack">
          {(t.my_role && !hidden(tab) && screens[tab]) || <Overview t={t} />}
        </div>
      </div>
    </main>
  );
}
