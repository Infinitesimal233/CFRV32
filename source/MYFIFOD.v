module MYFIFOD #(
    parameter WIDTH = 8,
    parameter DEPTH = 2048
)(
    input               wclk,
    input               wenc,
    input  [WIDTH-1:0]  wdata,
    input               rclk,
    input               renc,
    output [WIDTH-1:0]  rdata,
    output              empty,
    output              full,
    output [10:0]       data_cnt
);

localparam AW = $clog2(DEPTH);

reg [AW:0] wptr = 0;
reg [AW:0] rptr = 0;

// 写指针
always @(posedge wclk) begin
    if (wenc && !full)
        wptr <= wptr + 1'd1;
end

// 读指针
always @(posedge rclk) begin
    if (renc && !empty)
        rptr <= rptr + 1'd1;
end

// 空满、计数
assign empty    = (wptr == rptr);
assign full     = (wptr[AW] != rptr[AW]) && (wptr[AW-1:0] == rptr[AW-1:0]);
assign data_cnt = wptr - rptr;

// ==============================
// 调用你风格的伪双口RAM
// ==============================
ramXE_DUAL #(
    .DWIDTH (WIDTH),
    .AWIDTH (AW)
) u_ram (
    .clka   (wclk),
    .dina   (wdata),
    .addra  (wptr[AW-1:0]),
    .wren   (wenc & !full),
    
    .clkb   (rclk),
    .addrb  (rptr[AW-1:0]),
    .q      (rdata)
);

endmodule