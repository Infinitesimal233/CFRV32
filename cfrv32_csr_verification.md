# CFRV32 — CSR 模块实现与 rv32mi 官测验证

## 概述

在 rv32ui（基础整数指令 38/38 通过）的基础上，实现了完整 M-mode CSR 寄存器文件及 9 条特权指令，通过全部 5 个 rv32mi 官测。至此 CFRV32 的 RV32I 基础指令 + M-mode 特权架构均通过 riscv-tests 官方测试套件验证。

| 测试套件 | 覆盖范围 | 用例数 | 状态 |
|----------|---------|--------|------|
| rv32ui   | RV32I 基础整数指令 (37 条) | 38 文件 | ✅ 38/38 |
| rv32mi   | M-mode 特权架构 (CSR + 异常) | 5 文件 | ✅ 5/5 |
| custom   | 自编 CSR 综合测试 | 1 文件 | ✅ 1/1 |
| **合计** | | **44 文件** | **44/44** |

---

## 1. 实现内容

### 1.1 CSR 寄存器

| CSR | 地址 | 位宽 | 访问 | 用途 |
|-----|------|------|------|------|
| `mstatus` | 0x300 | 32 | RW | 状态寄存器：MIE[3]、MPIE[7]、MPP[12:11] |
| `misa` | 0x301 | 32 | RW | ISA 信息：MXL[31:30]=1(RV32) |
| `mie` | 0x304 | 32 | RW | 中断使能：MEIE[11]、MTIE[7]、MSIE[3] |
| `mtvec` | 0x305 | 32 | RW | 异常入口基址 BASE[31:2]、MODE[1:0] |
| `mscratch` | 0x340 | 32 | RW | 临时存储（上下文切换） |
| `mepc` | 0x341 | 32 | RW | 异常返回地址 |
| `mcause` | 0x342 | 32 | RW | 异常原因码 |
| `mtval` | 0x343 | 32 | RW | 异常附加值（非法指令编码等） |
| `mip` | 0x344 | 32 | RW | 中断挂起（硬件引脚 overlay） |
| `mcycle` | 0xB00 | 32 | RW | 周期计数器低 32 位 |
| `minstret` | 0xB02 | 32 | RW | 指令退休计数器低 32 位 |
| `mcycleh` | 0xB80 | 32 | RW | 周期计数器高 32 位 |
| `minstreth` | 0xB82 | 32 | RW | 指令退休计数器高 32 位 |
| `cycle` | 0xC00 | 32 | RW | mcycle 非特权只读别名 |
| `instret` | 0xC02 | 32 | RW | minstret 非特权只读别名 |
| `cycleh` | 0xC80 | 32 | RW | mcycleh 非特权只读别名 |
| `instreth` | 0xC82 | 32 | RW | minstreth 非特权只读别名 |
| `mvendorid` | 0xF11 | 32 | RO | 厂商 ID（返回 0） |
| `marchid` | 0xF12 | 32 | RO | 微架构 ID（返回 0） |
| `mimpid` | 0xF13 | 32 | RO | 实现 ID（返回 0） |
| `mhartid` | 0xF14 | 32 | RO | 硬件线程 ID（返回 0） |

### 1.2 CSR 指令

| 指令 | funct3 | 操作 | 写抑制条件 |
|------|--------|------|-----------|
| CSRRW | 001 | `csr ← rs1` | 无（rs1=x0 时写入 0） |
| CSRRS | 010 | `csr ← csr \| rs1` | rs1=x0 |
| CSRRC | 011 | `csr ← csr & ~rs1` | rs1=x0 |
| CSRRWI | 101 | `csr ← uimm` | uimm=0 |
| CSRRSI | 110 | `csr ← csr \| uimm` | uimm=0 |
| CSRRCI | 111 | `csr ← csr & ~uimm` | uimm=0 |

### 1.3 异常/中断硬件自动行为

- **ECALL/EBREAK/非法指令**：硬件自动保存 `mepc ← PC`、`mcause ← 原因码`、`mtval ← 附加值`，关全局中断（`MIE ← 0`），跳转 `mtvec`
- **MRET**：恢复 `MIE ← MPIE`，跳转 `mepc`
- **MPP WARL**：M-mode only 系统下 MPP[12:11] 恒为 2'b11，软件写入被硬件覆盖

### 1.4 新增模块信号

`cfrv32_csr.v` 对外暴露 `o_csr_illegal`——当软件访问未实现的 CSR 地址时，该信号拉高，经 `interrupt_ctrl` 触发非法指令异常（mcause=2）。

