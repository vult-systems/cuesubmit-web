@echo off
setlocal EnableExtensions EnableDelayedExpansion
title OpenCue RQD Deployment
color 0A

:: ============================================================================
:: INSTALL.bat — Full fresh install of OpenCue RQD + CueNIMBY
::
:: USE WHEN: Setting up a NEW machine, or fully reinstalling from scratch.
:: FOR UPDATES to existing machines: use the web app Deploy page instead.
::
:: - Installs Python 3.9, OpenCue wheel packages, NSSM service wrapper
:: - Configures OpenCueRQD Windows service + CueNIMBY auto-start
:: - Service account .\csadmin (same on every lab PC), PS Remoting enabled
::
:: Usage:
::   INSTALL.bat                         Interactive (asks for the room number)
::   INSTALL.bat /SILENT /ROOM:3060      Fully silent — no prompts, no pauses
::
:: The room tag is the building + room number, e.g. FH3060. Only the room
:: number is asked for; it must be one of KNOWN_ROOMS below. It is never
:: guessed from the computer name: machines can keep an old name (AD404-...)
:: after moving to a new room.
:: ============================================================================

:: Parse arguments
set "SILENT=0"
set "ARG_ROOM="
for %%A in (%*) do (
    set "_arg=%%A"
    if /i "!_arg!"=="/SILENT" set "SILENT=1"
    if /i "!_arg:~0,6!"=="/ROOM:" set "ARG_ROOM=!_arg:~6!"
)

echo.
echo  ============================================
echo   OpenCue RQD Deployment
echo  ============================================
echo.
echo   Starting deployment script...
echo   If this window closes immediately, run from
echo   an elevated Command Prompt instead.
echo.

:: --- Admin check ---
net session >nul 2>&1 || (
    echo [ERROR] Run as Administrator
    echo         Double-click RUN-INSTALL.bat on the deploy share instead
    if "!SILENT!"=="0" pause
    exit /b 1
)

:: --- Paths ---
set "SCRIPT_DIR=%~dp0"
set "UTILS_DIR=%SCRIPT_DIR%utils\"
set "NSSM=%UTILS_DIR%nssm-2.24\win64\nssm.exe"
set "PY_INSTALLER=%UTILS_DIR%python-3.9.13-amd64.exe"
set "PYTHON_EXE=C:\Program Files\Python39\python.exe"

:: --- Core config ---
set "CUEBOT_IP=10.50.35.83"
set "CUEBOT_PORT=8443"
set "RQD_PORT=8444"
set "DEFAULT_PASS=Adam12-angd"

:: --- Lab rooms (FH building) ---
:: Add a room here (and a name in :ROOM_NAME) when a new lab gets render nodes.
set "BUILDING=FH"
set "KNOWN_ROOMS=3056 3057 3058 3059 3060 3061 3068 3085"

:: ============================================================================
:: Room (always asked and confirmed; the computer name only suggests a default,
:: since a moved machine can keep an old name)
:: ============================================================================
echo [Lab Setup]
for /f "tokens=*" %%h in ('hostname') do set "HOST_NAME=%%h"
echo   Computer name: !HOST_NAME!

:: Show what an earlier install recorded, so a moved machine is easy to spot
set "OLD_LAB="
for /f "tokens=3" %%v in ('reg query "HKLM\SOFTWARE\UIW3D" /v Lab 2^>nul ^| findstr /i "REG_SZ"') do set "OLD_LAB=%%v"
if defined OLD_LAB echo   Previously installed as room: !OLD_LAB!  ^(will be replaced^)

:: Suggest the room from a name like FH3060-2LQ04J4 (part before the first "-")
set "SUGGEST="
set "LAB_TAG="
for /f "tokens=1 delims=-" %%a in ("!HOST_NAME!") do set "LAB_TAG=%%a"
call :NORMALIZE_TAG
if defined LAB_TAG set "SUGGEST=!_num!"

set "LAB_TAG="
if "!ARG_ROOM!"=="" goto :no_room_arg
set "LAB_TAG=!ARG_ROOM!"
call :NORMALIZE_TAG
if defined LAB_TAG (
    echo   Room from argument: !LAB_TAG!
    goto :lab_detected
)
echo   [ERROR] /ROOM:!ARG_ROOM! is not one of the lab rooms: !KNOWN_ROOMS!
if "!SILENT!"=="0" pause
exit /b 1

:no_room_arg
if "!SILENT!"=="1" (
    echo   [ERROR] /SILENT mode requires /ROOM:^<room number^>, e.g. /ROOM:3060
    exit /b 1
)

