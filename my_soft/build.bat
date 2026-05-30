@echo off
cd /d "%~dp0"
echo ==============================================
echo  CFRV32 -- C to Hex Build
echo ==============================================
echo.

:: Configure make.exe path here
set MAKE_PATH=..\make_tool\make_bin\make.exe
::

:: 1. Build firmware (force rebuild with -B)
echo [1/2] Building firmware ...
"%MAKE_PATH%" -B > log.txt 2>&1

if errorlevel 1 (
    echo.
    echo Build failed!
    type log.txt
    pause
    exit /b 1
)

:: 2. Run hex2raw.py to generate .hex files (parsing ELF directly)
echo.
echo [2/2] Generating code.hex + data.hex ...
..\python_bag\python.exe hex2raw.py firmware.elf

echo.
echo ==============================================
echo  Done!
echo    code.hex -- load to IRAM at 0x00000000
echo    data.hex -- load to DRAM at 0x00004000
echo ==============================================
echo.
