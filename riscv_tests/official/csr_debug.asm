# Minimal CSR test: reproduce tests 11-12 from standard csr test
# Tests csrrs write to mscratch followed by csrrs read

# === CODE segment (IRAM at 0x00000000) ===
# Test sequence:
# 1. Write 0x0BAD0000 to mscratch (setup value from test 10)
# 2. mscratch |= 0xBEEF  (test 11: csrrs mscratch, a0 where a0=0xBEEF)
# 3. Read mscratch       (test 12: csrrs a0, mscratch, zero)
# 4. Check a0 == 0x0BADBEEF

# --- Setup: initialize mscratch ---
    lui t0, 0x0BAD0       # t0 = 0x0BAD0000
    csrrw zero, mscratch, t0  # mscratch = 0x0BAD0000

# --- Test 11 equivalent: csrrs a0, mscratch, a0 where a0=0xBEEF ---
    lui a0, 0xC           # a0 = 0x0000C000
    addi a0, a0, -273     # a0 = 0x0000BEEF
    csrrs a0, mscratch, a0 # a0 = old mscratch (0x0BAD0000), mscratch |= 0xBEEF → 0x0BADBEEF
    # Check: a0 should be 0x0BAD0000
    lui t1, 0x0BAD0
    bne a0, t1, fail

# --- Test 12 equivalent: csrrs a0, mscratch, zero ---
    csrrs a0, mscratch, zero  # a0 = mscratch (should be 0x0BADBEEF), no write (rs1=x0)
    lui t1, 0xBADC
    addi t1, t1, -273     # t1 = 0x0BADBEEF
    bne a0, t1, fail

# --- Success ---
    lui t0, 0x8           # t0 = 0x8000
    sw zero, -4(t0)       # *(0x7FFC) = 0 → TOHOST PASS
    jal zero, spin

fail:
    addi a0, zero, 1
    lui t0, 0x8           # t0 = 0x8000
    sw a0, -4(t0)         # *(0x7FFC) = 1 → TOHOST FAIL (debug: code=1 means csr12 check failed)
spin:
    jal zero, spin
