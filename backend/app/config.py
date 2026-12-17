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


def _list(name: str, default: list[str]) -> list[str]:
    value = os.getenv(name)
    if value is None or not value.strip():
        return default
    return [part.strip() for part in value.split(",") if part.strip()]


_DEFAULT_JWT_SECRETS = {
    "",
    "dev-secret-change-me",
    "change-me-to-a-long-random-string",
}


class Settings:
    environment: str = os.getenv("ENV", "development").strip().lower()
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
    face_template_key: str = os.getenv("FACE_TEMPLATE_KEY", "").strip()

    cors_origins: list[str] = _list(
        "CORS_ORIGINS",
        ["*"] if environment != "production" else [],
    )
    require_https: bool = _bool("REQUIRE_HTTPS", environment == "production")
    rate_limit_rpm: int = int(os.getenv("RATE_LIMIT_RPM", "180"))

    tomtom_api_key: str = os.getenv("TOMTOM_API_KEY", "").strip()
    gemini_api_key: str = os.getenv("GEMINI_API_KEY", "").strip()
    gemini_model: str = os.getenv("GEMINI_MODEL", "gemini-2.5-flash").strip()

    ollama_url: str = os.getenv("OLLAMA_URL", "http://localhost:11434").rstrip("/")
    ollama_text_model: str = os.getenv("OLLAMA_TEXT_MODEL", "qwen2.5:7b")
    ollama_vision_model: str = os.getenv("OLLAMA_VISION_MODEL", "qwen2.5vl:3b")

    enable_vision: bool = _bool("ENABLE_VISION", True)
    enable_face_matching: bool = _bool("ENABLE_FACE_MATCHING", True)
    enable_personal_albums: bool = _bool("ENABLE_PERSONAL_ALBUMS", True)
    enable_embedded_worker: bool = _bool("ENABLE_EMBEDDED_WORKER", True)

    is_hosted_db: bool = bool(os.getenv("DATABASE_URL", "").strip()) and not os.getenv("DATABASE_URL", "").strip().startswith("sqlite")
    seed_demo: bool = _bool("SEED_DEMO", not is_hosted_db and environment != "production")
    allow_demo_accounts: bool = _bool("ALLOW_DEMO_ACCOUNTS", not is_hosted_db and environment != "production")

    nominatim_user_agent: str = os.getenv(
        "NOMINATIM_USER_AGENT", "SAFAR-PBL-student-project/2.0"
    )
    enable_geocoding: bool = _bool("ENABLE_GEOCODING", True)
    enable_covers: bool = _bool("ENABLE_COVERS", True)
    unsplash_access_key: str = os.getenv("UNSPLASH_ACCESS_KEY", "").strip()
    # Decides which plan day is "today" during a live trip.
    trip_tz: str = os.getenv("TRIP_TZ", "Asia/Kolkata")

    # Optional external links / native App Links configuration.
    web_app_url: str = os.getenv("WEB_APP_URL", "").strip().rstrip("/")
    android_app_package: str = os.getenv("ANDROID_APP_PACKAGE", "app.safar.safar").strip()
    android_sha256_cert_fingerprints: list[str] = _list("ANDROID_SHA256_CERT_FINGERPRINTS", [])
    apple_team_app_id: str = os.getenv("APPLE_TEAM_APP_ID", "").strip()

    @property
    def is_production(self) -> bool:
        return self.environment == "production"

    def validate_release_safety(self) -> None:
        if self.is_production:
            if self.jwt_secret in _DEFAULT_JWT_SECRETS or len(self.jwt_secret) < 32:
                raise RuntimeError("Production requires a strong non-default JWT_SECRET (32+ chars)")
            if self.allow_demo_accounts or self.seed_demo:
                raise RuntimeError("Production requires ALLOW_DEMO_ACCOUNTS=false and SEED_DEMO=false")
            if not self.cors_origins or "*" in self.cors_origins:
                raise RuntimeError("Production requires explicit restricted CORS_ORIGINS")


settings = Settings()
settings.upload_dir.mkdir(parents=True, exist_ok=True)
settings.model_dir.mkdir(parents=True, exist_ok=True)
