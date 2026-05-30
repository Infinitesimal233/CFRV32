# AXU15EG Board Constraints for CFRV32 FPGA Top
# Part: xczu15eg-ffvb1156-2-i
# IO standards verified against ALINX official reference (system.xdc, uart.xdc, gpio.xdc)

# === 200MHz Differential System Clock (BANK64 MRCC) ===
create_clock -period 5.000 -name sys_clk -waveform {0.000 2.500} [get_ports i_sys_clk_p]

set_property PACKAGE_PIN AL8  [get_ports i_sys_clk_p]
set_property PACKAGE_PIN AL7  [get_ports i_sys_clk_n]
set_property IOSTANDARD DIFF_SSTL12 [get_ports i_sys_clk_p]
set_property IOSTANDARD DIFF_SSTL12 [get_ports i_sys_clk_n]

# === PL Reset Key (BANK44, low-active) ===
set_property PACKAGE_PIN AN12 [get_ports i_ext_rst_n]
set_property IOSTANDARD LVCMOS33 [get_ports i_ext_rst_n]

set_false_path -from [get_ports i_ext_rst_n]
set_input_delay -clock sys_clk 0.0 [get_ports i_ext_rst_n]

# === PL User LEDs (BANK44) — toggle at 1Hz, no timing requirement ===
set_property PACKAGE_PIN AM13 [get_ports o_led1]
set_property PACKAGE_PIN AP12 [get_ports o_led2]
set_property IOSTANDARD LVCMOS33 [get_ports {o_led1 o_led2}]

set_false_path -to [get_ports {o_led1 o_led2}]

# === PL UART (BANK50) — 115200 baud, timing not critical ===
set_property PACKAGE_PIN D10  [get_ports o_ser_tx]
set_property PACKAGE_PIN D11  [get_ports i_ser_rx]
set_property IOSTANDARD LVCMOS33 [get_ports {o_ser_tx i_ser_rx}]

set_false_path -to [get_ports {o_ser_tx}]
set_input_delay  -clock sys_clk 0.0 [get_ports i_ser_rx]
