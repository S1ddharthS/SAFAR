# SAFAR

**Plan trips with AI. Travel together. Turn everyone's photos into a beautiful album.**

A Flutter app and a FastAPI backend that runs on your laptop.

| Feature | What it does | How |
|---|---|---|
| **AI trip planner** | "4 days in Kerala, ₹30k, love food and nature" gives a day-by-day plan with stays, places, food, transport, costs, tips and a map. "Ask AI to change" edits it. | Google Gemini (free tier) with a strict JSON schema; pins checked against OpenStreetMap |
| **Travel together** | Invite friends with a code. Make a trip **open** so strangers on Explore can request to join, with host approval. **Travellers going your way** finds public trips to the same place on overlapping dates. | Region aliases (Munnar → Kerala), date overlap and shared interests |
| **AI albums** | Everyone uploads photos. They're grouped into chapters by day and place; blurry shots and duplicates are removed, the best are picked, and each chapter gets a title, story and captions. Share as a PDF with photos. | EXIF GPS/time, OSM reverse geocoding, local **CLIP + LAION aesthetic on your GPU**, then Gemini vision writes the text |

The previous version of this repo is kept at git tag `v1-archive`.

---

## Project layout

```
backend/   FastAPI + SQLite + local uploads
  app/ai.py         all LLM calls (Gemini → Ollama fallback)
  app/vision.py     local GPU photo analysis (CLIP, aesthetic, blur, duplicates)
  app/geo.py        EXIF, thumbnails, Nominatim, chapter clustering
  app/pipelines.py  background jobs: album generation, photo analysis, map pins
  app/routers/      users, trips, social (explore/join/matches), photos, albums
  app/seed.py       demo users and open trips (password demo1234)
  tests/            pytest
app/       Flutter app (Android, iOS, web)
  lib/core/         api client, session, theme, shared widgets
  lib/features/     auth, home, explore, planner, trip (plan/people/photos/album tabs), album, profile
```

## 1. Backend (Windows, Python 3.11+)

```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\python -m pip install torch torchvision --index-url https://download.pytorch.org/whl/cu124   # GPU build
.\.venv\Scripts\python -m pip install -r requirements.txt
copy .env.example .env      # then put your key in GEMINI_API_KEY
.\.venv\Scripts\python -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

- Get a free Gemini key at https://aistudio.google.com/apikey.
- Open http://localhost:8000/docs to try the API, and http://localhost:8000/health to see AI/GPU status.
- The first start downloads the CLIP model (~600 MB) into `backend/models/`.
- **Optional offline fallback:** install [Ollama](https://ollama.com), then `ollama pull qwen2.5:7b` (text) and `ollama pull qwen2.5vl:3b` (captions). They're used only when Gemini fails or the quota runs out.
- Tests: `.\.venv\Scripts\python -m pytest -q`

## 2. Flutter app

```powershell
cd app
flutter pub get
flutter run -d chrome                 # quickest: runs in the browser
flutter run                           # Android emulator / USB phone
```

Server address (change it on the login screen under **Server**):
- Android emulator: `http://10.0.2.2:8000` (default)
- Real phone on the same Wi-Fi: `http://<your laptop IP>:8000` (find it with `ipconfig`; allow port 8000 in Windows Firewall)
- Chrome: `http://localhost:8000`

## 3. Demo script

1. Sign in with the **Arjun** demo chip (all demo passwords: `demo1234`).
2. **Plan with AI** → "4 days in Kerala, backwaters and seafood" → Generate → browse the days, stays, budget and map → **Save trip** with **Open trip** on.
3. Open the seeded trip **Kerala with the gang** → **People**: "Travellers going your way" shows Ananya's overlapping Kerala trip.
4. Sign out, sign in as **Rohan** → **Explore** → open a trip → **Request to join**. Sign back in as the host → People → **Approve**.
5. In a trip → **Photos** → upload 15–30 real phone photos (originals keep GPS) → **Album** → **Generate** → watch the progress → read the album → **Share as PDF**.

## Notes and limits

- Plans are AI-suggested: check hotels, prices and opening hours before booking. Every place has an "Open in Maps" link.
- Photo location comes from EXIF GPS. Android's photo picker can strip GPS from some photos; the app then uses the camera location, the phone's location or the trip location, and the photo is labelled with its location source. Photos sent through WhatsApp have no GPS or time.
- The Gemini free tier has rate limits and may use data to improve Google products. Don't upload sensitive photos.
- Nominatim (OpenStreetMap) allows 1 request per second; results are cached in the database.
- Built for a laptop demo: SQLite, local disk storage, no email/push notifications.
