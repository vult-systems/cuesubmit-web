@echo off
setlocal EnableExtensions
title OpenCue Update Launcher - %COMPUTERNAME%

:: ============================================================================
:: RUN-UPDATE.bat  -  Manual OpenCue update from the deploy share
::
:: DOUBLE-CLICK this file from the share. Do NOT "Run as administrator".
::
:: Why: an elevated (admin) window runs in a separate logon session that
:: cannot see the network share, so UPDATE.bat started elevated straight from
:: \\server\... fails before it even begins. This launcher runs as you,
:: copies the update to a local folder, then shows the admin (UAC) prompt and
:: runs UPDATE.bat from that local copy.
::
:: At the UAC prompt, sign in as:  .\csadmin
:: ============================================================================

set "SRC=%~dp0"
set "STAGE=%TEMP%\OpenCueUpdate"

echo.
echo  Copying update files from the share to this PC...
if exist "%STAGE%" rmdir /s /q "%STAGE%"
robocopy "%SRC%." "%STAGE%" UPDATE.bat POST-UPDATE.ps1 /R:2 /W:2 /NJH /NJS /NP >nul
if errorlevel 8 goto :copyfail
robocopy "%SRC%source" "%STAGE%\source" /E /R:2 /W:2 /NJH /NJS /NP >nul
if errorlevel 8 goto :copyfail
if not exist "%STAGE%\UPDATE.bat" goto :copyfail
if not exist "%STAGE%\source\rqd\" goto :copyfail
echo  Done.
echo.
echo  Requesting administrator rights. Sign in as  .\csadmin  at the prompt.
echo  The update runs in a new window; this one waits for it to finish.
echo.

:: [char]34 adds the quotes around the folder path without nesting quotes
:: inside this cmd line. Exit code 1223 = the UAC prompt was cancelled.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "try { $p = Start-Process -FilePath (Join-Path $env:STAGE 'UPDATE.bat') -ArgumentList ([char]34 + $env:STAGE + [char]34) -Verb RunAs -Wait -PassThru -ErrorAction Stop; exit $p.ExitCode } catch { exit 1223 }"
set "RC=%ERRORLEVEL%"

rmdir /s /q "%STAGE%" >nul 2>&1

echo.
if "%RC%"=="0" (
    echo  Update finished. RQD restarts in about a minute.
    echo  Check that this PC shows up on the Hosts page of the web app.
) else if "%RC%"=="1223" (
    echo  Cancelled: administrator rights were not granted.
) else (
    echo  UPDATE.bat failed with code %RC%. See C:\OpenCue\logs\update.log
)
echo.
pause
exit /b %RC%

:copyfail
echo.
echo  ERROR: could not copy the update files from
echo    %SRC%
echo  Make sure you opened this file from the deploy share.
echo.
pause
exit /b 1
