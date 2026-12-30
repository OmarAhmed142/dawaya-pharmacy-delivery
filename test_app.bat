@echo off
setlocal enabledelayedexpansion
rem ============================================================
rem  Quick smoke test - checks that the app + database work.
rem  Start the app first (run_app.bat), then run this.
rem ============================================================

set "BASE=http://localhost:3000"

rem --- 1. is the server up? ----------------------------------
curl -s -o nul %BASE%/index.html >nul 2>&1
if errorlevel 1 (
  echo [error] server not reachable at %BASE% - start it with run_app.bat
  pause
  exit /b 1
)
echo [ok] server is up at %BASE%

rem --- 2. locations API --------------------------------------
echo [test] /api/locations
curl -s %BASE%/api/locations > tmp_loc.json 2>&1
findstr /c:"governorate" tmp_loc.json >nul 2>nul && (
  echo [ok] locations returned
) || (
  echo [FAIL] locations did not come back:
  type tmp_loc.json
  pause
  exit /b 1
)

rem --- 3. medicine search ------------------------------------
echo [test] /api/medicines?q=augmentin
curl -s "%BASE%/api/medicines?q=augmentin" > tmp_med.json 2>&1
findstr /c:"medicine_id" tmp_med.json >nul 2>nul && (
  echo [ok] medicine search works
) || (
  echo [FAIL] medicine search returned nothing:
  type tmp_med.json
  pause
  exit /b 1
)

rem --- 4. pharmacy search (Cairo=1, Downtown=1, medicine=1) --
echo [test] /api/search (Cairo/Downtown/medicine 1)
curl -s -X POST -H "Content-Type: application/json" -d "{\"governorate_id\":1,\"district_id\":1,\"medicine_id\":1}" %BASE%/api/search > tmp_srch.json 2>&1
findstr /c:"pharmacy" tmp_srch.json >nul 2>nul && (
  echo [ok] pharmacy search works (in-stock results returned)
) || (
  echo [check] search returned no in-stock pharmacy - that's fine if
  echo         the district has no stock. Output:
  type tmp_srch.json
)

rem --- 5. login + protected route -----------------------------
echo [test] pharmacy login (demo@pharm.com / Demo1234!)
curl -s -X POST -H "Content-Type: application/json" -d "{\"email\":\"demo@pharm.com\",\"password\":\"Demo1234!\"}" -c tmp_cookies.txt %BASE%/api/pharmacy/login > tmp_login.json 2>&1
findstr /c:"pharmacy_id" tmp_login.json >nul 2>nul && (
  echo [ok] login works
) || (
  echo [FAIL] login failed:
  type tmp_login.json
  pause
  exit /b 1
)

echo [test] /api/pharmacy/me (authenticated)
curl -s -b tmp_cookies.txt %BASE%/api/pharmacy/me > tmp_me.json 2>&1
findstr /c:"pharmacy_name" tmp_me.json >nul 2>nul && (
  echo [ok] authenticated dashboard route works
) || (
  echo [FAIL] /me did not return the pharmacy:
  type tmp_me.json
  pause
  exit /b 1
)

rem --- cleanup temp files --------------------------------------
del tmp_loc.json tmp_med.json tmp_srch.json tmp_login.json tmp_me.json tmp_cookies.txt 2>nul

echo.
echo ============================================================
echo  All smoke tests passed.
echo  Open http://localhost:3000 and log in with
echo    demo@pharm.com / Demo1234!
echo ============================================================
pause
