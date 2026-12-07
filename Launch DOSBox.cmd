@echo off
setlocal
pushd "%~dp0" || exit /b 1

set "TIMER_DOSBOX=%ProgramFiles(x86)%\DOSBox-0.74-3\DOSBox.exe"
if not exist "%TIMER_DOSBOX%" set "TIMER_DOSBOX=%ProgramFiles%\DOSBox-0.74-3\DOSBox.exe"
if not exist "%TIMER_DOSBOX%" for %%I in (DOSBox.exe) do set "TIMER_DOSBOX=%%~$PATH:I"
if not defined TIMER_DOSBOX (
    echo DOSBox.exe not found. Install DOSBox 0.74-3 or add DOSBox to PATH.
    pause
    popd
    exit /b 1
)

"%TIMER_DOSBOX%" -conf "bios_timer\dos_box.conf"
set "TIMER_EXIT=%errorlevel%"
popd
exit /b %TIMER_EXIT%
