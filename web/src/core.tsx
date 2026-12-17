import axios from "axios";
import { QueryClient, useQuery } from "@tanstack/react-query";
import { useState, useRef, useEffect, type ReactNode, type FormEvent } from "react";
import { X, LoaderCircle } from "lucide-react";
export type Data = Record<string, any>;
export type Form = FormEvent<HTMLFormElement>;
export const fields = (e: Form) => {
  e.preventDefault();
  return Object.fromEntries(new FormData(e.currentTarget)) as Record<string, string>;
};
export const client = new QueryClient({
  defaultOptions: { queries: { retry: false, staleTime: 15000, refetchOnWindowFocus: true } },
});
export const http = axios.create({ baseURL: "/api", timeout: 240000 });
export function token() {
  return localStorage.getItem("safar-token");
}
export function logout() {
  localStorage.removeItem("safar-token");
  sessionStorage.removeItem("safar-plan-draft");
  client.clear();
  location.assign("/");
}
http.interceptors.request.use((c) => {
  if (token()) c.headers.Authorization = "Bearer " + token();
  return c;
});
http.interceptors.response.use(
  (r) => r,
  (e) => {
    if (e.response?.status === 401 && token() && e.config?.headers.Authorization === "Bearer " + token())
      logout();
    const d = e.response?.data?.detail;
    throw new Error(
      Array.isArray(d)
        ? d.map((x) => x.msg).join(", ")
        : typeof d === "string"
          ? d
          : "Cannot reach SAFAR. Check the backend and try again.",
    );
  },
);
export const post = async (url: string, data?: unknown) => (await http.post(url, data)).data;
export const patch = async (url: string, data: unknown) => (await http.patch(url, data)).data;
export const del = async (url: string) => (await http.delete(url)).data;
export function useData<T = Data>(
  url: string,
  interval: number | ((data: T | undefined) => number | false) = 0,
) {
  return useQuery<T>({
    queryKey: [url],
    enabled: !!url,
    queryFn: async ({ signal }) => (await http.get(url, { signal })).data,
    refetchInterval: typeof interval === "function" ? (q) => interval(q.state.data) : interval || false,
  });
}
export function notify(text: string) {
  window.dispatchEvent(new CustomEvent("notice", { detail: text }));
}
export function Notice() {
  const [msg, set] = useState("");
  useEffect(() => {
    let timer: number;
    function show(e: Event) {
      set((e as CustomEvent).detail);
      clearTimeout(timer);
      timer = window.setTimeout(() => set(""), 5500);
    }
    window.addEventListener("notice", show);
    return () => {
      clearTimeout(timer);
      window.removeEventListener("notice", show);
    };
  }, []);
  return msg ? (
    <button role="alert" className="toast" onClick={() => set("")}>
      {msg} <X size={16} />
    </button>
  ) : null;
}
export function useTask() {
  const [busy, set] = useState(false),
    lock = useRef(false);
  async function run(task: () => Promise<unknown>, message = "", refresh = true) {
    if (lock.current) return;
    lock.current = true;
    set(true);
    try {
      await task();
      if (message) notify(message);
      if (refresh) void client.invalidateQueries();
    } catch (e) {
      notify(e instanceof Error ? e.message : "Something went wrong");
    } finally {
      lock.current = false;
      set(false);
    }
  }
  return { busy, run };
}
export function Wait({ q }: { q: { isLoading: boolean; error: Error | null; refetch: () => unknown } }) {
  return q.isLoading ? (
    <p className="line">
      <LoaderCircle className="spin" /> Loading…
    </p>
  ) : q.error ? (
    <p role="alert">
      {q.error.message} <button onClick={() => q.refetch()}>Retry</button>
    </p>
  ) : null;
}
export function Dialog({
  close,
  children,
  title,
}: {
  close: () => void;
  children: ReactNode;
  title: string;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const d = ref.current!;
    d.showModal();
    return () => d.close();
  }, []);
  return (
    <dialog
      ref={ref}
      aria-label={title}
      onCancel={close}
      onClick={(e) => {
        if (e.target === ref.current) close();
      }}
    >
      <section className="stack">
        <Notice />
        <div className="spread">
          <h2>{title}</h2>
          <button type="button" className="icon" aria-label="Close" onClick={close}>
            <X />
          </button>
        </div>
        {children}
      </section>
    </dialog>
  );
}
export const money = (n: number) =>
  n == null ? "—" : "₹" + Number(n).toLocaleString("en-IN", { maximumFractionDigits: 2 });
export const date = (v: string) =>
  v
    ? new Date(v.slice(0, 10) + "T12:00:00").toLocaleDateString("en-GB", {
        day: "numeric",
        month: "short",
        year: "numeric",
      })
    : "Flexible dates";
export const dates = (t: Data) =>
  date(t.start_date) + (t.end_date && t.end_date !== t.start_date ? " – " + date(t.end_date) : "");
export function endDate(start: string, days: number) {
  if (!start) return null;
  const d = new Date(start + "T00:00:00Z");
  d.setUTCDate(d.getUTCDate() + days - 1);
  return d.toISOString().slice(0, 10);
}
export const tags = (s: string) =>
  s
    .split(",")
    .map((x) => x.trim())
    .filter(Boolean);
export const maps = (p: Data) =>
  "https://www.google.com/maps/search/?api=1&query=" +
  encodeURIComponent(p.lat && p.lon ? p.lat + "," + p.lon : [p.name, p.area].filter(Boolean).join(", "));
export function External({ url, children }: { url: string; children: ReactNode }) {
  return /^https?:\/\//i.test(url) ? (
    <a target="_blank" rel="noopener noreferrer" className="link" href={url}>
      {children}
    </a>
  ) : null;
}
export const base = (t: Data) => "/trips/" + t.id;
export function position(): Promise<{ lat: number; lon: number }> {
  return new Promise((ok, fail) =>
    navigator.geolocation.getCurrentPosition(
      (p) => ok({ lat: p.coords.latitude, lon: p.coords.longitude }),
      () => fail(new Error("Location unavailable. Allow location access and try again.")),
      { timeout: 12000 },
    ),
  );
}
export function Bars({ values }: { values: Data }) {
  const rows = Object.entries(values).filter(([k, v]) => k !== "total" && typeof v === "number");
  return (
    <div className="stack compact">
      {rows.map(([k, v]) => (
        <div key={k}>
          <div className="spread">
            <span>{k.replaceAll("_", " ")}</span>
            <b>{money(v)}</b>
          </div>
          <progress value={v} max={Math.max(1, values.total || rows.reduce((s, x) => s + x[1], 0))} />
        </div>
      ))}
    </div>
  );
}
