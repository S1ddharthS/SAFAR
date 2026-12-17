"""SAFAR v2 + Yaadein API. Run: uvicorn app.main:app --host 0.0.0.0 --port 8000"""

from __future__ import annotations

import logging
import re
import threading
import time
from collections import defaultdict, deque
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app import ai, pipelines, vision, worker
from app.config import settings
from app.db import SessionLocal, engine, lock_down_tables, run_migrations
from app.routers import (
    albums,
    assistant,
    chat,
    checklist,
    expenses,
    live,
    travel,
    offline,
    notifications,
    personal_albums,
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

_REDACT_RE = re.compile(r"(Bearer\s+[A-Za-z0-9\-_\.]+|token=[A-Za-z0-9\-_\.]+)", re.IGNORECASE)


class _SensitiveLogFilter(logging.Filter):
    def filter(self, record: logging.LogRecord) -> bool:
        if isinstance(record.msg, str):
            record.msg = _REDACT_RE.sub("[REDACTED]", record.msg)
        if record.args:
            record.args = tuple(
                _REDACT_RE.sub("[REDACTED]", a) if isinstance(a, str) else a
                for a in (record.args if isinstance(record.args, tuple) else (record.args,))
            )
        return True


logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
for _handler in logging.getLogger().handlers:
    _handler.addFilter(_SensitiveLogFilter())


_RATE_LOCK = threading.Lock()
_RATE_BUCKETS: dict[str, deque[float]] = defaultdict(deque)


def _rate_limited(key: str, limit_rpm: int) -> bool:
    if limit_rpm <= 0:
        return False
    now = time.monotonic()
    cutoff = now - 60.0
    with _RATE_LOCK:
        q = _RATE_BUCKETS[key]
        while q and q[0] < cutoff:
            q.popleft()
        if len(q) >= limit_rpm:
            return True
        q.append(now)
    return False


@asynccontextmanager
async def lifespan(_: FastAPI):
    settings.validate_release_safety()
    run_migrations()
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
        threading.Thread(target=vision.warm_up, daemon=True).start()
    if settings.enable_embedded_worker:
        worker.start_worker(poll_seconds=0.5)
    try:
        yield
    finally:
        worker.stop_worker()


app = FastAPI(title="SAFAR API", version="2.1.0", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.middleware("http")
async def security_guard(request: Request, call_next):
    # Enforce HTTPS in production when not local testclient.
    if settings.require_https:
        proto = (request.headers.get("x-forwarded-proto") or request.url.scheme or "").lower()
        host = (request.headers.get("host") or "").split(":")[0].lower()
        if proto != "https" and host not in {"localhost", "127.0.0.1", "testserver"}:
            return JSONResponse({"detail": "HTTPS required"}, status_code=status.HTTP_403_FORBIDDEN)

    path = request.url.path
    if path.startswith(("/auth/", "/album-links/", "/a/")) or path.endswith(("/photos", "/album/me/export", "/receipt", "/documents")):
        client_ip = request.client.host if request.client else "unknown"
        bucket_key = f"{client_ip}:{path.split('/')[1]}"
        if _rate_limited(bucket_key, settings.rate_limit_rpm):
            return JSONResponse({"detail": "Too many requests"}, status_code=status.HTTP_429_TOO_MANY_REQUESTS)

    response = await call_next(request)
    response.headers.setdefault("X-Content-Type-Options", "nosniff")
    return response


for module in (
    users,
    trips,
    social,
    photos,
    personal_albums,
    albums,
    notifications,
    checklist,
    expenses,
    chat,
    proposals,
    safety,
    assistant,
    places,
    travel,
    offline,
    live,
):
    app.include_router(module.router)


@app.get("/health")
def health():
    return {
        "ok": True,
        "ai": ai.status(),
        "vision": vision.status(),
        "database": engine.dialect.name,
        "storage": storage.kind,
        "yaadein": {
            "enabled": settings.enable_personal_albums,
            "face_matching": settings.enable_face_matching,
            "demo_accounts": settings.allow_demo_accounts,
        },
    }
