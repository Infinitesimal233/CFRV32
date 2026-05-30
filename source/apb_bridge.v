// =============================================================================
// CFRV32 - AHB-to-APB Bridge
//
// 功能: 将 AHB-Lite 传输转换为 APB (Advanced Peripheral Bus) 传输
//   APB 是低功耗、低速外设总线，用于 GPIO/UART/TIMER 等慢速设备
//
// APB 传输时序 (2 个周期):
//   Setup 周期: PSEL=1, PWRITE=val, PADDR=addr, PENABLE=0
//   Access 周期: PSEL=1, PENABLE=1, 等待 PREADY=1 → 完成
//
// 注意: APB 自身不流水化, 比 AHB 简单得多。这正是分层总线的设计意图:
//   高速路径走 AHB-Lite (IRAM/DRAM)
//   低速路径走 APB (UART/GPIO/TIMER)
// =============================================================================

module apb_bridge (
    input           i_hclk,
    input           i_hreset_n,

    // ---- AHB-Lite Slave 侧 (面向 AHB Master) ----
    input           i_hsel,             // 此 bridge 被选中
    input           i_hwrite,           // 0=读, 1=写
    input   [1:0]   i_hsize,            // 传输大小
    input  [31:0]   i_haddr,            // 地址
    input  [31:0]   i_hwdata,           // 写数据

    output reg      o_hready,           // 向 AHB Master 反馈就绪
    output reg [31:0] o_hrdata,         // 读数据返回

    // ---- APB 侧 (面向外设) ----
    output reg      o_psel,             // 外设选中
    output reg      o_penable,          // APB enable
    output reg      o_pwrite,
    output reg [31:0] o_paddr,
    output reg [31:0] o_pwdata,

    input  [31:0]   i_prdata,           // 外设读数据
    input           i_pready            // 外设就绪
);

    // ---- APB 状态机 ----
    localparam IDLE   = 2'b00;             // 空闲, 等待 AHB 选中
    localparam SETUP  = 2'b01;             // PSEL=1, PENABLE=0
    localparam ACCESS = 2'b10;             // PSEL=1, PENABLE=1

    reg [1:0] state, state_next;           // 当前状态 / 下一状态

    // ---- 状态机时序 ----
    always @(posedge i_hclk or negedge i_hreset_n) begin
        if (!i_hreset_n)
            state <= IDLE;
        else
            state <= state_next;
    end

    // ---- 状态机组合逻辑 ----
    always @(*) begin
        state_next = state;

        case (state)
            IDLE: begin
                if (i_hsel)
                    state_next = SETUP;
            end

            SETUP: begin
                if (i_hsel)
                    state_next = ACCESS;
                else
                    state_next = IDLE;         // AHB 取消选中, 直接回 IDLE (防止幻影传输)
            end

            ACCESS: begin
                if (i_pready) begin
                    if (i_hsel)
                        state_next = SETUP;    // 背靠背传输
                    else
                        state_next = IDLE;
                end
            end

            default: state_next = IDLE;
        endcase
    end

    // ---- APB 输出 ----
    always @(*) begin
        o_psel    = 1'b0;
        o_penable = 1'b0;
        o_pwrite  = 1'b0;
        o_paddr   = 32'h00000000;
        o_pwdata  = 32'h00000000;

        if (state == SETUP) begin
            o_psel    = 1'b1;
            o_penable = 1'b0;
            o_pwrite  = i_hwrite;
            o_paddr   = i_haddr;
            o_pwdata  = i_hwdata;
        end else if (state == ACCESS) begin
            o_psel    = 1'b1;
            o_penable = 1'b1;
            o_pwrite  = i_hwrite;
            o_paddr   = i_haddr;
            o_pwdata  = i_hwdata;
        end
    end

    // ---- AHB 侧响应 ----
    always @(*) begin
        o_hready = 1'b0;
        o_hrdata = i_prdata;

        case (state)
            IDLE: begin
                o_hready = ~i_hsel;     // 选中时拉低, AHB master 等待 SETUP+ACCESS
            end
            SETUP: begin
                o_hready = 1'b0;
            end
            ACCESS: begin
                o_hready = i_pready;
            end
            default: begin
                o_hready = 1'b1;
            end
        endcase
    end

endmodule
