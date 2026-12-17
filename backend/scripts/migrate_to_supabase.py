"""Copy the local SQLite database and uploaded photos into Supabase.

Run once, from the backend folder, after filling DATABASE_URL, SUPABASE_URL and
SUPABASE_SERVICE_KEY in backend/.env:

    .venv\\Scripts\\python scripts\\migrate_to_supabase.py

It refuses to run if the Supabase database already has users (pass --force to
wipe the Supabase tables and copy again). The local files are not deleted.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from sqlalchemy import create_engine, insert, select, text  # noqa: E402

from app import models  # noqa: E402,F401  (registers tables)
from app.config import settings  # noqa: E402
from app.db import IS_SQLITE, Base, engine, lock_down_tables, run_migrations  # noqa: E402
from app.storage import storage  # noqa: E402

SOURCE = ROOT / "safar.db"
UPLOADS = ROOT / "uploads"
BATCH = 500


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--force", action="store_true", help="empty the Supabase tables first")
    parser.add_argument("--source", default=str(SOURCE))
    args = parser.parse_args()

    if IS_SQLITE:
        sys.exit("DATABASE_URL in backend/.env still points at SQLite. Set it to the Supabase connection string.")
    if storage.kind != "supabase":
        sys.exit("SUPABASE_URL and SUPABASE_SERVICE_KEY must be set in backend/.env.")
    source = create_engine(f"sqlite:///{Path(args.source).as_posix()}")

    print(f"Target database: {engine.url.host}")
    run_migrations()
    lock_down_tables()
    tables = Base.metadata.sorted_tables  # parents before children

    with engine.begin() as dst:
        users = dst.execute(text("SELECT count(*) FROM users")).scalar()
        if users and not args.force:
            sys.exit(f"Supabase already has {users} users. Re-run with --force to replace everything.")
        if args.force:
            names = ", ".join(f'"{t.name}"' for t in tables)
            dst.execute(text(f"TRUNCATE {names} CASCADE"))

        with source.connect() as src:
            existing = set(source.dialect.get_table_names(src))
            for table in tables:
                if table.name not in existing:
                    print(f"  {table.name:22} (not in old database, skipped)")
                    continue
                src_cols = {c["name"] for c in source.dialect.get_columns(src, table.name)}
                cols = [c for c in table.columns if c.name in src_cols]
                rows = [dict(r._mapping) for r in src.execute(select(*[table.c[c.name] for c in cols]))]
                for i in range(0, len(rows), BATCH):
                    dst.execute(insert(table), rows[i : i + BATCH])
                print(f"  {table.name:22} {len(rows):6} rows")

    storage.ensure_bucket()
    with engine.connect() as conn:
        photo_paths = [
            p
            for row in conn.execute(text("SELECT file_path, display_path, thumb_path FROM photos"))
            for p in row
            if p
        ]
        export_paths = [
            row[0]
            for row in conn.execute(text("SELECT file_path FROM album_exports"))
            if row[0]
        ]
        paths = photo_paths + export_paths
    print(f"Uploading {len(paths)} private media/export files to bucket '{settings.supabase_bucket}'...")
    missing = 0
    for n, rel in enumerate(paths, 1):
        local = UPLOADS / rel
        if not local.is_file():
            missing += 1
            continue
        mime = (
            "application/pdf"
            if rel.endswith(".pdf")
            else "image/png"
            if rel.endswith(".png")
            else "image/webp"
            if rel.endswith(".webp")
            else "image/jpeg"
        )
        storage.put(rel, local.read_bytes(), mime)
        if n % 20 == 0:
            print(f"  {n}/{len(paths)}")
    print(f"Done. {len(paths) - missing} files uploaded, {missing} missing locally.")
    print("You can keep safar.db and uploads/ as a backup; the app no longer uses them.")


if __name__ == "__main__":
    main()
