# SAFAR

**AI trip planner, travel buddies, live trip tools, and personal photo albums.**

A Flutter app (`app/`) backed by a FastAPI + SQLAlchemy + Alembic service (`backend/`).

## Core capabilities

| Area | What it does | Implementation |
| --- | --- | --- |
| **AI Trip Planner** | Generates day-by-day itineraries, stays, food, budgets, and maps from natural-language prompts. | Gemini (`gemini-2.5-flash`) with Ollama fallback + OSM / Nominatim map checks |
| **Travel Together** | Open trips on Explore, host-approved join requests, invite codes, companion matching, live check-ins, expenses & group chat. | Membership-enforced endpoints + notification deduplication |
| **Personal Albums (Yaadein)** | Within a trip, uploads start `pending` and stay visible only to the uploader until recipients, category, and PDF export permission are confirmed. Each member receives their own filtered Story, Gallery, opaque link `/a/{opaque_id}`, and server-rendered PDF export. | `policy.py` auth checks, stripped display/thumb images (zero EXIF/GPS), authenticated `/photos/{id}/media/{variant}` streaming, durable DB `album_jobs` worker, ThreeUI book presets (`pine_paper`, `ocean_sand`, `ink_amber`), `fpdf2` PDFs, optional encrypted SFace/YuNet face matching |

## Project layout

- `backend/app/` — FastAPI app, `policy.py` central access control, `album_engine.py`, `pdf_render.py`, `worker.py`, `face_matching.py`, `storage.py`, routers
- `backend/alembic/` — Versioned migrations (`0001_baseline` -> `0002_yaadein`)
- `backend/scripts/migrate_to_supabase.py` — One-time SQLite + `uploads/` migration helper to hosted Supabase Postgres & private Storage (runs `run_migrations()` before copying)
- `app/lib/` — Flutter mobile/web app (Riverpod, GoRouter, ThreeUI, `flutter_secure_storage` token storage, `PhotoReviewScreen`, `PersonalAlbumScreen`)

## 1. Backend setup (local or hosted)

```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\python -m pip install -r requirements.txt
copy .env.example .env
# Edit backend/.env with GEMINI_API_KEY and optional Supabase/UNSPLASH keys. Never commit .env!
.\.venv\Scripts\python -m alembic upgrade head
.\.venv\Scripts\python -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

- API docs & health check: `http://localhost:8000/docs`, `http://localhost:8000/health`
- Background worker runs embedded by default (`ENABLE_EMBEDDED_WORKER=true`), or run separately via:
  ```powershell
  .\.venv\Scripts\python -m app.worker
  ```
- Tests:
  ```powershell
  .\.venv\Scripts\python -m pytest -q
  ```

### Hosted deployment & security checklist

- Configure `ENV=production` in `backend/.env` (or container env). Startup enforces:
  - strong non-default `JWT_SECRET` (32+ chars)
  - independent `FACE_TEMPLATE_KEY` (so JWT rotation never invalidates enrolled face templates)
  - `ALLOW_DEMO_ACCOUNTS=false` and `SEED_DEMO=false`
  - explicit `CORS_ORIGINS` (no `*`)
  - `REQUIRE_HTTPS=true` behind your TLS reverse proxy
- Use a **private** Supabase Storage bucket (`SUPABASE_BUCKET=photos`) and Session Pooler `DATABASE_URL`; never enable public object URLs.
- For external `/a/{opaque_id}` links: configure `WEB_APP_URL`, `ANDROID_APP_PACKAGE`, `ANDROID_SHA256_CERT_FINGERPRINTS`, and `APPLE_TEAM_APP_ID` in backend env so `/.well-known/assetlinks.json` and `/.well-known/apple-app-site-association` serve valid manifests, and pass `-PSAFAR_APP_HOST=your.domain` when building Android release APKs.

### React website

Run `./run-supabase.cmd` from the backend directory for Supabase. The API runs the album worker in-process by default. Back up an existing database before first startup because the API runs Alembic migrations automatically.

In a second terminal, run `npm ci` once in `web`, then `npm run dev`. See [web setup](web/README.md).

## 2. Flutter app

For Android on Windows, start the backend separately, connect one phone with USB debugging enabled and run `.\run.cmd` from the `app` folder. The launcher selects the USB phone and forwards port 8000 automatically.

For Chrome, run the following from the project root.

```powershell
cd app
flutter pub get
flutter run -d chrome --web-port 5173
```

- Run analysis & tests:
  ```powershell
  flutter analyze
  flutter test
  ```
- Local debug builds permit cleartext HTTP strictly to `localhost`, `127.0.0.1`, and Android emulator `10.0.2.2`; release builds require HTTPS.

## Using the trip dashboard

Start the API first with `backend\run-supabase.cmd`, then use `app\run.cmd` for an authorised USB Android device or `npm run dev` inside `web`. Back up the database before upgrading. The backend runs Alembic on startup. Revision `0004_travel` adds coordination data, travel documents and expense fields. Keep the Supabase Storage bucket private.

- **Travel together.** The organiser can set a meeting point, create named subgroups by assigning members, delegate leadership and appoint coordinators. One leader or coordinator marks arrival and departure for the members travelling together in their subgroup. Travellers can step out for independent progress. A shared update records what the group reported. It does not verify anyone's physical location.
- **Find people.** Quick replies last 30 minutes. A shared location is a single snapshot visible to trip members for up to 15 minutes during a live trip. Use Stop sharing to remove it early. The API filters expired pins and clears them on subsequent coordination writes. Routine updates can be muted per trip.
- **Change plans.** The organiser can preview delays, fix appointments, reorder unvisited days and replace unlocked stops. Review timing conflicts before applying changes. Undo restores the most recent matching schedule when visit and photo history permit. Route previews label fallback estimates. Check opening times and traffic separately.
- **Record costs.** Personal expenses are private. Group costs support percentage and custom splits. The shared fund records contributions and spending by the organiser. SAFAR does not hold money or verify UPI transfers. Check the recipient and amount before paying. Receipt reading sends the selected image to the configured AI provider with consent. Review its output before saving.
- **Save bookings.** PDFs, JPEGs and PNGs up to 10 MB are private by default. Sharing makes a file available to trip members. Reminders appear on the dashboard in the 24 hours before a booking. Downloaded copies are outside SAFAR's access controls.
- **Prepare for poor signal.** Save an itinerary from the Flutter dashboard before going offline. Offline trips includes coordinates and private device notes. Save again to refresh the itinerary. Removing the copy also removes its notes. Pending expenses retry when the app reconnects. Check Offline trips for rejected entries. The web dashboard exports a text itinerary. Road maps and shared group actions need a connection.
- **Deployment.** Forward WebSocket upgrades for the trip updates endpoint. Live invalidation is process-local. Use one API worker for immediate updates across clients. The dashboard also polls while active.
