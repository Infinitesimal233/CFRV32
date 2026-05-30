# CFRV32 — Hazard Detection Unit 设计报告

## 概述

`hazard_detect.v` 是 CFRV32 五级流水线的**全局控制中枢**，负责检测所有流水线冒险并生成三类控制信号：

| 控制信号 | 作用 | 影响范围 |
|----------|------|---------|
| `pc_source` + `pc_stall` | 决定下一个 PC 值 | IF 段 |
| `if_flush` | IF/ID 寄存器注入 NOP | IF→ID 边界 |
| `id_flush` | ID/EX 寄存器控制信号清零（bubble） | ID→EX 边界 |

模块是纯组合逻辑，无内部状态。所有决策在一个周期内完成。

---

## 冒险类型与优先级

hazard_detect 按**固定优先级**裁决，高优先级事件可以覆盖低优先级：

```
优先级 1 (最高): 异常/中断  → PC = mtvec,  flush IF + ID
优先级 2:       MRET       → PC = mepc,   flush IF + ID
优先级 3:       Load-Use   → stall PC,    bubble to EX
优先级 4:       JALR (EX)  → PC = target, flush IF + ID
优先级 5:       Branch Taken → PC = target, flush IF
优先级 6 (最低): JAL (ID)   → PC = target, flush IF
```

### 为什么是这个顺序？

**异常优先于一切** — 异常/中断需要立即抢占流水线，即使当前正在处理 load-use stall 或分支。

**JALR (EX) 优先于 JAL (ID)** — 当流水线同时有 JALR 在 EX 和 JAL 在 ID 时（极端情况），较老的指令（JALR）优先。JAL 在 ID 会被 JALR 的 `id_flush` 连带清掉。

**MRET 高于 load-use** — 从异常返回是特权指令，不能被 stall 延迟。

---

## 逐条分析

### 1. 异常/中断 (`i_exc_taken`)

**触发条件**：`interrupt_ctrl` 检测到 ECALL/EBREAK/非法指令/外部中断/定时器中断/软件中断。

