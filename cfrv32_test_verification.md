# CFRV32 — 测试验证文档

## 概述

CFRV32 采用两层测试策略：

| 层级 | 测试套件 | 覆盖范围 | 用例数 | 状态 |
|------|---------|---------|--------|------|
| **L1 — Sanity** | 自编自检汇编测试 | 37 条基础指令（单用例/指令） | 31 组 | ✅ 31/31 通过 |
| **L2 — Official** | riscv-tests 官测 (rv32ui) | 37 条基础指令（多 corner case + bypass） | 38 个文件 | ✅ 38/38 通过 |

两层共用同一个 tohost 自检机制：测试通过时向地址 `0x00007FFC` 写入 `0`，失败时写入错误编号。Testbench 监控该地址写入，打印 PASS/FAIL。

---

## 1. 测试环境

### 1.1 工具链

| 组件 | 路径 | 版本 |
|------|------|------|
| RISC-V GCC | `CFRV32/riscv_mini_gcc/bin/riscv-none-embed-gcc` | 8.2.0 |
| RISC-V objcopy | `CFRV32/riscv_mini_gcc/bin/riscv-none-embed-objcopy` | 8.2.0 |
| Vivado XSim | `C:/Xilinx/Vivado/2023.2/bin/xsim` | 2023.2 |
| Perl | 系统自带 | — |

### 1.2 文件结构

```
CFRV32/
├── source/                          # RTL 源码
│   ├── cfrv32_core.v                # 顶层核心
│   ├── decoder.v, alu.v, ...        # 各模块
│   └── ...
├── testbench/
│   └── tb_cfrv32_core.sv            # 通用 testbench（参数化切换测试）
├── riscv_tests/
│   ├── sanity/                      # L1: 自编测试
│   │   ├── rv32i_sanity.S           # 汇编源文件
│   │   ├── link.lds                 # 链接脚本
│   │   ├── build.sh                 # 编译脚本
│   │   ├── sanity_code.txt          # 生成的 hex 文件
│   │   └── sanity_data.txt
│   └── official/                    # L2: 官测
│       ├── riscv_test.h             # CFRV32 测试环境 wrapper
│       ├── link.lds                 # 链接脚本（继承 sanity）
│       ├── build_all.sh             # 编译脚本（批量）
│       ├── run_one.tcl              # 单次仿真
│       ├── run_all.tcl              # 批量仿真
│       └── {test}_code.txt          # 38 个 hex 文件
└── riscv-tests/                     # riscv-tests 官测上游仓库
    ├── isa/rv32ui/                   # RV32UI 测试源文件
    ├── isa/rv64ui/                   # 实际测试逻辑（被 rv32ui 引用）
    └── isa/macros/scalar/
        └── test_macros.h            # TEST_RR_OP / TEST_IMM_OP 等宏
```

### 1.3 内存映射

```
0x00000000  ┌──────────┐
            │  IRAM    │  16KB (4096 × 32bit)
            │  .text   │  编译时放这里
0x00004000  ├──────────┤
            │  DRAM    │  16KB (4096 × 32bit)
            │  .data   │  编译时放这里
            │  stack   │  sp = 0x00007FF0
0x00007FFC  │  tohost  │  自检结果写入地址
0x00008000  └──────────┘
```

---

## 2. L1 — Sanity Test

### 2.1 设计思路

自编一个汇编文件 `rv32i_sanity.S`，按编号顺序测试每条 RV32I 指令。每条测试用 `x31` 记录当前编号，执行目标指令后立即比对结果。比对失败则跳 `fail`，向 tohost 写入 `x31`（错误码）；全部通过则跳 `pass`，写入 `0`。

```asm
# 每条测试的模式：
li x31, N               # 设置错误编号 = N
li x1, <operand1>
li x2, <operand2>
<instruction under test>
li x4, <expected_result>
bne x3, x4, fail        # 结果不匹配 → 失败

# ...

pass:
    li x1, 0
    sw x1, 0x7FFC(x0)   # tohost ← 0 (PASS)
    j dead_loop

fail:
    sw x31, 0x7FFC(x0)  # tohost ← error_code (FAIL)
    j dead_loop
```