set "ASK_COUNT=0"
:ask_room
set /a ASK_COUNT+=1
if !ASK_COUNT! GTR 5 (
    echo   [ERROR] No valid room entered. Re-run RUN-INSTALL.bat to try again.
    pause
    exit /b 1
)
echo.
echo   Which lab is this PC in?
echo     3056 - 3060   Classroom labs
echo     3061          The Cave ^(upperclassmen lab^)
echo     3068          Freshman lab
echo     3085          ClockTower lab
set "LAB_TAG=!SUGGEST!"
if defined SUGGEST (
    set /p "LAB_TAG=  Room number [press Enter for !SUGGEST!]: "
) else (
    set /p "LAB_TAG=  Room number: "
)
call :NORMALIZE_TAG
if not defined LAB_TAG (
    echo   Not one of the lab rooms. Type just the number, e.g. 3060.
    goto :ask_room
)
set "CONFIRM="
set /p "CONFIRM=  Room tag will be !LAB_TAG! - !ROOM_NAME!. Correct? (Y/N): "
if /i not "!CONFIRM!"=="Y" goto :ask_room

:lab_detected

set "SERVICE_USER=.\csadmin"
set "SERVICE_PASS=%DEFAULT_PASS%"

echo   Service user: %SERVICE_USER%
echo   Lab tag: %LAB_TAG%
echo   Password: [using default]
echo.
if "!SILENT!"=="0" pause

:: --- Machine-level lab identity ---
setx UIW3D_LAB "%LAB_TAG%" /M >nul
reg add "HKLM\SOFTWARE\UIW3D" /v Lab /t REG_SZ /d "%LAB_TAG%" /f >nul

:: ============================================================================
:: Verify required files
:: ============================================================================
echo [1/10] Verifying deployment files...
if not exist "%NSSM%" (
    echo   [ERROR] NSSM not found: %NSSM%
    if "!SILENT!"=="0" pause
    exit /b 1
)
if not exist "%UTILS_DIR%wheels\*.whl" (
    echo   [ERROR] Wheel packages missing in utils\wheels\
    if "!SILENT!"=="0" pause
    exit /b 1
)
echo   OK

:: ============================================================================
:: Enable PS Remoting / WinRM
:: ============================================================================
echo [2/10] Enabling PowerShell Remoting (WinRM)...
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
  "$ErrorActionPreference='SilentlyContinue';" ^
  "Enable-PSRemoting -Force -SkipNetworkProfileCheck | Out-Null;" ^
  "Get-NetConnectionProfile | Where-Object {$_.NetworkCategory -eq 'Public'} | ForEach-Object { Set-NetConnectionProfile -InterfaceIndex $_.InterfaceIndex -NetworkCategory Private };" ^
  "Enable-NetFirewallRule -DisplayGroup 'Windows Remote Management' -ErrorAction SilentlyContinue | Out-Null;" ^
  "Set-Service WinRM -StartupType Automatic;" ^
  "Restart-Service WinRM -Force;" ^
  "New-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Force -ErrorAction SilentlyContinue | Out-Null;" ^
  "New-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name 'LocalAccountTokenFilterPolicy' -PropertyType DWord -Value 1 -Force -ErrorAction SilentlyContinue | Out-Null;"
echo   OK

net localgroup "Remote Management Users" "%SERVICE_USER%" /add >nul 2>&1
net localgroup "Administrators" "%SERVICE_USER%" /add >nul 2>&1

:: ============================================================================
:: Seed network credentials for render output share
:: ============================================================================
echo [3/10] Setting up network credentials...

:: Add credentials for the service account to access the render output share
:: This runs as the current admin user - credentials will be available to service
cmdkey /add:%CUEBOT_IP% /user:perforce /pass:uiw3d >nul 2>&1

:: Also try to map the drive to verify access works
net use \\%CUEBOT_IP%\RenderOutputRepo /user:perforce uiw3d >nul 2>&1
if errorlevel 1 (
    echo   [WARN] Could not verify access to \\%CUEBOT_IP%\RenderOutputRepo
    echo          Renders may fail to write output files
) else (
    echo   Network share access verified
    net use \\%CUEBOT_IP%\RenderOutputRepo /delete >nul 2>&1
)
echo   OK

:: ============================================================================
:: Remove existing service
:: ============================================================================
echo [4/10] Removing existing OpenCueRQD service...
net stop OpenCueRQD >nul 2>&1
"%NSSM%" remove OpenCueRQD confirm >nul 2>&1
echo   OK

