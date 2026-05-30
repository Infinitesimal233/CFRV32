@echo off
setlocal
cd /d "%~dp0"

echo ==============================================
echo  DIAGNOSTIC — Test each step individually
echo ==============================================
echo.

:: ---- 1. Check working directory ----
echo [DIAG 1] Current directory: %CD%
echo [DIAG 1] Script directory:   %~dp0
if exist ".\" (echo   OK - testbench exists) else (echo   FAIL - testbench missing)

:: ---- 2. Find Vivado ----
echo.
echo [DIAG 2] Testing Vivado ...
set "VIVADO_BIN="
for %%D in (
    "C:\Xilinx\Vivado\2023.2"
    "C:\Xilinx\Vivado\2024.1"
    "C:\Xilinx\Vivado\2024.2"
) do (
    if exist "%%~D\bin\xvlog.bat" set "VIVADO_BIN=%%~D\bin"
)
if "%VIVADO_BIN%"=="" (
    where xvlog >NUL 2>&1
    if errorlevel 1 (
        echo   FAIL: Vivado not found in PATH or standard locations!
        pause
        exit /b 1
    )
    echo   Found in PATH
) else (
    echo   Found: %VIVADO_BIN%
    set "PATH=%VIVADO_BIN%;%VIVADO_BIN%\unwrapped\win64.o;%PATH%"
)

:: ---- 3. Test xvlog (Vivado .bat wrappers MUST be called with "call") ----
echo.
echo [DIAG 3] Testing xvlog --version ...
call xvlog --version > "%TEMP%\xvlog_test.log" 2>&1
if errorlevel 1 (
    echo   FAIL: xvlog --version returned error
    type "%TEMP%\xvlog_test.log"
) else (
    echo   OK - xvlog works
)

:: ---- 4. Single file compile ----
echo.
echo [DIAG 4] Testing xvlog with a single source file ...
if not exist "tb_cfrv32_soc.sv" (
    echo   FAIL - tb_cfrv32_soc.sv not found
    dir /b *.sv 2>NUL
    pause
    exit /b 1
)
call xvlog --nolog -sv tb_cfrv32_soc.sv > diag_xvlog.log 2>&1
if errorlevel 1 (
    echo   FAIL: xvlog compile error:
    type diag_xvlog.log
) else (
    echo   OK - single file compile succeeded
)

:: ---- 5. Full compile ----
echo.
echo [DIAG 5] Testing full xvlog compile (28 files) ...
call xvlog --nolog -sv "../source/cfrv32_core.v" "../source/cfrv32_csr.v" "../source/pc_reg.v" "../source/if_id.v" "../source/decoder.v" "../source/regfile.v" "../source/imm_gen.v" "../source/branch_comp.v" "../source/id_ex.v" "../source/alu.v" "../source/forward_mux.v" "../source/ex_mem.v" "../source/mem_handler.v" "../source/mem_wb.v" "../source/hazard_detect.v" "../source/forward_unit.v" "../source/interrupt_ctrl.v" "../source/bus_mux.v" "../source/ahb_master.v" "../source/apb_bridge.v" "../source/apb_decoder.v" "../source/apb_gpio.v" "../source/apb_uart.v" "../source/apb_mtime.v" "../source/cfrv32_soc.v" "../../MYFIFOD.v" "ramXE_DUAL.v" tb_cfrv32_soc.sv > diag_full_xvlog.log 2>&1
if errorlevel 1 (
    echo   FAIL: full compile error:
    type diag_full_xvlog.log
    pause
    exit /b 1
)
echo   OK - full compile succeeded

:: ---- 6. Test xelab ----
echo.
echo [DIAG 6] Testing xelab ...
if exist "..\my_soft\code.hex" (
    call xelab tb_cfrv32_soc -generic_top "CODE_HEX=%~dp0..\my_soft\code.hex" -generic_top "DATA_HEX=%~dp0..\my_soft\data.hex" --timescale 1ns/1ps > diag_xelab.log 2>&1
    if errorlevel 1 (
        echo   FAIL: xelab error:
        type diag_xelab.log
        pause
        exit /b 1
    )
    echo   OK - elaboration succeeded
) else (
    echo   SKIP - ..\my_soft\code.hex not found
)

:: ---- 7. Test xsim (1 second only) ----
echo.
echo [DIAG 7] Testing xsim (short run, 1 second) ...
echo run 1us > _diag_xsim.tcl
echo exit >> _diag_xsim.tcl
call xsim tb_cfrv32_soc --tclbatch _diag_xsim.tcl > diag_xsim.log 2>&1
if errorlevel 1 (
    echo   FAIL: xsim error:
    type diag_xsim.log
) else (
    echo   OK - xsim works
)

:: ---- 8. List log files ----
echo.
echo [DIAG 8] Log files in testbench:
dir /b *.log 2>NUL
if errorlevel 1 echo   (none)

echo.
echo ==============================================
echo  Diagnostics complete.
echo ==============================================
pause
exit /b 0
