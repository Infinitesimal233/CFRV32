// =============================================================================
// CFRV32 — Core Testbench (SystemVerilog)
//
// 用法 (从 CFRV32/testbench/ 目录运行):
//   ModelSim / Questa:
//     vlib work
//     vlog ../source/*.v tb_cfrv32_core.sv
//     vsim -c tb_cfrv32_core -gCODE_HEX=../../riscv_tests/test1/T1code.txt \
//                            -gDATA_HEX=../../riscv_tests/test1/T1data.txt \
//                            -do "run -all"
//
// 切换测试: 改 -gCODE_HEX / -gDATA_HEX 的路径 (test1 ~ test10)
//
// 判定:
//   PASS — 核心正常执行 ≥ MIN_INSNS 条指令且无死锁
//   FAIL — 指令数不足 或 PC 长时间卡死
//
// 注: 测试 C 程序无自检逻辑, PASS 表示流水线未卡死,
//     算法结果正确性需通过波形或加自检代码验证.
// =============================================================================

`timescale 1ns / 10ps

module tb_cfrv32_core;

    // ========================================================================
    //  参数 (可通过命令行 -g 覆盖)
    // ========================================================================

    // 路径基于 CFRV32/testbench/ 运行, 用相对路径指向 CFRV32/riscv_tests
    parameter CODE_HEX  = "../riscv_tests/sanity/sanity_code.txt";
    parameter DATA_HEX  = "../riscv_tests/sanity/sanity_data.txt";
    parameter END_PC    = 32'h000003C0;        // 代码段末尾地址 (参考 TNassembly.txt)
    parameter TIMEOUT   = 200_000;             // 最大仿真周期数
    parameter MIN_INSNS = 50;                  // 最少执行指令数 (低于此数 → FAIL)
    parameter STUCK_THRESHOLD = 60;            // PC 连续不动周期数 → 死锁

    // ========================================================================
    //  信号声明 — 全部在模块级, 使用前声明
    // ========================================================================

    // 时钟 & 复位
    reg clk;
    reg rst_n;

    // 中断输入 (本测试不使用)
    wire timer_irq = 1'b0;
    wire ext_irq   = 1'b0;
    wire soft_irq  = 1'b0;

    // AHB-Lite 从设备 (tie-off: 测试代码只访问 DRAM, 不走 AHB)
    wire [31:0] ahb_haddr;
    wire        ahb_hwrite;
    wire  [2:0] ahb_hsize;
    wire [31:0] ahb_hwdata;
    wire [31:0] ahb_hrdata = 32'h00000000;
    wire        ahb_hready = 1'b1;
    wire        ahb_hresp  = 1'b0;

    // 调试信号 — 必须在 DUT 例化之前声明
    wire [31:0] dbg_pc;
    wire [31:0] dbg_instr;
    wire        dbg_stall;
    wire        dbg_mem_wr;
    wire [31:0] dbg_mem_addr;
    wire [31:0] dbg_mem_wdata;

    // 性能计数器
    integer     cycle_count;
    integer     insn_count;
    reg [31:0]  prev_pc;
    integer     stall_cycles;

    // 死锁检测
    integer     pc_stuck_count;
    reg [31:0]  last_non_stall_pc;

    // tohost 监控
    integer     tohost_val;                    // tohost 写入的值 (0=PASS, 非0=FAIL)
    reg         tohost_seen;                   // 是否检测到 tohost 写

    // 主仿真流程
    string      test_name;                     // SV: string 替代 reg [255:0]
    reg         test_pass;

    // ========================================================================
    //  DUT 例化
    // ========================================================================

    cfrv32_core #(
        .PC_START       (32'h00000000),
        .IRAM_DEPTH     (4096),                // 16KB
        .DRAM_DEPTH     (4096),                // 16KB
        .IRAM_HEX_FILE  (CODE_HEX),
        .DRAM_HEX_FILE  (DATA_HEX)
    ) u_dut (
        .i_clk         (clk),
        .i_rst_n       (rst_n),
        .i_timer_irq   (timer_irq),
        .i_ext_irq     (ext_irq),
        .i_soft_irq    (soft_irq),
        .o_ahb_haddr   (ahb_haddr),
        .o_ahb_hwrite  (ahb_hwrite),
        .o_ahb_hsize   (ahb_hsize),
        .o_ahb_hwdata  (ahb_hwdata),
        .i_ahb_hrdata  (ahb_hrdata),
        .i_ahb_hready  (ahb_hready),
        .i_ahb_hresp   (ahb_hresp),
        .o_dbg_pc      (dbg_pc),
        .o_dbg_instr   (dbg_instr),
        .o_dbg_stall   (dbg_stall),
        .o_dbg_mem_wr  (dbg_mem_wr),
        .o_dbg_mem_addr(dbg_mem_addr),
        .o_dbg_mem_wdata(dbg_mem_wdata)
    );

    // ========================================================================
    //  时钟 & 复位生成
    // ========================================================================

    // 200MHz 时钟 (周期 5ns)
    initial clk = 1'b0;
    always #2.5 clk = ~clk;

    // 上电复位: 保持 20 个周期
    initial begin
        rst_n = 1'b0;
        #(200);
        rst_n = 1'b1;
    end

    // ========================================================================
    //  变量初始化
    // ========================================================================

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

    // ========================================================================
    //  性能计数器
    // ========================================================================

    always @(posedge clk) begin
        if (rst_n) begin
            cycle_count <= cycle_count + 1;

            // 退休指令: PC 变化且非 stall
            if (!dbg_stall && dbg_pc != prev_pc)
                insn_count <= insn_count + 1;

            // stall 周期计数
            if (dbg_stall)
                stall_cycles <= stall_cycles + 1;

            prev_pc <= dbg_pc;
        end
    end

    // ========================================================================
    //  死锁检测: stall=0 但 PC 连续 N 周期不变 → 流水线卡死
    // ========================================================================

    always @(posedge clk) begin
        if (rst_n) begin
            if (!dbg_stall) begin
                if (dbg_pc == last_non_stall_pc)
                    pc_stuck_count <= pc_stuck_count + 1;
                else begin
                    pc_stuck_count    <= 0;
                    last_non_stall_pc <= dbg_pc;
                end
            end
        end else begin
            pc_stuck_count    <= 0;
            last_non_stall_pc <= 32'hFFFFFFFF;
        end
    end

    // ========================================================================
    //  定期状态打印
    // ========================================================================

    always @(posedge clk) begin
        if (rst_n && (cycle_count % 5000 == 0) && cycle_count > 0) begin
            $display("[%8d] PC=0x%08h  insns=%d  stall=%d  stuck=%d",
                     cycle_count, dbg_pc, insn_count, stall_cycles, pc_stuck_count);
        end
    end

    // ========================================================================
    //  主仿真流程
    // ========================================================================

    initial begin
        // 等待复位释放
        wait(rst_n == 1'b1);
        $display("============================================================");
        $display(" CFRV32 Core Testbench");
        $display(" CODE: %s", CODE_HEX);
        $display(" DATA: %s", DATA_HEX);
        $display(" TIMEOUT: %0d cycles", TIMEOUT);
        $display("============================================================");
        $display("");
        $display("[%8d] Reset released, starting simulation...", cycle_count);
        $display("");

        // 等待超时 / 死锁 / tohost 写入
        while (!tohost_seen && cycle_count < TIMEOUT && pc_stuck_count < STUCK_THRESHOLD) begin
            @(posedge clk);
            if (rst_n && dbg_mem_wr && dbg_mem_addr == 32'h00007FFC) begin
                tohost_val  = dbg_mem_wdata;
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

        // 报告退出原因
        if (!tohost_seen) begin
            $display("");
            $display("============================================================");
            if (cycle_count >= TIMEOUT)
                $display(" TIMEOUT reached (%0d cycles)", TIMEOUT);
            else if (pc_stuck_count >= STUCK_THRESHOLD)
                $display(" DEADLOCK detected: PC=0x%08h stuck for %0d cycles (stall=0)",
                         dbg_pc, pc_stuck_count);
        end

        // ---- 判定 ----
        $display(" Final PC       = 0x%08h", dbg_pc);
        $display(" Total cycles   = %0d", cycle_count);
        $display(" Instructions   = %0d", insn_count);
        $display(" Stall cycles   = %0d (%0d%%)", stall_cycles,
                 cycle_count > 0 ? (stall_cycles * 100 / cycle_count) : 0);
        $display(" End PC expected= 0x%08h", END_PC);

        if (tohost_seen) begin
            test_pass = (tohost_val == 0) ? 1'b1 : 1'b0;
        end else if (insn_count >= MIN_INSNS && pc_stuck_count < STUCK_THRESHOLD)
            test_pass = 1'b1;

        if (test_pass) begin
            $display("");
            $display("  *** TEST PASSED ***");
        end else begin
            $display("");
            $display("  *** TEST FAILED ***");
            if (tohost_seen && tohost_val != 0)
                $display("  Reason: self-check failed (tohost=%0d)", tohost_val);
            else if (!tohost_seen && insn_count < MIN_INSNS)
                $display("  Reason: too few instructions (%0d < %0d)", insn_count, MIN_INSNS);
            if (pc_stuck_count >= STUCK_THRESHOLD)
                $display("  Reason: deadlock at PC=0x%08h", dbg_pc);
        end

        $display("============================================================");
        $display("");
        $display("Simulation finished. Check dump.vcd for waveform.");
        $finish;
    end

    // ========================================================================
    //  波形 dump (VCD)
    // ========================================================================

    initial begin
        $dumpfile("dump.vcd");
        $dumpvars(0, tb_cfrv32_core);
    end

    // ========================================================================
    //  断言
    // ========================================================================

    // 复位期间 PC 应为 0
    property pc_reset;
        @(posedge clk) !rst_n |-> dbg_pc == 32'h00000000;
    endproperty
    assert property (pc_reset) else $error("PC != 0 during reset: 0x%08h at cycle %0d", dbg_pc, cycle_count);

    // PC 不应为 X/Z
    property pc_known;
        @(posedge clk) disable iff (!rst_n)
        !$isunknown(dbg_pc);
    endproperty
    assert property (pc_known) else $error("PC is X/Z at cycle %0d", cycle_count);

    // stall 时 PC 应保持不变
    property pc_stall_stable;
        @(posedge clk) dbg_stall |=> $stable(dbg_pc);
    endproperty
    assert property (pc_stall_stable) else $error("PC changed during stall at cycle %0d", cycle_count);

endmodule
