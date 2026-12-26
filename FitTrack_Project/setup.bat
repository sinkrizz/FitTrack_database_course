@echo off
REM FitTrack: build the whole database from scratch
set PGBIN=C:\Program Files\PostgreSQL\18\bin
set DB=fit_track_fresh

"%PGBIN%\dropdb.exe"   -U postgres -h localhost --if-exists --force %DB%
"%PGBIN%\createdb.exe" -U postgres -h localhost %DB%
"%PGBIN%\psql.exe"     -U postgres -h localhost -d %DB% -f "%~dp0setup.sql"
echo Done. Open %DB% in pgAdmin.
pause