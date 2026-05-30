// =============================================================================
// CFRV32 - Control and Status Register (CSR) File
//
// 功能: 实现 RISC-V M-mode 特权架构的最小必需 CSR 集合
//
// CSR 地址映射 (12-bit):
//   mstatus   (0x300): 机器状态寄存器
//     [3]  MIE  : 全局中断使能
//     [7]  MPIE : 异常前 MIE 值 (用于 MRET 恢复)
//     [11:8] MPP: 异常前特权模式 (M-mode only → 固定 2'b11)
//
//   mtvec     (0x305): 异常入口基址
//     [31:2] BASE: 异常向量的基地址 (4 字节对齐)
//     [1:0]  MODE: 00=Direct (所有异常跳 BASE), 01=Vectored
//
//   mepc      (0x341): 异常返回地址
//   mcause    (0x342): 异常原因
//   mtval     (0x343): 异常附加值 (非法指令值 / 非法地址)
//
//   mie       (0x304): 中断使能 [3] MSIE, [7] MTIE, [11] MEIE
//   mip       (0x344): 中断挂起 [3] MSIP, [7] MTIP, [11] MEIP
//   mscratch  (0x340): 临时寄存器 (FreeRTOS 上下文切换用)
//
// CSR 指令:
//   12-bit CSR 地址来自 instr[31:20]
//   funct3 决定操作: 001=CSRRW, 010=CSRRS, 011=CSRRC, 101=CSRRWI, 110=CSRRSI, 111=CSRRCI
// =============================================================================

