#!/bin/bash
# =============================================================================
# Run one official test through XSim
# Usage: ./run_one.sh <test_name>
# Example: ./run_one.sh add
# =============================================================================
set -e

TEST_NAME="$1"
if [ -z "$TEST_NAME" ]; then
    echo "Usage: ./run_one.sh <test_name>"
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TB_DIR="${SCRIPT_DIR}/../../testbench"

CODE_HEX="${SCRIPT_DIR}/${TEST_NAME}_code.txt"
DATA_HEX="${SCRIPT_DIR}/${TEST_NAME}_data.txt"

if [ ! -f "$CODE_HEX" ]; then
    echo "ERROR: ${CODE_HEX} not found — run build_all.sh first"
    exit 1
fi
if [ ! -f "$DATA_HEX" ]; then
    echo "ERROR: ${DATA_HEX} not found"
    exit 1
fi

echo "=== Running riscv-test: ${TEST_NAME} ==="

pushd "${TB_DIR}" > /dev/null
rm -f dump.vcd xsim.jou xsim.log xelab.log xvlog.log

# Compile
xvlog -sv ../source/*.v tb_cfrv32_core.sv 2>&1 | tail -1

# Elaborate
xelab tb_cfrv32_core \
    -generic_top "CODE_HEX=${CODE_HEX}" \
    -generic_top "DATA_HEX=${DATA_HEX}" \
    --timescale 1ns/1ps 2>&1 | tail -1

# Simulate
xsim tb_cfrv32_core --runall 2>&1 | grep -E "TOHOST:|PASSED|FAILED|Final PC|Instructions|cycles"

popd > /dev/null
