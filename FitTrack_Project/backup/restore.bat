@echo off
REM FitTrack restore: loads a backup into a NEW database, fit_track_restored
set PGBIN=C:\Program Files\PostgreSQL\18\bin
set /p FILE=Type the backup file name (e.g. fit_track_2026-12-18_2030.backup):

"%PGBIN%\dropdb.exe"   -U postgres -h localhost --if-exists --force fit_track_restored
"%PGBIN%\createdb.exe" -U postgres -h localhost fit_track_restored
"%PGBIN%\pg_restore.exe" -U postgres -h localhost -d fit_track_restored "%~dp0%FILE%"
echo Restored into database fit_track_restored
pause