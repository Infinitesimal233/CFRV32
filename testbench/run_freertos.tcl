set code_hex "../freertos/code.hex"
set data_hex "../freertos/data.hex"

puts "CODE_HEX = $code_hex"
puts "DATA_HEX = $data_hex"

if {[catch {exec xelab tb_cfrv32_soc -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} result]} {
    puts "XELAB ERR: $result"
    quit
}
puts "Elab OK"

puts "Simulating..."
catch {exec xsim tb_cfrv32_soc --runall} sim_out

foreach line [split $sim_out "\n"] {
    if {[regexp {^\[|TOHOST|TEST (PASSED|FAILED)\*\*|Final PC|Total cycles|GPIO_OUT|PC=0x|TRACE|MIE_CHG|TRAP|RESTART|timer_irq|mtimecmp|Deadlock|TIMEOUT} $line]} {
        puts $line
    }
}

quit