### 2.2 覆盖指令

31 组测试覆盖 37 条基础 RV32I 指令（部分测试组含多条指令）：

| 类别 | 指令 | 数量 |
|------|------|------|
| R-type | ADD, SUB, AND, OR, XOR, SLL, SRL, SRA, SLT, SLTU | 10 |
| I-type ALU | ADDI, ANDI, ORI, XORI, SLLI, SRLI, SRAI, SLTI, SLTIU | 9 |
| Load | LW, LH, LHU, LB, LBU | 5 |
| Store | SW, SH, SB | 3 |
| Branch | BEQ, BNE, BLT, BGE, BLTU, BGEU | 6 |
| Jump | JAL, JALR | 2 |
| Upper-imm | LUI, AUIPC | 2 |
| **合计** | | **37** |

未覆盖（需 CSR 支持）：ECALL, EBREAK, MRET, CSRRW, CSRRS, CSRRC, CSRRWI, CSRRSI, CSRRCI, FENCE, FENCE.I（共 10 条）。

### 2.3 运行方式

```bash
# 编译
cd CFRV32/riscv_tests/sanity && bash build.sh

# 仿真
cd CFRV32/testbench
xvlog -sv ../source/*.v tb_cfrv32_core.sv
xelab tb_cfrv32_core \
    -generic_top "CODE_HEX=.../sanity_code.txt" \
    -generic_top "DATA_HEX=.../sanity_data.txt" \
    --timescale 1ns/1ps
xsim tb_cfrv32_core --runall
```

### 2.4 结果

```
TOHOST: write detected at cycle 239
TOHOST: value = 0x00000000 (0)
TOHOST: *** TEST PASSED (self-reported) ***
Total cycles   = 239
Instructions   = 225
Stall cycles   = 4 (1%)
IPC            ≈ 0.94
```

---

## 3. L2 — Official riscv-tests

### 3.1 适配方案

riscv-tests 官测使用 ECALL 指令进行 pass/fail 信号传递，依赖 CSR 寄存器（`mcause`, `mepc`, `mtvec`）。CFRV32 尚未实现 CSR 模块，因此需要替换测试环境。

创建 `CFRV32/riscv_tests/official/riscv_test.h` 作为官测环境 wrapper，将所有变体宏（`RVTEST_RV32U`, `RVTEST_RV64U` 等）映射为空 init 宏，用直接内存写入替代 ECALL：

```asm
// 官测原版 (env/p/riscv_test.h):
#define RVTEST_PASS    fence; li TESTNUM, 1; li a7, 93; li a0, 0; ecall
#define RVTEST_FAIL    fence; 1: beqz TESTNUM, 1b; sll TESTNUM, TESTNUM, 1; ...

// CFRV32 wrapper:
#define RVTEST_PASS    lui t0, 0x00008; sw x0, -4(t0); 1: j 1b;
#define RVTEST_FAIL    1: beqz TESTNUM, 1b; lui t0, 0x00008; sw TESTNUM, -4(t0); 2: j 2b;
```

`TESTNUM` 使用 `x31`（与 test_macros 不冲突），tohost 地址保持 `0x00007FFC`。

### 3.2 测试规模

每个指令测试包含完整的 corner case 覆盖，以 ADD 为例：

