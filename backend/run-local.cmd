@echo off
setlocal
cd /d "%~dp0" || exit /b 1
rem A space overrides .env and is stripped by app.config to select local storage.
set "SUPABASE_URL= "
set "DATABASE_URL=sqlite:///./safar.db"
echo SAFAR local mode - using backend\safar.db and local uploads
".venv\Scripts\python.exe" -m uvicorn app.main:app --host 127.0.0.1 --port 8000
