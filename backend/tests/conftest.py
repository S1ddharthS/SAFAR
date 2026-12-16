import os
import sys
import tempfile
from pathlib import Path

import pytest

_tmp = Path(tempfile.mkdtemp(prefix="safar-test-"))
os.environ.update(
    DATABASE_URL=f"sqlite:///{(_tmp / 'test.db').as_posix()}",
    UPLOAD_DIR=str(_tmp / "uploads"),
    MODEL_DIR=str(_tmp / "models"),
    ENABLE_VISION="false",
    ENABLE_FACE_MATCHING="false",
    ENABLE_EMBEDDED_WORKER="false",
    ENABLE_GEOCODING="false",
    ENABLE_COVERS="false",
    UNSPLASH_ACCESS_KEY="",
    SEED_DEMO="false",
    GEMINI_API_KEY="",
    SUPABASE_URL="",
    SUPABASE_SERVICE_KEY="",
    OLLAMA_URL="http://127.0.0.1:9",  # nothing listens here: AI is "unavailable"
    JWT_SECRET="test-secret-that-is-long-enough-for-hs256-ok",
)
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402


@pytest.fixture(scope="session")
def client():
    with TestClient(app) as c:
        yield c


_counter = {"n": 0}


@pytest.fixture
def make_user(client):
    def _make(name="Tester", interests=None):
        _counter["n"] += 1
        email = f"user{_counter['n']}@test.dev"
        r = client.post("/auth/register", json={"name": name, "email": email, "password": "secret123"})
        assert r.status_code == 200, r.text
        token = r.json()["token"]
        headers = {"Authorization": f"Bearer {token}"}
        if interests:
            client.patch("/me", json={"interests": interests}, headers=headers)
        return {"id": r.json()["user"]["id"], "headers": headers, "email": email}

    return _make
