# CFRV32 timing constraints — target 200MHz (core-level synthesis)
create_clock -period 5.000 -name clk [get_ports i_clk]
# I/O delays set to 0 for core-level synthesis;
# board-level constraints applied during implementation
set_input_delay -clock clk 0.0 [all_inputs]
set_output_delay -clock clk 0.0 [all_outputs]

# Debug outputs — non-functional monitoring taps; exclude from timing
set_false_path -to [get_ports {o_dbg_pc[*] o_dbg_instr[*] o_dbg_stall o_dbg_mem_wr o_dbg_mem_addr[*] o_dbg_mem_wdata[*]}]
