// =============================================================================
// CFRV32 - Memory Handler (MEM stage)
//
// 功能: 处理 Load/Store 的字节对齐和符号扩展
//   输入: i_addr=地址, i_wdata=store数据, i_mem_op=funct3
//
//   Load:
//     mem_op=000 (LB) :  符号扩展 byte
//     mem_op=001 (LH) :  符号扩展 halfword
//     mem_op=010 (LW) :  32-bit word
//     mem_op=100 (LBU):  零扩展 byte
//     mem_op=101 (LHU):  零扩展 halfword
//
//   Store:
//     mem_op=000 (SB) :  写 byte
//     mem_op=001 (SH) :  写 halfword
//     mem_op=010 (SW) :  写 word
//
// 综合提示: 写操作需要生成字节使能 o_wstrb[3:0]，读操作需要从
//   32-bit 总线数据中提取对应字节/半字并做符号/零扩展。
// =============================================================================

module mem_handler (
    input  [31:0]   i_addr,             // ALU 计算的地址
    input  [31:0]   i_wdata,            // 写数据 (rs2_data, 经 forwardC)
    input  [31:0]   i_rdata_raw,        // 从 DRAM 读出的原始 32-bit 数据
    input   [2:0]   i_mem_op,           // funct3: 000=byte, 001=half, 010=word
    input           i_mem_wr,           // 写使能
    input           i_mem_rd,           // 读使能

    output reg [31:0] o_rdata,          // 处理后的读数据（对齐+扩展）
    output reg [31:0] o_wdata,          // 处理后的写数据（对齐）
    output reg [ 3:0] o_wstrb,          // 字节写使能
    output reg        o_misaligned      // 非对齐访问标志
);

    // ---- 对齐检查 ----
    // RISC-V 允许非对齐但在简单实现中报异常
    wire addr_misaligned_w = i_mem_wr && (
        ((i_mem_op[1:0] == 2'b01) && (i_addr[0] != 1'b0)) ||        // halfword: 地址 bit0 须为 0
        ((i_mem_op[1:0] == 2'b10) && (i_addr[1:0] != 2'b00))        // word: 地址 bit[1:0] 须为 0
    );
    wire addr_misaligned_r = i_mem_rd && (
        ((i_mem_op[1:0] == 2'b01) && (i_addr[0] != 1'b0)) ||        // halfword load: bit0 须为 0
        ((i_mem_op[1:0] == 2'b10) && (i_addr[1:0] != 2'b00))        // word load: bit[1:0] 须为 0
    );

    // ---- 主体 ----
    always @(*) begin
        o_rdata      = 32'b0;
        o_wdata      = i_wdata;
        o_wstrb      = 4'b0000;
        o_misaligned = addr_misaligned_w || addr_misaligned_r;

        // ---- 读处理 ----
        if (i_mem_rd) begin
            case (i_mem_op[1:0])
                2'b00: begin  // Byte
                    case (i_addr[1:0])
                        2'b00: o_rdata = {{24{i_rdata_raw[ 7]}}, i_rdata_raw[ 7: 0]};
                        2'b01: o_rdata = {{24{i_rdata_raw[15]}}, i_rdata_raw[15: 8]};
                        2'b10: o_rdata = {{24{i_rdata_raw[23]}}, i_rdata_raw[23:16]};
                        2'b11: o_rdata = {{24{i_rdata_raw[31]}}, i_rdata_raw[31:24]};
                    endcase
                    // LBU 零扩展
                    if (i_mem_op[2]) o_rdata = {24'b0, o_rdata[7:0]};
                end
                2'b01: begin  // Halfword
                    if (i_addr[1])
                        o_rdata = {{16{i_rdata_raw[31]}}, i_rdata_raw[31:16]};
                    else
                        o_rdata = {{16{i_rdata_raw[15]}}, i_rdata_raw[15: 0]};
                    // LHU 零扩展
                    if (i_mem_op[2]) o_rdata = {16'b0, o_rdata[15:0]};
                end
                2'b10: begin  // Word
                    o_rdata = i_rdata_raw;
                end
            endcase
        end

        // ---- 写处理 ----
        if (i_mem_wr) begin
            case (i_mem_op[1:0])
                2'b00: begin  // SB
                    case (i_addr[1:0])
                        2'b00: begin o_wdata = {24'b0, i_wdata[7:0]};      o_wstrb = 4'b0001; end
                        2'b01: begin o_wdata = {16'b0, i_wdata[7:0], 8'b0}; o_wstrb = 4'b0010; end
                        2'b10: begin o_wdata = {8'b0, i_wdata[7:0], 16'b0}; o_wstrb = 4'b0100; end
                        2'b11: begin o_wdata = {i_wdata[7:0], 24'b0};      o_wstrb = 4'b1000; end
                    endcase
                end
                2'b01: begin  // SH
                    if (i_addr[1]) begin
                        o_wdata = {i_wdata[15:0], 16'b0};
                        o_wstrb = 4'b1100;
                    end else begin
                        o_wdata = {16'b0, i_wdata[15:0]};
                        o_wstrb = 4'b0011;
                    end
                end
                2'b10: begin  // SW
                    o_wdata = i_wdata;
                    o_wstrb = 4'b1111;
                end
            endcase
            // 非对齐 store 不写内存 (触发异常, 不产生副作用)
            if (addr_misaligned_w)
                o_wstrb = 4'b0000;
        end
    end

endmodule
