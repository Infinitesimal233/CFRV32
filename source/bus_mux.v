// =============================================================================
// CFRV32 - Bus Multiplexer (MEM stage)
//
// 功能: 根据地址范围路由 MEM 段的内存访问到正确的目标
//
// 地址映射:
//   0x00000000 ~ 0x00003FFF : IRAM (由 IF 段独立访问, 不经过此模块)
//   0x00004000 ~ 0x00007FFF : DRAM (16KB)
//   0x10000000             : GPIO (APB)
//   0x10000004             : UART (APB)
//   0x10000008             : TIMER (APB)
// =============================================================================

module bus_mux (
    input  [31:0]   i_addr,             // MEM 段访存地址
    input           i_cpu_req,          // 有效请求

    // ---- 片选输出 ----
    output reg      o_sel_dram,         // 1=访问 DRAM
    output reg      o_sel_apb,          // 1=访问 APB 外设

    // ---- 地址未映射 (访问越界) ----
    output reg      o_addr_fault
);

    // ---- 地址范围译码 ----
    wire dram_match = (i_addr[31:14] == 18'h0001);                       // 0x0000_4000 ~ 0x0000_7FFF
    wire apb_match  = (i_addr[31:12] == 20'h10000);                      // 0x1000_0000 ~ 0x1000_0FFF (4KB)

    // ---- 主体 ----
    always @(*) begin
        o_sel_dram   = 1'b0;
        o_sel_apb    = 1'b0;
        o_addr_fault = 1'b0;

        if (i_cpu_req) begin
            if (dram_match)
                o_sel_dram = 1'b1;
            else if (apb_match)
                o_sel_apb  = 1'b1;
            else
                o_addr_fault = 1'b1;    // 未映射的地址
        end
    end

endmodule
