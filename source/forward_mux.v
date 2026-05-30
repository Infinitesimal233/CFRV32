// =============================================================================
// CFRV32 - Forwarding Multiplexer (EX stage)
//
// 功能: 4 选 1 多路选择器，选择 ALU 的输入操作数
//   00: 来自 ID/EX 寄存器（流水线默认值，无转发）
//   01: 来自 MEM/WB 写回数据（上一指令的结果）
//   10: 来自 EX/MEM ALU 结果（上一条指令的 EX 段结果）
//   11: 来自 MEM 段读出的 RAM 数据（load forwarding）
//
// 用于: forwardA（rs1 转发）和 forwardB（rs2 转发）
// =============================================================================

module forward_mux (
    input   [1:0]   i_sel,              // 选择信号 (from forward_unit)
    input  [31:0]   i_data0_id_ex,      // ID/EX 锁存值（默认路径）
    input  [31:0]   i_data1_wb,         // MEM/WB 写回值
    input  [31:0]   i_data2_ex_mem,     // EX/MEM ALU 结果
    input  [31:0]   i_data3_mem,        // MEM 段 RAM 读出值（load forwarding）

    output [31:0]   o_data              // 选中值
);

    assign o_data = (i_sel == 2'd0) ? i_data0_id_ex :
                    (i_sel == 2'd1) ? i_data1_wb     :
                    (i_sel == 2'd2) ? i_data2_ex_mem :
                    i_data3_mem;                     // i_sel == 2'd3

endmodule
