# CFRV32 — 5 级流水线 RISC-V 处理器

CFRV32 是一个自研的 **RISC-V 处理器软核**，采用经典 **5 级流水线**（IF → ID → EX → MEM → WB），哈佛架构，支持 **RV32I 完整指令集**（40+ 指令）、**M-mode 特权架构**（CSR + 中断/异常）和 **AHB-Lite / APB 总线**。适合想学习 RISC-V 处理器微架构的 FPGA 爱好者、嵌入式开发者以及计算机体系结构方向的学生。

已在 ALINX AXU15EG 开发板（XCZU15EG-FFVB1156, 200MHz）上完成完整验证；**没有 FPGA 板也可在 Vivado XSim 中仿真运行**。

## 特性

| 类别 | 详情 |
|------|------|
| **ISA** | RV32I（完整 40+ 条指令） |
| **流水线** | 5 级（IF / ID / EX / MEM / WB），数据 forwarding + 分支预测 |
| **寄存器** | 32 × 32-bit |
| **特权架构** | M-mode CSR（mstatus / mtvec / mepc / mcause / mtval / mie / mip / mscratch） |
| **总线** | AHB-Lite Master（IRAM / DRAM 各独立端口）+ APB Bridge |
| **外设** | GPIO / UART / Machine Timer（mtime/mtimecmp） |
| **中断** | 定时器中断 + 外部中断 + ECALL/EBREAK/MRET |
| **FPGA 频率** | 200 MHz（全流程布局布线后 fmax = 201.2 MHz） |
| **RTOS** | 支持 FreeRTOS V10.6.2（6 项内核特性全部验证通过） |

## 项目结构

```
CFRV32/
├── source/          # RTL 源码（29 个 Verilog 文件）
│   ├── cfrv32_core.v        CPU 核顶层
│   ├── cfrv32_soc.v         SoC 顶层（CPU + 总线 + 外设）
│   ├── cfrv32_fpga_top.v    FPGA 顶层 wrapper
│   ├── cfrv32_csr.v         M-mode CSR 寄存器
│   ├── ahb_master.v         AHB-Lite Master 接口
│   ├── apb_bridge.v         AHB-to-APB 桥
│   ├── apb_gpio.v / apb_uart.v / apb_mtime.v    APB 外设
│   └── ...                  各流水段与总线模块
├── xdc/             # FPGA 引脚约束文件（AXU15EG）
├── my_soft/         # 裸机 C 程序开发环境（双击 build.bat 编译）
├── freertos/        # FreeRTOS 移植与测试程序
├── riscv_tests/     # 自动化测试框架（91 项测试）
├── riscv-tests/     # RISC-V 官方测试套件
├── sim/             # 仿真 testbench
├── testbench/       # 仿真基础设施
├── riscv_mini_gcc/  # RISC-V GCC 工具链（Windows 零配置）
├── make_tool/       # GNU Make（Windows 零配置）
├── python_bag/      # Python 运行时（Windows 零配置）
└── *.md             # 设计文档与验证报告
```

## 快速开始

> **环境要求**：Windows 10/11 + Vivado 2023.2 及以上。项目自带 RISC-V GCC 工具链、GNU Make 和 Python 运行时，**无需额外安装任何开发环境**。

### 编译 C 程序

在 Windows 资源管理器中打开 `CFRV32\my_soft\`，**双击 `build.bat`**，自动生成 `code.hex` 和 `data.hex`。

> 仿真和上板对 `main.c` 的写法要求不同——仿真用 `return 0` 结束，上板用 `while(1)` 死循环。项目 `main.c` 中已保留多个版本，切换只需修改一行 `#if 0`。详见 [my_soft/tutorial.md](my_soft/tutorial.md)。

### 仿真运行（无需 FPGA）

双击 `my_soft\run_sim.bat`，自动在 Vivado XSim 中编译全部 RTL 并运行 SoC 级仿真。仿真通过时会输出 `TEST PASSED`。

### FPGA 上板

项目默认以 **ALINX AXU15EG**（XCZU15EG-FFVB1156, 200MHz）为目标板卡。

1. Vivado 新建工程，Part 选 `xczu15eg-ffvb1156-2-i`
2. 添加 `source\` 下全部 `.v` 文件
3. 添加 `xdc\axu15eg_board.xdc`
4. 将 `code.hex` 和 `data.hex` 拷贝到工程根目录（`.xpr` 文件所在位置）
5. 配置 `pre.tcl`（详见 [cfrv32_fpga_deploy_guide.md](cfrv32_fpga_deploy_guide.md)）
6. Run Synthesis → Run Implementation → Generate Bitstream

> 若使用其他 FPGA 型号或开发板，只需替换 `xdc\` 下的约束文件（引脚、时钟、IO 标准），RTL 源码无需任何修改。不同 FPGA 的综合/实现结果和 fmax 可能不同，必要时需调整时钟频率约束以及 `cfrv32_fpga_top.v` 中的 `CLK_FREQ` 参数（影响 UART 波特率和 mtime 计数速度）。

## 验证结果

| 类别 | 结果 |
|------|:---:|
| RISC-V 官测 (rv32ui) | 38/38 PASS |
| CSR + 异常测试 | 9/9 PASS |
| 自定义诊断测试 | 21/21 PASS |
| C 程序测试 | 10/10 PASS |
| 最小化与 sanity 测试 | 2/2 PASS |
| SoC 外设测试 | 11/11 PASS |
| **仿真合计** | **91/91 PASS** |
| LED 闪烁 | PASS |
| UART 回环 | PASS |
| FreeRTOS 双任务 Demo | PASS（> 10 分钟稳定） |
| FreeRTOS 6 项内核特性 | PASS（全量 13 个并发任务） |

## 文档

| 文档 | 内容 |
|------|------|
| [cfrv32_design_spec.md](cfrv32_design_spec.md) | 设计规格与架构说明 |
| [cfrv32_fmax_optimization.md](cfrv32_fmax_optimization.md) | fmax 优化历程（120 → 201 MHz） |
| [cfrv32_fpga_deploy_guide.md](cfrv32_fpga_deploy_guide.md) | FPGA 上板部署教程 |
| [cfrv32_verification_report.md](cfrv32_verification_report.md) | RTL 调试与验证全记录 |
| [cfrv32_known_issues.md](cfrv32_known_issues.md) | 已知问题与风险清单 |
| [BUGLOG.md](BUGLOG.md) | Bug 修复记录 |
| [my_soft/tutorial.md](my_soft/tutorial.md) | C 程序开发教程 |
| [freertos/tutorial.md](freertos/tutorial.md) | FreeRTOS 移植与测试教程 |

## 致谢

- **MAX_RISCV** 开源项目（https://gitee.com/sunxiang_git/max_-riscv）提供了 Windows 环境下零配置的 RISC-V GCC 工具链和 Python 运行时
- **ALINX** AXU15EG 开发板参考设计提供了 FPGA 约束文件起点
- **FreeRTOS-Kernel** V10.6.2（https://github.com/FreeRTOS/FreeRTOS-Kernel）提供了 RTOS 内核和 RISC-V 移植层
- **riscv-tests**（https://github.com/riscv-software-src/riscv-tests）提供了指令级验证基准
- **PicoRV32** 和 **CK_riscv** 的设计为架构决策提供了参考
