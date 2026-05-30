@echo off
cd /d "%~dp0"
xelab tb_cfrv32_soc -generic_top CODE_HEX=../freertos/code.hex -generic_top DATA_HEX=../freertos/data.hex --timescale 1ns/1ps
xsim tb_cfrv32_soc --runall
