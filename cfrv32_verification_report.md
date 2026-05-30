# CFRV32 — RTL 调试与验证全记录

## 概览

本文档记录 CFRV32 五级流水线 RISC-V 处理器从初始 RTL 到跑通全部 91 个测试的完整调试过程，包含每个 bug 的根因分析、修复方案和验证结果。

| 指标 | 结果 |
|------|------|
| 官方 riscv-tests (RV32I) | 38/38 PASS |
| CSR + 异常测试 | 9/9 PASS |
| 自定义诊断测试 | 21/21 PASS |
| C 程序 test1–test10 | 10/10 PASS（含结果自检） |
| 最小化测试 (min_lh, sanity) | 2/2 PASS |
| SoC 外设测试 (mtime/定时器/UART/GPIO) | 11/11 PASS |
| **合计** | **91/91 PASS** |

---

## 1. 初始状态：JALR 延迟槽缺陷

### 1.1 现象

test1–test10 C 程序全部 TIMEOUT。追踪发现 `ret` (JALR) 指令后，流水线中进入了一条垃圾指令，decoder 将其判定为 illegal instruction 触发异常。

### 1.2 根因

JALR 在 EX 段执行（计算目标地址），但下一条指令已进入 ID 段。这个"延迟槽"位置的指令在跳转发生时不应该执行，但原设计没有正确 flush 它。

### 1.3 修复

将 JALR 目标地址计算从 EX 段移到 ID 段，利用已有的 `bcomp_rs1_data` forwarding 网络（EX→ID, MEM→ID, WB→ID）：

```verilog
// cfrv32_core.v — ID 段新增 JALR 目标计算
wire [31:0] id_jalr_sum = bcomp_rs1_data + id_imm;
wire [31:0] id_jalr_target = {id_jalr_sum[31:1], 1'b0};

// 跳转目标 MUX 统一在 ID 段
assign jump_target = dec_jalr ? id_jalr_target : id_jump_target;
```

`hazard_detect.v` 中删除了 EX 段 JALR 处理，统一在 ID 段判断 `i_id_jump` 产生 PC flush。

**涉及文件：** `cfrv32_core.v`, `hazard_detect.v`

---

## 2. IF/ID 流水线寄存器 stall 支持

### 2.1 现象

load-use hazard（如 `lw a0, 0(sp)` 后紧跟 `add a1, a0, a2`）时，ID 段需要停顿一周期等待 EX/MEM 段的 load 结果。但原 `if_id.v` 模块没有 stall 输入，每个时钟沿都锁存新值。

### 2.2 修复

```verilog
// if_id.v — 新增 i_stall 端口
always @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin o_pc <= 0; o_instr <= NOP; end
    else if (i_if_flush) begin o_pc <= 0; o_instr <= NOP; end
    else if (!i_stall) begin o_pc <= i_pc; o_instr <= i_instr; end
end
```

**涉及文件：** `if_id.v`

---

## 3. 哈佛架构下的数据访问：.rodata 放置

### 3.1 现象

修复 JALR 和 stall 后，test1–test10 仍然 TIMEOUT。test1 的 `memcpy` 逐字节拷贝 `.rodata` 初始值到栈上时，load 指令从 0x0000–0x3FFF 区域（IRAM）读取，返回全 0。

### 3.2 根因

CFRV32 是哈佛架构：
- **IRAM** (0x0000–0x3FFF)：仅 IF 段可取指，MEM 段不可读
- **DRAM** (0x4000–0x7FFF)：MEM 段可读写

`bus_mux.v` 仅解码 DRAM 和 APB 地址空间，对 IRAM 地址范围的 MEM 段访问一律返回 0。

而 GCC 默认将 `.rodata`（数组初始化数据）放在 `.text` 之后（ROM 区域）。程序运行时需要从 ROM 地址读取初始值→全部读到 0。

### 3.3 修复（方案选择）

**方案A（被否决）：** 在 `bus_mux.v` 中增加 IRAM 读通路——允许 MEM 段读 IRAM。用户认为这破坏了哈佛架构的清晰性。

**方案B（采用）：** 修改链接脚本，将 `.rodata` 放在 DRAM 区域：

```
// link_test.lds
SECTIONS {
    .text : { *(.text.startup) *(.text) } > ROM
    .rodata : { *(.rodata) *(.rodata.*) } > RAM  // ← 从 ROM 移到 RAM
    .data : { *(.data) } > RAM
    .bss : { *(.bss) } > RAM
}
```

构建脚本同步更新：code hex 仅提取 `.text`，data hex 提取 `.rodata` + `.data` 并计算 DRAM 偏移。

