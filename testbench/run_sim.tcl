set script_dir [file dirname [info script]]
set code_hex [file normalize "${script_dir}/../riscv_tests/sanity/sanity_code.txt"]
set data_hex [file normalize "${script_dir}/../riscv_tests/sanity/sanity_data.txt"]

xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}"
xsim tb_cfrv32_core --runall
quit
