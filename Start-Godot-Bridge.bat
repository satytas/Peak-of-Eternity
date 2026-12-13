@echo off
title Godot Workspace Bridge
cd /d "%~dp0"
where node >nul 2>nul
if errorlevel 1 (
  echo.
  echo [ERROR] Node.js was not found in PATH.
  echo Please install Node.js LTS from https://nodejs.org and try again.
  pause
  exit /b 1
)
node godot-bridge.mjs %*
echo.
echo Bridge stopped. Press any key to close.
pause >nul
