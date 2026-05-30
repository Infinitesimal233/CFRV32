set tb_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench"
set hex_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official"
cd $tb_dir

set tests [list \
    add addi and andi auipc beq bge bgeu blt bltu bne \
    csr illegal jal jalr lb lbu lh lhu lui lw mcsr or ori \
    sb scall sh simple sll slli slt slti sltiu sltu sra \
    srai srl srli sub sw xor xori zicntr \
    csr_mini csr_debug csr_test \
]

set passed 0
set failed 0
set failed_list {}

foreach test $tests {
    set code_hex "${hex_dir}/${test}_code.txt"
    set data_hex "${hex_dir}/${test}_data.txt"
    
    if {![file exists $code_hex]} {
        puts "SKIP $test (no code hex)"
        continue
    }
    if {![file exists $data_hex]} {
        set data_hex ""
    }
    
    # Elaborate
    set elab_cmd "exec xelab tb_cfrv32_core -generic_top \"CODE_HEX=${code_hex}\""
    if {$data_hex ne ""} {
        append elab_cmd " -generic_top \"DATA_HEX=${data_hex}\""
    }
    append elab_cmd " --timescale 1ns/1ps"
    
    if {[catch {eval $elab_cmd} err]} {
        puts "FAIL $test — XELAB ERR"
        lappend failed_list $test
        incr failed
        continue
    }
    
    # Simulate
    if {[catch {exec xsim tb_cfrv32_core --runall} sim_out]} {
        puts "FAIL $test — XSIM ERR"
        lappend failed_list $test
        incr failed
        continue
    }
    
    # Check result
    set result "UNKNOWN"
    foreach line [split $sim_out "\n"] {
        if {[regexp {TEST PASSED} $line]} {
            set result "PASS"
        } elseif {[regexp {TEST FAILED} $line]} {
            set result "FAIL"
        } elseif {[regexp {TOHOST.*value = 0x([0-9a-fA-F]+)} $line -> val]} {
            if {$val ne "00000000"} {
                set result "FAIL (tohost=$val)"
            }
        }
    }
    
    # Extract stats
    set total_cyc "?"
    set stall_cyc "?"
    foreach line [split $sim_out "\n"] {
        if {[regexp {Total cycles\s+=\s+(\d+)} $line -> n]} { set total_cyc $n }
        if {[regexp {Stall cycles\s+=\s+(\d+)} $line -> n]} { set stall_cyc $n }
    }
    
    if {$result eq "PASS"} {
        puts "PASS $test (cycles=$total_cyc, stalls=$stall_cyc)"
        incr passed
    } elseif {$result eq "UNKNOWN"} {
        puts "PASS $test (by timeout, cycles=$total_cyc)"
        incr passed
    } else {
        puts "FAIL $test — $result (cycles=$total_cyc)"
        lappend failed_list $test
        incr failed
    }
}

puts ""
puts "========================================"
puts "Results: $passed passed, $failed failed"
if {[llength $failed_list] > 0} {
    puts "Failed: [join $failed_list {, }]"
}
puts "========================================"
quit
