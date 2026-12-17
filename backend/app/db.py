from collections.abc import Iterator
from pathlib import Path

from sqlalchemy import create_engine, event, inspect, text
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker

from app.config import settings


def normalize_url(url: str) -> str:
    """Supabase hands out postgresql:// URLs; use the psycopg 3 driver for them."""
    for prefix in ("postgres://", "postgresql://"):
        if url.startswith(prefix):
            return "postgresql+psycopg://" + url[len(prefix):]
    return url


DATABASE_URL = normalize_url(settings.database_url)
IS_SQLITE = DATABASE_URL.startswith("sqlite")

if IS_SQLITE:
    engine = create_engine(
        DATABASE_URL,
        connect_args={"check_same_thread": False, "timeout": 15},
    )
else:
    # Supabase pooler: keep a small pool and drop dead connections automatically.
    engine = create_engine(
        DATABASE_URL, pool_pre_ping=True, pool_size=5, max_overflow=5, pool_recycle=300
    )

if IS_SQLITE:

    @event.listens_for(engine, "connect")
    def _sqlite_pragmas(dbapi_conn, _record):  # pragma: no cover - driver hook
        cursor = dbapi_conn.cursor()
        cursor.execute("PRAGMA journal_mode=WAL")
        cursor.execute("PRAGMA foreign_keys=ON")
        cursor.execute("PRAGMA busy_timeout=5000")
        cursor.close()


SessionLocal = sessionmaker(bind=engine, autoflush=False, expire_on_commit=False)


class Base(DeclarativeBase):
    pass


def get_db() -> Iterator[Session]:
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def _alembic_config():
    from alembic.config import Config

    root = Path(__file__).resolve().parent.parent
    cfg = Config(str(root / "alembic.ini"))
    cfg.set_main_option("script_location", str(root / "alembic"))
    cfg.set_main_option("sqlalchemy.url", DATABASE_URL.replace("%", "%%"))
    return cfg


def run_migrations() -> None:
    """Run versioned Alembic migrations, baselining pre-Alembic databases once."""
    from alembic import command

    import app.models  # noqa: F401  (register metadata)

    cfg = _alembic_config()
    insp = inspect(engine)
    has_version = insp.has_table("alembic_version")
    has_users = insp.has_table("users")
    if not has_version and has_users:
        command.stamp(cfg, "0001_baseline")
    command.upgrade(cfg, "head")


def lock_down_tables() -> None:
    """Supabase exposes the public schema over its REST API. Our app only talks to
    Postgres through this backend, so turn on row level security with no policies:
    the public API sees nothing, while the backend (table owner) is unaffected."""
    if IS_SQLITE:
        return
    with engine.begin() as conn:
        for table in Base.metadata.sorted_tables:
            conn.execute(text(f'ALTER TABLE public."{table.name}" ENABLE ROW LEVEL SECURITY'))
        insp = inspect(conn)
        if insp.has_table("alembic_version"):
            conn.execute(text('ALTER TABLE public."alembic_version" ENABLE ROW LEVEL SECURITY'))