module cfrv32_csr (
    input           i_clk,
    input           i_rst_n,

    // ---- CSR 指令接口 ----
    input           i_csr_wr,           // CSR 写使能 (EX 段, 已寄存)
    input  [11:0]   i_csr_addr,         // CSR 地址 — 读端口 (ID 段, 组合)
    input  [11:0]   i_csr_waddr,        // CSR 地址 — 写端口 (EX 段, 已寄存)
    input   [2:0]   i_csr_op,           // funct3 — 读端口 (写操作码见 i_csr_wop)
    input   [2:0]   i_csr_wop,          // funct3 — 写端口 (EX 段, 已寄存)
    input  [31:0]   i_csr_wdata,        // 写数据 (EX 段, 已寄存)
    output [31:0]   o_csr_rdata,        // 读出的 CSR 原值
    output          o_csr_illegal,     // 1=CSR 地址非法 (应触发异常)

    // ---- 异常/中断接口 (from interrupt_ctrl) ----
    input           i_exc_taken,        // 异常/中断触发
    input  [31:0]   i_exc_pc,           // 异常发生时的 PC
    input  [31:0]   i_exc_cause,        // mcause 值
    input  [31:0]   i_exc_tval,         // mtval 值

    // ---- MRET 接口 ----
    input           i_mret_exec,        // 1=执行 MRET

    // ---- 指令退休 ----
    input           i_retired,          // 1=WB 段有一条指令退休 (minstret)

    // ---- 中断引脚 (来自 core top, 用于 MIP 读 overlay) ----
    input  [31:0]   i_mip_pins,         // {20'd0, ext_irq, 3'd0, timer_irq, 3'd0, soft_irq, 3'd0}

    // ---- 状态输出 (供 interrupt_ctrl 使用) ----
    output [31:0]   o_mstatus,
    output [31:0]   o_mtvec,
    output [31:0]   o_mepc,
    output [31:0]   o_mcause,
    output [31:0]   o_mtval,
    output [31:0]   o_mie,
    output [31:0]   o_mip,
    output [31:0]   o_mscratch
);

    // ---- CSR 地址常量 ----
    localparam CSR_MSTATUS  = 12'h300;     // 状态寄存器 (MIE/MPIE/MPP)
    localparam CSR_MIE      = 12'h304;     // 中断使能寄存器
    localparam CSR_MTVEC    = 12'h305;     // 中断入口地址寄存器
    localparam CSR_MSCRATCH = 12'h340;     // 临时存储 (上下文切换用)
    localparam CSR_MEPC     = 12'h341;     // 异常返回 PC
    localparam CSR_MCAUSE   = 12'h342;     // 异常原因寄存器
    localparam CSR_MTVAL    = 12'h343;     // 异常附加值 (非法指令/地址)
    localparam CSR_MIP      = 12'h344;     // 中断挂起寄存器
    localparam CSR_MISA     = 12'h301;     // ISA 与扩展信息
    localparam CSR_MVENDORID= 12'hF11;     // 厂商 ID
    localparam CSR_MARCHID  = 12'hF12;     // 微架构 ID
    localparam CSR_MIMPID   = 12'hF13;     // 实现 ID
    localparam CSR_MHARTID  = 12'hF14;     // 硬件线程 ID
    localparam CSR_MCYCLE   = 12'hB00;     // 周期计数器 (低 32 位)
    localparam CSR_MINSTRET = 12'hB02;     // 指令退休计数器 (低 32 位)
    localparam CSR_MCYCLEH  = 12'hB80;     // 周期计数器 (高 32 位)
    localparam CSR_MINSTRETH= 12'hB82;     // 指令退休计数器 (高 32 位)
    localparam CSR_CYCLE    = 12'hC00;     // cycle   (mcycle  非特权只读镜像)
    localparam CSR_INSTRET  = 12'hC02;     // instret (minstret 非特权只读镜像)
    localparam CSR_CYCLEH   = 12'hC80;     // cycleh  (mcycleh 非特权只读镜像)
    localparam CSR_INSTRETH = 12'hC82;     // instreth(minstreth非特权只读镜像)

    // ---- CSR 寄存器 ----
    reg [31:0] mstatus_reg;                // 机器状态: [3]=MIE, [7]=MPIE, [12:11]=MPP
    reg [31:0] mtvec_reg;                  // 中断入口基址 (BASE[31:2], MODE[1:0])
    reg [31:0] mepc_reg;                   // 异常返回地址
    reg [31:0] mcause_reg;                 // 异常原因码 (bit31=1 表示中断)
    reg [31:0] mtval_reg;                  // 异常附加信息
    reg [31:0] mie_reg;                    // 中断使能 (bit11=MEIE, bit7=MTIE, bit3=MSIE)
    reg [31:0] mip_reg;                    // 中断挂起 (bit11=MEIP, bit7=MTIP, bit3=MSIP)
    reg [31:0] mscratch_reg;               // 临时存储 (FreeRTOS 上下文切换用)
    reg [31:0] misa_reg;                   // ISA 信息: [31:30]=MXL(1=RV32), [25:0]=Extensions
    reg [31:0] mcycle_reg;                 // 周期计数器 (每个时钟 +1)
    reg [31:0] minstret_reg;               // 指令退休计数器 (每条完成的指令 +1)
    reg [31:0] mcycleh_reg;                // 周期计数器 (高 32 位, 溢出)
    reg [31:0] minstreth_reg;              // 指令退休计数器 (高 32 位, 溢出)

    // ---- 读 CSR: 根据地址选择 ----
    reg [31:0] csr_rdata_next;             // CSR 读数据 (组合逻辑输出)
    always @(*) begin
        case (i_csr_addr)
            CSR_MSTATUS:  csr_rdata_next = mstatus_reg;
            CSR_MIE:      csr_rdata_next = mie_reg;
            CSR_MTVEC:    csr_rdata_next = mtvec_reg;
            CSR_MSCRATCH: csr_rdata_next = mscratch_reg;
            CSR_MEPC:     csr_rdata_next = mepc_reg;
            CSR_MCAUSE:   csr_rdata_next = mcause_reg;
            CSR_MTVAL:    csr_rdata_next = mtval_reg;
            CSR_MIP: begin
                csr_rdata_next = mip_reg | i_mip_pins;
                $display("[CSR] MIP read: mip_reg=%08h pins=%08h → rdata=%08h",
                         mip_reg, i_mip_pins, csr_rdata_next);
            end
            CSR_MISA:     csr_rdata_next = misa_reg;
            CSR_MVENDORID:csr_rdata_next = 32'h00000000;
            CSR_MARCHID:  csr_rdata_next = 32'h00000000;
            CSR_MIMPID:   csr_rdata_next = 32'h00000000;
            CSR_MHARTID:  csr_rdata_next = 32'h00000000;
            CSR_MCYCLE:   csr_rdata_next = mcycle_reg;
            CSR_MINSTRET: csr_rdata_next = minstret_reg;
            CSR_MCYCLEH:  csr_rdata_next = mcycleh_reg;
            CSR_MINSTRETH:csr_rdata_next = minstreth_reg;
            CSR_CYCLE:    csr_rdata_next = mcycle_reg;
            CSR_INSTRET:  csr_rdata_next = minstret_reg;
            CSR_CYCLEH:   csr_rdata_next = mcycleh_reg;
            CSR_INSTRETH: csr_rdata_next = minstreth_reg;
            default:      csr_rdata_next = 32'h00000000;
        endcase
    end
    assign o_csr_rdata = csr_rdata_next;


    // ---- 写 CSR 的数据计算 ----
    // CSRRW:  csr ← rs1_val
    // CSRRS:  csr ← csr | rs1_val
    // CSRRC:  csr ← csr & ~rs1_val
    // CSRRWI/CSRRSI/CSRRCI: 同上, 但用 zimm (零扩展 5-bit rs1)
    wire [31:0] wdata = i_csr_wdata;       // CSR 写数据 (来自 rs1 或 uimm[4:0])

    function [31:0] csr_new_val;
        input [31:0] old_val;
        begin
            case (i_csr_wop)
                3'b001, 3'b101: csr_new_val = wdata;              // CSRRW / CSRRWI
                3'b010, 3'b110: csr_new_val = old_val | wdata;    // CSRRS / CSRRSI
                3'b011, 3'b111: csr_new_val = old_val & ~wdata;   // CSRRC / CSRRCI
                default:        csr_new_val = old_val;
            endcase
        end
    endfunction

    // ---- 异常触发时, 若有 CSR 写 pending, 先让 CSR 写完成 ----
    //   否则 csrw mtvec/mepc + ecall/mret 序列中, CSR 写入会被抑制
    wire exc_taken_masked = i_exc_taken && !i_csr_wr;
    wire mret_masked      = i_mret_exec && !i_csr_wr;

    // ---- CSR 写操作 ----
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            mstatus_reg  <= 32'h00001800;       // MPP=11 (M-mode), MIE=0, MPIE=0
            mtvec_reg    <= 32'h00000000;
            mepc_reg     <= 32'h00000000;
            mcause_reg   <= 32'h00000000;
            mtval_reg    <= 32'h00000000;
            mie_reg      <= 32'h00000000;
            mip_reg      <= 32'h00000000;
            mscratch_reg <= 32'h00000000;
            misa_reg     <= 32'h40000000;     // MXL=1 (RV32), Extensions=0
            mcycle_reg   <= 32'h00000000;
            minstret_reg <= 32'h00000000;
            mcycleh_reg  <= 32'h00000000;
            minstreth_reg<= 32'h00000000;
        end else begin
            // ---- 周期计数器: 每个时钟周期 +1 ----
            {mcycleh_reg, mcycle_reg} <= {mcycleh_reg, mcycle_reg} + 64'd1;

            // ---- 指令退休计数器: WB 段退休一条指令时 +1 ----
            if (i_retired)
                {minstreth_reg, minstret_reg} <= {minstreth_reg, minstret_reg} + 64'd1;
            // ---- 异常/中断触发: 硬件自动更新 (但若 CSR 写 pending 则先不触发) ----
            if (exc_taken_masked) begin
                mstatus_reg[7]     <= mstatus_reg[3];  // MPIE ← MIE
                mstatus_reg[3]     <= 1'b0;             // MIE ← 0 (关中断)
                mstatus_reg[12:11] <= 2'b11;            // MPP ← M-mode
                mepc_reg           <= i_exc_pc;
                mcause_reg         <= i_exc_cause;
                mtval_reg          <= i_exc_tval;
            end
            // ---- MRET: 恢复状态 (但若 CSR 写 pending 则先不触发) ----
            else if (mret_masked) begin
                mstatus_reg[3]     <= mstatus_reg[7];    // MIE ← MPIE
                mstatus_reg[7]     <= 1'b1;              // MPIE ← 1
                mstatus_reg[12:11] <= 2'b11;             // MPP ← M-mode
            end
            // ---- CSR 指令写操作 (用 EX 段已寄存的地址/操作码) ----
            else if (i_csr_wr) begin
                case (i_csr_waddr)
                    // MPP is WARL in M-mode-only system: always 2'b11
                    CSR_MSTATUS:  mstatus_reg  <= csr_new_val(mstatus_reg) | 32'h00001800;
                    CSR_MIE:      mie_reg      <= csr_new_val(mie_reg);
                    CSR_MISA:     misa_reg     <= csr_new_val(misa_reg);
                    CSR_MTVEC:    mtvec_reg    <= csr_new_val(mtvec_reg);
                    CSR_MSCRATCH: mscratch_reg <= csr_new_val(mscratch_reg);
                    CSR_MEPC:     mepc_reg     <= csr_new_val(mepc_reg);
                    CSR_MCAUSE:   mcause_reg   <= csr_new_val(mcause_reg);
                    CSR_MTVAL:    mtval_reg    <= csr_new_val(mtval_reg);
                    CSR_MIP:      mip_reg      <= (csr_new_val(mip_reg) & ~i_mip_pins)
                                                           | (mip_reg & i_mip_pins);
                    CSR_MCYCLE:   mcycle_reg   <= csr_new_val(mcycle_reg);
                    CSR_MINSTRET: minstret_reg <= csr_new_val(minstret_reg);
                    CSR_MCYCLEH:  mcycleh_reg  <= csr_new_val(mcycleh_reg);
                    CSR_MINSTRETH:minstreth_reg<= csr_new_val(minstreth_reg);
                    CSR_CYCLE:    mcycle_reg   <= csr_new_val(mcycle_reg);
                    CSR_INSTRET:  minstret_reg <= csr_new_val(minstret_reg);
                    CSR_CYCLEH:   mcycleh_reg  <= csr_new_val(mcycleh_reg);
                    CSR_INSTRETH: minstreth_reg<= csr_new_val(minstreth_reg);
                endcase
            end
        end
    end

    // ---- 输出 ----
    assign o_mstatus  = mstatus_reg;
    assign o_mtvec    = mtvec_reg;
    assign o_mepc     = mepc_reg;
    assign o_mcause   = mcause_reg;
    assign o_mtval    = mtval_reg;
    assign o_mie      = mie_reg;
    assign o_mip      = mip_reg;
    assign o_mscratch = mscratch_reg;

    // 非法 CSR 地址检测: 访问未实现的 CSR → 触发非法指令异常
    assign o_csr_illegal = !(i_csr_addr == CSR_MSTATUS  || i_csr_addr == CSR_MIE     ||
                              i_csr_addr == CSR_MTVEC    || i_csr_addr == CSR_MSCRATCH ||
                              i_csr_addr == CSR_MEPC     || i_csr_addr == CSR_MCAUSE   ||
                              i_csr_addr == CSR_MTVAL    || i_csr_addr == CSR_MIP       ||
                              i_csr_addr == CSR_MISA     ||
                              i_csr_addr == CSR_MVENDORID|| i_csr_addr == CSR_MARCHID   ||
                              i_csr_addr == CSR_MIMPID   || i_csr_addr == CSR_MHARTID   ||
                              i_csr_addr == CSR_MCYCLE   || i_csr_addr == CSR_MINSTRET  ||
                              i_csr_addr == CSR_MCYCLEH  || i_csr_addr == CSR_MINSTRETH ||
                              i_csr_addr == CSR_CYCLE    || i_csr_addr == CSR_INSTRET   ||
                              i_csr_addr == CSR_CYCLEH   || i_csr_addr == CSR_INSTRETH);

endmodule
