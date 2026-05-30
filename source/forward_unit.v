// =============================================================================
// CFRV32 - Forwarding Unit
//
// 功能: 检测数据冒险并生成转发控制信号 (forwardA/B/C/D)
//
//   转发路径:
//     forwardA: EX 段 ALU data0 (rs1) 的来源选择
//       00 = ID/EX 默认值（无转发）
//       01 = MEM/WB 写回值（2 周期前的指令结果）
//       10 = EX/MEM ALU 结果（1 周期前的指令结果）
//       11 = MEM 段 RAM 读数据（load forwarding，用于 load-load 序列）
//
//     forwardB: EX 段 ALU data1 (rs2/imm) 的来源选择
//       (编码同上)
//
//     forwardC: MEM 段 store 数据转发 (已废弃, 保留接口为设计冗余)
//       store 数据转发已由 forwardB 在 EX 段完成 (fwdB_out → ex_mem.rs2_data)
//
//     forwardD: ID 段 RegFile 读数据的同周期转发 (WB→ID bypass)
//       00 = 无转发
//       01 = 转发给 rs1
//       10 = 转发给 rs2
//
// 优先级: 较新的数据优先
//   EX/MEM (1 周期前) > MEM/WB (2 周期前) > 更早
// =============================================================================

module forward_unit (
    // ---- EX 段源寄存器地址 (来自 id_ex 锁存) ----
    input   [4:0]   i_ex_rs1_addr,
    input   [4:0]   i_ex_rs2_addr,

    // ---- EX/MEM 段目的寄存器信息 ----
    input   [4:0]   i_ex_mem_rd_addr,
    input           i_ex_mem_reg_wr,
    input           i_ex_mem_mem_rd,     // 1=EX/MEM 指令是 load

    // ---- MEM/WB 段目的寄存器信息 ----
    input   [4:0]   i_mem_wb_rd_addr,
    input           i_mem_wb_reg_wr,

    // ---- 更早的写回信息 (用于 store 数据转发) ----
    input   [4:0]   i_mem_already_wb_rd, // 更早的 WB 目的寄存器
    input           i_mem_already_reg_wr,
    input           i_ex_mem_mem_wr,     // 1=EX/MEM 指令是 store

    // ---- 写回值 (用于判断 store 转发冲突) ----
    input  [31:0]   i_ex_mem_alu_result,
    input  [31:0]   i_mem_wb_alu_result,

    // ---- ID 段寄存器地址 (用于 forwardD) ----
    input   [4:0]   i_id_rs1_addr,
    input   [4:0]   i_id_rs2_addr,

    // ---- 输出 ----
    output reg [1:0] o_forwardA,
    output reg [1:0] o_forwardB,
    output      [1:0] o_forwardC,     // 已废弃: store 转发由 forwardB 在 EX 段完成
    output reg [1:0] o_forwardD
);

    // ---- forwardA: rs1 转发到 EX ALU data0 ----
    always @(*) begin
        if (i_ex_mem_reg_wr && (i_ex_mem_rd_addr != 5'd0) &&
            (i_ex_mem_rd_addr == i_ex_rs1_addr) && !i_ex_mem_mem_rd)
            o_forwardA = 2'b10;         // 选 EX/MEM ALU 结果
        else if (i_mem_wb_reg_wr && (i_mem_wb_rd_addr != 5'd0) &&
                 (i_mem_wb_rd_addr == i_ex_rs1_addr))
            o_forwardA = 2'b01;         // 选 MEM/WB 写回值
        else
            o_forwardA = 2'b00;         // 默认值 (ID/EX 锁存)
    end

    // ---- forwardB: rs2 转发到 EX ALU data1 ----
    always @(*) begin
        if (i_ex_mem_reg_wr && (i_ex_mem_rd_addr != 5'd0) &&
            (i_ex_mem_rd_addr == i_ex_rs2_addr) && !i_ex_mem_mem_rd)
            o_forwardB = 2'b10;
        else if (i_mem_wb_reg_wr && (i_mem_wb_rd_addr != 5'd0) &&
                 (i_mem_wb_rd_addr == i_ex_rs2_addr))
            o_forwardB = 2'b01;
        else
            o_forwardB = 2'b00;
    end

    // ---- forwardC: 预留接口 (未实现) ----
    //
    // store 指令的 rs2 数据转发已由 forwardB 在 EX 段完成:
    //   forwardB 选择正确 rs2 → fwdB_out → ex_mem.rs2_data → mem_rs2_data
    // 到达 MEM 段时 rs2 已是正确值, 无需二次转发.
    // o_forwardC 及关联输入端口 (i_ex_mem_mem_wr, i_ex_mem_alu_result,
    // i_mem_wb_alu_result, i_mem_already_wb_rd, i_mem_already_reg_wr)
    // 均为设计冗余, 综合工具会自动优化.
    assign o_forwardC = 2'b00;

    // ---- forwardD: RegFile 同周期读转发 (WB→ID bypass) ----
    always @(*) begin
        if (i_mem_wb_reg_wr && (i_mem_wb_rd_addr != 5'd0)) begin
            if (i_mem_wb_rd_addr == i_id_rs1_addr)
                o_forwardD = 2'b01;     // rs1 用 WB 写数据
            else if (i_mem_wb_rd_addr == i_id_rs2_addr)
                o_forwardD = 2'b10;     // rs2 用 WB 写数据
            else
                o_forwardD = 2'b00;
        end else begin
            o_forwardD = 2'b00;
        end
    end

endmodule