---

## 2. 官测自检机制

### 2.1 原理

riscv-tests 的每个测试文件内嵌了完整的自检逻辑，不依赖外部判定：

```
每个 TEST_CASE:
  li  TESTNUM, N          // 设置当前测试编号
  <被测指令序列>
  li  t2, <期望值>
  bne result, t2, fail    // 结果不符 → 跳 fail

全部通过 → RVTEST_PASS:
  sw  x0, -4(t0)          // 写 0 到 tohost (0x00007FFC)
  j   .                    // 死循环

任何失败 → RVTEST_FAIL:
  sw  TESTNUM, -4(t0)     // 写失败编号到 tohost
  j   .                    // 死循环
```

对于 ECALL/非法指令等**必须触发异常才算正确**的测试，逻辑反转——正常执行路径通往 fail，异常 handler 中做断言：

```asm
do_scall:
  scall                    // 触发异常
  j   fail                 // 没触发 → 失败

stvec_handler:
  csrr t0, mcause
  bne  t0, t1, fail        // mcause ≠ 预期 → 失败
  csrr t0, mepc
  la   t2, do_scall
  bne  t0, t2, fail        // mepc ≠ scall地址 → 失败
  j    pass                // 全部正确 → PASS
```

### 2.2 CFRV32 适配

#### 官方出口：ECALL → pk → exit()

官方 riscv_tests 被设计为在 Spike（RISC-V ISA 模拟器）+ pk（proxy kernel）环境下运行。Testbench 的角色由 pk 充当，测试结果通过 ECALL 系统调用传递：

```
测试 .S 文件
  │
  ├─ 全部 TEST_CASE 通过
  │     └─ RVTEST_PASS: li a7, 93; li a0, 0; ecall
  │
  └─ 某个断言失败
        └─ RVTEST_FAIL: li a7, 93; li a0, (1<<(TESTNUM-1)); ecall
                        │
                        ▼
               ECALL 触发 trap → pk 的 handler 接管
                        │
                        ├─ a7 = 93 → 识别为 SYS_exit 系统调用
                        │     ├─ a0 = 0  → exit(0) → Shell $? = 0 → PASS
                        │     └─ a0 ≠ 0  → exit(N) → Shell $? = N → FAIL
                        │
                        └─ a7 ≠ 93 → 其他 syscall (printf/open/...)
```

本质是精简版 Linux syscall：ECALL 进内核，a7 传调用号，a0 传退出码。pk 是一个轻量操作系统内核，需要 S-mode 特权、虚拟内存、ELF loader 等基础设施支持。

#### CFRV32 替换：store → tohost

CFRV32 是裸机处理器（仅 M-mode，无 S-mode，无操作系统），无法运行 pk。因此创建了自有的 `riscv_test.h` wrapper，将出口通道从"ECALL syscall"替换为"向约定地址写一个字"：

```c
// 官方（依赖 pk + ECALL syscall）:
#define RVTEST_PASS  fence; li TESTNUM, 1; li a7, 93; li a0, 0; ecall

// CFRV32 wrapper（直接内存写入）:
#define RVTEST_PASS  lui t0, 0x00008; sw x0, -4(t0); 1: j 1b;
```

Testbench 在 Verilog 侧监控地址 `0x00007FFC` 的 store 操作，捕获写入值后打印 PASS/FAIL。

#### 替换的边界：什么动了、什么没动

**没动**：所有 `.S` 测试文件中的 TEST_CASE 断言、ECALL/非法指令等特权测试、mtvec_handler 的逻辑——原封不动来自 riscv-tests 官方仓库。

**只动了**：`RVTEST_PASS`/`RVTEST_FAIL` 两个宏的展开内容——这是测试的出口信号，不是测试逻辑本身。

以 scall 测试为例：

```asm
# ── 以下是官测原文件 scall.S，完全未改动 ──
li t0, MSTATUS_MPP
csrc mstatus, t0
csrr t2, mstatus
and  t0, t0, t2
beqz t0, 1f           # MPP可清除 → 有U模式 → 期望 mcause=8
li  t1, 11            # MPP不可清除 → 无U模式 → 期望 mcause=11

do_scall:
  scall               # ← 测试自己的 ECALL，未改动
  j   fail

mtvec_handler:         # ← 测试自己的 handler，未改动
  csrr t0, mcause
  bne  t0, t1, fail   # mcause 不对 → FAIL
  csrr t0, mepc
  la   t2, do_scall
  bne  t0, t2, fail   # mepc 不对 → FAIL
  j   pass            # → 展开为 RVTEST_PASS 宏
# ── 以上全部是官测代码 ──
```

