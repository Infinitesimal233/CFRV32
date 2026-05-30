@echo off
cd /d "%~dp0"
echo ==============================================
echo  CFRV32 my_soft -- Clean Build Artifacts
echo ==============================================
echo.

set MAKE_PATH=..\make_tool\make_bin\make.exe

if exist "%MAKE_PATH%" (
    "%MAKE_PATH%" clean >nul 2>&1
)

del /Q /F log.txt 2>NUL
del /Q /F *.log 2>NUL

:: Also clean testbench logs
if exist "..\testbench\" (
    del /Q /F "..\testbench\*.log" 2>NUL
)

echo   Deleted *.o *.bin *.elf *.hex *.dump log.txt *.log
echo.
echo ==============================================
echo  Clean complete.
echo ==============================================
