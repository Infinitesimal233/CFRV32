// =============================================================================
// CFRV32 — Testbench 使用说明
//
// 目录结构:
//   CFRV32/
//     riscv_tests/            测试用例 (test1 ~ test10)
//     testbench/
//       tb_cfrv32_core.sv     通用 testbench (参数化切换测试)
//       README.md             本文件
//
// =============================================================================
// 快速开始
// =============================================================================
//
// 用 ModelSim / Questa (推荐):
//
//   1. 打开终端, cd 到 CFRV32/testbench/
//
//   2. 编译所有源文件:
//        vlib work
//        vlog ../source/*.v tb_cfrv32_core.sv
//
//   3. 运行仿真 (test1):
//        vsim -c tb_cfrv32_core -gCODE_HEX=../riscv_tests/test1/T1code.txt -gDATA_HEX=../riscv_tests/test1/T1data.txt -do "run -all"
//
//   4. 查看波形:
//        vsim -gui tb_cfrv32_core -gCODE_HEX=... -do "log -r /*; run -all"
//        然后用 gtkwave dump.vcd
//
// 用 Vivado XSim:
//
//   1. cd CFRV32/testbench/
//   2. xvlog ../source/*.v tb_cfrv32_core.sv
//   3. xelab tb_cfrv32_core -generic_top "CODE_HEX=..."
//   4. xsim tb_cfrv32_core --runall
//
// 用 Icarus Verilog (开源):
//
//   1. cd CFRV32/testbench/
//   2. iverilog -o tb.vvp ../source/*.v tb_cfrv32_core.sv
//   3. vvp tb.vvp
//   4. gtkwave dump.vcd
//
// =============================================================================
// 切换测试用例
// =============================================================================
//
// 修改 CODE_HEX 和 DATA_HEX 参数即可:
//
//   test1 (二分查找):  -gCODE_HEX=../riscv_tests/test1/T1code.txt  -gDATA_HEX=../riscv_tests/test1/T1data.txt
//   test2 (冒泡排序):  -gCODE_HEX=../riscv_tests/test2/T2code.txt  -gDATA_HEX=../riscv_tests/test2/T2data.txt
//   test3 (插入排序):  -gCODE_HEX=../riscv_tests/test3/T3code.txt  -gDATA_HEX=../riscv_tests/test3/T3data.txt
//   test4 (最大子数组):-gCODE_HEX=../riscv_tests/test4/T4code.txt  -gDATA_HEX=../riscv_tests/test4/T4data.txt
//   test5 (线性查找):  -gCODE_HEX=../riscv_tests/test5/T5code.txt  -gDATA_HEX=../riscv_tests/test5/T5data.txt
//   test6 (归并排序):  -gCODE_HEX=../riscv_tests/test6/T6code.txt  -gDATA_HEX=../riscv_tests/test6/T6data.txt
//   test7 (快速排序):  -gCODE_HEX=../riscv_tests/test7/T7code.txt  -gDATA_HEX=../riscv_tests/test7/T7data.txt
//   test8 (数组反转):  -gCODE_HEX=../riscv_tests/test8/T8code.txt  -gDATA_HEX=../riscv_tests/test8/T8data.txt
//   test9 (选择排序):  -gCODE_HEX=../riscv_tests/test9/T9code.txt  -gDATA_HEX=../riscv_tests/test9/T9data.txt
//   test10(矩阵转置): -gCODE_HEX=../riscv_tests/test10/T10code.txt -gDATA_HEX=../riscv_tests/test10/T10data.txt
//
// =============================================================================
// 地址映射注意事项
// =============================================================================
//
// TNassembly.txt 中代码地址从 0x00003000 开始, 但 hex 文件加载到 IRAM[0]
// (对应 CPU 地址 0x00000000)。PC 相对跳转 (auipc+jalr, branch) 与加载
// 地址无关, 可以正常工作。
//
// 但数据地址使用 lui 指令生成绝对地址, 若链接时 .rodata 地址与加载地址
// 不一致, 数据访问可能出错。需要通过仿真波形确认 memcpy 的源地址指向
// 正确的数据。如果数据地址不对, 需要调整链接脚本或 hex 提取流程。
//
// =============================================================================
// 判定标准
// =============================================================================
//
// PASS: 核心正常执行 ≥ MIN_INSNS 条指令, 无死锁, 超时前持续运行
// FAIL: 指令数不足 (MIN_INSNS) 或 PC 长时间卡死 (STUCK_THRESHOLD 周期)
//
// 注: 测试程序没有自检逻辑, 会在 main() 结束后通过 ret 重新进入 main()。
// 因此 PASS 只表示流水线未卡死, 不保证算法结果正确。正确性需要看波形
// 或加自检代码验证。
//
// =============================================================================
// 推荐验证顺序
// =============================================================================
//
// test5 (线性查找) → 基础流水线
// test1 (二分查找) → 分支跳转
// test8 (数组反转) → load/store
// test2 (冒泡排序) → 嵌套循环
// test6 (归并排序) → 递归 (jal/jalr)
// test10(矩阵转置) → 二维寻址
//
// =============================================================================