:: ============================================================================
:: Python install
:: ============================================================================
echo [5/10] Checking Python 3.9...
if not exist "%PYTHON_EXE%" (
    "%PY_INSTALLER%" /quiet InstallAllUsers=1 PrependPath=1 TargetDir="C:\Program Files\Python39"
    timeout /t 10 >nul
)
:: Put Python and its Scripts folder on PATH: machine-wide for later sessions,
:: and for this window so pip doesn't warn "scripts ... not on PATH".
powershell.exe -NoProfile -Command "$p = [Environment]::GetEnvironmentVariable('Path', 'Machine'); $add = @('C:\Program Files\Python39', 'C:\Program Files\Python39\Scripts') | Where-Object { ($p -split ';') -notcontains $_ }; if ($add) { [Environment]::SetEnvironmentVariable('Path', ((@($p.TrimEnd(';')) + $add) -join ';'), 'Machine') }"
set "PATH=C:\Program Files\Python39;C:\Program Files\Python39\Scripts;%PATH%"
echo   OK

:: ============================================================================
:: Python packages
:: ============================================================================
echo [6/10] Installing OpenCue packages...
"%PYTHON_EXE%" -m pip install --upgrade pip -q
for %%w in ("%UTILS_DIR%wheels\*.whl") do (
    "%PYTHON_EXE%" -m pip install "%%w" -q
)
"%PYTHON_EXE%" -m pip install wmi pywin32 -q
:: Install CueNIMBY dependencies for system tray, notifications, and activity detection
"%PYTHON_EXE%" -m pip install pystray Pillow plyer pynput -q
echo   OK

:: ============================================================================
:: Directories + config
:: ============================================================================
echo [7/10] Setting up directories...
mkdir C:\OpenCue\config >nul 2>&1
mkdir C:\OpenCue\logs >nul 2>&1
copy /y "%SCRIPT_DIR%source\config\*" "C:\OpenCue\config\" >nul
copy /y "%NSSM%" "C:\OpenCue\nssm.exe" >nul

:: Replace __LAB_TAG__ placeholder in rqd.conf with actual lab tag
powershell -Command "(Get-Content 'C:\OpenCue\config\rqd.conf') -replace '__LAB_TAG__', '%LAB_TAG%' | Set-Content 'C:\OpenCue\config\rqd.conf'"

:: Setup pycue config file (opencue.yaml) for all users
:: pycue looks for config in %USERPROFILE%\.config\opencue\opencue.yaml
echo   Setting up pycue config...
for /f "tokens=*" %%u in ('dir /b C:\Users ^| findstr /v /i "Public Default"') do (
    mkdir "C:\Users\%%u\.config\opencue" >nul 2>&1
    copy /y "%SCRIPT_DIR%source\config\opencue.yaml" "C:\Users\%%u\.config\opencue\" >nul 2>&1
)
:: Also set for Default profile (new users)
mkdir "C:\Users\Default\.config\opencue" >nul 2>&1
copy /y "%SCRIPT_DIR%source\config\opencue.yaml" "C:\Users\Default\.config\opencue\" >nul 2>&1

:: Setup CueNIMBY for user-session NIMBY control
echo   Setting up CueNIMBY auto-start...
set "STARTUP_FOLDER=C:\ProgramData\Microsoft\Windows\Start Menu\Programs\Startup"
copy /y "%SCRIPT_DIR%source\config\StartCueNimby.vbs" "%STARTUP_FOLDER%\" >nul
echo   OK

:: ============================================================================
:: Environment + firewall
:: ============================================================================
echo [8/10] Environment + firewall...
setx ADSKFLEX_LICENSE_FILE "27000@jabba.ad.uiwtx.edu" /M >nul
setx CUEBOT_HOSTNAME "%CUEBOT_IP%" /M >nul
setx CUEBOT_HOSTS "%CUEBOT_IP%:%CUEBOT_PORT%" /M >nul

:: Maya environment - add to system PATH
set "MAYA_FOUND=0"
for %%Y in (2027 2026 2025 2024) do (
    if "!MAYA_FOUND!"=="0" (
        set "MAYA_BIN=C:\Program Files\Autodesk\Maya%%Y\bin"
        if exist "!MAYA_BIN!" (
            powershell -Command "$oldPath = [Environment]::GetEnvironmentVariable('Path', 'Machine'); if ($oldPath -notlike '*Maya%%Y*') { [Environment]::SetEnvironmentVariable('Path', $oldPath + ';!MAYA_BIN!', 'Machine') }"
            echo   Maya %%Y added to PATH
            set "MAYA_FOUND=1"
        )
    )
)
if "!MAYA_FOUND!"=="0" (
    echo   [WARN] Maya not found - Render command may fail
)

