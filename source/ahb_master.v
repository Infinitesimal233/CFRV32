// =============================================================================
// CFRV32 - AHB-Lite Master Interface
//
// 功能: 将 CPU 内部的内存请求转换为 AHB-Lite 总线协议
//
// AHB-Lite 是 ARM AMBA 3 中定义的精简版高性能总线:
//   - 单 Master, 无仲裁
//   - 流水线化 (地址相位和数据相位重叠)
//   - 支持 burst 传输, 但本实现仅用 SINGLE
//
// 传输时序:
//   地址相位: HADDR/HWRITE/HSIZE/HTRANS 在 HCLK 上升沿采样
//   数据相位: HWDATA/HRDATA 在下一个 HCLK 上升沿采样 (当 HREADY=1)
//
// 握手: i_cpu_req 拉高 → 发起 AHB 传输 → 等待 HREADY → o_cpu_ack 返回
//   hready=0 时 CPU 必须 stall 整个流水线
// =============================================================================

module ahb_master (
    input           i_hclk,
    input           i_hreset_n,

    // ---- CPU 侧接口 ----
    input           i_cpu_req,          // 请求传输
    input           i_cpu_write,        // 0=读, 1=写
    input   [1:0]   i_cpu_size,         // 00=byte, 01=half, 10=word
    input  [31:0]   i_cpu_addr,         // 地址
    input  [31:0]   i_cpu_wdata,        // 写数据

    output          o_cpu_ack,          // 传输完成
    output [31:0]   o_cpu_rdata,        // 读数据
    output          o_cpu_hready,       // 总线就绪 (0=stall CPU)

    // ---- AHB-Lite 总线侧接口 ----
    output reg [31:0] o_haddr,
    output reg        o_hwrite,
    output reg  [2:0] o_hsize,
    output reg  [2:0] o_hburst,
    output reg  [3:0] o_hprot,
    output reg  [1:0] o_htrans,
    output reg [31:0] o_hwdata,

    input             i_hready,
    input             i_hresp,
    input      [31:0] i_hrdata
);

    // ---- 状态机 ----
    localparam IDLE   = 2'b00;             // 空闲, 等待 CPU 请求
    localparam ADDR   = 2'b01;             // 地址相位 (等待 HREADY)
    localparam DONE   = 2'b10;             // 传输完成

    reg [1:0] state, state_next;           // 当前状态 / 下一状态

    // ---- 请求锁存: 事务开始时锁存写控制信号, 解耦 CPU 流水线与 AHB 传输 ----
    // 如果没有这个锁存, 当 CPU 流水线在 APB 事务期间推进时, store 离开 MEM 段,
    // i_cpu_write/i_cpu_addr/i_cpu_wdata 会变化, 破坏正在进行的 AHB 写事务.
    reg        req_write;
    reg [31:0] req_addr;
    reg [31:0] req_wdata;
    reg  [1:0] req_size;

    always @(posedge i_hclk or negedge i_hreset_n) begin
        if (!i_hreset_n) begin
            req_write <= 1'b0;
            req_addr  <= 32'd0;
            req_wdata <= 32'd0;
            req_size  <= 2'b0;
        end else if ((state == IDLE || state == DONE) && i_cpu_req) begin
            req_write <= i_cpu_write;
            req_addr  <= i_cpu_addr;
            req_wdata <= i_cpu_wdata;
            req_size  <= i_cpu_size;
        end
    end

    // ---- 传输大小编码 (使用锁存后的 size) ----
    wire [2:0] hsize_val = (req_size == 2'b00) ? 3'b000 :
                           (req_size == 2'b01) ? 3'b001 :
                                                   3'b010;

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
                if (i_cpu_req)
                    state_next = ADDR;
            end

            ADDR: begin
                if (i_hready)
                    state_next = DONE;
            end

            DONE: begin
                if (i_cpu_req)
                    state_next = ADDR;
                else
                    state_next = IDLE;
            end

            default: state_next = IDLE;
        endcase
    end

    // ---- AHB 总线输出 (使用锁存后的请求信号, 与 CPU 流水线解耦) ----
    always @(*) begin
        o_haddr  = 32'h00000000;
        o_hwrite = 1'b0;
        o_hsize  = 3'b010;
        o_hburst = 3'b000;
        o_hprot  = 4'b0010;
        o_htrans = 2'b00;
        o_hwdata = req_wdata;

        if (state == ADDR) begin
            o_haddr  = req_addr;
            o_hwrite = req_write;
            o_hsize  = hsize_val;
            o_hburst = 3'b000;
            o_hprot  = 4'b0010;
            o_htrans = 2'b10;          // NONSEQ
        end
    end

    // ---- CPU 侧响应 ----
    assign o_cpu_ack    = (state == ADDR) && i_hready;
    assign o_cpu_rdata  = i_hrdata;
    assign o_cpu_hready = (state != ADDR) || i_hready;

endmodule
