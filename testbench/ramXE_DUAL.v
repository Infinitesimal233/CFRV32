// =============================================================================
// Behavioral ramXE_DUAL for simulation (replaces Xilinx primitive)
// =============================================================================

module ramXE_DUAL #(
    parameter DWIDTH = 8,
    parameter AWIDTH = 8
) (
    input                   clka,
    input  [DWIDTH-1:0]     dina,
    input  [AWIDTH-1:0]     addra,
    input                   wren,

    input                   clkb,
    input  [AWIDTH-1:0]     addrb,
    output [DWIDTH-1:0]     q
);

    localparam DEPTH = 1 << AWIDTH;
    reg [DWIDTH-1:0] mem [0:DEPTH-1];
    reg [DWIDTH-1:0] q_reg;

    always @(posedge clka) begin
        if (wren)
            mem[addra] <= dina;
    end

    always @(posedge clkb) begin
        q_reg <= mem[addrb];
    end

    assign q = q_reg;

endmodule
