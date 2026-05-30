@echo off
setlocal enabledelayedexpansion
cd /d "%~dp0"
set "VIVADO_BIN=C:\Xilinx\Vivado\2023.2\bin"
set "PATH=%VIVADO_BIN%;%VIVADO_BIN%\unwrapped\win64.o;%PATH%"
rmdir /S /Q xsim.dir 2>/dev/null

call xvlog --nolog -sv "../source/cfrv32_core.v" "../source/cfrv32_csr.v" "../source/pc_reg.v" "../source/if_id.v" "../source/decoder.v" "../source/regfile.v" "../source/imm_gen.v" "../source/branch_comp.v" "../source/id_ex.v" "../source/alu.v" "../source/forward_mux.v" "../source/ex_mem.v" "../source/mem_handler.v" "../source/mem_wb.v" "../source/hazard_detect.v" "../source/forward_unit.v" "../source/interrupt_ctrl.v" "../source/bus_mux.v" "../source/ahb_master.v" tb_cfrv32_core.sv > xvlog_a4.log 2>&1
if errorlevel 1 (echo XVLOG FAIL & exit /b 1)
echo Compile OK

:: Simulate what run_all.bat does (using its %~dp0 which is the riscv_tests dir)
set "A_LIST= official/simple official/add"
for %%I in (!A_LIST!) do (
    for /F "tokens=1,2 delims=/" %%A in ("%%I") do (
        set "DIR=%%A"
        set "NAME=%%B"
    )
    set "CODE=D:\max_riscv\max_riscv_master\max_riscv_master\CFRV32\riscv_tests\!DIR!\!NAME!_code.txt"
    set "DATA=D:\max_riscv\max_riscv_master\max_riscv_master\CFRV32\riscv_tests\!DIR!\!NAME!_data.txt"
    echo CODE=!CODE!
    echo DATA=!DATA!
    if not exist "!CODE!" (
        echo   !NAME! SKIP - file not found
    ) else (
        <nul set /p ="  !NAME! ... "
        call xelab tb_cfrv32_core -generic_top "CODE_HEX=!CODE!" -generic_top "DATA_HEX=!DATA!" --timescale 1ns/1ps > xelab_a4.log 2>&1
        echo xelab err: !ERRORLEVEL!
        if !ERRORLEVEL! neq 0 (
            echo XELAB FAIL
            echo --- xelab log ---
            type xelab_a4.log
        ) else (
            call xsim tb_cfrv32_core --runall > xsim_a4.log 2>&1
            findstr /c:"TEST PASSED" xsim_a4.log >/dev/null 2>&1
            if not errorlevel 1 (echo PASS) else (echo FAIL)
        )
    )
)
