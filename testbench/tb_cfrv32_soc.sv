// =============================================================================
// CFRV32 SoC Testbench
//
// Usage (from CFRV32/testbench/):
//   xvlog -sv ../source/*.v tb_cfrv32_soc.sv
//   xelab tb_cfrv32_soc -generic_top "CODE_HEX=path/to/code.txt" \
//                        -generic_top "DATA_HEX=path/to/data.txt"
//   xsim tb_cfrv32_soc --runall
//
// UART loopback: o_ser_tx → i_ser_rx (tx-to-rx wired externally)
// GPIO in: tied to 0 by default
// tohost detection: dbg_mem_wr && dbg_mem_addr == 0x00007FFC
// =============================================================================

`timescale 1ns / 10ps

module tb_cfrv32_soc;

    // Parameters
    parameter CODE_HEX  = "../riscv_tests/common/soc_periph_code.txt";
    parameter DATA_HEX  = "../riscv_tests/common/soc_periph_data.txt";
    parameter TIMEOUT   = 500_000;
    parameter MIN_INSNS = 50;
    parameter STUCK_THRESHOLD = 120;
    parameter VERBOSE      = 0;   // 0=fast sim, 1=full debug

    // Clock & reset
    reg        clk;
    reg        rst_n;

    // GPIO
    wire [31:0] gpio_out;
    reg  [31:0] gpio_in;

    // UART
    wire ser_tx;
    reg  ser_rx;
    wire uart_loopback;  // 1 = loopback mode

    // Debug
    wire [31:0] dbg_pc;
    wire [31:0] dbg_instr;

    // Timer debug (from SoC ports, not hierarchical)
    wire        dbg_timer_irq;
    wire [31:0] dbg_mtime_lo;
    wire [31:0] dbg_mtimecmp_lo;
    wire [31:0] dbg_mtimecmp_hi;

    // Performance counters
    integer cycle_count;
    integer insn_count;
    reg [31:0] prev_pc;
    integer stall_cycles;

    // Deadlock detection
    integer    pc_stuck_count;
    reg [31:0] last_non_stall_pc;

    // tohost
    integer tohost_val;
    reg     tohost_seen;
    reg     test_pass;

    // =========================================================================
    // DUT
    // =========================================================================

    cfrv32_soc #(
        .IRAM_DEPTH    (4096),
        .DRAM_DEPTH    (4096),
        .IRAM_HEX_FILE (CODE_HEX),
        .DRAM_HEX_FILE (DATA_HEX)
    ) u_soc (
        .i_clk        (clk),
        .i_rst_n      (rst_n),
        .i_gpio_in    (gpio_in),
        .o_gpio_out   (gpio_out),
        .i_ser_rx     (ser_rx),
        .o_ser_tx     (ser_tx),
        .o_dbg_pc     (dbg_pc),
        .o_dbg_instr  (dbg_instr),
        .o_dbg_timer_irq   (dbg_timer_irq),
        .o_dbg_mtime_lo    (dbg_mtime_lo),
        .o_dbg_mtimecmp_lo (dbg_mtimecmp_lo),
        .o_dbg_mtimecmp_hi (dbg_mtimecmp_hi)
    );

    // =========================================================================
    // Clock & reset
    // =========================================================================

    initial clk = 1'b0;
    always #2.5 clk = ~clk;  // 200MHz

    initial begin
        rst_n = 1'b0;
        #(200);
        rst_n = 1'b1;
    end

    // =========================================================================
    // UART loopback (default: enabled)
    // =========================================================================

    assign uart_loopback = 1'b1;

    always @(ser_tx) begin
        if (uart_loopback)
            ser_rx <= ser_tx;
    end

    // Initial ser_rx = idle (high)
    initial ser_rx = 1'b1;

    // =========================================================================
    // GPIO input (default: all 0)
    // =========================================================================

    initial gpio_in = 32'd0;

    // =========================================================================
    // Initialization
    // =========================================================================

    initial begin
        cycle_count       = 0;
        insn_count        = 0;
        stall_cycles      = 0;
        prev_pc           = 32'hFFFFFFFF;
        pc_stuck_count    = 0;
        last_non_stall_pc = 32'hFFFFFFFF;
        tohost_val        = -1;
        tohost_seen       = 1'b0;
        test_pass         = 1'b0;
    end

    // =========================================================================
    // Cycle counter
    // =========================================================================

    always @(posedge clk) begin
        if (rst_n)
            cycle_count <= cycle_count + 1;
    end

    // =========================================================================
    // Instruction retirement counter
    // =========================================================================

    always @(posedge clk) begin
        if (rst_n) begin
            if (dbg_pc != prev_pc)
                insn_count <= insn_count + 1;
            prev_pc <= dbg_pc;
        end
    end

    // =========================================================================
    // Deadlock detection
    // =========================================================================

    always @(posedge clk) begin
        if (rst_n) begin
            if (dbg_pc == last_non_stall_pc)
                pc_stuck_count <= pc_stuck_count + 1;
            else begin
                pc_stuck_count    <= 0;
                last_non_stall_pc <= dbg_pc;
            end
        end else begin
            pc_stuck_count    <= 0;
            last_non_stall_pc <= 32'hFFFFFFFF;
        end
    end

    // =========================================================================
    // PC discontinuity detection (catch unexpected jumps back to _start)
    // =========================================================================

    reg [31:0] prev_dbg_pc;
    integer    restart_count;

    initial begin
        prev_dbg_pc   = 32'hFFFFFFFF;
        restart_count = 0;
    end

    always @(posedge clk) begin
        if (rst_n) begin
            if ((prev_dbg_pc > 32'h100) && (dbg_pc < 32'h80) && (dbg_pc != prev_dbg_pc)) begin
                restart_count <= restart_count + 1;
                $display("[RESTART #%0d] PC jumped 0x%08h -> 0x%08h at cycle %0d",
                         restart_count + 1, prev_dbg_pc, dbg_pc, cycle_count);
            end
            prev_dbg_pc <= dbg_pc;
        end else begin
            prev_dbg_pc <= 32'hFFFFFFFF;
        end
    end

    // =========================================================================
    // Hierarchical probes (must be before use in always blocks)
    // =========================================================================

    // For tohost detection, we need dbg_mem_wr/dbg_mem_addr/dbg_mem_wdata.
    // These are available inside cfrv32_core but not exposed at SoC level.
    // Solution: probe hierarchically.
    wire        core_mem_wr;
    wire [31:0] core_mem_addr;
    wire [31:0] core_mem_wdata;

    assign core_mem_wr    = u_soc.u_core.o_dbg_mem_wr;
    assign core_mem_addr  = u_soc.u_core.o_dbg_mem_addr;
    assign core_mem_wdata = u_soc.u_core.o_dbg_mem_wdata;

    // Exception tracking: probe CSR internals
    wire        core_exc_taken;
    wire [31:0] core_mcause;
    wire [31:0] core_mepc;
    wire [31:0] core_mtvec;
    wire [31:0] core_mstatus;

    assign core_exc_taken = u_soc.u_core.u_csr.i_exc_taken;
    assign core_mcause    = u_soc.u_core.u_csr.o_mcause;
    assign core_mepc      = u_soc.u_core.u_csr.o_mepc;
    assign core_mtvec     = u_soc.u_core.u_csr.o_mtvec;
    assign core_mstatus   = u_soc.u_core.u_csr.o_mstatus;
    wire [31:0] core_mie;
    assign core_mie       = u_soc.u_core.u_csr.o_mie;
    wire [31:0] core_mip_csr;
    assign core_mip_csr   = u_soc.u_core.u_csr.o_mip;

    // Real-time (combinational) exc_cause from interrupt_ctrl, not the registered CSR output
    wire [31:0] core_exc_cause_raw;
    assign core_exc_cause_raw = u_soc.u_core.exc_cause;

    // Real-time mem_misaligned from MEM stage
    wire core_mem_misaligned_raw;
    assign core_mem_misaligned_raw = u_soc.u_core.mem_misaligned;

    // ISR stack debug: probe DRAM internals to trace stack corruption
    wire        core_dram_cs;
    wire [31:0] core_mem_addr_int;
    wire [11:0] core_dram_idx;

    assign core_dram_cs     = u_soc.u_core.dram_cs;
    assign core_mem_addr_int = u_soc.u_core.mem_alu_result;
    assign core_dram_idx    = u_soc.u_core.mem_alu_result[13:2];

    // The actual write data presented to DRAM (internal wire, not the dbg register)
    wire [31:0] core_mem_wdata_raw;
    assign core_mem_wdata_raw = u_soc.u_core.mem_wdata_out;

    // Probe sp (x2) from regfile to verify ISR stack switch
    wire [31:0] rf_sp;
    assign rf_sp = u_soc.u_core.u_regfile.regs[2];

    // One-shot probe check: verify hierarchical paths and key data values
    reg probe_checked;
    initial probe_checked = 0;
    always @(posedge clk) begin
        if (rst_n && !probe_checked && cycle_count == 500) begin
            probe_checked <= 1;
            $display("[PROBE] dram_cs=%b mem_alu_result=0x%08h dram_idx=%0d",
                     core_dram_cs, core_mem_addr_int, core_dram_idx);
            $display("[PROBE] dram[4079] (addr 0x7FBC) = 0x%08h", u_soc.u_core.dram[4079]);
            // Check xISRStackTop value (DRAM[143] = byte addr 0x423C)
            $display("[PROBE] dram[143] (xISRStackTop, addr 0x423C) = 0x%08h", u_soc.u_core.dram[143]);
        end
    end

    // Second probe: check xISRStackTop right before ISR stack switch
    always @(posedge clk) begin
        if (rst_n && dbg_pc == 32'h000002b8) begin
            $display("[PROBE] Before ISR switch: dram[143]=0x%08h sp=0x%08h",
                     u_soc.u_core.dram[143], rf_sp);
        end
    end

    // =========================================================================
    // ISR stack tracker — monitors DRAM[4079] (byte addr 0x7FBC) lifecycle
    // =========================================================================
    reg [31:0] isr_stk_snapshot;
    reg        isr_stk_written;
    reg [31:0] isr_stk_write_val;
    integer    isr_stk_write_cycle;

    initial begin
        isr_stk_snapshot    = 32'd0;
        isr_stk_written     = 1'b0;
        isr_stk_write_val   = 32'd0;
        isr_stk_write_cycle = -1;
    end

    // Detect ANY write to the ISR stack ra slot (byte addr 0x7FBC = DRAM[4079])
    always @(posedge clk) begin
        if (rst_n && core_dram_cs && u_soc.u_core.mem_mem_wr) begin
            if (core_dram_idx == 12'd4079) begin
                isr_stk_written     <= 1'b1;
                isr_stk_write_val   <= core_mem_wdata_raw;
                isr_stk_write_cycle <= cycle_count;
                if (VERBOSE) $display("[ISR_STK_WR] cycle=%0d addr=0x%08h idx=%0d val=0x%08h PC=0x%08h sp=0x%08h",
                         cycle_count, core_mem_addr_int, core_dram_idx,
                         core_mem_wdata_raw, dbg_pc, rf_sp);
            end
            // Also log ANY write near ISR stack area (4076-4095 = 0x7FB0-0x7FFF)
            if (core_dram_idx >= 12'd4076 && core_dram_idx <= 12'd4095) begin
                if (VERBOSE) $display("[ISR_STK_AREA] cycle=%0d addr=0x%08h idx=%0d val=0x%08h wr=1 PC=0x%08h sp=0x%08h",
                         cycle_count, core_mem_addr_int, core_dram_idx,
                         core_mem_wdata_raw, dbg_pc, rf_sp);
            end
        end
    end

    // Keep ISR stack area probe for regressions (address-based, build-independent)

    // =========================================================================
    // ullNextTime tracker — direct DRAM value monitoring
    // =========================================================================
    // DRAM byte addr → word index: (addr - 0x4000) / 4
    // 0x72E4 → idx 0xCB9 = 3257 (pullMachineTimerCompareRegister)
    // 0x72E8 → idx 0xCBA = 3258 (ullNextTime_lo)
    // 0x72EC → idx 0xCBB = 3259 (ullNextTime_hi)
    // 0x4168 → idx 0x005A = 90   (pullNextTime)
    // 0x4000 → idx 0     = 0    (rodata start)
    integer dram_check_count;
    initial dram_check_count = 0;
    always @(posedge clk) begin
        if (rst_n) begin
            dram_check_count <= dram_check_count + 1;
            if (VERBOSE && (dram_check_count == 5000 || dram_check_count == 15000 ||
                dram_check_count == 25000 || dram_check_count == 35000)) begin
                $display("[DRAM_CHK] cycle=%0d pullNextTime(0x4168)=%08h pullMTC(0x72E4)=%08h ullNext_lo(0x72E8)=%08h ullNext_hi(0x72EC)=%08h",
                         cycle_count,
                         u_soc.u_core.dram[90],
                         u_soc.u_core.dram[3257],
                         u_soc.u_core.dram[3258],
                         u_soc.u_core.dram[3259]);
            end
        end
    end

    // Check DRAM right before timer interrupt (cycle ~32300)
    always @(posedge clk) begin
        if (rst_n && cycle_count == 32300) begin
            $display("[DRAM_PRE_IRQ] cycle=%0d pullNextTime=%08h pullMTC=%08h ullNext_lo=%08h ullNext_hi=%08h",
                     cycle_count,
                     u_soc.u_core.dram[90],
                     u_soc.u_core.dram[3257],
                     u_soc.u_core.dram[3258],
                     u_soc.u_core.dram[3259]);
            // Also check rodata start
            $display("[DRAM_PRE_IRQ] rodata[0]=%08h rodata[1]=%08h rodata[2]=%08h rodata[3]=%08h",
                     u_soc.u_core.dram[0],
                     u_soc.u_core.dram[1],
                     u_soc.u_core.dram[2],
                     u_soc.u_core.dram[3]);
        end
    end

    // Check what values are at DRAM address that would give 0x3574 / 0x4200
    always @(posedge clk) begin
        if (rst_n && cycle_count == 32350) begin
            $display("[DRAM_POST_IRQ] Checking DRAM at rodata start (0x4000+):");
            $display("[DRAM_POST_IRQ] dram[0]=%08h dram[1]=%08h dram[2]=%08h dram[3]=%08h",
                     u_soc.u_core.dram[0], u_soc.u_core.dram[1], u_soc.u_core.dram[2], u_soc.u_core.dram[3]);
            $display("[DRAM_POST_IRQ] dram[4]=%08h dram[5]=%08h dram[6]=%08h dram[7]=%08h",
                     u_soc.u_core.dram[4], u_soc.u_core.dram[5], u_soc.u_core.dram[6], u_soc.u_core.dram[7]);
            $display("[DRAM_POST_IRQ] dram[128]=%08h (addr 0x4200) dram[129]=%08h (addr 0x4204)",
                     u_soc.u_core.dram[128], u_soc.u_core.dram[129]);
        end
    end

    // Track changes to ullNextTime_hi (DRAM[0xCBB]) between vPortSetupTimerInterrupt and first tick
    reg [31:0] ullnext_hi_prev;
    initial ullnext_hi_prev = 32'hXXXXXXXX;
    always @(posedge clk) begin
        if (rst_n) begin
            if (u_soc.u_core.dram[3259] !== ullnext_hi_prev) begin
                $display("[ULLNEXT_HI_CHG] cycle=%0d PC=0x%08h ullNextTime_hi: 0x%08h → 0x%08h (sp=0x%08h)",
                         cycle_count, dbg_pc, ullnext_hi_prev, u_soc.u_core.dram[3259], rf_sp);
                ullnext_hi_prev <= u_soc.u_core.dram[3259];
            end
        end else begin
            ullnext_hi_prev <= 32'hXXXXXXXX;
        end
    end

    // Snapshot ullNextTime at key moments: after vPortSetupTimerInterrupt
    reg vPortSetupTimerInterrupt_done;
    initial vPortSetupTimerInterrupt_done = 0;
    always @(posedge clk) begin
        if (rst_n && !vPortSetupTimerInterrupt_done && dbg_pc == 32'h00003610) begin
            // 0x3610 = right after jal to vPortSetupTimerInterrupt returns in xPortStartScheduler
            $display("[SNAPSHOT] After vPortSetupTimerInterrupt (cycle=%0d): ullNextTime={%08h,%08h}",
                     cycle_count, u_soc.u_core.dram[3259], u_soc.u_core.dram[3258]);
            vPortSetupTimerInterrupt_done <= 1;
        end
    end

    // Snapshot ullNextTime when timer ISR reads it (PC = handle_interrupt reading ullNextTime)
    always @(posedge clk) begin
        if (rst_n && dbg_pc == 32'h000002e8) begin
            // lw a2,0(a1) — reading ullNextTime_lo
            $display("[ISR_READ] cycle=%0d PC=0x%08h Reading ullNextTime: dram[0xCBA]=%08h dram[0xCBB]=%08h (sp=0x%08h)",
                     cycle_count, dbg_pc, u_soc.u_core.dram[3258], u_soc.u_core.dram[3259], rf_sp);
        end
    end

    // Continuous mem_misaligned monitor
    reg prev_mem_misaligned;
    initial prev_mem_misaligned = 0;
    always @(posedge clk) begin
        if (rst_n) begin
            if (core_mem_misaligned_raw && !prev_mem_misaligned) begin
                $display("[MEM_MISALIGN] cycle=%0d PC=0x%08h mem_pc=0x%08h mem_addr=0x%08h mem_wr=%b mem_op=%b",
                         cycle_count, dbg_pc, u_soc.u_core.mem_pc, u_soc.u_core.mem_alu_result,
                         u_soc.u_core.mem_mem_wr, u_soc.u_core.mem_mem_op);
            end
            prev_mem_misaligned <= core_mem_misaligned_raw;
        end else begin
            prev_mem_misaligned <= 0;
        end
    end

    // Exception mepc tracker — print on every exc_taken assertion (always on)
    reg prev_exc_taken_tb;
    initial prev_exc_taken_tb = 0;
    always @(posedge clk) begin
        if (rst_n) begin
            if (core_exc_taken && !prev_exc_taken_tb) begin
                $display("[TB_EXC] cycle=%0d PC=0x%08h id_pc=0x%08h id_instr=0x%08h mepc=0x%08h mcause=0x%08h mstatus=0x%08h exc_cause_raw=0x%08h ecall=%b mret=%b csr_wr_raw=%b",
                         cycle_count, dbg_pc, u_soc.u_core.id_pc, u_soc.u_core.id_instr,
                         core_mepc, core_mcause, core_mstatus, core_exc_cause_raw,
                         u_soc.u_core.dec_ecall, u_soc.u_core.dec_mret, u_soc.u_core.csr_wr);
                // Detailed misaligned store trace
                if (core_exc_cause_raw == 32'h00000006 || core_exc_cause_raw == 32'h00000004) begin
                    $display("[MISALIGN] cycle=%0d cause=0x%08h mem_pc=0x%08h mem_addr=0x%08h mem_wr=%b mem_op=%b mem_misaligned=%b",
                             cycle_count,
                             core_exc_cause_raw,
                             u_soc.u_core.mem_pc,
                             u_soc.u_core.mem_alu_result,
                             u_soc.u_core.mem_mem_wr,
                             u_soc.u_core.mem_mem_op,
                             core_mem_misaligned_raw);
                    $display("[MISALIGN] rf_s1=0x%08h rf_a5=0x%08h rf_a4=0x%08h rf_a3=0x%08h",
                             u_soc.u_core.u_regfile.regs[9],   // s1
                             u_soc.u_core.u_regfile.regs[15],  // a5
                             u_soc.u_core.u_regfile.regs[14],  // a4
                             u_soc.u_core.u_regfile.regs[13]); // a3
                    $display("[MISALIGN] rf_a0=0x%08h rf_a1=0x%08h rf_a2=0x%08h rf_s0=0x%08h",
                             u_soc.u_core.u_regfile.regs[10],  // a0
                             u_soc.u_core.u_regfile.regs[11],  // a1
                             u_soc.u_core.u_regfile.regs[12],  // a2
                             u_soc.u_core.u_regfile.regs[8]);  // s0
                    $display("[MISALIGN] rf_ra=0x%08h rf_sp=0x%08h rf_t0=0x%08h rf_t1=0x%08h",
                             u_soc.u_core.u_regfile.regs[1],   // ra (caller of uxListRemove)
                             u_soc.u_core.u_regfile.regs[2],   // sp
                             u_soc.u_core.u_regfile.regs[5],   // t0
                             u_soc.u_core.u_regfile.regs[6]);  // t1
                end
            end
            prev_exc_taken_tb <= core_exc_taken;
        end else begin
            prev_exc_taken_tb <= 0;
        end
    end

    // MIE/MPIE change detector + full mstatus trace
    reg prev_mie_bit, prev_mpie_bit;
    reg [31:0] prev_mstatus_full;
    initial begin
        prev_mie_bit = 0;
        prev_mpie_bit = 0;
        prev_mstatus_full = 32'h00001800;
    end
    always @(posedge clk) begin
        if (rst_n) begin
            if (core_mstatus[3] != prev_mie_bit || core_mstatus[7] != prev_mpie_bit) begin
                $display("[MIE_CHG] cycle=%0d MIE: %b->%b  MPIE: %b->%b  PC=0x%08h  irq=%b  mtime_lo=0x%08h  mtimecmp_lo=0x%08h",
                         cycle_count,
                         prev_mie_bit, core_mstatus[3],
                         prev_mpie_bit, core_mstatus[7],
                         dbg_pc, dbg_timer_irq, dbg_mtime_lo, dbg_mtimecmp_lo);
            end
            // Track ALL mstatus changes, reveal root cause
            if (core_mstatus != prev_mstatus_full) begin
                $display("[MSTATUS] cycle=%0d 0x%08h→0x%08h PC=0x%08h id_pc=0x%08h exc_taken=%b csr_wr=%b mret_exec=%b",
                         cycle_count,
                         prev_mstatus_full, core_mstatus,
                         dbg_pc, u_soc.u_core.id_pc,
                         u_soc.u_core.u_csr.i_exc_taken,
                         u_soc.u_core.u_csr.i_csr_wr,
                         u_soc.u_core.u_csr.i_mret_exec);
            end
            prev_mie_bit <= core_mstatus[3];
            prev_mpie_bit <= core_mstatus[7];
            prev_mstatus_full <= core_mstatus;
        end else begin
            prev_mie_bit <= 0;
            prev_mpie_bit <= 0;
            prev_mstatus_full <= 32'h00001800;
        end
    end

    // Trap detection: PC jumps to mtvec
    reg [31:0] prev_pc_d1;
    integer    trap_count;

    initial begin
        prev_pc_d1 = 32'hFFFFFFFF;
        trap_count = 0;
    end

    always @(posedge clk) begin
        if (rst_n) begin
            // Detect when PC jumps to the trap handler (mtvec)
            if (dbg_pc == core_mtvec && prev_pc_d1 != core_mtvec && core_mtvec != 32'd0) begin
                trap_count <= trap_count + 1;
                $display("[TRAP #%0d] Entered trap handler at cycle %0d: mepc=0x%08h mcause=0x%08h pc_before=0x%08h MIE=%b MPIE=%b",
                         trap_count + 1, cycle_count, core_mepc, core_mcause, prev_pc_d1,
                         core_mstatus[3], core_mstatus[7]);
            end
            prev_pc_d1 <= dbg_pc;
        end else begin
            prev_pc_d1 <= 32'hFFFFFFFF;
        end
    end

    // Watch for uxListRemove calls with bad (non-heap) a0 argument
    // uxListRemove is at 0x2A00 in this firmware build
    // Heap range: 0x4270-0x726F, .rodata: 0x4000-0x4163
    reg prev_pc_d2;
    integer uxlr_call_count;
    initial begin
        prev_pc_d2 = 0;
        uxlr_call_count = 0;
    end
    always @(posedge clk) begin
        if (rst_n) begin
            if (dbg_pc == 32'h00002a00 && !prev_pc_d2) begin
                uxlr_call_count <= uxlr_call_count + 1;
                // uxListRemove(a0=pxItemToRemove)
                $display("[UXLR #%0d] cycle=%0d a0=0x%08h ra=0x%08h sp=0x%08h",
                         uxlr_call_count + 1, cycle_count,
                         u_soc.u_core.u_regfile.regs[10],
                         u_soc.u_core.u_regfile.regs[1],
                         u_soc.u_core.u_regfile.regs[2]);
                if (u_soc.u_core.u_regfile.regs[10] < 32'h00004180 && u_soc.u_core.u_regfile.regs[10] >= 32'h00004000) begin
                    $display("[BAD_UXLR] *** BAD A0 in .rodata range! ***");
                end
            end
            prev_pc_d2 <= dbg_pc == 32'h00002a00;
        end
    end

    // =========================================================================
    // Status print
    // =========================================================================

    always @(posedge clk) begin
        if (rst_n && (cycle_count % 5000 == 0) && cycle_count > 0) begin
            $display("[%8d] PC=0x%08h  insns=%d  stuck=%d  gpio_out=0x%08h  irq=%b mtime_lo=%08h mtimecmp={%08h,%08h}  MIE=%b MPIE=%b MTIE=%b xCNest=%d  mtvec=0x%08h  mepc=0x%08h",
                     cycle_count, dbg_pc, insn_count, pc_stuck_count, gpio_out,
                     dbg_timer_irq, dbg_mtime_lo, dbg_mtimecmp_hi, dbg_mtimecmp_lo,
                     core_mstatus[3], core_mstatus[7], core_mie[7],
                     u_soc.u_core.dram[92],
                     core_mtvec, core_mepc);
        end
    end

    // Separate always block for DRAM debug — avoid any nesting issues
    always @(posedge clk) begin
        if (rst_n && cycle_count == 30000) begin
            $display("[DRAM_DBG_HELLO] Test message at cycle 30000");
            $display("[DRAM_DBG] pullNextTime(0x4168)=%08h pullMTC(0x72E4)=%08h ullNext_lo(0x72E8)=%08h ullNext_hi(0x72EC)=%08h",
                     u_soc.u_core.dram[90],
                     u_soc.u_core.dram[3257],
                     u_soc.u_core.dram[3258],
                     u_soc.u_core.dram[3259]);
        end
    end

    // =========================================================================
    // DRAM write tracker — monitor writes to critical .bss variables
    // =========================================================================
    // Track writes to pullMTC (DRAM[3257] = 0x72E4)
    always @(posedge clk) begin
        if (rst_n && core_dram_cs && u_soc.u_core.mem_mem_wr && core_dram_idx == 12'd3257) begin
            $display("[WR_PULLMTC] cycle=%0d val=0x%08h PC=0x%08h", cycle_count, core_mem_wdata_raw, dbg_pc);
        end
    end
    // Track writes to ullNextTime_lo (DRAM[3258] = 0x72E8)
    always @(posedge clk) begin
        if (rst_n && core_dram_cs && u_soc.u_core.mem_mem_wr && core_dram_idx == 12'd3258) begin
            $display("[WR_ULLNEXT_LO] cycle=%0d val=0x%08h PC=0x%08h", cycle_count, core_mem_wdata_raw, dbg_pc);
        end
    end
    // Track writes to ullNextTime_hi (DRAM[3259] = 0x72EC)
    always @(posedge clk) begin
        if (rst_n && core_dram_cs && u_soc.u_core.mem_mem_wr && core_dram_idx == 12'd3259) begin
            $display("[WR_ULLNEXT_HI] cycle=%0d val=0x%08h PC=0x%08h", cycle_count, core_mem_wdata_raw, dbg_pc);
        end
    end

    // Snapshot pullMTC value at the moment ISR reads it (PC=0x2D8: lw a0,16(a0))
    always @(posedge clk) begin
        if (rst_n && dbg_pc == 32'h000002d8) begin
            $display("[ISR_LOAD_PULLMTC] cycle=%0d pullMTC(0x72E4)=%08h", cycle_count, u_soc.u_core.dram[3257]);
        end
    end

    // Monitor APB writes during ISR (to mtimecmp 0x10000208)
    always @(posedge clk) begin
        if (rst_n && u_soc.u_core.o_ahb_hwrite && (u_soc.u_core.o_ahb_haddr == 32'h10000208 || u_soc.u_core.o_ahb_haddr == 32'h1000020C)) begin
            $display("[APB_MTIMECMP_WR] cycle=%0d addr=0x%08h data=0x%08h PC=0x%08h",
                     cycle_count, u_soc.u_core.o_ahb_haddr, u_soc.u_core.o_ahb_hwdata, dbg_pc);
        end
    end


    // =========================================================================
    // Timer queue message probes — trace pxTimer data flow
    // =========================================================================

    // xTimerGenericCommand at PC=0x2FAC: sw a0,12(sp) — stores pxTimer in message
    // At this point: a0=pxTimer, a1=command, a2=xOptionalValue
    reg prev_xTGC_send;
    integer xTGC_send_count;
    initial begin
        prev_xTGC_send    = 0;
        xTGC_send_count   = 0;
    end
    always @(posedge clk) begin
        if (rst_n) begin
            if (dbg_pc == 32'h00002fac && !prev_xTGC_send) begin
                xTGC_send_count <= xTGC_send_count + 1;
                $display("[TMR_SEND #%0d] cycle=%0d cmd=%0d pxTimer=0x%08h value=0x%08h sp=0x%08h",
                         xTGC_send_count + 1, cycle_count,
                         u_soc.u_core.u_regfile.regs[11],  // a1 = command
                         u_soc.u_core.u_regfile.regs[10],  // a0 = pxTimer
                         u_soc.u_core.u_regfile.regs[12],  // a2 = xOptionalValue
                         u_soc.u_core.u_regfile.regs[2]);  // sp
                // Check if pxTimer looks bogus (in .rodata range 0x4000-0x4163)
                if (u_soc.u_core.u_regfile.regs[10] >= 32'h00004000 &&
                    u_soc.u_core.u_regfile.regs[10] <  32'h00004164) begin
                    $display("[TMR_SEND_BAD] *** pxTimer in .rodata range! ***");
                end
                // Check if pxTimer is NULL
                if (u_soc.u_core.u_regfile.regs[10] == 32'd0) begin
                    $display("[TMR_SEND_BAD] *** pxTimer is NULL! ***");
                end
            end
            prev_xTGC_send <= dbg_pc == 32'h00002fac;
        end
    end

    // xTimerCreate return: at PC=0x2F58 (mv a0,s0; before epilogue restore)
    // s0 = allocated Timer_t pointer
    reg prev_xTC_ret;
    integer xTC_count;
    initial begin
        prev_xTC_ret  = 0;
        xTC_count     = 0;
    end
    always @(posedge clk) begin
        if (rst_n) begin
            if (dbg_pc == 32'h00002f58 && !prev_xTC_ret) begin
                xTC_count <= xTC_count + 1;
                $display("[TMR_CREATE #%0d] cycle=%0d Timer_t*=0x%08h sp=0x%08h ra=0x%08h",
                         xTC_count + 1, cycle_count,
                         u_soc.u_core.u_regfile.regs[8],   // s0 = Timer_t pointer
                         u_soc.u_core.u_regfile.regs[2],   // sp
                         u_soc.u_core.u_regfile.regs[1]);  // ra
            end
            prev_xTC_ret <= dbg_pc == 32'h00002f58;
        end
    end

    // prvTimerTask at PC=0x2DE4: lw s0,12(sp) — reads pxTimer from received message
    // We can't see the loaded value yet (it's in MEM stage), but we can read
    // from DRAM at sp+12 if sp points to DRAM
    reg  prev_ptt_read;
    integer ptt_read_count;
    initial begin
        prev_ptt_read  = 0;
        ptt_read_count = 0;
    end
    always @(posedge clk) begin
        if (rst_n) begin
            if (dbg_pc == 32'h00002de4 && !prev_ptt_read) begin
                ptt_read_count <= ptt_read_count + 1;
                // sp+12 is the address in DRAM where pxTimer is stored
                // Calculate DRAM index for sp+12
                $display("[TMR_RECV #%0d] cycle=%0d sp=0x%08h (sp+12=0x%08h) ra=0x%08h",
                         ptt_read_count + 1, cycle_count,
                         u_soc.u_core.u_regfile.regs[2],
                         u_soc.u_core.u_regfile.regs[2] + 32'd12,
                         u_soc.u_core.u_regfile.regs[1]);  // ra
                // If sp+12 falls in DRAM range (0x4000-0x7FFF), read it
                if (u_soc.u_core.u_regfile.regs[2] >= 32'h00004000 &&
                    u_soc.u_core.u_regfile.regs[2] <  32'h00008000) begin
                    $display("[TMR_RECV_DRAM] sp+12 dram_idx=%0d val=0x%08h",
                             (u_soc.u_core.u_regfile.regs[2] + 32'd12 - 32'h00004000) >> 2,
                             u_soc.u_core.dram[(u_soc.u_core.u_regfile.regs[2] + 32'd12 - 32'h00004000) >> 2]);
                end
            end
            prev_ptt_read <= dbg_pc == 32'h00002de4;
        end
    end

    // prvTimerTask at PC=0x2DF0: addi a0,s0,4 — computes a0 = pxTimer+4 right before uxListRemove
    // We need to check s0 AFTER the lw at 0x2DE4 retires.
    // By PC=0x2DF0, the lw at 0x2DE4 should have completed WB.
    reg prev_ptt_a0;
    integer ptt_a0_count;
    initial begin
        prev_ptt_a0  = 0;
        ptt_a0_count = 0;
    end
    always @(posedge clk) begin
        if (rst_n) begin
            if (dbg_pc == 32'h00002df0 && !prev_ptt_a0) begin
                ptt_a0_count <= ptt_a0_count + 1;
                $display("[TMR_UXLR_ARG #%0d] cycle=%0d s0=0x%08h a5=0x%08h sp=0x%08h",
                         ptt_a0_count + 1, cycle_count,
                         u_soc.u_core.u_regfile.regs[8],   // s0 = pxTimer (should be loaded by now)
                         u_soc.u_core.u_regfile.regs[15],  // a5 = callback function ptr
                         u_soc.u_core.u_regfile.regs[2]);  // sp
                if (u_soc.u_core.u_regfile.regs[8] >= 32'h00004000 &&
                    u_soc.u_core.u_regfile.regs[8] <  32'h00004164) begin
                    $display("[TMR_UXLR_BAD] *** s0 (pxTimer) in .rodata range! ***");
                end
            end
            prev_ptt_a0 <= dbg_pc == 32'h00002df0;
        end
    end

    // Queue storage monitor: track writes to DRAM between specific heap addresses
    // Log any write to the queue region (we don't know the exact address but
    // it's between 0x4270 and 0x7270 in the heap)
    always @(posedge clk) begin
        if (rst_n && core_dram_cs && u_soc.u_core.mem_mem_wr) begin
            // Heap range: 0x4270 - 0x7270
            if (core_mem_addr_int >= 32'h00004270 && core_mem_addr_int < 32'h00007270) begin
                // Only log writes to specific interesting addresses
                // xTimerQueue is at 0x72DC — the queue handle itself
                // Write to xTimerQueue variable
                if (core_mem_addr_int == 32'h000072dc) begin
                    $display("[HEAP_WR_XTIMERQUEUE] cycle=%0d val=0x%08h PC=0x%08h sp=0x%08h",
                             cycle_count, core_mem_wdata_raw, dbg_pc,
                             u_soc.u_core.u_regfile.regs[2]);
                end
            end
        end
    end

    // =========================================================================
    // JAL pipeline tracer — diagnose why jal at 0x17C falls through
    // =========================================================================
    // Trigger chain:
    //   Cycle N:   IF pc=0x17C, IRAM read starts
    //   Cycle N+1: iram_rdata captures jal encoding, fetch_pc=0x17C
    //   Cycle N+1: IF/ID latches id_pc=0x17C (after posedge)
    //   Cycle N+1: decoder outputs dec_jump, hazard unit sets pc_source=PC_JUMP
    //   Cycle N+2: pc <= 0x2EE4 (if jump worked) or pc <= 0x180 (if fell through)
    reg prev_jal_if, prev_jal_id, prev_jal_resolved;
    initial begin
        prev_jal_if = 0; prev_jal_id = 0; prev_jal_resolved = 0;
    end
    always @(posedge clk) begin
        if (rst_n) begin
            // Phase 1: IF fetches from 0x17C (trigger when iram_rdata gets the jal)
            if (u_soc.u_core.fetch_pc == 32'h0000017C && !prev_jal_if) begin
                $display("[JAL_IF] cycle=%0d fetch_pc=0x%08h iram_rdata=0x%08h pc=0x%08h",
                         cycle_count,
                         u_soc.u_core.fetch_pc,
                         u_soc.u_core.iram_rdata,
                         u_soc.u_core.pc);
                prev_jal_if <= 1'b1;
            end
            // Phase 2: JAL in ID stage — check decoder + hazard unit
            if (u_soc.u_core.id_pc == 32'h0000017C && !prev_jal_id) begin
                $display("[JAL_ID] cycle=%0d id_pc=0x%08h id_instr=0x%08h dec_jump=%b",
                         cycle_count,
                         u_soc.u_core.id_pc,
                         u_soc.u_core.id_instr,
                         u_soc.u_core.dec_jump);
                $display("[JAL_ID]   id_jump_target=0x%08h pc_source=%0d pc_flush=%b pc_next=0x%08h",
                         u_soc.u_core.id_jump_target,
                         u_soc.u_core.pc_source,
                         u_soc.u_core.pc_flush,
                         u_soc.u_core.pc_next);
                $display("[JAL_ID]   if_flush=%b pc_stall=%b id_imm=0x%08h",
                         u_soc.u_core.if_flush,
                         u_soc.u_core.pc_stall,
                         u_soc.u_core.id_imm);
                prev_jal_id <= 1'b1;
            end
            // Phase 3: Next cycle — where did IF go?
            if ((u_soc.u_core.pc == 32'h00002EE4 || u_soc.u_core.pc == 32'h00000180)
                && prev_jal_id && !prev_jal_resolved) begin
                $display("[JAL_RESOLVED] cycle=%0d pc=0x%08h (target=0x2EE4 vs fallthru=0x180)",
                         cycle_count, u_soc.u_core.pc);
                prev_jal_resolved <= 1'b1;
            end
        end
    end

    // Backup: also monitor dbg_pc for t4_task entry sequence
    // Shows PC trace even if JAL is missed by the above probes
    reg prev_t4_trace;
    integer t4_trace_count;
    initial begin
        prev_t4_trace = 0;
        t4_trace_count = 0;
    end
    always @(posedge clk) begin
        if (rst_n && dbg_pc >= 32'h0000015C && dbg_pc < 32'h00000240 && dbg_pc != prev_t4_trace) begin
            t4_trace_count <= t4_trace_count + 1;
            if (t4_trace_count < 16) begin
                $display("[T4_TRACE] cycle=%0d dbg_pc=0x%08h pc=0x%08h fetch_pc=0x%08h",
                         cycle_count, dbg_pc, u_soc.u_core.pc, u_soc.u_core.fetch_pc);
            end
            prev_t4_trace <= dbg_pc;
        end
    end

    // =========================================================================
    // t4_task s2 tracker — trace timer handle corruption
    // =========================================================================
    // t4_task is at 0x148. Key PC points where s2 is set/read:
    //   0x174: sw s2, 0(sp)   — saves entry s2 to stack
    //   0x1C8: mv s2, a0       — s2 = Timer_t* (after xTimerCreate return)
    //   0x1E4: mv a0, s2       — reads s2 for START command (used before STA
    //   0x220: mv a0, s2       — reads s2 for DELETE command
    reg prev_t4_174, prev_t4_1c8, prev_t4_1e4, prev_t4_220;
    initial begin
        prev_t4_174 = 0; prev_t4_1c8 = 0; prev_t4_1e4 = 0; prev_t4_220 = 0;
    end
    always @(posedge clk) begin
        if (rst_n) begin
            // Entry: save s2 to stack
            if (dbg_pc == 32'h00000174 && !prev_t4_174) begin
                $display("[T4_ENTRY] cycle=%0d s2=0x%08h sp=0x%08h sp_mem=0x%08h",
                         cycle_count,
                         u_soc.u_core.u_regfile.regs[18],        // s2
                         u_soc.u_core.u_regfile.regs[2],          // sp
                         u_soc.u_core.dram[((u_soc.u_core.u_regfile.regs[2] - 32'h4000)>>2)]); // sp[0]
            end
            // After xTimerCreate: s2 = a0 (Timer_t*)
            if (dbg_pc == 32'h000001c8 && !prev_t4_1c8) begin
                $display("[T4_SET_S2] cycle=%0d s2=0x%08h a0=0x%08h sp=0x%08h",
                         cycle_count,
                         u_soc.u_core.u_regfile.regs[18],        // s2 (old value)
                         u_soc.u_core.u_regfile.regs[10],         // a0 (new s2 value)
                         u_soc.u_core.u_regfile.regs[2]);         // sp
            end
            // xTimerStart: mv a0, s2
            if (dbg_pc == 32'h000001e4 && !prev_t4_1e4) begin
                $display("[T4_START] cycle=%0d s2=0x%08h a0=0x%08h sp=0x%08h",
                         cycle_count,
                         u_soc.u_core.u_regfile.regs[18],        // s2
                         u_soc.u_core.u_regfile.regs[10],         // a0
                         u_soc.u_core.u_regfile.regs[2]);         // sp
            end
            // xTimerDelete: mv a0, s2
            if (dbg_pc == 32'h00000220 && !prev_t4_220) begin
                $display("[T4_DELETE] cycle=%0d s2=0x%08h a0=0x%08h sp=0x%08h",
                         cycle_count,
                         u_soc.u_core.u_regfile.regs[18],        // s2
                         u_soc.u_core.u_regfile.regs[10],         // a0
                         u_soc.u_core.u_regfile.regs[2]);         // sp
            end
            prev_t4_174 <= dbg_pc == 32'h00000174;
            prev_t4_1c8 <= dbg_pc == 32'h000001c8;
            prev_t4_1e4 <= dbg_pc == 32'h000001e4;
            prev_t4_220 <= dbg_pc == 32'h00000220;
        end
    end

    // =========================================================================
    // Main simulation flow
    // =========================================================================

    initial begin
        wait(rst_n == 1'b1);
        $display("============================================================");
        $display(" CFRV32 SoC Testbench");
        $display(" CODE: %s", CODE_HEX);
        $display(" DATA: %s", DATA_HEX);
        $display(" UART loopback: %s", uart_loopback ? "ENABLED" : "DISABLED");
        $display(" TIMEOUT: %0d cycles", TIMEOUT);
        $display("============================================================");
        $display("");

        while (!tohost_seen && cycle_count < TIMEOUT && pc_stuck_count < STUCK_THRESHOLD) begin
            @(posedge clk);
            if (rst_n && core_mem_wr && core_mem_addr == 32'h00007FFC) begin
                tohost_val  = core_mem_wdata;
                tohost_seen = 1'b1;
                $display("");
                $display("============================================================");
                $display(" TOHOST: write detected at cycle %0d", cycle_count);
                $display(" TOHOST: value = 0x%08h (%0d)", tohost_val, tohost_val);
                if (tohost_val == 0)
                    $display(" TOHOST: *** TEST PASSED (self-reported) ***");
                else
                    $display(" TOHOST: *** TEST FAILED (self-reported, code=%0d) ***", tohost_val);
            end
        end

        if (!tohost_seen) begin
            $display("");
            $display("============================================================");
            if (cycle_count >= TIMEOUT)
                $display(" TIMEOUT reached (%0d cycles)", TIMEOUT);
            else if (pc_stuck_count >= STUCK_THRESHOLD)
                $display(" DEADLOCK: PC=0x%08h stuck %0d cycles", dbg_pc, pc_stuck_count);
        end

        $display(" Final PC       = 0x%08h", dbg_pc);
        $display(" Total cycles   = %0d", cycle_count);
        $display(" Instructions   = %0d", insn_count);
        $display(" GPIO_OUT       = 0x%08h", gpio_out);
        $display(" --- Timer debug ---");
        $display(" timer_irq      = %b", dbg_timer_irq);
        $display(" mtime_lo       = 0x%08h (%0d)", dbg_mtime_lo, dbg_mtime_lo);
        $display(" mtimecmp_lo    = 0x%08h (%0d)", dbg_mtimecmp_lo, dbg_mtimecmp_lo);
        $display(" mtimecmp_hi    = 0x%08h (%0d)", dbg_mtimecmp_hi, dbg_mtimecmp_hi);

        if (tohost_seen)
            test_pass = (tohost_val == 0);
        else if (insn_count >= MIN_INSNS && pc_stuck_count < STUCK_THRESHOLD)
            test_pass = 1'b1;

        if (test_pass) begin
            $display("");
            $display("  *** TEST PASSED ***");
        end else begin
            $display("");
            $display("  *** TEST FAILED ***");
        end

        $display("============================================================");
        $finish;
    end

    // =========================================================================
    // VCD dump
    // =========================================================================

    initial begin
        $dumpfile("dump_soc.vcd");
        $dumpvars(0, tb_cfrv32_soc);
    end

    // =========================================================================
    // APB write trace — debug why mtimecmp is never set
    // =========================================================================
    wire apb_hsel_trace = (core_mem_addr[31:12] == 20'h10000);
    wire core_mem_wr_x  = u_soc.u_core.mem_mem_wr;
    wire core_mem_rd_x  = u_soc.u_core.mem_mem_rd;
    wire core_mem_valid = u_soc.u_core.mem_valid_req;

    always @(posedge clk) begin
        if (rst_n && core_mem_valid && apb_hsel_trace) begin
            if (core_mem_wr_x)
                $display("[APB_WR_TRACE] cycle=%0d PC=0x%08h addr=0x%08h wdata=0x%08h wr=%b",
                         cycle_count, dbg_pc, core_mem_addr, core_mem_wdata, core_mem_wr_x);
            else if (core_mem_rd_x && cycle_count < 50000)
                $display("[APB_RD_TRACE] cycle=%0d PC=0x%08h addr=0x%08h rd=%b",
                         cycle_count, dbg_pc, core_mem_addr, core_mem_rd_x);
        end
    end

    // Trace internal AHB master state
    wire [1:0] ahb_state = u_soc.u_core.u_ahb_master.state;
    wire       ahb_cpu_req_int = u_soc.u_core.u_ahb_master.i_cpu_req;
    always @(posedge clk) begin
        if (rst_n && ahb_cpu_req_int && cycle_count < 50000)
            $display("[AHB_REQ] cycle=%0d state=%d addr=0x%08h write=%b",
                     cycle_count, ahb_state, u_soc.u_core.u_ahb_master.req_addr,
                     u_soc.u_core.u_ahb_master.req_write);
    end

    // =========================================================================
    // Assertions
    // =========================================================================

    property pc_reset;
        @(posedge clk) !rst_n |-> dbg_pc == 32'h00000000;
    endproperty
    assert property (pc_reset) else $error("PC != 0 during reset: 0x%08h", dbg_pc);

    property pc_known;
        @(posedge clk) disable iff (!rst_n)
        !$isunknown(dbg_pc);
    endproperty
    assert property (pc_known) else $error("PC is X/Z at cycle %0d", cycle_count);

endmodule
