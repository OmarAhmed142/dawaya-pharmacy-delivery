@echo off
setlocal
rem Starts the Delivery Pharmacy app on http://localhost:3000
rem Requires Node.js installed; node_modules are installed automatically.
rem The window stays open while the server is running - close it to stop.

cd /d "%~dp0\app"

where node >nul 2>nul
if errorlevel 1 (
  echo [error] Node.js not found. Install it from https://nodejs.org,
  echo         then run this file again.
  pause
  exit /b 1
)

if not exist node_modules (
  echo [setup] first run - installing app dependencies (npm install)
  call npm install || (
    echo [error] npm install failed.
    pause
    exit /b 1
  )
)

echo.
echo Starting the app...
echo   open http://localhost:3000 in your browser
echo   demo login: demo@pharm.com / Demo1234!
echo
echo Press Ctrl+C in this window to stop the server.
echo ============================================================
node server.js
pause
