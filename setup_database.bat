@echo off
setlocal
rem ============================================================
rem  One-click database setup - Delivery Pharmacy project
rem  Re-runnable: it only does the steps that are still missing.
rem  Requires: a running MySQL 8 server and mysql.exe in PATH.
rem ============================================================

rem --- if your MySQL root account has a password, set it here ---
set "DB_USER=root"
set "DB_PASS="
if "%DB_PASS%"=="" (set "MYSQLPW=") else (set "MYSQLPW=-p%DB_PASS%")

where mysql >nul 2>nul
if errorlevel 1 (
  echo [error] "mysql" command not found in PATH.
  echo         Install MySQL 8, then either add
  echo         C:\Program Files\MySQL\MySQL Server 8.0\bin to your PATH,
  echo         or set the path in this file, then re-run.
  pause
  exit /b 1
)

cd /d "%~dp0"

rem --- 1. can we reach the MySQL server? ----------------------
mysql -u"%DB_USER%" %MYSQLPW% -e "SELECT 1" >nul 2>&1
if errorlevel 1 (
  echo [error] Cannot connect to MySQL as %DB_USER%.
  echo         1) Is the server running? Start the "MySQL80" service
  echo            (Win+R, services.msc, find MySQL80, Start).
  echo         2) If your root account has a password, set it as
  echo            DB_PASS=yourpassword near the top of this file.
  pause
  exit /b 1
)
echo [ok] MySQL reachable as %DB_USER%

rem --- 2. is the project already initialized? -----------------
set "SETUP_DONE=no"
for /f %%i in ('mysql -u"%DB_USER%" %MYSQLPW% delivery_pharmacy -e "SELECT COUNT(*) FROM pharmacies" 2^>nul') do set "SETUP_DONE=yes"

if "%SETUP_DONE%"=="yes" (
  echo [ok] database already initialized - only checking the medicines import
) else (
  echo [setup] creating schema (01_schema.sql)
  mysql -u"%DB_USER%" %MYSQLPW% < db\01_schema.sql || goto :fail
  echo [setup] seeding regions (02_seed_regions.sql)
  mysql -u"%DB_USER%" %MYSQLPW% < db\02_seed_regions.sql || goto :fail
  echo [setup] seeding pharmacies + demo accounts (03_seed_pharmacies.sql)
  mysql -u"%DB_USER%" %MYSQLPW% < db\03_seed_pharmacies.sql || goto :fail
)

rem --- 3. import the medicines (skip if already done) ----------
set "MEDS_EMPTY=yes"
for /f %%i in ('mysql -u"%DB_USER%" %MYSQLPW% delivery_pharmacy -e "SELECT COUNT(*) FROM medicines" 2^>nul') do set "MEDS_EMPTY=no"

if "%MEDS_EMPTY%"=="no" (
  echo [ok] medicines already imported - skipping
) else (
  echo [import] importing 248,218 medicines from 13 chunk files - this takes a few minutes
  for %f in (medicines_001.sql medicines_002.sql medicines_003.sql medicines_004.sql medicines_005.sql medicines_006.sql medicines_007.sql medicines_008.sql medicines_009.sql medicines_010.sql medicines_011.sql medicines_012.sql medicines_013.sql) do (
    echo [import] %f
    mysql -u"%DB_USER%" %MYSQLPW% delivery_pharmacy < db\04_data\inserts\%f || goto :fail
  )
)

echo.
echo ============================================================
echo  Database ready.
echo  Next: double-click run_app.bat, then open http://localhost:3000
echo
echo  Demo pharmacy logins:
echo    demo@pharm.com   / Demo1234!   (City Care)
echo    pharma@pharm.com / Pharma123!  (Green Cross)
echo ============================================================
pause
exit /b 0

:fail
echo.
echo [ERROR] a step failed - read the message above.
pause
exit /b 1
