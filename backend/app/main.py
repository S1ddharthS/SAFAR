"""SAFAR v2 API. Run: uvicorn app.main:app --host 0.0.0.0 --port 8000"""

import logging
import threading
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles

from app import ai, vision
from app.config import settings
from app.db import Base, SessionLocal, engine, ensure_columns
from app.routers import (
    albums,
    assistant,
    chat,
    checklist,
    expenses,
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

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")


@asynccontextmanager
async def lifespan(_: FastAPI):
    Base.metadata.create_all(engine)
    ensure_columns()
    if settings.seed_demo:
        with SessionLocal() as db:
            seed(db)
            seed_extras(db)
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
    users, trips, social, photos, albums, notifications, checklist, expenses, chat, proposals, safety, assistant, places
):
    app.include_router(module.router)

app.mount("/uploads", StaticFiles(directory=settings.upload_dir), name="uploads")


@app.get("/health")
def health():
    return {"ok": True, "ai": ai.status(), "vision": vision.status()}
