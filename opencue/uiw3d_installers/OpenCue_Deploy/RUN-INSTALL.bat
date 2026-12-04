@echo off
setlocal EnableExtensions
title OpenCue Install Launcher - %COMPUTERNAME%

:: ============================================================================
:: RUN-INSTALL.bat  -  Fresh OpenCue install on a new or wiped lab PC
::
:: DOUBLE-CLICK this file from the share. Do NOT "Run as administrator".
::
:: Why: an elevated (admin) window runs in a separate logon session that
:: cannot see the network share, so INSTALL.bat started elevated straight
:: from \\server\... cannot find its installers. This launcher runs as you,
:: copies the whole install folder (~30 MB) to this PC, then shows the admin
:: (UAC) prompt and runs INSTALL.bat from that local copy.
::
:: At the UAC prompt, sign in as:  .\csadmin
:: ============================================================================

set "SRC=%~dp0"
set "STAGE=%TEMP%\OpenCueInstall"

echo.
echo  Copying install files from the share to this PC (about 30 MB)...
if exist "%STAGE%" rmdir /s /q "%STAGE%"
robocopy "%SRC%." "%STAGE%" /E /XD logs /R:2 /W:2 /NJH /NJS /NP /NFL /NDL >nul
if errorlevel 8 goto :copyfail
if not exist "%STAGE%\INSTALL.bat" goto :copyfail
if not exist "%STAGE%\utils\python-3.9.13-amd64.exe" goto :copyfail
if not exist "%STAGE%\source\config\rqd.conf" goto :copyfail
echo  Done.
echo.
echo  Requesting administrator rights. Sign in as  .\csadmin  at the prompt.
echo  The install (~10 minutes) runs in a new window; this one waits for it.
echo.

:: Exit code 1223 = the UAC prompt was cancelled.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "try { $p = Start-Process -FilePath (Join-Path $env:STAGE 'INSTALL.bat') -Verb RunAs -Wait -PassThru -ErrorAction Stop; exit $p.ExitCode } catch { exit 1223 }"
set "RC=%ERRORLEVEL%"

rmdir /s /q "%STAGE%" >nul 2>&1

echo.
if "%RC%"=="0" (
    echo  Install finished. Check that this PC shows up on the Hosts page
    echo  of the web app within a few minutes.
) else if "%RC%"=="1223" (
    echo  Cancelled: administrator rights were not granted.
) else (
    echo  INSTALL.bat failed with code %RC%. Scroll up in the install window,
    echo  or see C:\OpenCue\logs\rqd_stderr.log
)
echo.
pause
exit /b %RC%

:copyfail
echo.
echo  ERROR: could not copy the install files from
echo    %SRC%
echo  Make sure you opened this file from the deploy share.
echo.
pause
exit /b 1
