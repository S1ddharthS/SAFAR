"""Settings, read once from environment / backend/.env."""

import os
from pathlib import Path

from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR / ".env")


def _bool(name: str, default: bool) -> bool:
    value = os.getenv(name)
    if value is None:
        return default
    return value.strip().lower() in {"1", "true", "yes", "on"}


class Settings:
    # Supabase: the Session pooler connection string from Project → Connect.
    database_url: str = os.getenv("DATABASE_URL", "").strip() or f"sqlite:///{(BASE_DIR / 'safar.db').as_posix()}"
    # Supabase Storage for photos. Leave empty to keep photos in UPLOAD_DIR.
    supabase_url: str = os.getenv("SUPABASE_URL", "").strip()
    supabase_service_key: str = os.getenv("SUPABASE_SERVICE_KEY", "").strip()
    supabase_bucket: str = os.getenv("SUPABASE_BUCKET", "photos").strip()
    upload_dir: Path = Path(os.getenv("UPLOAD_DIR", str(BASE_DIR / "uploads")))
    model_dir: Path = Path(os.getenv("MODEL_DIR", str(BASE_DIR / "models")))

    jwt_secret: str = os.getenv("JWT_SECRET", "dev-secret-change-me")
    jwt_days: int = int(os.getenv("JWT_DAYS", "14"))

    gemini_api_key: str = os.getenv("GEMINI_API_KEY", "").strip()
    gemini_model: str = os.getenv("GEMINI_MODEL", "gemini-2.5-flash").strip()

    ollama_url: str = os.getenv("OLLAMA_URL", "http://localhost:11434").rstrip("/")
    ollama_text_model: str = os.getenv("OLLAMA_TEXT_MODEL", "qwen2.5:7b")
    ollama_vision_model: str = os.getenv("OLLAMA_VISION_MODEL", "qwen2.5vl:3b")

    enable_vision: bool = _bool("ENABLE_VISION", True)
    seed_demo: bool = _bool("SEED_DEMO", True)
    nominatim_user_agent: str = os.getenv(
        "NOMINATIM_USER_AGENT", "SAFAR-PBL-student-project/2.0"
    )
    enable_geocoding: bool = _bool("ENABLE_GEOCODING", True)
    enable_covers: bool = _bool("ENABLE_COVERS", True)
    unsplash_access_key: str = os.getenv("UNSPLASH_ACCESS_KEY", "").strip()
    # Decides which plan day is "today" during a live trip.
    trip_tz: str = os.getenv("TRIP_TZ", "Asia/Kolkata")


settings = Settings()
settings.upload_dir.mkdir(parents=True, exist_ok=True)
settings.model_dir.mkdir(parents=True, exist_ok=True)
