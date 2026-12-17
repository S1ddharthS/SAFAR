import { useState, useEffect, lazy, Suspense } from "react";
import { createRoot } from "react-dom/client";
import {
  BrowserRouter,
  Routes,
  Route,
  Link,
  NavLink,
  useLocation,
  useNavigate,
  Navigate,
} from "react-router-dom";
import { QueryClientProvider } from "@tanstack/react-query";
import { Sparkles, Bell, Menu, X, ArrowRight, Sun, Moon } from "lucide-react";
import "@fontsource-variable/lora";
import "@fontsource-variable/lora/wght-italic.css";
import "@fontsource-variable/dm-sans";
import "leaflet/dist/leaflet.css";
import "./style.css";
import { Home, Trips } from "./Home";
import { client, Notice, fields, token, post, useData, useTask, type Form } from "./core";
import { Profile, Inbox, Nearby, Safety } from "./Account";
const Planner = lazy(() => import("./Planner"));
const Trip = lazy(() => import("./Trip"));
function Auth({ signup = false }: { signup?: boolean }) {
  const { state } = useLocation(),
    nav = useNavigate(),
    { busy, run } = useTask();
  const dest = state?.back || "/";
  if (token()) return <Navigate to={dest} replace />;
  function submit(e: Form) {
    const data = fields(e);
    run(
      async () => {
        const r = await post("/auth/" + (signup ? "register" : "login"), data);
        client.clear();
        localStorage.setItem("safar-token", r.token);
        client.setQueryData(["/me"], r.user);
        nav(dest, { replace: true });
      },
      "",
      false,
    );
  }
  return (
    <main className="wrap auth">
      <img src="/kashmir.jpg" alt="Kashmir" />
      <form className="stack" onSubmit={submit}>
        <h1>{signup ? "Create your account" : "Welcome back"}</h1>
        <p>
          {state?.back
            ? "Sign in to continue your journey."
            : "Keep your plans, photos and travel group together."}
        </p>
        {signup && (
          <label>
            Name
            <input required name="name" autoComplete="name" maxLength={80} />
          </label>
        )}
        <label>
          Email
          <input name="email" type="email" required autoComplete="email" />
        </label>
        <label>
          Password
          <input
            name="password"
            type="password"
            required
            minLength={6}
            autoComplete={signup ? "new-password" : "current-password"}
          />
        </label>
        <button className="primary" disabled={busy}>
          {busy ? "Please wait…" : signup ? "Create account" : "Log in"} <ArrowRight />
        </button>
        <Link className="link" state={state} to={signup ? "/login" : "/signup"}>
          {signup ? "Already registered? Log in" : "New to Safar? Create an account"}
        </Link>
      </form>
    </main>
  );
}
function Shell() {
  const loc = useLocation(),
    logged = !!token(),
    me = useData(logged ? "/me" : ""),
    inbox = useData(logged ? "/me/notifications" : "", 45000);
  const [open, set] = useState(false),
    [dark, theme] = useState(() => localStorage.theme === "dark");
  useEffect(() => {
    document.documentElement.dataset.theme = dark ? "dark" : "light";
    localStorage.theme = dark ? "dark" : "light";
  }, [dark]);
  useEffect(() => {
    window.scrollTo(0, 0);
    set(false);
  }, [loc]);
  return (
    <>
      <header>
        <div className="wrap bar">
          <Link to="/" className="brand">
            <img src="/mark.svg" alt="" />
            Safar
          </Link>
          <nav className={open ? "open" : ""}>
            <NavLink to="/">Home</NavLink>
            <NavLink to="/explore">Explore</NavLink>
            <NavLink to="/trips">My trips</NavLink>
            <NavLink to="/plan">
              <Sparkles size={17} />
              AI Planner
            </NavLink>
          </nav>
          <div className="line tools">
            <button className="icon" aria-label="Toggle dark mode" onClick={() => theme(!dark)}>
              {dark ? <Sun /> : <Moon />}
            </button>
            {logged ? (
              <>
                <Link className="icon" aria-label="Notifications" to="/notifications">
                  <Bell />
                  {!!inbox.data?.unread && <sup>{inbox.data.unread}</sup>}
                </Link>
                <Link to="/profile" className="avatar" aria-label="Profile">
                  {me.data?.name?.[0] || "…"}
                </Link>
              </>
            ) : (
              <>
                <Link to="/login" className="login">
                  Log in
                </Link>
                <Link to="/signup" className="primary btn">
                  Get started <ArrowRight size={17} />
                </Link>
              </>
            )}
            <button aria-label="Menu" className="icon menu" onClick={() => set(!open)}>
              {open ? <X /> : <Menu />}
            </button>
          </div>
        </div>
      </header>
      <Suspense fallback={<main className="wrap">Loading…</main>}>
        <Routes>
          <Route path="/" element={<Home />} />
          <Route path="/login" element={<Auth />} />
          <Route path="/signup" element={<Auth signup />} />
          {logged ? (
            <>
              <Route path="/explore" element={<Trips explore />} />
              <Route path="/trips" element={<Trips />} />
              <Route path="/plan" element={<Planner />} />
              <Route path="/profile" element={<Profile />} />
              <Route path="/notifications" element={<Inbox />} />
              <Route path="/nearby" element={<Nearby />} />
              <Route
                path="/safety"
                element={
                  <main className="wrap">
                    <Safety />
                  </main>
                }
              />
              <Route path="/trips/:id/:tab?" element={<Trip />} />
              <Route path="*" element={<Navigate to="/" replace />} />
            </>
          ) : (
            <Route
              path="*"
              element={<Navigate to="/login" state={{ back: loc.pathname + loc.search }} replace />}
            />
          )}
        </Routes>
      </Suspense>
      <footer>
        <div className="wrap spread">
          <Link className="brand" to="/">
            <img src="/mark.svg" alt="" />
            Safar
          </Link>
          <div className="line">
            <Link to="/nearby">Nearby essentials</Link>
            <Link to="/safety">Safety centre</Link>
            <Link to="/profile">My profile</Link>
          </div>
        </div>
      </footer>
      <Notice />
    </>
  );
}
createRoot(document.getElementById("root")!).render(
  <QueryClientProvider client={client}>
    <BrowserRouter>
      <Shell />
    </BrowserRouter>
  </QueryClientProvider>,
);
