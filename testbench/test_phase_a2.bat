@echo off
cd /d "%~dp0"
echo CWD: %CD%
echo Looking for tb_cfrv32_core.sv:
if exist "tb_cfrv32_core.sv" (echo   FOUND) else (echo   NOT FOUND)
set "VIVADO_BIN=C:\Xilinx\Vivado\2023.2\bin"
set "PATH=%VIVADO_BIN%;%VIVADO_BIN%\unwrapped\win64.o;%PATH%"
rmdir /S /Q xsim.dir 2>/dev/null
call xvlog --nolog -sv "../source/cfrv32_core.v" "../source/cfrv32_csr.v" "../source/pc_reg.v" "../source/if_id.v" "../source/decoder.v" "../source/regfile.v" "../source/imm_gen.v" "../source/branch_comp.v" "../source/id_ex.v" "../source/alu.v" "../source/forward_mux.v" "../source/ex_mem.v" "../source/mem_handler.v" "../source/mem_wb.v" "../source/hazard_detect.v" "../source/forward_unit.v" "../source/interrupt_ctrl.v" "../source/bus_mux.v" "../source/ahb_master.v" tb_cfrv32_core.sv > xvlog_test2.log 2>&1
echo xvlog exit: %ERRORLEVEL%
echo --- xvlog output ---
type xvlog_test2.log
echo ---
if %ERRORLEVEL% equ 0 (
    call xelab tb_cfrv32_core -generic_top "CODE_HEX=D:\max_riscv\max_riscv_master\max_riscv_master\CFRV32\riscv_tests\official\add_code.txt" -generic_top "DATA_HEX=D:\max_riscv\max_riscv_master\max_riscv_master\CFRV32\riscv_tests\official\add_data.txt" --timescale 1ns/1ps > xelab_test2.log 2>&1
    echo xelab exit: %ERRORLEVEL%
    type xelab_test2.log
    if %ERRORLEVEL% equ 0 (
        call xsim tb_cfrv32_core --runall > xsim_test2.log 2>&1
        echo xsim exit: %ERRORLEVEL%
        findstr /c:"TEST PASSED" xsim_test2.log
        findstr /c:"TOHOST:" xsim_test2.log
    )
)