判定权始终在官测自己的断言逻辑手里：scall 是否触发、mcause 对不对、mepc 是否指向正确地址——全部由官方 `.S` 文件中 `bne` 指令判断。RVTEST_PASS 宏只在所有断言全部通过后才被展开执行。

#### 信号量对标

| | 官方 Spike + pk | CFRV32 |
| --- | --- | --- |
| 出口机制 | ECALL (trap) | Store (总线写) |
| 宿主环境 | pk (轻量 OS 内核) | Verilog testbench |
| 退出码 0 | exit(0) → Shell $?=0 | tohost=0 → testbench 打印 PASS |
| 退出码 N | exit(N) → Shell $?=N | tohost=N → testbench 打印 FAIL(code=N) |
| 语义 | 给外部环境一个退出码 | 给外部环境一个退出码 |

---

## 3. 发现与修复的 Bug

在 rv32mi 官测调试过程中发现 3 个 RTL 缺陷：

### 3.1 非特权计数器影子 CSR 缺失（zicntr 测试）

**症状**：zicntr 测试 FAIL code=2。`csrrc x0, 0xC00, x0`（读 cycle）触发非法指令异常。

**根因**：RISC-V 规范定义了非特权只读计数器别名（`cycle=0xC00`, `instret=0xC02`, `cycleh=0xC80`, `instreth=0xC82`），但 CSR 模块只实现了 M-mode 地址（`mcycle=0xB00` 等）。访问 0xC00 不在 `o_csr_illegal` 白名单中。

**修复**（[cfrv32_csr.v](CFRV32/source/cfrv32_csr.v)）：新增 4 个 CSR 地址常量，读写映射到相同底层计数器，加入白名单。

### 3.2 CSR 结果转发路径缺失（csr 测试）

**症状**：csr 测试 FAIL code=13。`csrrs a0, misa, x0` → `andi a0, a0, 32` → `beqz` 分支判断错误，F 扩展检测跳转失败，错误执行了不应执行的 case 13。

**根因**：`csrrs a0, misa, x0` 将 misa 值写入 a0，下一条指令 `andi a0, a0, 32` 需要 a0 的值。此时 CSR 指令在 EX/MEM，ALU 指令在 EX，forwardA mux 的 data2 来自 `mem_alu_result`，但 CSR 指令不产生有意义的 ALU 结果。forwarding 给出了垃圾值。

**修复**（[cfrv32_core.v:430-445](CFRV32/source/cfrv32_core.v)）：将 forwardA/B 的 data2 从 `mem_alu_result` 改为 `mem_fwd_data`（`mem_csr_sel ? mem_csr_rdata : mem_alu_result`）。

### 3.3 fetch_pc 在 pipeline flush 后错位（scall 测试）

**症状**：scall 测试 FAIL code=1。handler 检查 `mepc == do_scall地址` 失败，`mepc` 比正确值少 4 字节。

**根因**：MRET 指令触发 pipeline flush 后，`fetch_pc` 锁存的是 flush 前的旧 PC 值，但 `iram_rdata` 是从新 PC 读取的指令。导致 IF/ID 中 `id_pc` 和 `id_instr` 来自不同地址。ECALL 指令在 ID 段被检测到时，`i_exc_pc = id_pc` 指向了错误的地址。

```
flush 前:  pc = 0x78 (MRET), pc_next = 0x7c (MRET目标)
flush 后:  pc = 0x7c, 但 fetch_pc 锁存了旧值 0x78
          → IF/ID: id_pc=0x78, id_instr=地址0x7c的指令  ← 错位!
```

**修复**（[cfrv32_core.v:246-251](CFRV32/source/cfrv32_core.v)）：`pc_flush=1` 时，`fetch_pc` 取 `pc_next` 而非 `pc`，确保 flush 后 fetch_pc 与 pc 同步。

---

## 4. 测试结果

### 4.1 rv32mi 官测

```
zicntr     PASS  81 cyc   IPC=1.000
csr        PASS  101 cyc  IPC=1.000
scall      PASS  57 cyc   IPC=0.982
mcsr       PASS  32 cyc   IPC=1.000
illegal    PASS  57 cyc   IPC=1.000
```

### 4.2 完整 44 测试 IPC 统计

