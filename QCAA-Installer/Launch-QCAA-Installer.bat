@echo off
REM ===================================================================
REM  QCAA Agent Installer - launcher
REM  Double-click this file to start the installer.
REM  It runs the PowerShell script with the execution policy bypassed
REM  for this process only (no system policy change) and no profile.
REM  The script self-elevates to Administrator if required.
REM ===================================================================
title QCAA Agent Installer
powershell.exe -ExecutionPolicy Bypass -NoProfile -File "%~dp0QCAA-Installer.ps1"
pause
