set hex_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official"

set tests [list \
    add addi and andi auipc beq bge bgeu blt bltu bne \
    csr illegal jal jalr lb lbu lh lhu lui lw mcsr or ori \
    sb scall sh simple sll slli slt slti sltiu sltu sra \
    srai srl srli sub sw xor xori zicntr \
    csr_mini csr_debug csr_test \
]

set passed 0
set failed 0

foreach test $tests {
    set code_hex "${hex_dir}/${test}_code.txt"
    set data_hex "${hex_dir}/${test}_data.txt"
    
    if {![file exists $code_hex]} {
        puts "SKIP $test (no code hex)"
        continue
    }
    
    if {[catch {
        if {[file exists $data_hex]} {
            exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps
        } else {
            exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" --timescale 1ns/1ps
        }
    } err]} {
        puts "FAIL $test — ELAB ERR"
        incr failed
        continue
    }
    
    if {[catch {exec xsim tb_cfrv32_core --runall} sim_out]} {
        puts "FAIL $test — SIM ERR"
        incr failed
        continue
    }
    
    set result PASS
    foreach line [split $sim_out "\n"] {
        if {[regexp {TEST FAILED} $line]} { set result FAIL }
        if {[regexp {TOHOST.*value = 0x([0-9a-fA-F]+)} $line -> val]} {
            if {$val ne "00000000"} { set result "FAIL tohost=$val" }
        }
    }
    
    set cyc ?
    foreach line [split $sim_out "\n"] {
        if {[regexp {Total cycles\s+=\s+(\d+)} $line -> n]} { set cyc $n }
    }
    
    if {$result eq "PASS"} {
        puts "PASS $test ($cyc cyc)"
        incr passed
    } else {
        puts "FAIL $test — $result ($cyc cyc)"
        incr failed
    }
}

puts ""
puts "============================================"
puts " Results: $passed passed, $failed failed"
puts "============================================"
quit
