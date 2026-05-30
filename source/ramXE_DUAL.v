module ramXE_DUAL
#(  
    parameter   DWIDTH = 32,
    parameter   AWIDTH = 8
)
(
    // 写端口 A
    input               clka,
    input  [DWIDTH-1:0] dina,
    input  [AWIDTH-1:0] addra,
    input               wren,
    
    // 读端口 B
    input               clkb,
    input  [AWIDTH-1:0] addrb,
    output [DWIDTH-1:0] q
);

reg [DWIDTH-1:0] RAM [2**AWIDTH-1:0];
reg [AWIDTH-1:0] raddr_reg;

// 写逻辑（和你原来完全一样）
always @(posedge clka)
begin
    if(wren) 
        RAM[addra] <= dina;
end

// 读逻辑：地址打拍，数据延迟1拍（和你风格完全一致）
always @(posedge clkb)
begin
    raddr_reg <= addrb;
end

assign q = RAM[raddr_reg];

endmodule