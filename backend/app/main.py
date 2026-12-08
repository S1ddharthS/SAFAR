"""SAFAR v2 API. Run: uvicorn app.main:app --host 0.0.0.0 --port 8000"""

import logging
import threading
from contextlib import asynccontextmanager

from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse, RedirectResponse
from fastapi.middleware.cors import CORSMiddleware

from app import ai, pipelines, vision
from app.config import settings
from app.db import Base, SessionLocal, engine, ensure_columns, lock_down_tables
from app.routers import (
    albums,
    assistant,
    chat,
    checklist,
    expenses,
    live,
    notifications,
    photos,
    places,
    proposals,
    safety,
    social,
    trips,
    users,
)
from app.seed import seed, seed_extras
from app.storage import storage

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")


@asynccontextmanager
async def lifespan(_: FastAPI):
    Base.metadata.create_all(engine)
    ensure_columns()
    lock_down_tables()
    if storage.kind == "supabase":
        storage.ensure_bucket()
    if settings.seed_demo:
        with SessionLocal() as db:
            seed(db)
            seed_extras(db)
    # Stock cover photos for trips that don't have one yet.
    threading.Thread(target=pipelines.backfill_covers, daemon=True).start()
    if settings.enable_vision:
        # Load CLIP in the background so the server starts instantly.
        threading.Thread(target=vision.warm_up, daemon=True).start()
    yield


app = FastAPI(title="SAFAR API", version="2.0.0", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

for module in (
    users, trips, social, photos, albums, notifications, checklist, expenses, chat, proposals, safety, assistant, places,
    live,
):
    app.include_router(module.router)

@app.get("/uploads/{rel:path}", include_in_schema=False)
def serve_upload(rel: str):
    """Photo URLs stay /uploads/...; with Supabase they redirect to a short-lived signed URL."""
    local = storage.local_file(rel)
    if local is not None:
        return FileResponse(local, headers={"Cache-Control": "private, max-age=86400"})
    url = storage.signed_url(rel)
    if url is None:
        raise HTTPException(404, "Not found")
    return RedirectResponse(url, status_code=307)


@app.get("/health")
def health():
    return {"ok": True, "ai": ai.status(), "vision": vision.status(), "database": engine.dialect.name, "storage": storage.kind}
