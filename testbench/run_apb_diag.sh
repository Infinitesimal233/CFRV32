#!/bin/bash
cd "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench"
vivado -mode batch -source _run_apb_diag.tcl 2>&1
