@echo off
REM AI Short Drama Studio - starts the server so the phone app can connect over Wi-Fi.
cd /d "%~dp0"
if not exist node_modules (
  echo Installing packages, first run only...
  call npm install
)
call npm run server:lan
pause