```asm
// 算术边界
TEST_RR_OP( 2,  add, 0x00000000, 0x00000000, 0x00000000 );
TEST_RR_OP( 3,  add, 0x00000002, 0x00000001, 0x00000001 );
TEST_RR_OP(14,  add, 0x00000000, 0xffffffff, 0x00000001 );   // 溢出回绕
TEST_RR_OP(16,  add, 0x80000000, 0x00000001, 0x7fffffff );   // 最大→最小

// 源/目标寄存器重叠
TEST_RR_SRC1_EQ_DEST( 17, add, 24, 13, 11 );  // rs1 == rd
TEST_RR_SRC2_EQ_DEST( 18, add, 25, 14, 11 );  // rs2 == rd
TEST_RR_SRC12_EQ_DEST( 19, add, 26, 13 );      // rs1 == rs2 == rd

// Bypassing（forwarding 压力测试）
TEST_RR_DEST_BYPASS( 20, 0, add, ... );  // 0 nop 绕过
TEST_RR_DEST_BYPASS( 21, 1, add, ... );  // 1 nop 绕过
TEST_RR_DEST_BYPASS( 22, 2, add, ... );  // 2 nop 绕过
TEST_RR_SRC12_BYPASS( 23, 0, 0, add, ... );  // 源操作数绕过
// ... 共 38 个子测试
```

单个测试文件平均 30-40 个子用例，38 个测试文件总计约 1000+ 个 sub-test。

### 3.3 运行

```bash
# 1. 编译全部（gcc → ELF → hex）
cd CFRV32/riscv_tests/official && bash build_all.sh

# 2. 编译 RTL（一次性）
cd CFRV32/testbench && xvlog -sv ../source/*.v tb_cfrv32_core.sv

# 3. 跑单个
vivado -mode tcl -source ../riscv_tests/official/run_one.tcl -tclargs add

# 4. 跑全部（约 5 分钟）
vivado -mode tcl -source ../riscv_tests/official/run_all.tcl
```

### 3.4 结果

**38/38 全部通过**

| 测试 | 周期 | | 测试 | 周期 | | 测试 | 周期 |
|------|------|------|------|------|------|------|------|
| simple | 8 | | add | 464 | | addi | 223 |
| and | 484 | | andi | 179 | | auipc | 31 |
| beq | 312 | | bge | 348 | | bgeu | 373 |
| blt | 312 | | bltu | 337 | | bne | 316 |
| jal | 28 | | jalr | 117 | | lb | 248 |
| lbu | 248 | | lh | 256 | | lhu | 260 |
| lui | 34 | | lw | 262 | | or | 487 |
| ori | 186 | | sb | 489 | | sh | 520 |
| sll | 492 | | slli | 222 | | slt | 458 |
| slti | 218 | | sltiu | 218 | | sltu | 458 |
| sra | 511 | | srai | 237 | | srl | 505 |
| srli | 231 | | sub | 456 | | sw | 523 |
| xor | 486 | | xori | 188 | | | |

IPC 统计：大部分测试 0 stall cycles，IPC ≈ 1.0（5 级标量流水线理论峰值）。

---

## 4. Bug 修复记录

### 4.1 同步 BRAM flush（JALR 跳转偏差）

**症状：** Sanity Test 31（JALR）失败，tohost 写入错误码 31。JALR 执行后 `j fail` 指令渗入流水线。

**根因：** 同步 BRAM（1 周期读延迟）导致 `iram_rdata` 是寄存器输出。当 `if_flush=1` 清除 IF/ID 时，取指阶段的指令刚好到达 `iram_rdata`。下一个周期 `if_flush=0`，IF/ID 加载该过期指令。

```
周期 N:   if_flush=1, IF/ID←NOP, IRAM 读 PC_flush → iram_rdata
周期 N+1: if_flush=0, IF/ID←iram_rdata (过期指令!) ← Bug
```

**修复：** 在 [cfrv32_core.v:230-237] 添加 NOP 直写逻辑：

```verilog
always @(posedge i_clk) begin
    if (if_flush)
        iram_rdata <= 32'h00000013;  // NOP (addi x0, x0, 0)
    else
        iram_rdata <= iram[pc[31:2]];
end
```

**影响范围：** 所有 flush 源（JALR EX-stage、JAL ID-stage、branch-taken、异常、MRET）。

