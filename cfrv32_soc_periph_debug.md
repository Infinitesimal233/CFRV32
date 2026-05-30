# CFRV32 — SoC 外设测试调试与修复

## Context

`cfrv32_soc` 顶层集成完成后，SoC 外设自检测试（`soc_periph_code.txt`）失败。软件写入 `MTIMECMP_LO + MTIMECMP_HI` 清零定时器中断后，读 CSR `mip` 检查 MTIP bit，发现 MTIP 仍为 1（中断未清除），跳转到 `fail_mtip_stuck` 标签，`tohost = 1`。

本文档记录该 bug 的根因分析、修复方案及全量回归验证结果。

---

## 1. 失效场景

### 1.1 测试指令序列

```
li   t2, 0x10000200       # MTIME base address
sw   x0, 0(t2)            # I5: write MTIMECMP_LO (value=0, buffered)
sw   x0, 4(t2)            # I6: write MTIMECMP_HI (value=0, commits both)
csrrw x0, mip, x0         # I7: read MIP, check MTIP cleared
bnez ..., fail_mtip_stuck  # branch if MTIP still set
```

### 1.2 硬件行为链

1. I5 (sw x0,0(t2)) 进入 MEM 段 → AHB Master 启动 APB 写事务（2 cycle SETUP→ACCESS）→ `mtimecmp_lo_buf` 锁存 0
2. I6 (sw x0,4(t2)) 需要进入 MEM 段 → 启动第二次 AHB 写 → 写 `mtimecmp_hi`，硬件原子提交 mtimecmp_lo + mtimecmp_hi
3. APB 外设 mtimecmp 更新 → `o_irq = (mtime >= 0) && (0 != 0)` = **0** → 中断清除
4. I7 (csrrw) 读 CSR `mip` → MTIP bit 应变为 0 → 测试通过

### 1.3 失败现象

```
TOHOST: value = 0x00000001 (1)
TOHOST: *** TEST FAILED ***
Final PC       = 0x00000174    ← fail_mtip_stuck
```

I6 的 AHB 写事务从未在总线上出现——`[AHB] WRITE addr=10000208` 这条 trace 缺失。I6 在到达 MEM 段之前被销毁。

---

## 2. 根因分析

### 2.1 关键信号链路

[cfrv32_core.v](source/cfrv32_core.v) 中的 APB CSR 冒险检测：

```verilog
wire ex_apb_wr  = ex_mem_wr && (ex_alu_result[31:12] == 20'h10000);   // (1)
wire mem_apb_wr = mem_mem_wr && bus_sel_apb;                          // (2)
wire apb_csr_hazard = (mem_apb_wr || ex_apb_wr) && dec_csr_sel;       // (3)

assign id_flush = hzd_id_flush || apb_csr_hazard || post_apb_csr_stall; // (4)
```

- (1) 检测 EX/MEM 流水线寄存器中的 APB store
- (2) 检测 MEM 段当前正在进行的 APB store
- (3) 当任一 stage 有 APB store 且 ID 段有 CSR 指令时，产生冒险
- (4) `id_flush` 将 ID/EX 流水线寄存器刷为 NOP

### 2.2 流水线寄存器特性

**ID/EX**（[id_ex.v](source/id_ex.v)）：

```verilog
if (i_flush)           // 优先级最高，刷为 NOP
    ...
else if (!i_stall)     // 仅当不 stall 时才锁存新值
    ...
```

**EX/MEM**（[ex_mem.v](source/ex_mem.v)）：

```verilog
if (!i_stall)          // stall 时保持当前值
    ...                // 无 flush 输入！
```

EX/MEM 没有 flush 能力。一旦指令进入 EX/MEM，只能通过 stall 冻结，无法被 kill。

### 2.3 逐周期流水线追踪

**Cycle N**（I5 在 MEM 做 AHB，I6 在 EX，CSR 进入 ID）：

```
apb_csr_hazard = 1       (mem_apb_wr=1, ex_apb_wr=1, dec_csr_sel=1)
ahb_stall = 1            (I5 的 AHB 事务未完成)
→ pc_stall = 1           (IF/ID 冻结，CSR 留在 ID)
→ id_flush = 1           (ID/EX 刷为 NOP)
→ ex_mem_stall = 1       (EX/MEM 冻结，I5 留在 MEM)
```

**posedge N** 时刻：

```
IF/ID: 冻结           → CSR 保持
ID/EX: i_flush=1      → 锁存 NOP（优先级 > stall）
EX/MEM: i_stall=1     → I5 保持（AHB 事务继续）
```

I6 此时在 ID/EX 的输出端（EX 段组合逻辑），尚未被 EX/MEM 锁存。`id_flush=1` 将 ID/EX 内部寄存器覆写为 NOP，而 EX/MEM 因 `i_stall=1` 未捕获 I6。**I6 在两个流水线寄存器之间的"裂缝"中永久丢失。**