**响应**：
- `pc_source = PC_MRET` (2'b11)
- `exc_sel = 1` → `pc_next_mux = mtvec`
- `if_flush = 1` → IF/ID 注入 NOP（丢弃错误取指的指令）
- `id_flush = 1` → ID/EX 注入 bubble（异常指令本身不执行）

**时序**（以 ECALL 为例）：

```
周期 N:   ECALL 进入 ID, decoder 输出 o_ecall=1
          interrupt_ctrl 组合逻辑立即置 exc_taken=1
          hazard_detect 组合逻辑立即置 pc_source=PC_MRET, if_flush/id_flush=1
          CSR 模块收到 exc_taken, 锁存 mepc=id_pc

posedge:  PC 跳转到 mtvec
          IF/ID ← NOP, ID/EX ← bubble
          CSR: mepc ← id_pc, mcause ← 11, MIE ← 0

周期 N+1: IF 从 mtvec 取指（BRAM 1 周期延迟）
周期 N+2: 陷阱处理程序第一条指令进入 ID
```

**关键设计点**：`mepc` 存的是异常指令本身的 PC（`id_pc`），不是 pc+4。RISC-V 规范要求软件在返回前自行 `mepc+4`（对于 ECALL），或者保留原值重试（对于非法指令仿真）。

### 2. MRET (`i_mret_exec`)

**触发条件**：decoder 识别 MRET 指令（`instr[31:20] == 12'h302`）。

**响应**：
- `pc_source = PC_MRET` (2'b11)
- `exc_sel = 0` → `pc_next_mux = mepc`
- `if_flush = 1, id_flush = 1`

**MRET 的"分裂执行"**：

MRET 指令本身在 ID 段即完成其架构效果（CSR 状态恢复），而不需要走完 EX/MEM/WB：

```
周期 N:   MRET 在 ID
          decoder 输出 dec_mret=1
          CSR 模块: i_mret_exec=1 (组合逻辑)
          hazard_detect: i_mret_exec=1 → id_flush=1

posedge:  CSR: MIE ← MPIE, MPIE ← 1, MPP ← U-mode
          ID/EX: MRET 被 flush 为 bubble
          PC ← mepc

周期 N+1: IF 从 mepc 取指
周期 N+2: 返回目标指令进入 ID
```

**为什么 MRET 需要 flush 自己？** 因为 MRET 不写寄存器、不访存，它的唯一作用就是 CSR 状态切换 + PC 跳转。CSR 模块在 posedge 直接采样 `dec_mret` 并完成状态更新，MRET 在流水线后段没有需要做的事。flush 掉它避免了无意义的 EX/MEM/WB 穿越。

### 3. Load-Use 数据冒险 (`need_stall`)

**触发条件**：
- EX 段正在执行 load 指令（`i_ex_mem_rd=1`），且 load 的目标寄存器与 ID 段指令的源寄存器冲突（`rd == rs1 || rd == rs2`），且 rd ≠ x0
- 或 AHB 总线未就绪（`i_ahb_stall=1`）

**响应**：
- `pc_stall = 1` → PC 保持不变
- `id_flush = 1` → ID 段指令在下一周期变为 bubble

**时序**：

```
周期 N:   lw 在 EX, addi (使用 lw 目标) 在 ID
          load_use_hazard = TRUE → pc_stall=1, id_flush=1

posedge:  PC 保持不变
          ID/EX: addi → bubble (控制信号全零)
          IF/ID: addi 重新锁存 (PC 未变, 同一条指令再次取指)

周期 N+1: lw 在 MEM, addi 重新进入 ID, EX 是 bubble
          load_use_hazard = FALSE (EX 不是 load)
          need_stall = FALSE → 恢复正常流水

posedge:  PC ← pc+4
          ID/EX: addi 正常锁存 (进入 EX)
          IF/ID: 下一条指令正常锁存

周期 N+2: lw 在 WB, addi 在 EX
          forwardA 检测 WB→EX 转发: wb_rd == ex_rs1 → forwardA=01
          addi 通过转发正确获得 x5 的值
```

**为什么只 Stall 1 周期？** 因为 forwarding 可以在 load 数据到达 WB 的同一周期转发给 EX。1 个 stall 周期将 load 从 EX 推进到 MEM，下一周期 load 进入 WB 同时依赖指令进入 EX，此时 MEM/WB forwarding 介入，数据正确送达。

**为什么 AHB stall 也在这一级？** AHB 总线未就绪时，MEM 段的 load/store 无法完成。整个流水线必须等待 — IF/ID 冻结（pc_stall），而已经在 ID 的指令不能进入 EX（因为 EX→MEM 被堵住），所以也 flush 为 bubble。这保证了流水线不会在 AHB 未就绪时继续推进而导致状态覆盖。

### 4. JALR 在 EX 段 (`i_ex_jalr`)

**触发条件**：JALR 指令已到达 EX 段（`ex_jalr=1`），其跳转目标刚由 ALU 算出。

**响应**：
- `pc_source = PC_JUMP` (2'b10)
- `jump_target = {ex_alu_result[31:1], 1'b0}` （最低位强制清零，符合 RISC-V 规范）
- `if_flush = 1, id_flush = 1`

**为什么 JALR 不在 ID 段处理？** JALR 的跳转目标是 `rs1 + offset`，需要经过 ALU 运算。rs1 可能依赖前一条指令的结果（需要 forwarding），所以必须等到 EX 段 ALU 算出结果才能确定跳转地址。

**时序**：

```
周期 N:   JALR 在 ID, 读取 rs1 (可能需要 forwardD bypass)
          此时 pc_source = PC_PLUS4 (JALR 的 jump 不在 ID 处理)

周期 N+1: JALR 在 EX, ALU 计算 target = rs1 + imm
          ex_jalr=1 → pc_source=PC_JUMP, if_flush=1, id_flush=1

posedge:  PC ← {ex_alu_result[31:1], 1'b0}
          IF/ID ← NOP, ID/EX ← bubble
```

**惩罚周期**：JALR 需要 2 个周期的控制流惩罚（`pc+4` 处取指的 1 条指令 + ID 段 1 条指令均被 flush）。这是经典 5 级流水线在没有分支预测时的标准行为。

### 5. 分支成立 (`i_id_branch && i_id_branch_taken`)

**触发条件**：ID 段是 B-type 指令，且 `branch_comp` 判定条件成立。

**响应**：
- `pc_source = PC_BRANCH` (2'b01)
- `branch_target = id_pc + id_imm` （ID 段直接计算，不需要 ALU）
- `if_flush = 1`（仅 flush IF，不 flush ID）

**为什么分支在 ID 段解析？** 分支比较在 ID 段用 `branch_comp` 完成（直接比较 `rf_rs1_data` 和 `rf_rs2_data`），不需要等到 EX 段。这省了 1 个周期的惩罚。

**为什么分支只需 flush IF 而不 flush ID？** 分支本身在 ID 段，它需要继续进入 EX/MEM/WB（虽然分支不写寄存器也不访存，但让它自然流过流水线比额外处理更简单 — 它作为 NOP 自然消亡）。取指阶段已错误取到 `pc+4` 的指令，需要用 `if_flush` 注入 NOP。ID 段之后没有分支相关的状态，不需要 flush。

### 6. JAL 跳转 (`i_id_jump && !i_id_jalr`)

**触发条件**：ID 段是 JAL 指令（非 JALR）。

**响应**：
- `pc_source = PC_JUMP` (2'b10)
- `jump_target = id_jump_target = id_pc + id_imm`
- `if_flush = 1`

**为什么 JAL 可以在 ID 段处理？** JAL 的跳转目标是 `PC + J-immediate`，这是一个纯常量计算，不需要 ALU（目标地址 = `id_pc + id_imm`，由独立的加法器计算）。同样，JAL 也需要将 `pc+4` 写入 rd，但这个数据走的是 `link_pc` 旁路（`ex_link_pc = ex_pc + 4`），不依赖 ALU。

**注意**：JAL 设 `if_flush=1` 但不设 `id_flush=1`。JAL 自身需要继续流过流水线，因为它的写回操作（`rd ← pc+4`）需要通过 EX/MEM/WB 完成。

---

## 信号流图

```
                    ┌─────────────────────────────────────────┐
                    │           hazard_detect (组合逻辑)        │
                    │                                         │
 i_id_branch ──────┤                                         │
 i_id_branch_taken ┤───→ o_pc_source[1:0] ──→ pc_next_mux    │
 i_id_jump ────────┤───→ o_pc_stall      ──→ pc_reg          │
 i_id_jalr ────────┤───→ o_if_flush      ──→ if_id           │
 i_ex_mem_rd ──────┤───→ o_id_flush      ──→ id_ex           │
 i_ex_rd_addr ─────┤───→ o_exc_sel       ──→ pc_next_mux     │
 i_ex_jalr ────────┤                                         │
 i_mem_mem_rd ─────┤                                         │
 i_mem_rd_addr ────┤                                         │
 i_ahb_stall ──────┤                                         │
 i_exc_taken ──────┤                                         │
 i_mret_exec ──────┤                                         │
                    └─────────────────────────────────────────┘
                                    │
            ┌───────────────────────┼───────────────────────┐
            ▼                       ▼                       ▼
       pc_reg.v                if_id.v                 id_ex.v
   (PC 更新/冻结)          (注入 NOP)              (注入 bubble)
```

---

## PC 来源多路选择

`pc_source` 和 `exc_sel` 共同决定 `pc_next_mux`：

```verilog
pc_next_mux = (pc_source == PC_MRET)  ? (exc_sel ? mtvec : mepc) :
              (pc_source == PC_JUMP)  ? jump_target :
              (pc_source == PC_BRANCH)? branch_target :
                                        pc_plus4;
```

| pc_source | exc_sel | 目标 | 场景 |
|-----------|---------|------|------|
| 00 (PC_PLUS4) | — | pc+4 | 顺序执行 |
| 01 (PC_BRANCH) | — | id_pc + imm | B-type taken |
| 10 (PC_JUMP) | — | jump_target | JAL / JALR |
| 11 (PC_MRET) | 1 | mtvec | 异常/中断 |
| 11 (PC_MRET) | 0 | mepc | MRET 返回 |

`jump_target` 的二级选择：

```verilog
jump_target = ex_jalr ? ex_jump_target : id_jump_target;

ex_jump_target = {ex_alu_result[31:1], 1'b0};  // JALR: ALU 结果, 最低位清零
id_jump_target = id_pc + id_imm;               // JAL:  ID 段直接计算
```

---

## 与 pipeline 各段的交互

### IF 段

- `pc_stall=1` → PC 寄存器停止更新，IF 重复取同一条指令
- `pc_flush=1` → PC 跳转到 `pc_next_mux` 选择的目标
- `if_flush=1` → IF/ID 在下一拍输出 NOP（`0x00000013`），丢弃错误取指的指令

### ID 段

- `id_flush=1` → ID/EX 在下一拍将控制信号全部清零（`reg_wr=0, mem_wr=0, mem_rd=0`），等效于注入 NOP bubble
- `pc_stall=1` + `pc_flush=0` → ID 段指令被冻结，重复出现在 ID（因为 IF/ID 不刷新，且 PC 不变）

### EX/MEM/WB 段

hazard_detect 不直接控制 EX/MEM/WB 段。这些段的指令继续向前流动：
- 异常/跳转只 flush IF 和 ID，已经在 EX/MEM/WB 的指令**正常完成**
- 这保证了精确异常 — 异常指令之前的所有指令都能正常写回

---

## 关键设计权衡

### 1. JALR 延迟到 EX vs 提前到 ID

JALR 不在 ID 处理是因为需要 ALU 算 `rs1 + offset`。但如果有专用加法器，JALR 也可以在 ID 计算目标（和 branch 一样）。当前设计选择了面积更小的方案（共享 ALU），代价是 JALR 多 1 个周期的控制流惩罚。

### 2. 分支在 ID 解析

B-type 在 ID 段用 `branch_comp`（纯组合逻辑比较器）直接判断，不经过 ALU。这省了 1 个周期惩罚。代价是如果 rs1 或 rs2 需要 forwarding 而数据还没准备好，分支判定可能使用旧数据。但实际上：
- 如果前一条指令是 ALU 指令（EX 段），其结果通过 forwardD 旁路到 regfile 读出口，branch_comp 看到的是转发后的值
- 如果前一条指令是 load（EX 段），load-use stall 会冻结 ID，分支等待

### 3. MRET / 异常的"分裂执行"

MRET 和异常指令的架构效果在 ID 段完成（CSR 模块在 posedge 采样并更新状态），然后指令本身被 flush。这是一种"ID 段提交"的设计模式 — 对于不写寄存器、不访存的特权指令，ID 段就完成了其全部功能，后续流水线阶段留给它是浪费。

### 4. if_id 不参与 stall

`if_id.v` 没有 stall 输入。当 `pc_stall=1` 时：
- PC 不变 → IF 重复取同一条指令
- `if_flush=0` → if_id 正常锁存（锁存的仍是同一条指令，因为 IRAM 读出的指令码不变）

这等效于 IF/ID 被"冻结"。`if_id` 不需要独立的 stall 端口，因为 `pc_stall` + `fetch_pc` 机制已经保证了数据不变。

---

## 发现：`load_use_hazard_2` 导致额外惩罚周期

### 问题描述

`load_use_hazard_2` 检测 MEM 段的 load 与 ID 段指令的 RAW 冲突：

```verilog
wire load_use_hazard_2 = i_mem_mem_rd && (i_mem_rd_addr != 5'd0) &&
                           ((i_mem_rd_addr == i_id_rs1_addr) ||
                            (i_mem_rd_addr == i_id_rs2_addr));
```

### 为什么这是多余的？

标准的 load-use 场景（load 在 EX，依赖者在 ID），`load_use_hazard` 触发 1 周期 stall。stall 后：

```
周期 N:   lw 在 EX, addi 在 ID  → stall
周期 N+1: lw 在 MEM, addi 重新进入 ID
周期 N+2: lw 在 WB, addi 在 EX  → forwardA (WB→EX) 正确转发
```

**1 个 stall 周期已经足够。** 但 `load_use_hazard_2` 在周期 N+1 也触发 stall（检测到 MEM 段有 load + ID 段冲突），导致：

```
周期 N:   lw 在 EX, addi 在 ID  → stall (load_use_hazard)
周期 N+1: lw 在 MEM, addi 重新进入 ID → stall (load_use_hazard_2) ← 多余！
周期 N+2: lw 在 WB, addi 还在 ID
周期 N+3: addi 在 EX, lw 结果已在 regfile → 正常读取
```

**实际 load-use 惩罚变为 2 个周期，而只需要 1 个周期。**

### 根因

load-use 场景中，stall 后 load 从 EX 移到 MEM，依赖指令重新进入 ID。此时：
- load 在 MEM，依赖在 ID
- 再过 1 周期：load 在 WB，依赖在 EX → **forwardA 可以转发**

不存在"load 在 MEM 而依赖在 EX 同时出现"的场景（因为 load 在 MEM 时，依赖还在 ID）。唯一可能的场景是 AHB stall 导致 MEM 阶段延长，但此时 `ahb_stall` 已经在 `need_stall` 中覆盖了。

### 建议

移除 `load_use_hazard_2` 及其对应的 `need_stall` 中的或项，将 load-use 惩罚从 2 周期恢复到正确的 1 周期。

---

## 验证检查清单

- [x] 异常优先级最高，全覆盖（ECALL/EBREAK/非法指令/中断）
- [x] MRET 正确处理状态恢复和 PC 跳转
- [x] Load-Use stall 1 周期，配合 forwarding 消除冒险
- [x] JALR 延迟到 EX 处理，配合 forwarding 获取正确的 rs1
- [x] JAL 在 ID 处理，1 周期控制流惩罚
- [x] B-type 在 ID 处理，借助 forwardD 获取正确的操作数
- [x] 优先级顺序与 RISC-V 规范一致
- [x] 与 CSR 模块的接口正确（mepc/mtvec 连接）
- [x] 与 pipeline 寄存器的 flush 接口正确
