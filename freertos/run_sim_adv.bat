@echo off
setlocal
cd /d "%~dp0"

echo ==============================================
echo  CFRV32 FreeRTOS Advanced -- Run Simulation
echo ==============================================
echo.

:: ---- Detect Vivado ----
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
        echo ERROR: Vivado not found.
        pause
        exit /b 1
    )
    echo Vivado: found in PATH
) else (
    echo Vivado: %VIVADO_BIN%
    set "PATH=%VIVADO_BIN%;%VIVADO_BIN%\unwrapped\win64.o;%PATH%"
)

:: ---- Check hex files ----
if not exist "code_adv.hex" (
    echo ERROR: code_adv.hex not found. Run build_adv.bat first.
    pause
    exit /b 1
)
if not exist "data_adv.hex" (
    echo ERROR: data_adv.hex not found. Run build_adv.bat first.
    pause
    exit /b 1
)

echo.
echo Expected time: ~1-2 min
echo.

:: ---- Clean previous xsim work library ----
echo [Clean] Removing old xsim.dir ...
cd /d "%~dp0..\testbench"
rmdir /S /Q xsim.dir 2>NUL
echo   OK

:: ================================================================
:: Step 1: Compile RTL + SoC testbench
:: ================================================================
echo [1/3] Compiling RTL + SoC testbench ...
call xvlog --nolog -sv "../source/cfrv32_core.v" "../source/cfrv32_csr.v" "../source/pc_reg.v" "../source/if_id.v" "../source/decoder.v" "../source/regfile.v" "../source/imm_gen.v" "../source/branch_comp.v" "../source/id_ex.v" "../source/alu.v" "../source/forward_mux.v" "../source/ex_mem.v" "../source/mem_handler.v" "../source/mem_wb.v" "../source/hazard_detect.v" "../source/forward_unit.v" "../source/interrupt_ctrl.v" "../source/bus_mux.v" "../source/ahb_master.v" "../source/apb_bridge.v" "../source/apb_decoder.v" "../source/apb_gpio.v" "../source/apb_uart.v" "../source/apb_mtime.v" "../source/cfrv32_soc.v" "../../MYFIFOD.v" "ramXE_DUAL.v" tb_cfrv32_soc.sv > xvlog_soc.log 2>&1
if errorlevel 1 (
    echo FAIL: compile error. See testbench\xvlog_soc.log
    cd /d "%~dp0"
    pause
    exit /b 1
)
echo   OK

:: ================================================================
:: Step 2: Elaborate with advanced hex files
:: ================================================================
echo [2/3] Elaborating with code_adv.hex + data_adv.hex ...
call xelab tb_cfrv32_soc -generic_top "CODE_HEX=%~dp0code_adv.hex" -generic_top "DATA_HEX=%~dp0data_adv.hex" --timescale 1ns/1ps > xelab_soc.log 2>&1
if errorlevel 1 (
    echo FAIL: elaboration error. See testbench\xelab_soc.log
    cd /d "%~dp0"
    pause
    exit /b 1
)
echo   OK

:: ================================================================
:: Step 3: Run simulation
:: ================================================================
echo [3/3] Running simulation (DO NOT CLOSE THIS WINDOW, ~1 min) ...
call xsim tb_cfrv32_soc --runall > xsim_soc.log 2>&1
cd /d "%~dp0"

:: Copy log to freertos for easy access
copy /Y "..\testbench\xsim_soc.log" "%~dp0xsim_soc_adv.log" >NUL

:: Show results (main_adv.c writes TOHOST for self-checking pass/fail)
echo.
echo ==============================================
echo  FreeRTOS Advanced Simulation Results
echo ==============================================
findstr /c:"TOHOST:"           "xsim_soc_adv.log" 2>NUL
findstr /c:"TEST PASSED"       "xsim_soc_adv.log" 2>NUL
findstr /c:"TEST FAILED"       "xsim_soc_adv.log" 2>NUL
findstr /c:"Final PC"          "xsim_soc_adv.log" 2>NUL
findstr /c:"Total cycles"      "xsim_soc_adv.log" 2>NUL
findstr /c:"TIMEOUT"           "xsim_soc_adv.log" 2>NUL
findstr /c:"DEADLOCK"          "xsim_soc_adv.log" 2>NUL
findstr /c:"RESTART"           "xsim_soc_adv.log" 2>NUL
echo ==============================================
echo.
echo Self-checking test (main_adv.c):
echo   TOHOST=0          = ALL 6 TESTS PASSED
echo   TOHOST=error_mask = FAILED (T1..T6 bitmask)
echo   TOHOST not seen   = TIMEOUT or DEADLOCK
echo.
echo Log saved to:
echo   freertos\xsim_soc_adv.log   (fast access)
echo   testbench\xsim_soc.log      (original)
echo.
echo Other logs in testbench\:
echo   xvlog_soc.log               (compilation)
echo   xelab_soc.log               (elaboration)
echo.
pause
exit /b 0
