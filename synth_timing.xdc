# CFRV32 timing constraints
create_clock -period 10.000 -name clk [get_ports i_clk]
set_input_delay -clock clk 1.0 [all_inputs]
set_output_delay -clock clk 1.0 [all_outputs]
