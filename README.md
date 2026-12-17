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

## Quick travel demo

Use a test trip with at least three stops on today's itinerary. Start it as the organiser. Open the live journey on a phone and the same trip's dashboard as another member in a browser.

1. In **GPS & traffic**, use **Demo arrival** and **Demo delay +20 min**. Neither changes a real check-in, sends GPS coordinates or calls a traffic provider. The delay preview uses the current itinerary and respects locked appointments.
2. Use **Group arrived** or **I've reached** for a real check-in. **Leave together** advances the group. A traveller following a leader does not have individual arrival controls.
3. **Expenses**, **Scan bill** and **Add expense** are on the Flutter live journey. Choose camera or gallery, review the AI result and save. UPI transfers still require manual settlement confirmation.
4. From **Dashboard**, select a day and download its street maps before losing signal. Flutter also saves the itinerary. Open **Home → Offline trips** and expand the trip. Pinch to zoom. The browser downloads a PNG. These are local street snapshots around up to 24 mapped stops per day, with coverage shown on download. They do not include turn-by-turn navigation. Download again after changing stops. Stop coordinates are sent to the public OpenStreetMap Overpass service for this request.
5. End the trip. Check the travellers list, recap, expenses and memories. Old codes and pending invitations cannot grant access while the trip is closed.

**Real GPS.** Sharing and auto-arrival are separate optional switches. Location permission is needed for either. Keep the journey open and the app in the foreground. Browsers require localhost or HTTPS for GPS. Location sharing refreshes roughly every 12 seconds and shows the latest fix to all trip members. Stop sharing when finished. Pins stop appearing after 75 seconds without a fresh fix. An expired coordinate may remain in the database until a subsequent coordination update. The live screen checks today's next stop using two readings at least 8 seconds apart within 100 metres, accuracy within 40 metres and reported speed at most 4 m/s. A leader's arrival updates their group. Manual check-in and Undo remain available.

**Real traffic.** Set `TOMTOM_API_KEY` in the backend environment and restart the API. The organiser can opt in to automatic car travel adjustments in the live journey. The next leg's planned stop coordinates go to TomTom. No GPS stream is required. SAFAR shifts upcoming unlocked stops when the predicted arrival is at least five minutes late due to traffic. It leaves conflicting protected stops, large delays and midnight crossings for manual review. Use **Dashboard → Adjust this day → Undo edit** to restore the last eligible change. No traffic key is needed for the demo.

**Edit a plan.** Open **Edit plan** in the generated preview or as organiser inside a saved itinerary. Open each stop, change details across days, then review once. Use **Update preview** before creating the trip, or **Save for everyone** for a saved trip. Locked stops, recorded visits and attached photos are protected. Change fixed times through the schedule editor.
