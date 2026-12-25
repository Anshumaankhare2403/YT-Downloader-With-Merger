@echo off
setlocal
set "HOST_DIR=%~dp0"
set "ELECTRON_RUN_AS_NODE=1"
if exist "%HOST_DIR%..\..\YT-Downloader.exe" (
  "%HOST_DIR%..\..\YT-Downloader.exe" "%HOST_DIR%host.cjs"
  exit /b %ERRORLEVEL%
)
if exist "%ProgramFiles%\nodejs\node.exe" (
  "%ProgramFiles%\nodejs\node.exe" "%HOST_DIR%host.cjs"
  exit /b %ERRORLEVEL%
)
if exist "%LOCALAPPDATA%\Programs\nodejs\node.exe" (
  "%LOCALAPPDATA%\Programs\nodejs\node.exe" "%HOST_DIR%host.cjs"
  exit /b %ERRORLEVEL%
)
node "%HOST_DIR%host.cjs"
