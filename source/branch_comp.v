// =============================================================================
// CFRV32 - Branch Comparator (ID stage)
//
// 功能: 在 ID 段判定分支条件是否成立
//   分支指令在 ID 段解析 → 若 branch_taken, 刷新 IF 段, 下周期取指从 target 开始
//   这带来 1-cycle 分支惩罚
//
// 输入:
//   i_rs1_data, i_rs2_data: 寄存器值
//   i_branch_type[2:0]:      funct3 (000=BEQ, 001=BNE, 100=BLT, 101=BGE, 110=BLTU, 111=BGEU)
// =============================================================================

module branch_comp (
    input  [31:0]   i_rs1_data,
    input  [31:0]   i_rs2_data,
    input   [2:0]   i_branch_type,      // funct3

    output reg       o_branch_taken     // 1=分支成立
);

    always @(*) begin
        case (i_branch_type)
            3'b000:  o_branch_taken = (i_rs1_data == i_rs2_data);                      // BEQ
            3'b001:  o_branch_taken = (i_rs1_data != i_rs2_data);                      // BNE
            3'b100:  o_branch_taken = ($signed(i_rs1_data) <  $signed(i_rs2_data));   // BLT
            3'b101:  o_branch_taken = ($signed(i_rs1_data) >= $signed(i_rs2_data));   // BGE
            3'b110:  o_branch_taken = (i_rs1_data <  i_rs2_data);                      // BLTU
            3'b111:  o_branch_taken = (i_rs1_data >= i_rs2_data);                      // BGEU
            default: o_branch_taken = 1'b0;
        endcase
    end

endmodule
