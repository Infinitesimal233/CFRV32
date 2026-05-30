@echo off
setlocal enabledelayedexpansion
cd /d "%~dp0"

echo ============================================================
echo  CFRV32 -- Full RTL Regression Test (66 hex pairs)
echo ============================================================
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

set "TB_DIR=%~dp0..\testbench"
set "OFFICIAL=%~dp0official"
set "COMMON=%~dp0common"
set "SANITY=%~dp0sanity"

set PASS=0
set FAIL=0
set SKIP=0
set FAIL_LIST=

:: ======================================================================
:: PHASE A -- Core tests (tb_cfrv32_core): compile once, run all
:: ======================================================================
echo.
echo ============================================================
echo  PHASE A: Core tests (tb_cfrv32_core^)
echo ============================================================
echo [A.0] Compiling core RTL ...
cd /d "%TB_DIR%"
rmdir /S /Q xsim.dir 2>NUL

call xvlog --nolog -sv "../source/cfrv32_core.v" "../source/cfrv32_csr.v" "../source/pc_reg.v" "../source/if_id.v" "../source/decoder.v" "../source/regfile.v" "../source/imm_gen.v" "../source/branch_comp.v" "../source/id_ex.v" "../source/alu.v" "../source/forward_mux.v" "../source/ex_mem.v" "../source/mem_handler.v" "../source/mem_wb.v" "../source/hazard_detect.v" "../source/forward_unit.v" "../source/interrupt_ctrl.v" "../source/bus_mux.v" "../source/ahb_master.v" tb_cfrv32_core.sv > xvlog_regr.log 2>&1
if errorlevel 1 (
    echo FAIL: compile error. See testbench\xvlog_regr.log
    cd /d "%~dp0"
    pause
    exit /b 1
)
echo   Compile OK

:: Build combined test list for Phase A
set "A_LIST="
for %%T in (simple add addi and andi auipc beq bge bgeu blt bltu bne jal jalr lb lbu lh lhu lui lw or ori sb sh sll slli slt slti sltiu sltu sra srai srl srli sub sw xor xori) do set "A_LIST=!A_LIST! official/%%T"
for %%T in (csr csr_mini csr_test ecall_mini illegal mcsr scall zicntr) do set "A_LIST=!A_LIST! official/%%T"
for %%T in (diag diag_fwd_2p diag_fwd_3p diag_fwd_bug diag_fwd_clean diag_fwd_val diag_ptr minimal) do set "A_LIST=!A_LIST! common/%%T"
set "A_LIST=!A_LIST! sanity/sanity"

echo.
echo [A.1] Running 55 core tests ...
echo ============================================================
for %%I in (!A_LIST!) do (
    for /F "tokens=1,2 delims=/" %%A in ("%%I") do (
        set "DIR=%%A"
        set "NAME=%%B"
    )
    set "CODE=%~dp0!DIR!\!NAME!_code.txt"
    set "DATA=%~dp0!DIR!\!NAME!_data.txt"

    if not exist "!CODE!" (
        echo   !NAME!      SKIP
        set /a SKIP+=1
    ) else (
        <nul set /p ="  !NAME! ... "
        call xelab tb_cfrv32_core -generic_top "CODE_HEX=!CODE!" -generic_top "DATA_HEX=!DATA!" --timescale 1ns/1ps > xelab_regr.log 2>&1
        if errorlevel 1 (
            echo XELAB FAIL
            set /a FAIL+=1
            set "FAIL_LIST=!FAIL_LIST! !NAME!(elab)"
        ) else (
            call xsim tb_cfrv32_core --runall > xsim_regr.log 2>&1
            findstr /c:"TEST PASSED" xsim_regr.log >NUL 2>&1
            if not errorlevel 1 (
                echo PASS
                set /a PASS+=1
            ) else (
                findstr /c:"TOHOST: *** TEST PASSED" xsim_regr.log >NUL 2>&1
                if not errorlevel 1 (
                    echo PASS
                    set /a PASS+=1
                ) else (
                    echo FAIL
                    set /a FAIL+=1
                    set "FAIL_LIST=!FAIL_LIST! !NAME!"
                )
            )
        )
    )
)

