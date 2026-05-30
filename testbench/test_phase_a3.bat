@echo off
setlocal enabledelayedexpansion
cd /d "%~dp0"
echo CWD: %CD%

set "VIVADO_BIN=C:\Xilinx\Vivado\2023.2\bin"
set "PATH=%VIVADO_BIN%;%VIVADO_BIN%\unwrapped\win64.o;%PATH%"

set "TB_DIR=%~dp0"
set PASS=0
set FAIL=0

rmdir /S /Q xsim.dir 2>/dev/null

:: Compile (same as run_all.bat Phase A)
echo [Compile] Phase A core RTL ...
call xvlog --nolog -sv "../source/cfrv32_core.v" "../source/cfrv32_csr.v" "../source/pc_reg.v" "../source/if_id.v" "../source/decoder.v" "../source/regfile.v" "../source/imm_gen.v" "../source/branch_comp.v" "../source/id_ex.v" "../source/alu.v" "../source/forward_mux.v" "../source/ex_mem.v" "../source/mem_handler.v" "../source/mem_wb.v" "../source/hazard_detect.v" "../source/forward_unit.v" "../source/interrupt_ctrl.v" "../source/bus_mux.v" "../source/ahb_master.v" tb_cfrv32_core.sv > xvlog_diag.log 2>&1
echo xvlog errorlevel: %ERRORLEVEL%
if errorlevel 1 (
    echo FAIL: xvlog compile error
    type xvlog_diag.log
    pause
    exit /b 1
)
echo   Compile OK

:: Test TWO consecutive xelab calls (simulate run_all.bat loop)
echo [Test 1] simple test
set "CODE=D:\max_riscv\max_riscv_master\max_riscv_master\CFRV32\riscv_tests\official\simple_code.txt"
set "DATA=D:\max_riscv\max_riscv_master\max_riscv_master\CFRV32\riscv_tests\official\simple_data.txt"
if not exist "!CODE!" (
    echo SKIP - CODE not found
) else (
    <nul set /p ="  simple ... "
    call xelab tb_cfrv32_core -generic_top "CODE_HEX=!CODE!" -generic_top "DATA_HEX=!DATA!" --timescale 1ns/1ps > xelab_diag1.log 2>&1
    echo xelab1 errorlevel: %ERRORLEVEL%
    type xelab_diag1.log
    if errorlevel 1 (
        echo XELAB FAIL
        set /a FAIL+=1
    ) else (
        call xsim tb_cfrv32_core --runall > xsim_diag1.log 2>&1
        findstr /c:"TEST PASSED" xsim_diag1.log >/dev/null 2>&1
        if not errorlevel 1 (
            echo PASS
            set /a PASS+=1
        ) else (
            echo FAIL
            set /a FAIL+=1
        )
    )
)

echo [Test 2] add test
set "CODE=D:\max_riscv\max_riscv_master\max_riscv_master\CFRV32\riscv_tests\official\add_code.txt"
set "DATA=D:\max_riscv\max_riscv_master\max_riscv_master\CFRV32\riscv_tests\official\add_data.txt"
if not exist "!CODE!" (
    echo SKIP - CODE not found
) else (
    <nul set /p ="  add ... "
    call xelab tb_cfrv32_core -generic_top "CODE_HEX=!CODE!" -generic_top "DATA_HEX=!DATA!" --timescale 1ns/1ps > xelab_diag2.log 2>&1
    echo xelab2 errorlevel: %ERRORLEVEL%
    type xelab_diag2.log
    if errorlevel 1 (
        echo XELAB FAIL
        set /a FAIL+=1
    ) else (
        call xsim tb_cfrv32_core --runall > xsim_diag2.log 2>&1
        findstr /c:"TEST PASSED" xsim_diag2.log >/dev/null 2>&1
        if not errorlevel 1 (
            echo PASS
            set /a PASS+=1
        ) else (
            echo FAIL
            set /a FAIL+=1
        )
    )
)

echo Results: %PASS% passed, %FAIL% failed