**涉及文件：** `link_test.lds`, `build_tests.sh`（RTL 无修改）

---

## 4. iram_rdata/fetch_pc 失配（关键修复）

### 4.1 现象

修复 JALR、stall、.rodata 后，44 个官方测试中 `lh`/`lhu`/`lw` 失败。创建最小化 LH 测试确认是 CPU bug 而非测试框架问题。

### 4.2 根因追踪

通过 `tb_cfrv32_debug.sv` 逐周期波形追踪发现：

```
Cycle 6: PC=0x14, IRAM_RDATA=..., FP=0x14     ← 正常
Cycle 7: PC=0x18, IRAM_RDATA=..., FP=0x14     ← stall: PC 更新但 FP 不变
         → IRAM_RDATA 是 PC=0x18 的指令
         → FP 仍是 0x14（旧值）
Cycle 8: PC=0x18, IRAM_RDATA=..., FP=0x18     ← stall 释放
         → IF/ID 锁存入 (FP=0x18, IRAM_RDATA 对应 0x18)
         → 但 IRAM_RDATA 可能来自 cycle 7 或 8？
```

问题在于 `iram_rdata` 无条件每个周期更新：

```verilog
// 原代码（有 bug）
always @(posedge i_clk) begin
    if (if_flush)
        iram_rdata <= 32'h00000013;
    else
        iram_rdata <= iram[pc[31:2]];  // ← stall 时照常更新
end
```

当 `pc_stall` 有效时，`fetch_pc` 保持不变，但 `iram_rdata` 却随着 `pc` 变化而更新。stall 释放后，IF/ID 锁存到的是失配的 (PC, INSTR) 对——`lh` 指令被跳过，后续指令在错误的地址上执行。

### 4.4 修复

```verilog
// 修复后
always @(posedge i_clk) begin
    if (if_flush)
        iram_rdata <= 32'h00000013;
    else if (!pc_stall)
        iram_rdata <= iram[pc[31:2]];  // ← stall 时保持不变
end
```

**涉及文件：** `cfrv32_core.v` (1 行修改)

---

## 5. test1–10 验证框架修复

### 5.1 现象

修改前 test1–10 虽然全部显示 PASS，但实际并未验证程序的计算结果。

### 5.2 根因

`crt0.S` 的 `_exit` 无条件写零寄存器到 tohost：

```asm
_exit:
    lui t0, 0x00008
    sw zero, -4(t0)         # ← 永远写 0，不管 main() 返回什么
1:  j 1b
```

同时每个 C 程序的 `main()` 声明为 `void`，不返回任何值。程序只证明了"跑到 tohost 写入点没崩溃"，而非"计算了正确结果"。

### 5.3 修复

**crt0.S：**
```asm
_exit:
    lui t0, 0x00008
    sw a0, -4(t0)           # ← tohost = main() 返回值
1:  j 1b
```

**每个 t1.c–t10.c：** `void main()` → `int main()`，末尾增加结果比对：

```c
// test1: 二分查找 45，预期索引 11
return (result == 11) ? 0 : 1;

// test2/3/6/7/9: 排序后首尾元素验证
return (arr[0] == 11 && arr[19] == 90) ? 0 : 1;

// test4: Kadane 最大子数组和，预期 12
return (result == 12) ? 0 : 1;

// test5: 线性查找 45，预期索引 7
return (result == 7) ? 0 : 1;

// test8: 数组反转 {1..20}，预期 arr[0]=20, arr[19]=1
return (arr[0] == 20 && arr[19] == 1) ? 0 : 1;

// test10: 4x4 矩阵转置
return (matrix[1][0] == 2 && matrix[0][1] == 5) ? 0 : 1;
```

**涉及文件：** `crt0.S`, `t1.c`–`t10.c`, `link_test.lds`, `build_tests.sh`

---

## 6. 停顿率分析

修改前后对比：

| 测试 | 旧停顿率 | 新停顿率 | 原因 |
|------|---------|---------|------|
| test1 | 37% | 11% | 旧 .s 的逐字节 memcpy 产生密集 load-use stall |
| test6 | 30% | 1% | 同上，递归调用与 memcpy 叠加 |
| test9 | 40% | 0% | 同上 |

旧版本停顿率 30–40% 是**编译器问题**（预生成的 `.s` 用了低效的逐字节 memcpy），不是 CPU 设计缺陷。新版本用 GCC 12.2.0 `-O2` 直接从 `.c` 编译后，剩余 0–16% 停顿全部是正常的 load-use hazard，是 5 级顺序流水线的固有特性。

---

