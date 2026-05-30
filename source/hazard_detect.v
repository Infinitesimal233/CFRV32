// =============================================================================
// CFRV32 - Hazard Detection Unit
//
// 功能: 检测流水线冒险并生成控制信号
//
// 处理的冒险类型:
//   1. Load-Use 数据冒险: EX 段是 load, 其结果寄存器被 ID 段指令使用
//      响应: stall IF/ID 各 1 周期, 向 EX 注入 bubble (NOP)
//
//   2. 分支冒险: ID 段 B-type, branch_taken = 1
//      响应: pc_flush IF, if_flush (向 IF/ID 注入 NOP)
//
//   3. JAL 跳转: ID 段 JAL
//      响应: pc 选 jump_target, if_flush
//
//   4. JALR 跳转: EX 段 JALR (目标在 EX 段计算)
//      响应: pc 选 jump_target, flush IF/ID
//
//   5. 异常: ECALL/EBREAK/非法指令 → 跳 mtvec, flush IF/ID/EX
//
//   6. MRET: 从异常返回 → 跳 mepc, flush IF/ID/EX
//
// 控制信号:
//   o_pc_stall  : PC 保持不变
//   o_if_flush  : IF/ID 寄存器注入 NOP
//   o_id_flush  : ID/EX 寄存器注入 NOP (bubble)
//   o_pc_source : 选择下一个 PC 的来源
//     2'b00 = PC+4, 2'b01 = branch_target, 2'b10 = jump_target, 2'b11 = mret
//   o_exc_sel   : 异常/中断时 PC 选 mtvec
// =============================================================================

