@echo off
setlocal
cd /d "%~dp0" || exit /b 1
".venv\Scripts\python.exe" -c "from app.db import engine; from app.storage import storage; import sys; sys.exit(0 if engine.dialect.name == 'postgresql' and storage.kind == 'supabase' else 'Missing cloud configuration. Check backend/.env. Refusing to run locally.')" || exit /b 1
".venv\Scripts\python.exe" -m uvicorn app.main:app --host 127.0.0.1 --port 8000
