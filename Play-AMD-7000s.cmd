@echo off
rem Double-click to play with AMD-7000s's tuned settings (scripts\play-tuned.ps1).
rem Before the first start: build (cargo build --locked --release -p victory), copy
rem victory.example.toml to victory.toml with your paths, and run scripts\prepare.ps1.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\play-tuned.ps1" %*
pause
