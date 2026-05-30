@echo off
cd /d "%~dp0"
echo ==============================================
echo  CFRV32 FreeRTOS -- Clean (main + adv)
echo ==============================================
echo.

:: Remove local build artifacts (both main.c and main_adv.c)
del /Q /F *.o *.elf *.hex *.dump *.log *.bin 2>NUL
del /Q /F *_adv.elf *_adv.hex *_adv.dump 2>NUL

:: Remove FreeRTOS-Kernel build artifacts
del /Q /F "..\FreeRTOS-Kernel\*.o" 2>NUL
del /Q /F "..\FreeRTOS-Kernel\portable\GCC\RISC-V\*.o" 2>NUL
del /Q /F "..\FreeRTOS-Kernel\portable\MemMang\*.o" 2>NUL

:: Also clean testbench logs
if exist "..\testbench\" (
    del /Q /F "..\testbench\*.log" 2>NUL
)

echo   Deleted: *.o *.elf *.hex *.dump *.log *.bin + *_adv.* + testbench\*.log
echo.
echo ==============================================
echo  Clean complete.
echo ==============================================
pause
exit /b 0
