@echo off
setlocal EnableExtensions
chcp 65001 >nul 2>&1
title trim

:: 0. Capture self path and raw args BEFORE any shift
set "TRIM_SELF=%~f0"
set "TRIM_RAW_ARGS=%*"

:: 1. Re-launch in native 64-bit cmd.exe if invoked from a 32-bit WOW64 host
if defined PROCESSOR_ARCHITEW6432 (
    "%SystemRoot%\Sysnative\cmd.exe" /c ""%TRIM_SELF%" %TRIM_RAW_ARGS%"
    exit /b %ERRORLEVEL%
)

:: 2. Translate GNU-style flags (--dry-run, --revert, --gui, etc.) to PowerShell switches
set "TRIM_ARGS="
set "TRIM_NEED_ADMIN=1"
:parse_args
if "%~1"=="" goto :args_done
if /i "%~1"=="--dry-run"            (set "TRIM_ARGS=%TRIM_ARGS% -DryRun" & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="-DryRun"              (set "TRIM_ARGS=%TRIM_ARGS% -DryRun" & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="--help"               (set "TRIM_ARGS=%TRIM_ARGS% -Help"   & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="-Help"                (set "TRIM_ARGS=%TRIM_ARGS% -Help"   & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="--check"              (set "TRIM_ARGS=%TRIM_ARGS% -Check"  & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="-Check"               (set "TRIM_ARGS=%TRIM_ARGS% -Check"  & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="--bench"              (set "TRIM_ARGS=%TRIM_ARGS% -Bench"  & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="-Bench"               (set "TRIM_ARGS=%TRIM_ARGS% -Bench"  & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="--repair"             (set "TRIM_ARGS=%TRIM_ARGS% -Repair" & shift /1 & goto :parse_args)
if /i "%~1"=="--laptop-dc"          (set "TRIM_ARGS=%TRIM_ARGS% -LaptopDc" & shift /1 & goto :parse_args)
if /i "%~1"=="--offline"            (set "TRIM_ARGS=%TRIM_ARGS% -Offline" & shift /1 & goto :parse_args)
if /i "%~1"=="--revert"             (set "TRIM_ARGS=%TRIM_ARGS% -Revert" & shift /1 & goto :parse_args)
if /i "%~1"=="--gui"                (set "TRIM_ARGS=%TRIM_ARGS% -Gui"    & shift /1 & goto :parse_args)
if /i "%~1"=="--all-opt-in"         (set "TRIM_ARGS=%TRIM_ARGS% -AllOptIn" & shift /1 & goto :parse_args)
if /i "%~1"=="--skip-restore-point" (set "TRIM_ARGS=%TRIM_ARGS% -SkipRestorePoint" & shift /1 & goto :parse_args)
if /i "%~1"=="--yes"                (set "TRIM_ARGS=%TRIM_ARGS% -Yes"    & shift /1 & goto :parse_args)
if /i "%~1"=="--opt-in"             (set "TRIM_ARGS=%TRIM_ARGS% -OptIn %~2" & shift /1 & shift /1 & goto :parse_args)
set "TRIM_ARGS=%TRIM_ARGS% %~1"
shift /1
goto :parse_args
:args_done

:: 3. UAC self-elevation via PowerShell Start-Process (no deprecated VBScript, env-safe quoting)
if "%TRIM_NEED_ADMIN%"=="1" (
    net session >nul 2>&1
    if errorlevel 1 (
        "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -Command "if ([string]::IsNullOrWhiteSpace($env:TRIM_RAW_ARGS)) { Start-Process -FilePath $env:TRIM_SELF -Verb RunAs } else { Start-Process -FilePath $env:TRIM_SELF -ArgumentList $env:TRIM_RAW_ARGS -Verb RunAs }"
        exit /b %ERRORLEVEL%
    )
)

:: 4. Execute embedded PowerShell payload cleanly via env var (zero temp files, AMSI-clean)
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -Command "$raw=[System.IO.File]::ReadAllText($env:TRIM_SELF,[System.Text.UTF8Encoding]::new($false)); $m='# <<<'+'TRIM_PS1_START>>>'; $idx=$raw.IndexOf($m); if($idx -lt 0){throw 'Payload marker missing'}; $ps=$raw.Substring($idx+$m.Length); & ([scriptblock]::Create($ps)) %TRIM_ARGS%"
exit /b %ERRORLEVEL%

# <<<TRIM_PS1_START>>>
