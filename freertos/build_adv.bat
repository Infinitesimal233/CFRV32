@echo off
setlocal enabledelayedexpansion
cd /d "%~dp0"

echo ==============================================
echo  CFRV32 FreeRTOS Advanced Build ^(main_adv.c^)
echo ==============================================
echo.

:: ---- Toolchain and paths ----
set "GCC=..\riscv_mini_gcc\bin\riscv-none-embed-gcc"
set "OBJDUMP=..\riscv_mini_gcc\bin\riscv-none-embed-objdump"
set "FREERTOS=..\FreeRTOS-Kernel"
set "PORTABLE=%FREERTOS%\portable\GCC\RISC-V"
set "MEMMANG=%FREERTOS%\portable\MemMang"

if not exist "%GCC%.exe" (
    echo ERROR: RISC-V GCC not found at %GCC%.exe
    pause
    exit /b 1
)

:: ---- Compile flags ----
set "CFLAGS_BASE=-march=rv32i -mabi=ilp32 -mcmodel=medlow"
set "CFLAGS_OPT=-ffunction-sections -fdata-sections -fno-builtin -Os -Wall"
set "CDEFS=-DSIMULATION"
set "INCLUDES=-I. -I%FREERTOS%\include -I%PORTABLE%"
set "CFLAGS=%CFLAGS_BASE% %CFLAGS_OPT% %CDEFS% %INCLUDES%"
set "ASFLAGS=%CFLAGS_BASE% %INCLUDES% -x assembler-with-cpp"
set "LDFLAGS_BASE=-T link.lds -Wl,--gc-sections,--print-memory-usage"
set "LDFLAGS_TAIL=-nostartfiles -nodefaultlibs -lc -lgcc"
set "LDFLAGS=%LDFLAGS_BASE% %LDFLAGS_TAIL%"

:: ---- Clean previous build ----
echo [Clean] Removing old build artifacts ...
del /Q /F *_adv.o *_adv.elf *_adv.hex *_adv.dump 2>NUL
del /Q /F "%FREERTOS%\*.o" 2>NUL
del /Q /F "%PORTABLE%\*.o" 2>NUL
del /Q /F "%MEMMANG%\*.o" 2>NUL

:: ---- Step 1: Compile ----
echo [1/3] Compiling FreeRTOS + main_adv.c ...

set "OBJS="
set "FAIL="

:: --- ASM sources ---
for %%S in (
    "crt0.S"
    "%PORTABLE%\portASM.S"
) do (
    echo   ASM: %%~S
    "%GCC%" %ASFLAGS% -c -o "%%~dpnS.o" "%%~S" 2>&1
    if errorlevel 1 (
        echo FAIL: ASM compile error for %%~S
        set FAIL=1
    )
    set "OBJS=!OBJS! %%~dpnS.o"
)
if defined FAIL goto :build_fail

:: --- C sources (main_adv.c instead of main.c) ---
for %%C in (
    "main_adv.c"
    "%FREERTOS%\tasks.c"
    "%FREERTOS%\queue.c"
    "%FREERTOS%\list.c"
    "%FREERTOS%\timers.c"
    "%PORTABLE%\port.c"
    "%MEMMANG%\heap_4.c"
) do (
    echo   CC:  %%~C
    "%GCC%" %CFLAGS% -c -o "%%~dpnC.o" "%%~C" 2>&1
    if errorlevel 1 (
        echo FAIL: C compile error for %%~C
        set FAIL=1
    )
    set "OBJS=!OBJS! %%~dpnC.o"
)
if defined FAIL goto :build_fail

:: --- Link ---
echo   LD:  firmware_adv.elf
"%GCC%" %OBJS% %CFLAGS% %LDFLAGS% -o firmware_adv.elf 2>&1
if errorlevel 1 (
    echo FAIL: Link error
    set FAIL=1
    goto :build_fail
)

:: --- Disassembly ---
echo   OBJDUMP: firmware_adv.dump
"%OBJDUMP%" -D firmware_adv.elf > firmware_adv.dump 2>&1

echo   OK

:: ---- Step 2: Convert to hex ----
echo [2/3] Converting firmware_adv.elf to code_adv.hex + data_adv.hex ...
python "..\my_soft\hex2raw.py" firmware_adv.elf 2>&1
if errorlevel 1 (
    echo FAIL: hex conversion error
    pause
    exit /b 1
)
:: Rename to _adv variants (hex2raw.py outputs code.hex / data.hex)
if exist "code.hex" ren "code.hex" "code_adv.hex"
if exist "data.hex" ren "data.hex" "data_adv.hex"
echo   OK
:: Copy _adv to standard names for Vivado (keep _adv originals)
copy /Y "code_adv.hex" "code.hex" >NUL 2>&1
copy /Y "data_adv.hex" "data.hex" >NUL 2>&1

:: ---- Step 3: Report ----
echo.
echo ==============================================
echo  Build Complete (main_adv.c)
echo ==============================================
echo   code_adv.hex / code.hex : IRAM (text + rodata)
echo   data_adv.hex / data.hex : DRAM (data + bss)
echo   firmware_adv.dump : disassembly
echo ==============================================
echo.
goto :end

:build_fail
echo.
echo ==============================================
echo  BUILD FAILED
echo ==============================================
echo.
endlocal
pause
exit /b 1

:end
endlocal
pause
exit /b 0
