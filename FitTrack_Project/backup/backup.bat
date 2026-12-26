@echo off
REM FitTrack backup: saves the whole fit_track database into one file
set PGBIN=C:\Program Files\PostgreSQL\18\bin
for /f %%i in ('powershell -NoProfile -Command "Get-Date -Format yyyy-MM-dd_HHmm"') do set TS=%%i

echo Backing up fit_track...
"%PGBIN%\pg_dump.exe" -U postgres -h localhost -d fit_track -F c -f "%~dp0fit_track_%TS%.backup"
"%PGBIN%\pg_dump.exe" -U postgres -h localhost -d fit_track -F p -f "%~dp0fit_track_%TS%.sql"
echo Done: fit_track_%TS%.backup and .sql
pause