:: ======================================================================
:: PHASE B -- SoC tests (tb_cfrv32_soc): compile once, run all
:: ======================================================================
echo.
echo ============================================================
echo  PHASE B: SoC tests (tb_cfrv32_soc^)
echo ============================================================
echo [B.0] Compiling SoC RTL ...
cd /d "%TB_DIR%"
rmdir /S /Q xsim.dir 2>NUL

call xvlog --nolog -sv "../source/cfrv32_core.v" "../source/cfrv32_csr.v" "../source/pc_reg.v" "../source/if_id.v" "../source/decoder.v" "../source/regfile.v" "../source/imm_gen.v" "../source/branch_comp.v" "../source/id_ex.v" "../source/alu.v" "../source/forward_mux.v" "../source/ex_mem.v" "../source/mem_handler.v" "../source/mem_wb.v" "../source/hazard_detect.v" "../source/forward_unit.v" "../source/interrupt_ctrl.v" "../source/bus_mux.v" "../source/ahb_master.v" "../source/apb_bridge.v" "../source/apb_decoder.v" "../source/apb_gpio.v" "../source/apb_uart.v" "../source/apb_mtime.v" "../source/cfrv32_soc.v" "../../MYFIFOD.v" "ramXE_DUAL.v" tb_cfrv32_soc.sv > xvlog_regr.log 2>&1
if errorlevel 1 (
    echo FAIL: SoC compile error. See testbench\xvlog_regr.log
    cd /d "%~dp0"
    pause
    exit /b 1
)
echo   Compile OK

set "B_LIST="
for /L %%N in (1,1,10) do set "B_LIST=!B_LIST! test%%N/t%%N"
set "B_LIST=!B_LIST! common/soc_periph"

echo.
echo [B.1] Running 11 SoC tests ...
echo ============================================================
for %%I in (!B_LIST!) do (
    for /F "tokens=1,2 delims=/" %%A in ("%%I") do (
        set "DIR=%%A"
        set "NAME=%%B"
    )
    set "CODE=%~dp0!DIR!\!NAME!_code.txt"
    set "DATA=%~dp0!DIR!\!NAME!_data.txt"

    if not exist "!CODE!" (
        echo   !NAME!      SKIP
        set /a SKIP+=1
    ) else (
        <nul set /p ="  !NAME! ... "
        call xelab tb_cfrv32_soc -generic_top "CODE_HEX=!CODE!" -generic_top "DATA_HEX=!DATA!" --timescale 1ns/1ps > xelab_regr.log 2>&1
        if errorlevel 1 (
            echo XELAB FAIL
            set /a FAIL+=1
            set "FAIL_LIST=!FAIL_LIST! !NAME!(elab)"
        ) else (
            call xsim tb_cfrv32_soc --runall > xsim_regr.log 2>&1
            findstr /c:"TEST PASSED" xsim_regr.log >NUL 2>&1
            if not errorlevel 1 (
                echo PASS
                set /a PASS+=1
            ) else (
                findstr /c:"TOHOST: *** TEST PASSED" xsim_regr.log >NUL 2>&1
                if not errorlevel 1 (
                    echo PASS
                    set /a PASS+=1
                ) else (
                    echo FAIL
                    set /a FAIL+=1
                    set "FAIL_LIST=!FAIL_LIST! !NAME!"
                )
            )
        )
    )
)

:: ======================================================================
:: Summary
:: ======================================================================
echo.
echo ============================================================
echo  Results: !PASS! passed, !FAIL! failed, !SKIP! skipped
if not "!FAIL_LIST!"=="" echo  Failed:!FAIL_LIST!
echo ============================================================
cd /d "%~dp0"
del /Q "%TB_DIR%\xelab_regr.log" "%TB_DIR%\xsim_regr.log" "%TB_DIR%\xvlog_regr.log" 2>NUL

echo.
echo Expected: 66 hex pairs, ~8-10 minutes
echo.
pause
exit /b 0
