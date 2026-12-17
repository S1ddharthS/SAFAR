import { useRef, useState } from "react";
import { base, fields, useData, useTask, post, del, patch, http, money, Bars, Wait, type Data } from "./core";
import { Trash2 } from "lucide-react";
export function Expenses({ t }: { t: Data }) {
  const b = base(t),
    path = b + "/expenses",
    q = useData(path),
    balance = useData(path + "/balances"),
    me = useData("/me"),
    s = balance.data,
    { run, busy } = useTask();
  const [split, set] = useState("equal"),
    [scope, setScope] = useState("group"),
    custom = split !== "equal",
    [lines, setLines] = useState<string[]>([]);
  const editor = useRef<HTMLFormElement>(null);
  function draft(title: string, amount?: number) {
    if (!editor.current) return;
    (editor.current.elements.namedItem("title") as HTMLInputElement).value = title;
    if (amount) (editor.current.elements.namedItem("amount") as HTMLInputElement).value = String(amount);
  }
  function dictate() {
    const browser = window as any;
    const Speech = browser.SpeechRecognition || browser.webkitSpeechRecognition;
    if (!Speech) {
      alert("Use the microphone on your keyboard to dictate an expense.");
      return;
    }
    const speech = new Speech();
    speech.lang = "en-IN";
    speech.onresult = (e: any) => {
      const text = e.results[0][0].transcript;
      const sum = text.replaceAll(",", "").match(/[0-9]+(?:[.][0-9]+)?/);
      draft(text, sum ? Number(sum[0]) : undefined);
    };
    speech.onerror = () => alert("Speech unavailable. Enter the expense manually.");
    speech.start();
  }
  async function download() {
    const r = await http.get(path + "/export", { responseType: "blob" });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(r.data);
    a.download = "safar-expenses.csv";
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  }
  return (
    <section className="stack">
      <div className="spread">
        <h2>Expenses</h2>
        <button className="soft" onClick={() => run(download, "", false)}>
          Export CSV
        </button>
      </div>
      <Wait q={q} />
      <Wait q={balance} />
      {s && (
        <div className="panel stack">
          <div className="spread">
            {[
              ["Spent", s.total],
              ["Your share", s.my_share],
              ["Budget", s.planned_budget ?? t.budget],
            ].map(([k, v]) => (
              <div key={k}>
                <small>{k}</small>
                <h3>{money(v)}</h3>
              </div>
            ))}
          </div>
          <Bars values={s.by_category} />
          <p>
            Shared funds {money(s.wallet || 0)} | Personal spend {money(s.personal || 0)}
          </p>
          <small>
            Contributions and purchases are records only. Shared funds do not change individual debts.
          </small>
        </div>
      )}
      {q.data && me.data && (
        <form
          ref={editor}
          className="stack panel"
          onSubmit={(e) => {
            const form = e.currentTarget,
              ids = new FormData(form).getAll("split"),
              v = fields(e);
            run(async () => {
              if (scope === "group" && !custom && !ids.length)
                throw new Error("Select at least one traveller.");
              const shares = custom
                ? Object.fromEntries(
                    t.members.filter((m: Data) => +v[m.id] > 0).map((m: Data) => [m.id, +v[m.id]]),
                  )
                : undefined;
              if (scope === "group" && custom && !Object.keys(shares!).length)
                throw new Error("Enter each traveller’s share.");
              await post(path, {
                amount: +v.amount,
                title: v.title,
                category: v.category,
                paid_by: v.paid_by,
                scope,
                split_between: ids,
                shares: split === "custom" ? shares : undefined,
                percentages: split === "percent" ? shares : undefined,
              });
              form.reset();
              set("equal");
              setScope("group");
              setLines([]);
            }, "Expense added");
          }}
        >
          <h3>Add an expense</h3>
          <div className="line">
            <button type="button" className="soft" onClick={dictate}>
              Dictate expense
            </button>
            <label>
              Scan receipt
              <input
                type="file"
                accept="image/jpeg,image/png"
                onChange={(e) => {
                  const file = e.target.files?.[0];
                  e.target.value = "";
                  if (
                    !file ||
                    !confirm(
                      "Send this receipt to the configured AI provider (Gemini or Ollama) to extract totals? Hide card or account details first.",
                    )
                  )
                    return;
                  run(
                    async () => {
                      const form = new FormData();
                      form.append("file", file);
                      form.append("consent", "true");
                      const result = await post(b + "/receipt", form);
                      draft(result.title, result.amount);
                      setLines(result.items);
                    },
                    "Review before saving",
                    false,
                  );
                }}
              />
            </label>
          </div>
          {lines.map((line, i) => (
            <small key={i}>{line}</small>
          ))}
          <label>
            Record as
            <select
              value={scope}
              onChange={(e) => {
                setScope(e.target.value);
                set("equal");
              }}
            >
              <option value="group">Group expense</option>
              <option value="personal">Private expense</option>
              <option value="deposit">Contribution to shared funds</option>
              {t.my_role === "owner" && <option value="withdrawal">Purchase from shared funds</option>}
            </select>
          </label>
          <div className="grid">
            <label>
              What for?
              <input name="title" required placeholder="Lunch" />
            </label>
            <label>
              Amount (₹)
              <input required type="number" name="amount" min=".01" step=".01" />
            </label>
            <label>
              Category
              <select name="category">
                {q.data.categories.map((x: string) => (
                  <option key={x}>{x}</option>
                ))}
              </select>
            </label>
            {scope === "group" && (
              <label>
                Paid by
                <select name="paid_by" defaultValue={me.data.id}>
                  {t.members.map((m: Data) => (
                    <option value={m.id} key={m.id}>
                      {m.name}
                    </option>
                  ))}
                </select>
              </label>
            )}
          </div>
          {scope === "group" && (
            <>
              <label>
                Split
                <select value={split} onChange={(e) => set(e.target.value)}>
                  <option value="equal">Equally between selected travellers</option>
                  <option value="custom">Custom amounts</option>
                  <option value="percent">Percentages (total 100)</option>
                </select>
              </label>
              <div className="line">
                {t.members.map((m: Data) => (
                  <label className="check" key={m.id}>
                    {custom ? (
                      <input type="number" min="0" step=".01" name={m.id} placeholder="₹" />
                    ) : (
                      <input type="checkbox" name="split" value={m.id} defaultChecked />
                    )}
                    {m.name}
                  </label>
                ))}
              </div>
            </>
          )}
          <button disabled={busy}>Add expense</button>
        </form>
      )}
      {s?.per_member && (
        <details className="panel">
          <summary>Individual balances</summary>
          {s.per_member.map((m: Data) => (
            <div key={m.user_id} className="spread">
              {m.name}
              <b>
                {m.net > 0 ? "Receives " : m.net < 0 ? "Owes " : ""}
                {money(Math.abs(m.net))}
              </b>
            </div>
          ))}
        </details>
      )}
      <h3>Settle up</h3>
      {s?.transfers.length === 0 && <p>Everyone is settled.</p>}
      {s?.transfers.map((x: Data, i: number) => (
        <div key={i} className="spread">
          {x.from_name} owes {x.to_name} {money(x.amount)}
          {x.from === me.data?.id && (
            <button
              className="soft"
              onClick={() => {
                const pa = prompt(
                  "Enter the verified UPI ID for " + x.to_name + ". Check the recipient in your payment app.",
                );
                if (pa && /^[a-z0-9._-]+@[a-z0-9.-]+$/i.test(pa))
                  location.href =
                    "upi://pay?" +
                    new URLSearchParams({ pa, pn: x.to_name, am: Number(x.amount).toFixed(2), cu: "INR" });
              }}
            >
              Open UPI
            </button>
          )}
          {x.from === me.data?.id && (
            <button
              disabled={busy}
              onClick={() =>
                confirm("Record this repayment? No money will be transferred.") &&
                run(() => post(b + "/settlements", { to_user: x.to, amount: x.amount }))
              }
            >
              Mark paid
            </button>
          )}
        </div>
      ))}
      <h3>History</h3>
      {q.data?.items.map((x: Data) => (
        <div key={x.id} className="panel spread">
          <div>
            <b>
              {x.scope && x.scope !== "group" ? x.scope + " | " : ""}
              {x.title} · {money(x.amount)}
            </b>
            <p>
              {x.paid_by.name} · {x.category} · {x.spent_at.slice(0, 10)}
            </p>
            <small>{x.shares.map((a: Data) => a.name + " " + money(a.amount)).join(" · ")}</small>
          </div>
          {(x.created_by === me.data?.id || t.my_role === "owner") && (
            <button
              className="icon"
              aria-label="Delete expense"
              onClick={() => confirm("Delete this entry?") && run(() => del("/expenses/" + x.id))}
            >
              <Trash2 />
            </button>
          )}
        </div>
      ))}
    </section>
  );
}
export function Checklist({ t }: { t: Data }) {
  const b = base(t) + "/checklist",
    q = useData<Data[]>(b),
    { run, busy } = useTask(),
    [filter, set] = useState("all"),
    categories = ["packing", "booking", "todo"];
  const done = q.data?.filter((x) => x.done).length || 0;
  return (
    <section className="stack">
      <div className="spread">
        <h2>Checklist</h2>
        <button disabled={busy} onClick={() => run(() => post(b + "/suggest"), "Suggestions added")}>
          AI suggestions
        </button>
      </div>
      <form
        className="line panel"
        onSubmit={(e) => {
          const f = e.currentTarget,
            v = fields(e);
          run(async () => {
            await post(b, { ...v, assignee_id: v.assignee_id || null });
            f.reset();
          });
        }}
      >
        <input name="text" placeholder="Add a task" required maxLength={200} />
        <select name="category" aria-label="Category">
          {categories.map((c) => (
            <option key={c}>{c}</option>
          ))}
        </select>
        <select name="assignee_id" aria-label="Assignee">
          <option value="">Anyone</option>
          {t.members.map((m: Data) => (
            <option key={m.id} value={m.id}>
              {m.name}
            </option>
          ))}
        </select>
        <button disabled={busy}>Add</button>
      </form>
      <Wait q={q} />
      <span>
        {done} of {q.data?.length || 0} complete
      </span>
      <progress value={done} max={q.data?.length || 1} />
      <div className="line">
        {["all", ...categories].map((c) => (
          <button className={filter === c ? "" : "soft"} key={c} onClick={() => set(c)}>
            {c}
          </button>
        ))}
      </div>
      {q.data
        ?.filter((x) => filter === "all" || filter === x.category)
        .map((x) => (
          <div key={x.id} className="spread panel">
            <label className="check">
              <input
                type="checkbox"
                checked={x.done}
                disabled={busy}
                onChange={() => run(() => patch("/checklist/" + x.id, { done: !x.done }))}
              />
              {x.done ? <s>{x.text}</s> : x.text}
            </label>
            <small>
              {x.category} · {x.assignee?.name || "Anyone"} {x.stop_name}
            </small>
            <button
              className="icon"
              aria-label="Remove task"
              onClick={() => run(() => del("/checklist/" + x.id))}
            >
              <Trash2 />
            </button>
          </div>
        ))}
    </section>
  );
}
