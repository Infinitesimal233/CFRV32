// =============================================================================
// CFRV32 - ALU (EX stage)
//
// 功能: 算术逻辑单元，支持 RV32I 所需的所有运算
//
// 控制编码:
//   ALU_ADD  = 4'b0000  ; ALU_SUB  = 4'b0001
//   ALU_SLL  = 4'b0010  ; ALU_SLT  = 4'b0011
//   ALU_SLTU = 4'b0100  ; ALU_XOR  = 4'b0101
//   ALU_SRL  = 4'b0110  ; ALU_SRA  = 4'b0111
//   ALU_OR   = 4'b1000  ; ALU_AND  = 4'b1001
//   ALU_SRC1 = 4'b1010  ; (result = data1, 用于 LUI)
// =============================================================================

module alu (
    input   [3:0]   i_alu_ctrl,         // ALU 操作码
    input  [31:0]   i_data0,            // 操作数 A（经 forwarding mux）
    input  [31:0]   i_data1,            // 操作数 B（经 forwarding mux 或 imm）
    input   [4:0]   i_shamt,            // 移位量（仅 I-type 移位指令用到）

    output reg [31:0] o_result,         // 运算结果
    output reg        o_zero            // 结果为 0 标志（用于分支）
);

    // ---- ALU 操作码 ----
    localparam ALU_ADD  = 4'b0000;
    localparam ALU_SUB  = 4'b0001;
    localparam ALU_SLL  = 4'b0010;
    localparam ALU_SLT  = 4'b0011;
    localparam ALU_SLTU = 4'b0100;
    localparam ALU_XOR  = 4'b0101;
    localparam ALU_SRL  = 4'b0110;
    localparam ALU_SRA  = 4'b0111;
    localparam ALU_OR   = 4'b1000;
    localparam ALU_AND  = 4'b1001;
    localparam ALU_SRC1 = 4'b1010;      // pass data1 through

    // ---- 运算结果 ----
    always @(*) begin
        case (i_alu_ctrl)
            ALU_ADD:  o_result = i_data0 + i_data1;
            ALU_SUB:  o_result = i_data0 - i_data1;
            ALU_SLL:  o_result = i_data0 << i_data1[4:0];
            ALU_SLT:  o_result = ($signed(i_data0) < $signed(i_data1)) ? 32'd1 : 32'd0;
            ALU_SLTU: o_result = (i_data0 < i_data1) ? 32'd1 : 32'd0;
            ALU_XOR:  o_result = i_data0 ^ i_data1;
            ALU_SRL:  o_result = i_data0 >> i_data1[4:0];
            ALU_SRA:  o_result = $signed(i_data0) >>> i_data1[4:0];
            ALU_OR:   o_result = i_data0 | i_data1;
            ALU_AND:  o_result = i_data0 & i_data1;
            ALU_SRC1: o_result = i_data1;
            default:  o_result = 32'b0;
        endcase
    end

    // ---- zero 标志: 用于 BEQ/BNE 等分支指令的比较 ----
    always @(*) begin
        o_zero = (i_data0 == i_data1);
    end

endmodule
