# CFRV32 SoC timing constraints — target 100MHz
create_clock -period 10.000 -name clk [get_ports i_clk]
set_input_delay -clock clk 1.0 [all_inputs]
set_output_delay -clock clk 1.0 [all_outputs]

# Debug outputs — non-functional monitoring taps; exclude from timing
set_false_path -to [get_ports {o_dbg_pc[*] o_dbg_instr[*] o_dbg_timer_irq o_dbg_mtime_lo[*] o_dbg_mtimecmp_lo[*] o_dbg_mtimecmp_hi[*]}]
