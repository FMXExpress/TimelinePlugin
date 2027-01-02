@echo off
setlocal
cd /d "%~dp0"
if not exist MotionHarness.exe cd /d "%~dp0..\build"
if not exist MotionHarness.exe goto fail
set "dest=captures-%RANDOM%-%RANDOM%"
mkdir "%dest%" || goto fail
cd "%dest%"
"..\MotionHarness.exe" -screens -capture > capture.log 2>&1
if errorlevel 1 goto fail
for %%F in (timeline.bmp lanes.bmp curve.bmp graph.bmp) do if not exist %%F goto fail
start "" explorer.exe "%cd%"
exit /b 0
:fail
echo Capture failed. Check MotionHarness.exe and capture.log.
pause
exit /b 1