### 4.2 tohost 检测不可靠

**症状：** Testbench 的 `fork-join` + `disable fork` 在 XSim 中无法可靠终止仿真进程。

**修复：** 用 `while` 循环替代 `fork-join`，新增 debug 输出端口（`o_dbg_mem_wr`, `o_dbg_mem_addr`, `o_dbg_mem_wdata`）替代 `$hierarchical_path`，后者在 XSim 中不可用。

**修改文件：**
- [cfrv32_core.v] — 新增 3 个 debug output port
- [tb_cfrv32_core.sv] — `while` 循环 + `@(posedge clk)` 检测 tohost 写入

### 4.3 build.sh 的 Python 依赖

**症状：** 系统无 Python3，hex 提取步骤失败。

**修复：** 用 `perl -e '... unpack("V", ...) ...'` 替代 Python3 的 `struct.unpack`。

### 4.4 MSYS2 参数传递

**症状：** Bash 调用 `xelab -generic_top "CODE_HEX=d:/..."` 时，`=` 被 MSYS2 剥离，导致参数拆分为 `CODE_HEX d:/...`。

**修复：** 通过 Vivado Tcl shell 调用 `exec xelab`，Tcl 的 `exec` 使用 `CreateProcess` 直接传参，绕过 MSYS2 参数转换。

---

## 5. 与 Design Spec 的对照

| 计划项 | 状态 | 验证方式 |
|--------|------|---------|
| RV32I 40+ 指令 | ✅ 37/37 通过 | Sanity + Official 两层测试 |
| 5 级流水线 | ✅ IPC ≈ 1.0 | 各测试 stall cycles ≈ 0 |
| Forwarding | ✅ bypass 子测试通过 | TEST_RR_DEST_BYPASS 系列 |
| Load-use stall | ✅ 6 stall cycles (LW 测试) | 波形 + 测试统计 |
| 哈佛架构 | ✅ IF / MEM 独立访存 | LW/SW 测试通过 |
| AHB-Lite 总线 | ✅ 内存访问正确 | SB/SH/SW → LB/LH/LW 回读 |
| JALR flush | ✅ 修复并验证 | Test 31 / jalr 测试 |

### 待完成

| 项目 | 状态 |
|------|------|
| CSR 模块 (mstatus/mtvec/mepc/...) | 未实现 |
| ECALL/EBREAK/MRET 指令 | 依赖 CSR |
| 定时器/外部中断 | 依赖 CSR |
| FENCE / FENCE.I | 单核无 Cache，NOP 即可 |
| riscv-tests rv32mi (M-mode 特权) | 依赖 CSR |
| FPGA 上板验证 | 待完成 |
| FreeRTOS 移植 | 待完成 |

---

## 6. 快速参考

### 6.1 切换到 L1 (sanity) 测试

```bash
cd CFRV32/testbench && xvlog -sv ../source/*.v tb_cfrv32_core.sv
xelab tb_cfrv32_core \
    -generic_top "CODE_HEX=d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/sanity/sanity_code.txt" \
    -generic_top "DATA_HEX=d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/sanity/sanity_data.txt" \
    --timescale 1ns/1ps
xsim tb_cfrv32_core --runall
```

### 6.2 切换到 L2 (official) 测试

```bash
cd CFRV32/riscv_tests/official && bash build_all.sh    # 编译（首次）
cd CFRV32/testbench && xvlog -sv ../source/*.v tb_cfrv32_core.sv
vivado -mode tcl -source ../riscv_tests/official/run_all.tcl
```

### 6.3 新增指令测试

在 L2 框架下增加新测试：
1. 修改 `CFRV32/riscv_tests/official/build_all.sh` 的 `ALL_TESTS` 列表
2. 确保 `riscv-tests/isa/rv32ui/<test>.S` 存在
3. 重新 `bash build_all.sh <test>`
4. 运行 `vivado -mode tcl -source run_one.tcl -tclargs <test>`