module hazard_detect (
    input           i_clk,
    input           i_rst_n,

    // ---- ID 段信息 ----
    input   [4:0]   i_id_rs1_addr,      // rs1 寄存器地址
    input   [4:0]   i_id_rs2_addr,      // rs2 寄存器地址
    input           i_id_jump,          // 1=ID 段是 JAL/JALR
    input           i_id_jalr,          // 1=ID 段是 JALR
    input           i_id_branch,        // 1=ID 段是 B-type 分支

    // ---- EX 段信息 ----
    input           i_ex_mem_rd,        // 1=EX 段指令是 load
    input   [4:0]   i_ex_rd_addr,       // EX 段指令的目的寄存器
    input           i_ex_jalr,          // 1=EX 段指令是 JALR (目标已算出)
    input           i_ex_branch,        // 1=EX 段指令是 B-type
    input           i_ex_branch_taken,  // 1=EX 段分支成立

    // ---- MEM 段信息 ----
    input           i_mem_mem_rd,       // 1=MEM 段指令是 load
    input   [4:0]   i_mem_rd_addr,      // MEM 段指令的目的寄存器

    // ---- CSR 冒险 ----
    input           i_ex_csr_wr,        // 1=EX 段有 CSR 写等待
    input           i_mem_csr_sel,      // 1=MEM 段是 CSR 指令（含读写）
    input           i_id_csr_sel,       // 1=ID 段是 CSR 指令
    input   [2:0]   i_csr_op,           // CSR 操作码 (funct3), op[2]=1 为立即数形式

    // ---- 总线/异常/中断 ----
    input           i_ahb_stall,        // 总线未就绪 (hready=0)
    input           i_exc_taken,        // 异常/中断触发
    input           i_mret_exec,        // 1=执行 MRET

    // ---- 输出 ----
    output reg      o_pc_stall,         // 暂停 PC
    output reg      o_if_flush,         // 刷新 IF/ID
    output reg      o_id_flush,         // 刷新 ID/EX (注入 bubble)
    output reg [1:0] o_pc_source,       // PC 来源选择
    output reg       o_exc_sel          // 1=PC 选 mtvec (异常), 0=PC 选 mepc (MRET)
);

    // ---- PC 来源编码 ----
    localparam PC_PLUS4   = 2'b00;         // PC + 4 (顺序)
    localparam PC_BRANCH  = 2'b01;         // PC + B-immediate
    localparam PC_JUMP    = 2'b10;         // JAL: PC + J-immediate; JALR: rs1+imm (from ALU)
    localparam PC_MRET    = 2'b11;         // MRET / exception

    // ---- Load-Use 检测 ----
    // 条件: EX 段或 MEM 段是 load, 且 load 的目的寄存器与 ID 段的源寄存器冲突
    wire load_use_hazard_ex = i_ex_mem_rd && (i_ex_rd_addr != 5'd0) &&
                              ((i_ex_rd_addr == i_id_rs1_addr) || (i_ex_rd_addr == i_id_rs2_addr));
    // MEM 段 load → ID 段依赖:
    //   - ALU 依赖: 不需要 stall。load 数据到 WB 时，依赖指令 sync 进入 EX，
    //     forwardA/B (WB→EX) 直接转发 (load→WB 和 dep→EX 在同一 posedge 触发)。
    //     插入 NOP 反而会让 load 结果在 WB 只停留 1 周期，错过转发窗口。
    //   - 分支依赖: 需要 stall 1 周期。分支在 ID 解析，必须等 load 进 WB
    //     后用 WB→ID 转发 (forwardD)，不能依赖 WB→EX 转发。
    //     仅当 ID 段是分支指令时才 stall，ALU 指令保持不 stall。
    wire load_use_hazard_mem = i_mem_mem_rd && (i_mem_rd_addr != 5'd0) &&
                               i_id_branch &&
                               ((i_mem_rd_addr == i_id_rs1_addr) ||
                                (i_mem_rd_addr == i_id_rs2_addr));
    wire load_use_hazard = load_use_hazard_ex || load_use_hazard_mem;

    // CSR load-use 冒险: MEM 段是 load, ID 段是 CSR 寄存器形式指令且依赖 load 结果
    //   普通 ALU 指令的 1 拍 stall 足够 (load→MEM 后 EX 段 forwarding 可拿到数据),
    //   但 CSR 写数据在 ID 段采样, MEM→ID 的 forwarding 路径不包含 load 结果,
    //   必须等 load 进 WB 后用 regfile 的 forwardD bypass. 因此需要额外 stall 1 拍.
    wire csr_uses_rs1      = i_id_csr_sel && !i_csr_op[2];  // 寄存器形式 (非立即数)
    wire csr_load_hazard_mem = i_mem_mem_rd && (i_mem_rd_addr != 5'd0) && csr_uses_rs1 &&
                               (i_mem_rd_addr == i_id_rs1_addr);

    // 合并 load-use: 普通 ALU load-use + CSR load-use (需额外 stall)
    wire load_use_hazard_all = load_use_hazard || csr_load_hazard_mem;

    // CSR 写后读冒险: EX 段有 CSR 写, ID 段是 CSR 指令 → stall 1 拍等写完成
    wire csr_hazard = i_ex_csr_wr && i_id_csr_sel;

    // MRET 读 CSR 冒险: EX/MEM 段有 CSR 指令未完成时 MRET 读 mepc/mstatus
    //   EX 段: csr_wr 未写入 → stall 1 拍
    //   MEM 段: CSR 写结果还在 MEM→WB 途中, mepc/mstatus 可能未更新 → stall 1 拍
    //   保守检查: 同时 check EX csr_wr 和 MEM csr_sel
    wire mret_csr_hazard = (i_ex_csr_wr || i_mem_csr_sel) && i_mret_exec;

    // 异常/中断 + CSR 写冒险: EX 段正在写 mtvec/mepc/mstatus 等 CSR,
    //   同一周期 ID 段指令触发异常, NBA 更新要等下个 posedge, 异常读到的 CSR 是旧值
    //   stall 1 拍: posedge 时 CSR 写入, 下周期异常读新值
    wire exc_csr_hazard = i_exc_taken && i_ex_csr_wr;

    // 只要 ID 段用到了 EX 段 load 的目标, 或 AHB 未就绪, 或 CSR/MRET/异常冒险, 就 stall
    wire need_stall = load_use_hazard_all || i_ahb_stall || csr_hazard || mret_csr_hazard || exc_csr_hazard;

    // 纯 AHB stall (无 load-use / CSR / MRET / 异常冒险): ID/EX 保持, 不注入 bubble
    // 其他 stall: ID/EX 注入 NOP (instruction 被 killed, 下周期从 IF/ID 重播)
    wire ahb_stall_only = i_ahb_stall && !load_use_hazard_all && !csr_hazard && !mret_csr_hazard && !exc_csr_hazard;

    // ---- 主体 ----
    always @(*) begin
        // ---- 默认值 ----
        o_pc_stall  = 1'b0;
        o_if_flush  = 1'b0;
        o_id_flush  = 1'b0;
        o_pc_source = PC_PLUS4;
        o_exc_sel   = 1'b0;

        // ---- 异常优先 (但分支成立时忽略错误路径指令的异常) ----
        // 如果 EX 段有 CSR 写, 先 stall 等写完成再取异常 (否则读到旧 CSR 值)
        if (i_exc_taken && !(i_ex_branch && i_ex_branch_taken) && !i_ex_csr_wr) begin
            o_pc_source = PC_MRET;
            o_exc_sel   = 1'b1;         // PC ← mtvec
            o_if_flush  = 1'b1;
            o_id_flush  = 1'b1;
        end
        // ---- MRET 前有 CSR 写未完成: stall 等写完成 ----
        else if (mret_csr_hazard) begin
            o_pc_stall = 1'b1;
            o_if_flush = 1'b0;
            o_id_flush = 1'b1;          // 向 EX 注入 bubble
        end
        // ---- MRET ----
        else if (i_mret_exec) begin
            o_pc_source = PC_MRET;
            o_exc_sel   = 1'b0;         // PC ← mepc
            o_if_flush  = 1'b1;
            o_id_flush  = 1'b1;
        end
        // ---- Load-Use 或 AHB Stall ----
        else if (need_stall) begin
            o_pc_stall = 1'b1;
            o_if_flush = 1'b0;
            // AHB-only stall: keep ID/EX (pipeline frozen, id_ex.i_stall holds)
            // Load-use / CSR / MRET / exc stall: inject NOP into ID/EX (bubble)
            o_id_flush = ahb_stall_only ? 1'b0 : 1'b1;
        end
        // ---- EX 段分支成立 (2-cycle penalty) ----
        else if (i_ex_branch && i_ex_branch_taken) begin
            o_pc_source = PC_BRANCH;
            o_if_flush  = 1'b1;
            o_id_flush  = 1'b1;
        end
        // ---- EX 段 JALR (目标已由 ALU 算出) ----
        else if (i_ex_jalr) begin
            o_pc_source = PC_JUMP;
            o_if_flush  = 1'b1;
            o_id_flush  = 1'b1;
        end
        // ---- ID 段 JAL (PC + J-imm, 不需要寄存器) ----
        else if (i_id_jump && !i_id_jalr) begin
            o_pc_source = PC_JUMP;
            o_if_flush  = 1'b1;
        end
        // ---- ID 段 JALR (需等 EX 计算目标, stall + flush IF) ----
        else if (i_id_jalr) begin
            o_pc_stall = 1'b1;
            o_if_flush = 1'b1;
        end
    end

endmodule
