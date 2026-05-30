# Minimal ECALL→mepc→MRET test
# Verifies exception entry saves correct PC and MRET returns correctly

.globl _start

_start:
    # Set up trap handler at trap_handler
    la t1, trap_handler
    csrw mtvec, t1

    # ECALL triggers exception → mepc = ECALL_PC, PC = mtvec (trap_handler)
    ecall

    # Execution resumes here after MRET from trap_handler
    # Write 0 to tohost to signal PASS
    li t0, 0
    lui t1, 0x00008       # t1 = 0x8000
    sw t0, -4(t1)          # tohost ← 0 (PASS) at 0x7FFC
1:  j 1b

# Trap handler: increment mepc past ECALL, then return
trap_handler:
    csrr t0, mepc          # t0 = mepc (ECALL address)
    addi t0, t0, 4          # skip past ECALL
    csrw mepc, t0           # update mepc
    mret                    # return to mepc (instruction after ECALL)