```
  ID/EX 输出           EX 组合逻辑        EX/MEM 输入
  ┌──────────┐        ┌──────────┐       ┌──────────┐
  │   I6     │────────▶   ALU    │──────▶│  N/A     │  ← 未被锁存
  │  ↓flush  │        │ forwarding│      │          │
  │   NOP    │        └──────────┘       └──────────┘
  └──────────┘                              ↑
                                       i_stall=1
                                       I5 仍在 MEM
```

### 2.4 关键洞察

**为什么这不是一个"CSR 读时序"问题？**

最初怀疑是 CSR 读 `mip` 时外设的 NBA 尚未传播（Verilog active events vs NBA events 的竞争）。但 `post_apb_csr_stall`（设计用于插入 1 周期额外等待）未能修复问题，说明根因不在此。

真正的问题是：第二条 store 指令**从未到达 MEM 段**。不是 CSR 读得太早，而是 APB 写根本没发生——`mtimecmp_hi` 从未被更新，中断始终未清除。

---

## 3. 修复方案

### 3.1 设计约束

- **不能无条件刷 ID/EX**：会杀死 EX 段中的有效 store 指令
- **不能取消 stall**：EX/MEM 必须 stall 以保持 AHB 事务稳定（AHB master 只支持单笔事务）
- **不能取消 pc_stall**：CSR 指令必须保持在 ID 段等待所有 APB 写完成
- **ID/EX 和 EX/MEM 必须同步 stall**：否则会在流水线中复制指令

### 3.2 核心思路

将无条件 `id_flush` 改为条件式：仅当 EX 段指令**可被 EX/MEM 安全捕获**时才刷 ID/EX。当 EX/MEM 因 AHB stall 冻结时，不刷——此时 ID/EX 输出端的有效 store 指令已被 EX/MEM 的 `i_stall=1` 保护（EX/MEM 不锁存新值，ID/EX 也不写入新值）。

### 3.3 代码修改

**文件**：[`CFRV32/source/cfrv32_core.v`](source/cfrv32_core.v)

**Before**:

```verilog
wire apb_csr_hazard = (mem_apb_wr || ex_apb_wr) && dec_csr_sel;

// post_apb_csr_stall: 1-cycle extra stall after AHB ack (band-aid)
reg post_apb_csr_stall;
always @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n)
        post_apb_csr_stall <= 1'b0;
    else if (apb_csr_hazard && !ahb_stall)
        post_apb_csr_stall <= 1'b1;
    else
        post_apb_csr_stall <= 1'b0;
end

assign pc_stall   = hzd_pc_stall || apb_csr_hazard || post_apb_csr_stall;
assign id_flush   = hzd_id_flush || apb_csr_hazard || post_apb_csr_stall;
assign ex_mem_stall = ahb_stall;
```

**After**:

```verilog
wire apb_csr_hazard = (mem_apb_wr || ex_apb_wr) && dec_csr_sel;

// 仅当 EX 段指令可被 EX/MEM 安全捕获时才刷 ID/EX。
// 当 EX/MEM 被 AHB stall 冻结时，flush 会销毁 EX 段的有效 store，
// 因此条件屏蔽。
//
//   EX/MEM stall=0 → ex_mem 可捕获 id_ex 输出 → flush 安全
//   EX/MEM stall=1 → ex_mem 冻结，id_ex 输出无处可去 → 不 flush
wire apb_csr_flush = apb_csr_hazard && !(ex_apb_wr && ex_mem_stall);

assign pc_stall   = hzd_pc_stall || apb_csr_hazard;
assign id_flush   = hzd_id_flush || apb_csr_flush;
assign ex_mem_stall = ahb_stall;
```

### 3.4 改动说明

| 项目 | 改前 | 改后 | 理由 |
|------|------|------|------|
| `id_flush` 中的 `apb_csr_hazard` | 无条件加入 | 替换为 `apb_csr_flush`（条件式） | 防止在 EX/MEM stall 期间 kill EX 段有效指令 |
| `post_apb_csr_stall` | 存在（reg + always + 参与 stall/flush） | 移除 | 此模块是为掩盖激进 flush 引入的补丁，真正根因修复后不再需要 |
| `pc_stall` 中的 `post_apb_csr_stall` | 加入 | 移除 | 同上 |
| `pc_stall` 中的 `apb_csr_hazard` | 加入 | 保留 | 仍需冻结 IF/ID 以防 CSR 流入 EX 段 |

### 3.5 修复后的流水线行为

同一场景，修复后：

**Cycle N**（I5 在 MEM 做 AHB，I6 在 EX，CSR 进入 ID）：

```
apb_csr_hazard = 1
ahb_stall = 1
ex_mem_stall = 1            （EX/MEM 冻结 → I5 留在 MEM）
→ apb_csr_flush = 1 && !(1 && 1) = 0   （条件屏蔽！）
→ id_flush = 0              （I6 在 ID/EX 中保留）
→ pc_stall = 1              （CSR 留在 ID）
```

**posedge N**：

