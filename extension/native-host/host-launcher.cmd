@echo off
setlocal
set "HOST_DIR=%~dp0"
set "ELECTRON_RUN_AS_NODE=1"
if exist "%HOST_DIR%..\..\YT-Downloader.exe" (
  "%HOST_DIR%..\..\YT-Downloader.exe" "%HOST_DIR%host.cjs"
) else (
  node "%HOST_DIR%host.cjs"
)
