`timescale 1ns / 10ps

module tb_cfrv32_debug;

    parameter CODE_HEX  = "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/min_lh/min_lh_code.txt";
    parameter DATA_HEX  = "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/min_lh/min_lh_data.txt";

    reg clk, rst_n;
    wire [31:0] dbg_pc, dbg_instr, dbg_mem_addr, dbg_mem_wdata;
    wire dbg_stall, dbg_mem_wr;

    cfrv32_core #(
        .PC_START(32'h00000000), .IRAM_DEPTH(4096), .DRAM_DEPTH(4096),
        .IRAM_HEX_FILE(CODE_HEX), .DRAM_HEX_FILE(DATA_HEX)
    ) u_dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_timer_irq(1'b0), .i_ext_irq(1'b0), .i_soft_irq(1'b0),
        .o_ahb_haddr(), .o_ahb_hwrite(), .o_ahb_hsize(), .o_ahb_hwdata(),
        .i_ahb_hrdata(32'h0), .i_ahb_hready(1'b1), .i_ahb_hresp(1'b0),
        .o_dbg_pc(dbg_pc), .o_dbg_instr(dbg_instr), .o_dbg_stall(dbg_stall),
        .o_dbg_mem_wr(dbg_mem_wr), .o_dbg_mem_addr(dbg_mem_addr), .o_dbg_mem_wdata(dbg_mem_wdata)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    integer cycle;
    initial begin cycle = 0; rst_n = 1'b0; #(200); rst_n = 1'b1; end
    always @(posedge clk) if (rst_n) cycle <= cycle + 1;

    // Trace key signals every cycle
    always @(negedge clk) begin
        if (rst_n && cycle < 50) begin
            $display("[%3d] PC=%08h IRAM_RDATA=%08h FP=%08h | ID_PC=%08h ID_INSTR=%08h | EX_PC=%08h ex_mem_rd=%b ex_mem_op=%d | MEM_ALU=%08h dram_cs=%b dram_rdata=%08h | WB_regwr=%b WB_rd=%d WB_data=%08h | stall=%b if_flush=%b id_flush=%b",
                cycle,
                u_dut.pc, u_dut.iram_rdata, u_dut.fetch_pc,
                u_dut.id_pc, u_dut.id_instr,
                u_dut.ex_pc, u_dut.ex_mem_rd, u_dut.ex_mem_op,
                u_dut.mem_alu_result, u_dut.dram_cs, u_dut.dram_rdata,
                u_dut.wb_reg_wr, u_dut.wb_rd_addr, u_dut.wb_wr_data,
                dbg_stall, u_dut.if_flush, u_dut.id_flush);
        end
    end

    // Print register file values after LH should have completed
    always @(negedge clk) begin
        if (rst_n && cycle == 20) begin
            $display("--- DRAM[0] = %08h ---", u_dut.dram[0]);
        end
    end

    initial begin
        wait(rst_n == 1'b1);
        while (cycle < 60) @(posedge clk);
        $display("=== End ===");
        $finish;
    end
endmodule