```
ID/EX: i_stall=ahb_stall=1, i_flush=0 → 保持 I6（不锁存新值）
EX/MEM: i_stall=1 → I5 保持（AHB 继续）
IF/ID: pc_stall=1 → CSR 保持
```

I6 保留在 ID/EX 输出端。流水线冻结，等待 AHB 完成。

**AHB 完成时**：

```
ahb_stall = 0
ex_mem_stall = 0
→ apb_csr_flush = 1 && !(1 && 0) = 1   （条件满足，冲刷安全）
→ id_flush = 1
```

**posedge**：

```
EX/MEM: i_stall=0 → 锁存 I6（I5→WB，I6→MEM）
ID/EX: i_flush=1 → 锁存 NOP
IF/ID: pc_still=1 → CSR 保持
```

I6 安全进入 MEM，启动第二次 AHB 写，更新 `mtimecmp_hi`。后续 CSR 读到正确的 MTIP=0。测试通过。

---

## 4. 附加清理

调试过程中添加的 `$display` trace 均已移除：

| 文件 | 清理内容 |
|------|---------|
| [cfrv32_core.v](source/cfrv32_core.v) | TRACE_I7 pipeline 追踪、CORE MEM_STORE 追踪、FWD_CORE forwarding 追踪、EXC_TRACE/PC_REDIR 异常追踪、timer IRQ 追踪、dbg_cycle 计数器 |
| [regfile.v](source/regfile.v) | x5/x7 读写追踪 |
| [ahb_master.v](source/ahb_master.v) | AHB WRITE/X 检测追踪 |
| [forward_unit.v](source/forward_unit.v) | forwardD 追踪 |

保留的调试输出（非本次添加，属于外设模块原始设计）：

| 文件 | 保留内容 |
|------|---------|
| [apb_mtime.v](source/apb_mtime.v) | RESET / WRITE / IRQ changed trace |
| [cfrv32_csr.v](source/cfrv32_csr.v) | MIP read trace |

---

## 5. 全量回归验证

### 5.1 测试覆盖

| 测试组 | 来源 | 用例数 | 结果 |
|--------|------|--------|------|
| **rv32ui** — 基础整数指令（单用例/指令） | riscv-tests 官测 | 38 | ✅ 全部通过 |
| **rv32mi** — 特权/CSR/异常 | riscv-tests 官测 | 5 | ✅ 全部通过 |
| **自定义** — CSR 集成测试 | 自编 | 1 | ✅ 通过 |
| **test1~test10** — C 程序 | 自编 | 10 | ✅ 全部通过 |
| **SoC 外设** — GPIO + UART + MTIME | 自编 | 1 | ✅ tohost=0 |
| **总计** | | **55** | **55/55 通过** |

### 5.2 SoC 外设测试详细结果

```
[mtime] WRITE reg=2 pwdata=00000212 → MTIMECMP_LO buffered
[mtime] WRITE reg=3 pwdata=00000000 → MTIMECMP_HI commit (atomic)
[mtime] IRQ changed: 0 → 1             ← 中断拉起（mtime 到达初始 mtimecmp）
[mtime] WRITE reg=2 pwdata=00000000 → MTIMECMP_LO buffered
[mtime] WRITE reg=3 pwdata=00000000 → MTIMECMP_HI commit (clear)
[mtime] IRQ changed: 1 → 0             ← 中断清除
[CSR] MIP read: pins=00000000          ← MTIP=0 确认
TOHOST: value = 0x00000000 (0)
TOHOST: *** TEST PASSED ***
Final PC       = 0x00000178
Total cycles   = 1115
```

### 5.3 仿真环境

| 项目 | 值 |
|------|----|
| 工具 | Vivado 2023.2.2 xsim |
| 测试平台 | `tb_cfrv32_core.sv`（rv32ui/rv32mi/C 程序）、`tb_cfrv32_soc.sv`（SoC 外设） |
| 仿真时间 | 总计约 30 分钟 |
| 总仿真周期 | ~4,000,000+（55 个测试累计） |

---

## 6. 涉及文件

| 文件 | 操作 | 说明 |
|------|------|------|
| `CFRV32/source/cfrv32_core.v` | 修改 | `apb_csr_flush` 条件式冲刷 + 移除 `post_apb_csr_stall` + 移除 debug trace |
| `CFRV32/source/regfile.v` | 修改 | 移除 debug `$display` |
| `CFRV32/source/ahb_master.v` | 修改 | 移除 debug `$display` |
| `CFRV32/source/forward_unit.v` | 修改 | 移除 debug `$display` |

---

## 7. 不改什么

- **核内部所有模块**（alu, decoder, hazard_detect, branch_comp 等）—— 已稳定，未触及
- **APB 外设**（apb_mtime, apb_gpio, apb_uart, apb_decoder, apb_bridge）—— 逻辑正确，未修改
- **流水线寄存器**（id_ex, ex_mem, mem_wb, if_id）—— 接口和行为保持不变
- **`post_apb_csr_stall` 相关逻辑虽已移除，但不影响原有功能**—— 它是一个过度的补丁，移除后流水线变得更简洁