netsh advfirewall firewall delete rule name="OpenCue RQD" >nul 2>&1
netsh advfirewall firewall add rule name="OpenCue RQD" dir=in action=allow protocol=tcp localport=%RQD_PORT% >nul
echo   OK

:: ============================================================================
:: Install service
:: ============================================================================
echo [9/10] Installing OpenCueRQD service...
"C:\OpenCue\nssm.exe" install OpenCueRQD "%PYTHON_EXE%" >nul
"C:\OpenCue\nssm.exe" set OpenCueRQD AppParameters "-m rqd -c C:\OpenCue\config\rqd.conf" >nul
"C:\OpenCue\nssm.exe" set OpenCueRQD AppDirectory "C:\OpenCue" >nul
"C:\OpenCue\nssm.exe" set OpenCueRQD Start SERVICE_AUTO_START >nul
"C:\OpenCue\nssm.exe" set OpenCueRQD AppStdout "C:\OpenCue\logs\rqd_stdout.log" >nul
"C:\OpenCue\nssm.exe" set OpenCueRQD AppStderr "C:\OpenCue\logs\rqd_stderr.log" >nul

:: Try service account first, fall back to LocalSystem if it fails
"C:\OpenCue\nssm.exe" set OpenCueRQD ObjectName "%SERVICE_USER%" "%SERVICE_PASS%" >nul 2>&1
net start OpenCueRQD >nul 2>&1
if errorlevel 1 (
    echo   [WARN] Service account failed, using LocalSystem instead
    net stop OpenCueRQD >nul 2>&1
    "C:\OpenCue\nssm.exe" set OpenCueRQD ObjectName "LocalSystem" >nul
    net start OpenCueRQD >nul 2>&1
)

:: ============================================================================
:: Post-checks (minimal, with why)
:: ============================================================================
echo.
echo  ============================================
echo   Post-checks
echo  ============================================

sc query OpenCueRQD | findstr RUNNING >nul && (
  echo  RQD: RUNNING
) || (
  echo  RQD: NOT RUNNING
  echo       WHY: check C:\OpenCue\logs\rqd_stderr.log
)

powershell.exe -NoProfile -Command "Test-WSMan localhost" >nul 2>&1 && (
  echo  WinRM: OK
) || (
  echo  WinRM: FAIL
  echo       WHY: remoting into this machine will fail
)

powershell.exe -NoProfile -Command ^
  "(Test-NetConnection localhost -Port 5985).TcpTestSucceeded" | findstr True >nul && (
  echo  Port 5985: OK
) || (
  echo  Port 5985: FAIL
)

powershell.exe -NoProfile -Command ^
  "(Test-NetConnection localhost -Port %RQD_PORT%).TcpTestSucceeded" | findstr True >nul && (
  echo  Port %RQD_PORT%: OK
) || (
  echo  Port %RQD_PORT%: FAIL
)

echo  Lab tag: %LAB_TAG%
echo  ============================================
echo   Deployment complete
echo  ============================================

if "!SILENT!"=="0" pause
endlocal
exit /b 0

:: ============================================================================
:NORMALIZE_TAG
:: Turns what was typed ("3060", "fh3060", "FH-3060") into the room tag
:: (FH3060) and sets ROOM_NAME. Clears LAB_TAG unless the number is one of
:: KNOWN_ROOMS.
set "ROOM_NAME="
if not defined LAB_TAG exit /b 0
set "LAB_TAG=!LAB_TAG: =!"
set "LAB_TAG=!LAB_TAG:-=!"
if not defined LAB_TAG exit /b 0
if /i "!LAB_TAG:~0,2!"=="!BUILDING!" set "LAB_TAG=!LAB_TAG:~2!"
set "_num=!LAB_TAG!"
set "LAB_TAG="
if not defined _num exit /b 0
for %%R in (!KNOWN_ROOMS!) do if "%%R"=="!_num!" set "LAB_TAG=!BUILDING!!_num!"
if not defined LAB_TAG exit /b 0
call :ROOM_NAME !_num!
exit /b 0

:ROOM_NAME
set "ROOM_NAME=Classroom lab"
if "%~1"=="3061" set "ROOM_NAME=The Cave (upperclassmen lab)"
if "%~1"=="3068" set "ROOM_NAME=Freshman lab"
if "%~1"=="3085" set "ROOM_NAME=ClockTower lab"
exit /b 0
