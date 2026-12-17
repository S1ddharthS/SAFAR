@echo off
setlocal
cd /d "%~dp0"
where flutter >nul 2>&1
if errorlevel 1 (
  echo Flutter is missing from PATH. Open a terminal where flutter works.
  exit /b 1
)

set "adb="
for %%S in ("%ANDROID_HOME%" "%ANDROID_SDK_ROOT%" "%LOCALAPPDATA%\Android\Sdk") do (
  if not "%%~S"=="" if not defined adb if exist "%%~S\platform-tools\adb.exe" set "adb=%%~S\platform-tools\adb.exe"
)
if not defined adb for %%A in (adb.exe) do set "adb=%%~$PATH:A"
if not defined adb (
  echo Cannot find adb. Set ANDROID_HOME to your Android SDK folder.
  exit /b 1
)

set "phone="
for /f "delims=" %%D in ('""%adb%" -d get-serialno"') do set "phone=%%D"
if not defined phone goto :missing
if "%phone%"=="unknown" goto :missing
"%adb%" -s "%phone%" reverse tcp:8000 tcp:8000
if errorlevel 1 goto :missing
echo SAFAR on %phone% using http://127.0.0.1:8000
if /i "%~1"=="--check" exit /b 0
call flutter run -d "%phone%" --dart-define=API_URL=http://127.0.0.1:8000
exit /b %errorlevel%

:missing
echo Connect one Android phone by USB, enable USB debugging and approve the prompt on the phone.
"%adb%" devices
exit /b 1
