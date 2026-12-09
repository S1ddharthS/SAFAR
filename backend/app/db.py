from collections.abc import Iterator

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
    engine = create_engine(DATABASE_URL, connect_args={"check_same_thread": False})
else:
    # Supabase pooler: keep a small pool and drop dead connections automatically.
    engine = create_engine(DATABASE_URL, pool_pre_ping=True, pool_size=5, max_overflow=5, pool_recycle=300)

if IS_SQLITE:

    @event.listens_for(engine, "connect")
    def _sqlite_pragmas(dbapi_conn, _record):  # pragma: no cover - driver hook
        cursor = dbapi_conn.cursor()
        cursor.execute("PRAGMA journal_mode=WAL")
        cursor.execute("PRAGMA foreign_keys=ON")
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


# Columns added after the first release. create_all() only creates missing
# tables, so existing databases get these via ALTER TABLE on startup.
_ADDED_COLUMNS = {
    "trips": {
        "discoverable": "BOOLEAN NOT NULL DEFAULT FALSE",
        "trip_type": "VARCHAR(10) NOT NULL DEFAULT 'friends'",
        "status": "VARCHAR(8) NOT NULL DEFAULT 'planned'",
        "started_at": "TIMESTAMP",
        "ended_at": "TIMESTAMP",
        "cover_image_url": "VARCHAR(600) NOT NULL DEFAULT ''",
        "cover_credit": "VARCHAR(200) NOT NULL DEFAULT ''",
        "cover_source": "VARCHAR(16) NOT NULL DEFAULT ''",
    },
    "trip_members": {"last_read_at": "DATETIME"},
    "photos": {"stop_day": "INTEGER", "stop_index": "INTEGER"},
    "checklist_items": {"stop_day": "INTEGER", "stop_name": "VARCHAR(200) NOT NULL DEFAULT ''"},
}


def ensure_columns() -> None:
    insp = inspect(engine)
    with engine.begin() as conn:
        for table, columns in _ADDED_COLUMNS.items():
            if not insp.has_table(table):
                continue
            existing = {c["name"] for c in insp.get_columns(table)}
            for name, ddl in columns.items():
                if name not in existing:
                    conn.execute(text(f"ALTER TABLE {table} ADD COLUMN {name} {ddl}"))


def lock_down_tables() -> None:
    """Supabase exposes the public schema over its REST API. Our app only talks to
    Postgres through this backend, so turn on row level security with no policies:
    the public API sees nothing, while the backend (table owner) is unaffected."""
    if IS_SQLITE:
        return
    with engine.begin() as conn:
        for table in Base.metadata.sorted_tables:
            conn.execute(text(f'ALTER TABLE public."{table.name}" ENABLE ROW LEVEL SECURITY'))
