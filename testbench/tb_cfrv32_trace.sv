`timescale 1ns / 10ps

module tb_cfrv32_trace;

    parameter CODE_HEX  = "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/common/crt0_v3_code.txt";
    parameter DATA_HEX  = "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/common/minimal_data.txt";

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

    // Trace every cycle
    always @(negedge clk) begin
        if (rst_n && cycle < 35) begin
            $display("[%3d] PC=0x%08h ID_instr=0x%08h stall=%b if_flush=%b id_flush=%b exc=%b",
                cycle, dbg_pc, dbg_instr, dbg_stall,
                u_dut.if_flush, u_dut.id_flush, u_dut.exc_taken);
        end
    end

    // Print exception detail
    always @(negedge clk) begin
        if (rst_n && cycle < 35 && u_dut.exc_taken) begin
            $display("[%3d] *** EXC: cause=0x%08h id_pc=0x%08h illegal=%b ecall=%b ebreak=%b ***",
                cycle, u_dut.exc_cause, u_dut.id_pc,
                u_dut.dec_illegal, u_dut.dec_ecall, u_dut.dec_ebreak);
        end
    end

    // Print ID stage signals
    always @(negedge clk) begin
        if (rst_n && cycle < 35 && cycle > 0) begin
            if (u_dut.id_instr != 32'h00000013 && u_dut.id_instr != 32'h00000000)
                $display("  ID: pc=0x%08h instr=0x%08h jump=%b jalr=%b branch=%b link=%b regwr=%b rd=%d rs1=%d rs2=%d imm=0x%08h",
                    u_dut.id_pc, u_dut.id_instr,
                    u_dut.dec_jump, u_dut.dec_jalr, u_dut.dec_branch, u_dut.dec_link_sel, u_dut.dec_reg_wr,
                    u_dut.id_rd_addr, u_dut.id_rs1_addr, u_dut.id_rs2_addr, u_dut.id_imm);
        end
    end

    initial begin
        wait(rst_n == 1'b1);
        while (cycle < 200) @(posedge clk);
        $display("=== End ===");
        $finish;
    end
endmodule
