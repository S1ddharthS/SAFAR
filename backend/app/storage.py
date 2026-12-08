"""Where photo files live: a private Supabase Storage bucket, or a local folder.

Supabase is used when SUPABASE_URL and SUPABASE_SERVICE_KEY are set; otherwise
files go to UPLOAD_DIR (handy for tests and offline work). Paths are always
relative, e.g. "<trip_id>/<stem>.jpg", and are what the database stores.
"""

from __future__ import annotations

import logging
import threading
import time
from pathlib import Path
from urllib.parse import quote

import httpx

from app.config import settings

log = logging.getLogger("safar.storage")


class StorageError(RuntimeError):
    pass


class LocalStorage:
    kind = "local"

    def __init__(self, root: Path):
        self.root = root

    def _path(self, rel: str) -> Path:
        path = (self.root / rel).resolve()
        if self.root.resolve() not in path.parents:
            raise StorageError("Bad path")
        return path

    def put(self, rel: str, data: bytes, content_type: str = "image/jpeg") -> None:
        path = self._path(rel)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def read(self, rel: str) -> bytes:
        try:
            return self._path(rel).read_bytes()
        except FileNotFoundError as exc:
            raise StorageError(f"Missing file {rel}") from exc

    def delete(self, rels: list[str]) -> None:
        for rel in rels:
            if rel:
                self._path(rel).unlink(missing_ok=True)

    def exists(self, rel: str) -> bool:
        return self._path(rel).is_file()

    def local_file(self, rel: str) -> Path | None:
        path = self._path(rel)
        return path if path.is_file() else None

    def signed_url(self, rel: str) -> str | None:
        return None  # served directly by the API


class SupabaseStorage:
    kind = "supabase"
    _SIGN_SECONDS = 3600

    def __init__(self, url: str, key: str, bucket: str):
        self.base = url.rstrip("/") + "/storage/v1"
        self.bucket = bucket
        self.headers = {"Authorization": f"Bearer {key}", "apikey": key}
        self.client = httpx.Client(timeout=60.0, headers=self.headers)
        self._signed: dict[str, tuple[float, str]] = {}
        self._lock = threading.Lock()

    def _obj(self, rel: str) -> str:
        return f"{self.base}/object/{self.bucket}/{quote(rel)}"

    def _check(self, resp: httpx.Response, what: str) -> None:
        if resp.status_code >= 400:
            raise StorageError(f"Supabase storage {what} failed ({resp.status_code}): {resp.text[:200]}")

    def put(self, rel: str, data: bytes, content_type: str = "image/jpeg") -> None:
        resp = self.client.post(self._obj(rel), content=data, headers={"Content-Type": content_type, "x-upsert": "true"})
        self._check(resp, "upload")

    def read(self, rel: str) -> bytes:
        resp = self.client.get(self._obj(rel))
        self._check(resp, "download")
        return resp.content

    def delete(self, rels: list[str]) -> None:
        rels = [r for r in rels if r]
        if not rels:
            return
        resp = self.client.request("DELETE", f"{self.base}/object/{self.bucket}", json={"prefixes": rels})
        if resp.status_code >= 400:
            log.warning("Could not delete %d file(s) from storage: %s", len(rels), resp.text[:200])
        with self._lock:
            for r in rels:
                self._signed.pop(r, None)

    def exists(self, rel: str) -> bool:
        return self.client.head(self._obj(rel)).status_code == 200

    def local_file(self, rel: str) -> Path | None:
        return None

    def signed_url(self, rel: str) -> str | None:
        now = time.time()
        with self._lock:
            hit = self._signed.get(rel)
            if hit and hit[0] > now + 300:  # reuse while it has 5+ minutes left
                return hit[1]
        resp = self.client.post(
            f"{self.base}/object/sign/{self.bucket}/{quote(rel)}", json={"expiresIn": self._SIGN_SECONDS}
        )
        if resp.status_code >= 400:
            return None
        url = self.base + resp.json()["signedURL"]
        with self._lock:
            self._signed[rel] = (now + self._SIGN_SECONDS, url)
        return url

    def ensure_bucket(self) -> None:
        resp = self.client.get(f"{self.base}/bucket/{self.bucket}")
        if resp.status_code == 200:
            return
        resp = self.client.post(f"{self.base}/bucket", json={"id": self.bucket, "name": self.bucket, "public": False})
        if resp.status_code >= 400 and "already exists" not in resp.text.lower():
            self._check(resp, "create bucket")


def _make():
    if settings.supabase_url and settings.supabase_service_key:
        return SupabaseStorage(settings.supabase_url, settings.supabase_service_key, settings.supabase_bucket)
    return LocalStorage(settings.upload_dir)


storage = _make()
