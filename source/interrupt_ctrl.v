// =============================================================================
// CFRV32 - Interrupt Controller
//
// 功能: 管理 RISC-V M-mode 中断/异常的优先级和仲裁
//
// 中断/异常类型 (mcause):
//   异常 (mcause[31]=0):
//     0: 指令地址未对齐 (不处理, 简化)
//     2: 非法指令
//     3: EBREAK
//     8: ECALL from U-mode (不适用, 只有M-mode)
//    11: ECALL from M-mode
//
//   中断 (mcause[31]=1):
//     3: 机器软件中断 (MSI)
//     7: 机器定时器中断 (MTI) — FreeRTOS SysTick
//    11: 机器外部中断 (MEI) — UART/GPIO
//
// 全局中断条件:
//   1. mstatus.MIE = 1 (全局中断使能)
//   2. mie 对应位 = 1
//   3. mip 对应位 = 1
//   4. 当前没有更高优先级的异常在处理
// =============================================================================

module interrupt_ctrl (
    input           i_clk,
    input           i_rst_n,

    // ---- CSR 输入 ----
    input  [31:0]   i_mstatus,          // [3]=MIE
    input  [31:0]   i_mie,              // 中断使能
    input  [31:0]   i_mip,              // 中断挂起

    // ---- 异常源 (来自 ID 段) ----
    input           i_illegal_instr,    // 非法指令异常
    input  [31:0]   i_illegal_instr_val,// 非法指令编码 (mtval)
    input           i_ecall,            // ECALL
    input           i_ebreak,           // EBREAK

    // ---- 异常源 (来自 MEM 段) ----
    input           i_mem_misaligned,   // 非对齐访问
    input           i_mem_is_ld,        // 1=load misaligned (code 4), 0=store misaligned (code 6)

    // ---- 输出 ----
    output reg      o_exc_taken,        // 1=触发异常/中断
    output reg [31:0] o_exc_cause,      // mcause 值
    output reg [31:0] o_exc_tval        // mtval 值 (非法指令值)
);

    // ---- 中断/异常仲裁 ----
    // 优先级: 异常 > MEI > MTI > MSI
    wire mie_global = i_mstatus[3];         // 全局中断使能
    wire mei_pending = i_mip[11] && i_mie[11]; // 机器外部中断挂起 (MEI)
    localparam DEBUG_MSG = 1'b0;  // 1=打印中断/异常诊断, 0=静默

    wire mti_pending = i_mip[7]  && i_mie[7];  // 机器定时器中断挂起 (MTI)
    wire msi_pending = i_mip[3]  && i_mie[3];  // 机器软件中断挂起 (MSI)

    wire any_exception = i_illegal_instr || i_ecall || i_ebreak; // 任何异常源有效

    // ---- Debug: track exc_taken assertions ----
    reg prev_exc_taken;
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n)
            prev_exc_taken <= 1'b0;
        else begin
            prev_exc_taken <= o_exc_taken;
            if (o_exc_taken && !prev_exc_taken && DEBUG_MSG)
                $display("[INTR] exc_taken asserted: cause=0x%08h mie=%b mie_reg=%08h mip=%08h ecall=%b ebreak=%b illegal=%b misaligned=%b",
                         o_exc_cause, i_mstatus[3], i_mie, i_mip, i_ecall, i_ebreak, i_illegal_instr, i_mem_misaligned);
        end
    end

    // ---- 主体 ----
    always @(*) begin
        o_exc_taken = 1'b0;
        o_exc_cause = 32'h00000000;
        o_exc_tval  = 32'h00000000;

        // ---- MEM 段异常优先 (指令更老) ----
        if (i_mem_misaligned) begin
            o_exc_taken = 1'b1;
            o_exc_cause = i_mem_is_ld ? 32'h00000004 : 32'h00000006;
            o_exc_tval  = 32'h00000000;
        end
        // ---- ID 段异常 ----
        else if (i_illegal_instr) begin
            o_exc_taken = 1'b1;
            o_exc_cause = 32'h00000002;     // Illegal instruction
            o_exc_tval  = i_illegal_instr_val; // mtval ← 非法指令编码
        end
        else if (i_ecall) begin
            o_exc_taken = 1'b1;
            o_exc_cause = 32'h0000000B;     // ECALL from M-mode
            o_exc_tval  = 32'h00000000;
        end
        else if (i_ebreak) begin
            o_exc_taken = 1'b1;
            o_exc_cause = 32'h00000003;     // EBREAK
            o_exc_tval  = 32'h00000000;
        end
        // ---- 中断 (需全局使能) ----
        else if (mie_global && mei_pending) begin
            o_exc_taken = 1'b1;
            o_exc_cause = 32'h8000000B;     // MEI
            o_exc_tval  = 32'h00000000;
        end
        else if (mie_global && mti_pending) begin
            o_exc_taken = 1'b1;
            o_exc_cause = 32'h80000007;     // MTI
            o_exc_tval  = 32'h00000000;
        end
        else if (mie_global && msi_pending) begin
            o_exc_taken = 1'b1;
            o_exc_cause = 32'h80000003;     // MSI
            o_exc_tval  = 32'h00000000;
        end
    end

endmodule