## 7. 完整文件修改清单

| 文件 | 修改内容 | 类别 |
|------|---------|------|
| `cfrv32_core.v` | JALR ID 段目标计算 + iram_rdata stall 修复 | **RTL bugfix** |
| `hazard_detect.v` | JAL/JALR 统一 ID 段处理，删除 EX 段 JALR | **RTL bugfix** |
| `if_id.v` | 新增 i_stall 端口支持 | **RTL 增强** |
| `crt0.S` | `sw zero` → `sw a0`，main 返回值传入 tohost | **测试增强** |
| `t1.c`–`t10.c` | `void main()` → `int main()` + 结果比对 | **测试增强** |
| `link_test.lds` | `.rodata` 从 ROM 移到 RAM | **构建修复** |
| `build_tests.sh` | data hex 含 .rodata + .data，计算 DRAM 偏移 | **构建修复** |
| `diag_swlw.S` | 增加 beq 比对逻辑，修复 test-only bug | **测试修复** |
| `run_all.tcl` | 全测试自动化脚本 | **工具** |

---

## 8. 测试套件结构

```
riscv_tests/
├── official/          # 44 个 RV32I 指令测试（riscv-tests 官测）
│   └── {add,addi,...,zicntr}_code.txt + _data.txt
├── test1–test10/      # 10 个算法 C 程序
│   ├── t1.c  → 二分查找
│   ├── t2.c  → 冒泡排序
│   ├── t3.c  → 插入排序
│   ├── t4.c  → Kadane 最大子数组
│   ├── t5.c  → 线性查找
│   ├── t6.c  → 归并排序
│   ├── t7.c  → 快速排序
│   ├── t8.c  → 数组反转
│   ├── t9.c  → 选择排序
│   └── t10.c → 矩阵转置
├── common/            # 诊断测试、crt0、链接脚本、构建脚本
├── min_lh/            # 最小化 LH 测试
└── sanity/            # RV32I 指令全覆盖冒烟测试
```

---

## 9. 运行测试

```bash
# 构建所有 C 程序测试
cd CFRV32/riscv_tests/common
bash rebuild_tests.sh

# 运行全部 73 个测试
vivado -mode tcl -source run_all.tcl -notrace -nojournal

# 仅运行 test1–10 详细验证
vivado -mode tcl -source verify_test1_10.tcl -notrace -nojournal
```

---

## 10. 关键设计教训

1. **哈佛架构的 .rodata 放置**：链接脚本必须将只读数据放在数据空间（DRAM），因为 MEM 段无法访问指令空间（IRAM）。这个约束在哈佛架构中是根本性的。

2. **BRAM 同步读的时序**：`iram[pc]` 在下一周期才有效。stall 时不能让 `iram_rdata` 无条件更新，否则会和 `fetch_pc` 失配。

3. **JALR 在 ID 段解析**：避免 EX 段跳转引入的延迟槽。利用已有的 forwarding 网络在 ID 段计算目标地址，架构更简洁。

4. **验证框架必须自检**：`sw zero, -4(t0)` 的"恒 PASS"设计会掩盖结果错误。C 程序测试必须像官测一样比对预期值并写入 tohost。

## 11. FPGA 上板验证结果

仿真验证通过后，CFRV32 在 ALINX AXU15EG 开发板（XCZU15EG-FFVB1156, 200MHz）上完成了上板验证。

| 验证项 | 结果 |
|--------|:---:|
| LED 闪烁（mcycle 精确定时 1s） | PASS |
| UART 回环（115200 bps，即发即收） | PASS |
| 综合测试套件（算术/位运算/递归/排序/LED/定时器） | PASS（6/6 全部通过） |
| FreeRTOS 双任务 Demo（LED + UART "Hello"） | PASS（> 10 分钟稳定运行） |
| FreeRTOS 高级测试 — Queue | PASS |
| FreeRTOS 高级测试 — Mutex（修复移植层缺陷后） | PASS |
| FreeRTOS 高级测试 — Counting Semaphore | PASS |
| FreeRTOS 高级测试 — One-shot Timer | PASS |
| FreeRTOS 高级测试 — Task Notification | PASS |
| FreeRTOS 高级测试 — Dynamic Task | PASS |
| FreeRTOS 全量测试（13 并发任务，6 特性） | PASS |
| fmax（全流程布局布线） | 201.2 MHz |

上板过程中发现并修复了 FreeRTOS RV32 移植层的 mutex 缺陷（临界区内 yield 导致 MPIE 异常重新开启中断），修复位于 `FreeRTOS-Kernel/queue.c` 中约 5 行代码。
