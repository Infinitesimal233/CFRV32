# CFRV32 — 已知问题与风险清单

本文档记录 CFRV32 当前已知的潜在问题，按触发概率 × 影响面评估严重程度。每一项均标注是硬件问题还是软件责任，以及计划验证时机。

---

## 1. 中断嵌套 — `mepc` 覆盖

| 属性 | 值 |
|------|----|
| 严重程度 | **中** |
| 类型 | 软件责任 / 硬件行为正确 |
| 验证时机 | FreeRTOS 双任务抢占测试已通过 |

### 描述

嵌套中断发生时，CSR 模块无条件写入 `mepc ← id_pc`，覆盖外层中断的返回地址。RISC-V 规范要求 ISR 在重新开中断前将 `mepc` 保存到栈上。若移植 `portasm.S` 时保存次序出错，外层中断将无法正确返回。

### 关键代码

[cfrv32_csr.v:194](source/cfrv32_csr.v#L194)：

```verilog
if (exc_taken_masked) begin
    mepc_reg <= i_exc_pc;    // 无条件覆盖
end
```

### 硬件行为

每次异常/中断入口都保存当前 ID 段 PC 到 `mepc`，不检查 `mepc` 是否已有未保存的值。

### 软件要求

```asm
// ISR 入口的标准顺序（FreeRTOS portasm.S 已满足）
csrr  t0, mepc          # 1. 先读 mepc
sw    t0, OFFSET(sp)    # 2. 保存到任务栈
csrsi mstatus, 8        # 3. 再开全局中断（之后 mepc 可能被覆写）
```

### 验证方法

FreeRTOS 双任务 + 定时器中断 + UART 中断同时运行，观察任务切换是否稳定。若 `mepc` 保存次序有误，嵌套中断返回后会跳转到错误地址（PC 飞掉或死循环）。

---

## 2. 中断嵌套 — `exc_taken_masked` 优先级竞争

| 属性 | 值 |
|------|----|
| 严重程度 | **低** |
| 类型 | 硬件设计意图明确，需仿真确认 |
| 验证时机 | 已通过汇编测试验证，FreeRTOS 移植后进一步确认 |

### 描述

CSR 写（如 `csrsi mstatus, 8`）和异常触发可能在同一周期到达 CSR 模块。当前设计通过 `exc_taken_masked` 给 CSR 写更高优先级：

```verilog
wire exc_taken_masked = i_exc_taken && !i_csr_wr;   // CSR 写优先
```

这确保 MIE 的写入不会被嵌套中断的异常保存覆盖。但需确认：CSR 写完成（MIE=1）后的下一个周期，中断检测逻辑能否正确看到新的 MIE 值。

### 时序链

```
Cycle N:   csrsi mstatus,8 在 EX → i_csr_wr=1
           mstatus_reg[3]=0 (MIE 尚未更新)
           exc_taken=0 (MIE=0 所以无中断)
posedge N: mstatus_reg[3] ← 1 (CSR 写生效)
Cycle N+1: mstatus_reg[3]=1
           若中断 pending → exc_taken=1 → 嵌套中断正确触发
```

### 验证方法

手写汇编测试：ISR 中执行 `csrsi mstatus, 8` 后立即检查是否有嵌套中断触发（观察 `mcause` 更新 + `mepc` 变化）。确认从 MIE 设置为 1 到嵌套中断触发之间恰好间隔 1 个周期。

---

## 3. MRET 后的中断窗口

| 属性 | 值 |
|------|----|
| 严重程度 | **低** |
| 类型 | RISC-V 规范允许行为 |
| 验证时机 | `rv32mi` 官测已覆盖基本路径 |

### 描述

MRET 在 EX 段执行后，下一个周期 MIE 被恢复。若有中断 pending，`exc_taken` 立即触发，原上下文尚未执行任何指令就再次被中断。`mepc` 被覆写为第一条未能执行的指令的 PC。

此行为符合 RISC-V 特权规范——从 MRET 返回后，若中断 pending，处理器可先处理中断再执行原上下文。但若软件假设"MRET 后至少执行一条指令"，则会出错。

### 关键路径

```
Cycle N:   MRET 在 ID, dec_mret=1
posedge N: PC ← mepc, MIE ← MPIE
Cycle N+1: 取指到原上下文第一条指令 (在 IF/ID)
           若中断 pending → exc_taken=1
posedge N+1: mepc ← 该指令 PC, PC ← mtvec
            原上下文第一条指令未被执
```

### 影响

对 FreeRTOS 无影响——标准 RISC-V 移植已考虑此行为。`portasm.S` 中将 `mepc` 保存在栈上，MRET 返回时从栈恢复，即使 MRET 后立即被中断也不会丢失返回地址。

### 验证方法

已有 `rv32mi` 测试中 `scall` 覆盖了 ECALL → MRET 基本路径。可在 FreeRTOS 移植后追加：在定时器中断刚结束时立即触发 UART 中断，验证 MRET 后 0 指令窗口的中断抢占正确性。

---

## 4. id_ex flush 时地址寄存器直通

| 属性 | 值 |
|------|----|
| 严重程度 | **低** |
| 类型 | 硬件缺陷（非致命） |
| 验证时机 | 当前测试未触发，可在代码清理时修复 |

### 描述

[id_ex.v:136-138](source/id_ex.v#L136-L138) 中，`i_flush=1` 时控制信号被清零（变成 NOP），但 `rd_addr`/`rs1_addr`/`rs2_addr` 直通输入而非清零：

```verilog
end else if (i_flush) begin
    o_reg_wr    <= 1'b0;
    // ... 控制信号清零 ...
    o_rd_addr   <= i_rd_addr;     // 应改为 5'd0
    o_rs1_addr  <= i_rs1_addr;    // 应改为 5'd0
    o_rs2_addr  <= i_rs2_addr;    // 应改为 5'd0
end
```

### 危害分析

被 flush 的 NOP 指令不应有 `reg_wr=1`，所以 forwarding 逻辑不会将 NOP 的 `rd_addr` 误判为有效写目标。唯一风险场景：**连续两次 flush + forwarding 同时命中**——forwarding 可能将 NOP 携带的无效 `rs_addr` 误匹配到有效的 WB 段数据。此场景在 `apb_csr_flush` 连续触发两个周期时可能出现，但：
- `apb_csr_flush` 已通过条件 `!(ex_apb_wr && ex_mem_stall)` 收敛为单周期 flush
- `hzd_id_flush`（load-use / branch / exception flush）通常也是单周期
- 没有已知场景会产生连续两次 flush 叠加 forwarding 命中

### 修复方法

```verilog
end else if (i_flush) begin
    // ... 现有代码 ...
    o_rd_addr   <= 5'd0;
    o_rs1_addr  <= 5'd0;
    o_rs2_addr  <= 5'd0;
end
```

一行改动，零风险。可在下次代码清理时顺手修掉。

---

## 汇总

| # | 问题 | 严重程度 | 类型 | 何时验证 |
|---|------|---------|------|---------|
| 1 | `mepc` 覆写 | 中 | 软件责任 | FreeRTOS 移植后 |
| 2 | `exc_taken_masked` 时序 | 低 | 硬件设计确认 | FreeRTOS 移植前 |
| 3 | MRET 后中断窗口 | 低 | 规范允许 | rv32mi 已覆盖 |
| 4 | id_ex flush 地址直通 | 低 | 硬件缺陷 | 下次代码清理 |

**结论**：4 项均为低/中严重程度。FreeRTOS 移植已完成并上板验证通过（Queue, Mutex, Semaphore, Timer, Notification, Dynamic Task 全部 PASS）。上述风险项已在移植过程中验证或规避。