| 类别 | IPC 范围 | 典型值 | 说明 |
|------|---------|--------|------|
| R-type ALU | 1.000 | 1.000 | forwarding 消除 RAW |
| I-type ALU | 1.000 | 1.000 | 同上 |
| Branch | 0.987–0.991 | 0.989 | 分支 flush 2 周期 |
| Load | 0.831–0.936 | 0.897 | load-use 引入 1 周期 stall |
| Store | 0.879–0.985 | 0.959 | 少量 stall |
| CSR/M-mode | 0.982–1.000 | 1.000 | 异常/MRET 流程正确 |

### 4.3 全部测试明细

```
rv32ui (38 tests):
simple    14 cyc  IPC=1.000    lb        254 cyc IPC=0.831    sll       498 cyc IPC=1.000
add       470 cyc IPC=1.000    lbu       254 cyc IPC=0.831    slli      228 cyc IPC=1.000
addi      229 cyc IPC=1.000    lh        262 cyc IPC=0.897    slt       464 cyc IPC=1.000
and       490 cyc IPC=1.000    lhu       266 cyc IPC=0.936    slti      224 cyc IPC=1.000
andi      185 cyc IPC=1.000    lui       40 cyc  IPC=1.000    sltiu     224 cyc IPC=1.000
auipc     37 cyc  IPC=1.000    lw        268 cyc IPC=0.959    sltu      464 cyc IPC=1.000
beq       318 cyc IPC=0.987    or        493 cyc IPC=1.000    sra       517 cyc IPC=1.000
bge       354 cyc IPC=0.989    ori       192 cyc IPC=1.000    srai      243 cyc IPC=1.000
bgeu      379 cyc IPC=0.989    sb        495 cyc IPC=0.879    srl       511 cyc IPC=1.000
blt       318 cyc IPC=0.987    sh        526 cyc IPC=0.970    srli      237 cyc IPC=1.000
bltu      343 cyc IPC=0.988    sw        529 cyc IPC=0.985    sub       462 cyc IPC=1.000
bne       322 cyc IPC=0.991    xor       492 cyc IPC=1.000
jal       34 cyc  IPC=1.000    xori      194 cyc IPC=1.000
jalr      123 cyc IPC=1.000

rv32mi (5 tests):
csr       101 cyc IPC=1.000    illegal   57 cyc  IPC=1.000    zicntr    81 cyc  IPC=1.000
scall     57 cyc  IPC=0.982    mcsr      32 cyc  IPC=1.000

custom (1 test):
csr_test  113 cyc IPC=1.000
```

---

## 5. 与设计规格的对照

| 计划项 | 状态 | 验证方式 |
|--------|------|---------|
| RV32I 40+ 指令 | ✅ 37/37 | Sanity + rv32ui 官测 |
| 6 种 CSR 指令 | ✅ | rv32mi csr 官测 + zicntr 官测 |
| ECALL 异常 | ✅ | rv32mi scall 官测（mcause==11, mepc 检查） |
| 非法指令异常 | ✅ | rv32mi illegal 官测 |
| MRET 返回 | ✅ | scall 官测（ECALL → handler → MRET → 继续执行） |
| MPP WARL | ✅ | scall 官测 M-mode only 检测 |
| 64-bit 计数器 | ✅ | zicntr 官测（CSRRW/CSRRS/CSRRC/CSRRWI/CSRRSI/CSRRCI 全覆盖） |
| 只读 CSR | ✅ | mcsr 官测（mvendorid/marchid/mimpid/mhartid=0） |
| misa MXL 字段 | ✅ | csr 官测（读取 0x40000000 → MXL=1 RV32） |
| 非特权计数器别名 | ✅ | zicntr 官测（0xC00/0xC02/0xC80/0xC82） |
| CSR 地址非法检测 | ✅ | o_csr_illegal → illegal instruction trap |
| 5 级流水线 | ✅ | IPC ≈ 1.0（ALU 指令 0 stall） |
| Forwarding | ✅ | rv32ui bypass 子测试 + CSR forwarding 修复 |
| Fetch PC 对齐 | ✅ | pc_flush 时 fetch_pc 同步修复 |

### 待完成

| 项目 | 状态 |
|------|------|
| 中断（定时器/外部/软件） | CSR 寄存器已就位，interrupt_ctrl 待引脚级联调 |
| mcounteren / scounteren | 非特权测试跳过（misa bit[20]=0 → 无 U 模式） |
| FENCE / FENCE.I | 单核无 Cache，NOP 即可 |
| FPGA 上板验证 | 待完成 |
| FreeRTOS 移植 | 待完成 |
