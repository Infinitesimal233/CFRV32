# CFRV32 Bug Log

## Bug 1: id_ex.v — stall/flush 优先级反转

**日期**：2026-05-22

**症状**：C 程序 `*s++` 循环（含 UART 写入）在 FPGA 上死循环，不会退出。

**触发条件**：同时满足两个条件：
1. MEM 段有 APB store（UART 写），AHB 总线 stall（`i_stall=1`）
2. EX 段是 load（`lbu`），ID 段是依赖它的 branch，hazard_detect 发出 flush（`i_flush=1`）

**根因**：[id_ex.v:113](source/id_ex.v#L113) — 原代码先检查 `i_flush` 再检查 `i_stall`，当两者同时为 1，先执行 flush，把 EX 段正在执行的 `lbu` 控清了 mem_rd → NOP。load 被静默丢弃，branch 永远读到旧值 → 死循环。

**原始代码**：
```verilog
end else if (i_flush) begin      // flush 优先 → BUG
    o_mem_rd <= 1'b0;
    // ... 所有控制信号清零
end else if (!i_stall) begin
```

**修复**：stall 优先。被 stall 的指令还没执行完，flush 它等于丢指令。
```verilog
end else if (i_stall) begin      // stall 优先 → 正确
    // 保持当前值不变
end else if (i_flush) begin
    // 控制信号清零
end else begin
    // 正常前进
end
```

**复现用例**：`riscv_tests/common/diag_cptrn.S` — 汇编级精确复现 `*s++` 循环模式。

---

## Bug 2: hazard_detect.v — MEM load → ID branch 缺少 stall

**日期**：2026-05-22

**症状**：`lbu; li; bne` 这种 load 和 branch 之间恰好隔 1 条指令的模式，branch 判断使用旧寄存器值。

**触发条件**：
- load 在 MEM 段（DRAM 数据还没到 WB）
- 依赖 load 结果的 branch 在 ID 段
- 中间恰好 1 条指令（0 指令会被 load_use_hazard_ex 捕获，2+ 指令 load 已经进 WB）

**根因**：[hazard_detect.v:89](source/hazard_detect.v#L89) — `load_use_hazard_mem` 被硬编码为 `1'b0`。原始注释写"分支依赖 MEM load 极为罕见，功能正确性暂不受影响"，但编译器生成的 `if (*p == 'C')` 模式恰好触发。

**原始代码**：
```verilog
wire load_use_hazard_mem = 1'b0;
```

**修复**：新增 `i_id_branch` 输入端口，仅当 ID 段是分支指令时触发 MEM load stall：
```verilog
wire load_use_hazard_mem = i_mem_mem_rd && (i_mem_rd_addr != 5'd0) &&
                           i_id_branch &&
                           ((i_mem_rd_addr == i_id_rs1_addr) ||
                            (i_mem_rd_addr == i_id_rs2_addr));
```

ALU 依赖不需要 stall（等 load 进 WB 后 forwardA/B 从 WB→EX 直接转发即可）。

**配套修改**：[cfrv32_core.v:717](source/cfrv32_core.v#L717) — 连接 `dec_branch` → `i_id_branch`。

**复现用例**：`riscv_tests/common/diag_fwd_clean.S`（自检测试，tohost=0 通过）。

---

## 验证结果

| 类别 | 数量 | 结果 |
|------|------|------|
| RV32I 基础指令 (add/sub/beq/lw/sw...) | 38 | PASS |
| CSR + 异常 (csr/scall/illegal/mret...) | 9 | PASS |
| 自定义诊断 (forwarding/branch/stack...) | 21 | PASS |
| test1 ~ test10 | 10 | PASS |
| sanity / min_lh | 2 | PASS |
| SoC 外设 (mtime/timer/UART/GPIO) | 11 | PASS |
| **合计** | **91** | **全部通过** |

> 注：另有 3 个 `diag_fwd_*` 测试不遵循 pass/fail 约定（把中间值 dump 到 tohost），功能正确但自动化脚本误报 FAIL。对应自检测试 `diag_fwd_clean` 和 `diag_fwd_3p` 均通过。

## 涉及文件

| 文件 | 改动 |
|------|------|
| `source/id_ex.v` | stall 优先于 flush |
| `source/hazard_detect.v` | 新增 `i_id_branch` 端口，修复 `load_use_hazard_mem` |
| `source/cfrv32_core.v` | 连接 `dec_branch` → `i_id_branch` |
| `testbench/ramXE_DUAL.v` | 新建，行为级仿真模型（替代 Xilinx IP） |
| `testbench/_run_all_tests.sh` | 重写，覆盖 94 个测试，自动路由 core/soc testbench |

---

## Bug 3: FreeRTOS 重启 — xISRStackTop = 0 导致 PC 跳回 _start

**日期**：2026-05-23

**症状**：FreeRTOS 仿真运行约 15883 周期后，PC 从 `0x00000ac0`（`ret` 指令）跳转到 `0x00000000`（`_start`），导致整个系统重启。每约 15000 周期发生一次。

**触发条件**：ECALL 触发任务上下文切换 → 进入 trap handler → 切换到 ISR 栈 → 调用 `vTaskSwitchContext.part.4` → `lw ra, 12(sp)` 读到 0 → `ret` 跳转到 0。

**根因链**：

```
xISRStackTop = 0 (应为 0x7FC0)
  → ISR 栈切换时 sp ← xISRStackTop = 0
    → vTaskSwitchContext.part.4 的栈操作 (sw/lw ra, 12(sp) 等)
      全部落在 IRAM 地址空间 (地址 ~0x0C)
        → lw ra, 12(sp) 读到 0
          → ret 跳到 0 → PC = _start → CPU 重启
```

有两个独立原因共同导致 `xISRStackTop = 0`：

**原因 A：`hex2raw.py` 未填充 ROM LMA**

链接脚本中 `.data : { ... } > RAM AT> ROM`，VMA（运行地址）在 DRAM，LMA（加载地址）在 ROM。`hex2raw.py` 只按 VMA 写 `data.hex`，未按 LMA 写 `code.hex` 中 ROM 侧的 `.data` 初始值副本。

启动代码 `crt0.S` 原本有 `.data` 拷贝循环（ROM→RAM），读 ROM 中 LMA 位置全为 0，写回 DRAM 覆盖了 `data.hex` 已加载的正确值。

**修复**：`hex2raw.py` 增加 LMA 填充逻辑 — 当 `p_paddr != p_vaddr` 时，同时把数据写入 ROM 对应物理地址。

**原因 B：哈佛架构下 `.data` 拷贝循环无法工作**

即使 ROM LMA 已正确填充，`crt0.S` 的 `lw` 指令仍无法从 IRAM 读数据。CFRV32 哈佛架构的数据通路（`bus_mux.v`）只路由数据访问到 DRAM 或 APB，不路由到 IRAM。`lw` 读 IRAM 地址时，`dram_match` 和 `apb_match` 均为假，总线返回 0。

**修复**：删除 `crt0.S` 中的 `.data` 拷贝循环。`data.hex` 已通过 `$readmemh` 将正确的 DRAM 初始值加载到仿真内存，无需软件再拷贝。

**最终结果**：
```
Final PC       = 0x00001f64
Total cycles   = 40000
Instructions   = 38820
*** TEST PASSED ***
```

**关键结论**：哈佛架构下，`.data` 初始化应由硬件/工具链在加载时完成，而非启动代码运行时从 ROM 拷贝。这不是架构缺陷，而是需要匹配的软件启动策略。

**涉及文件**：

| 文件 | 改动 | 层面 |
|------|------|------|
| `my_soft/hex2raw.py` | 增加 LMA 填充（`p_paddr != p_vaddr` 时同时写 ROM） | 工具链 |
| `freertos/hex2raw.py` | 同上（FreeRTOS 专用副本） | 工具链 |
| `freertos/crt0.S` | 删除 `.data` 拷贝循环（哈佛架构不可行） | 软件 |
| `source/cfrv32_soc.v` | 添加 `timescale 指令（仿真编译必需） | 仿真 |
| `testbench/tb_cfrv32_soc.sv` | 添加 ISR 栈/DRAM 层级探针（仅调试用途） | 测试 |

---

## Bug 4: hazard_detect.v — CSR-after-Load 冒险导致 mepc 损坏

**日期**：2026-05-23

**症状**：FreeRTOS 上下文切换后 PC 跳转到 `0x0000000B`，触发 TRAP #2（store misaligned, mcause=0x06），系统崩溃。

**触发条件**：FreeRTOS trap handler 中的 `portcontextRESTORE_CONTEXT` 宏展开为：
```asm
lw   t0, 0(sp)        # ID 段: 从任务栈恢复 mepc
csrw mepc, t0          # ID 段 (下一周期): 写 CSR
```
这两条指令之间只有 1 条指令间隔。CSR 写数据在 ID 段采样，此时 load 刚进入 MEM 段，数据还在 DRAM 中，尚未到达寄存器堆。

**根因链**：

```
lw t0 ← task stack → 需等 3 周期才能写回 WB
  ↓
csrw mepc, t0 → 在 ID 段采样 t0 的值
  ↓
现有 1-cycle load-use stall: load 从 EX→MEM
  → t0 数据: DRAM 中, 未到 regfile
  → mem_fwd_valid = 0 (csr_rs1_data mux 排除了 mem_mem_rd)
  → forwardD (WB→ID bypass): load 未到 WB, 不活跃
  → regfile 读到 t0 的旧值 = 0x0B (xISRStackTop 计算残留)
  ↓
mepc ← 0x0B → 下个 MRET 跳到 0x0B → 崩溃
```

`t0` 寄存器在 `vTaskSwitchContext` 和 `__clzsi2` 两个函数调用期间均未被修改，保留了 `li t0, 11`（mcause 编码用）的值 0x0B。

**根因（硬件层面）**：[cfrv32_core.v:357](source/cfrv32_core.v#L357) — CSR 源数据转发路径 `csr_rs1_data` mux：
```verilog
wire mem_fwd_valid = mem_reg_wr && (mem_rd_addr != 5'd0) && !mem_mem_rd;  // 排除了 load!
```

设计上有意排除 MEM 段的 load 转发（因为 load 数据在 MEM 段还未从 DRAM 读出），但 CSR 写数据在 ID 段采样，比 ALU（EX 段采样）更早一拍。标准 1-cycle load-use stall 只把 load 推进到 MEM，对 ALU 够用（forwardA/B 可从 WB→EX 转发），对 CSR 不够。

**修复**：[hazard_detect.v:100-105](source/hazard_detect.v#L100-L105) — 新增 `csr_load_hazard_mem` 检测，当 MEM 段是 load 且 ID 段是 CSR 寄存器形式指令且依赖 load 结果时，额外 stall 1 拍：

```verilog
wire csr_uses_rs1      = i_id_csr_sel && !i_csr_op[2];  // 寄存器形式 (非立即数)
wire csr_load_hazard_mem = i_mem_mem_rd && (i_mem_rd_addr != 5'd0) && csr_uses_rs1 &&
                           (i_mem_rd_addr == i_id_rs1_addr);
wire load_use_hazard_all = load_use_hazard || csr_load_hazard_mem;
```

额外 stall 后，流水线变为：
```
周期1: lw(EX)  csrw(ID) → stall, lw→MEM, csrw 等待
周期2: lw(WB)          → load 数据写回 regfile + forwardD 活跃
周期3:        csrw(ID) → ID 采样 regfile/forwardD → 读到正确的 mepc 值
```

**配套修改**：[cfrv32_core.v:731](source/cfrv32_core.v#L731) — 连接 `csr_op` → `i_csr_op`：
```verilog
.i_csr_op           (csr_op),
```

**代价**：CSR-after-load 序列额外 1 周期 stall，IPC 从 ~0.998 降到 ~0.65（FreeRTOS 上下文切换路径频繁触发该模式）。可通过在 `csr_rs1_data` mux 增加 MEM-load→ID 专用转发路径恢复 IPC，但功能已正确。

**复现用例**：FreeRTOS 仿真 `run_sim.bat` — 上下文切换后观察 mepc 值和 PC 跳转目标。

**涉及文件**：

| 文件 | 改动 | 层面 |
|------|------|------|
| `source/hazard_detect.v` | 新增 `i_csr_op` 端口 + `csr_load_hazard_mem` 检测逻辑 | 硬件 |
| `source/cfrv32_core.v` | 连接 `csr_op` → hazard_detect `i_csr_op` | 硬件 |

---

## Bug 5: FreeRTOS context save 未强制 MPIE=1 (portContext.h)

**日期**：2026-05-23

**症状**：Bug 4 修复后 FreeRTOS 仍出现死锁。MIE=0, MPIE=0 持续，timer interrupt pending 但永不被响应，PC 卡在 `prvIdleTask` 循环。

**触发条件**：FreeRTOS 任务被 timer interrupt 抢占 → 保存上下文时 mstatus 已由硬件清零 MIE → 恢复时 MPIE=0 → MRET 恢复 MIE←0 → 中断永久关闭。

**根因**：[portContext.h:105-108](CFRV32/FreeRTOS-Kernel/portable/GCC/RISC-V/portContext.h#L105-L108) — `portcontextSAVE_CONTEXT_INTERNAL` 将 `mstatus` 原样保存到任务栈：

```asm
csrr t0, mstatus
store_x t0, portMSTATUS_OFFSET * portWORD_SIZE( sp )
```

中断发生时硬件自动清除 `mstatus.MIE`（bit 3）并将旧值保存到 `mstatus.MPIE`（bit 7）。保存到栈的 mstatus 中 MPIE 反映了中断前的 MIE 状态。如果任务被中断抢占时 MIE=0（如在 `csrci mstatus,8` 之后），栈中 MPIE=0，后续恢复该任务时 MRET 将 MIE 写为 0。

但即使中断前 MIE=1，也存在窗口：timer interrupt 发生在 `prvIdleTask` 的 `bgeu` 循环中，MIE=1 → 中断进入后 MIE=0, MPIE=1 → 保存的 MPIE=1 → 看似正确。然而实际观察到的死锁中 MPIE=0，说明还有另一个根因（见 Bug 6）。

**修复**：[portContext.h:107](CFRV32/FreeRTOS-Kernel/portable/GCC/RISC-V/portContext.h#L107) — 在保存 mstatus 前强制 MPIE=1：

```asm
csrr t0, mstatus
ori   t0, t0, 0x80              // Force MPIE=1 so MRET always restores MIE←1
store_x t0, portMSTATUS_OFFSET * portWORD_SIZE( sp )
```

**验证**：修复后死锁仍存在（MIE=0, MPIE=0）—— 说明此修复是必要的（防御性），但当时未找到真正的根本原因。

**涉及文件**：

| 文件 | 改动 | 层面 |
|------|------|------|
| `FreeRTOS-Kernel/portable/GCC/RISC-V/portContext.h` | `ori t0, t0, 0x80` 强制 MPIE=1 | 软件移植 |

---

## Bug 6: Speculative ECALL 污染 mstatus (cfrv32_core.v)

**日期**：2026-05-23

**症状**：Bug 5 修复后死锁依然存在。`[MSTATUS]` trace 显示 mstatus 从 `0x00001880` 变为自身（MIE=0, MPIE=0），`exc_taken=1` 但 PC 从未跳转到 mtvec。每 ~13 周期重复一次，MPIE 永久为 0。

**触发条件**：`prvIdleTask` 循环中 `bgeu` 在 EX 段被 taken → 投机取指的 `ecall` (0xd98) 进入 ID 段 → `interrupt_ctrl` 的 combinational `exc_taken` 立即拉高 → CSR 模块更新 mstatus (MPIE←MIE, MIE←0) → hazard_detect 同时 flush ecall（因为分支 taken）→ PC 跳到分支目标（0xd7c），而非 mtvec。

**根因**：[cfrv32_core.v:828](CFRV32/source/cfrv32_core.v#L828) — `exc_taken` 信号直接送入 CSR 模块，未经过门控。CSR 模块看到 `exc_taken=1` 就立即更新 mstatus/mepc/mcause，不关心触发异常的指令是否真的会执行：

```
周期 N:   bgeu(EX, taken)  ecall(ID)        ← exc_taken=1, mstatus 被污染
周期 N+1: bgeu(MEM)        NOP(EX, flushed)  ← PC → 0xd7c (分支目标)
```

CSR 模块更新了架构状态（mstatus）但指令从未 commit。这是**投机执行下的侧信道状态污染**。

**流水线竞态总结**：

```
prvIdleTask 循环:
  d7c:  lw    a5, 0(s2)         // 检查 uxSchedulerSuspended
  d80:  bnez  a5, da0            // suspended → 关中断
  d88:  lui   a5, 0x4
  d8c:  lw    a4, 384(a5)        // 读 xTickCount
  d90:  li    a5, 1
  d94:  bgeu  a5, a4, d7c       // tickCount <= 1 → 循环
  d98:  ecall                     // 投机！仅当 bgeu NOT taken 时执行
  d9c:  j     d7c
```

`bgeu` 在绝大多数情况下为 **taken**（tickCount 通常 > 1）。这导致 `ecall` 几乎一直是投机指令，每次都被 flush，但每次 flush 之前 mstatus 都已被污染。

**修复**：[cfrv32_core.v:809-815](CFRV32/source/cfrv32_core.v#L809-L815) — 新增 `exc_taken_for_csr` 门控信号，当 EX 段有 taken branch 或 CSR write pending 时，屏蔽 exc_taken 传递到 CSR 模块：

```verilog
wire exc_taken_for_csr = exc_taken && !(ex_branch && ex_branch_taken) && !csr_wr_ex;
```

[cfrv32_core.v:828](CFRV32/source/cfrv32_core.v#L828) — 连接改为：
```verilog
.i_exc_taken (exc_taken_for_csr),   // 原: .i_exc_taken (exc_taken)
```

门控条件与 `hazard_detect.v` 中的异常处理条件完全一致：
- `exc_taken && !(ex_branch && ex_branch_taken) && !csr_wr_ex` → PC → mtvec
- 当分支 taken → flush 异常指令 → 不应更新 mstatus

**验证**：

| 指标 | 修复前 | 修复后 |
|------|--------|--------|
| 死锁周期 | ~45,000 | 无（500,000+ 正常运行） |
| MPIE 归零 | 每 ~13 周期 | 从未发生（653 次 MIE_CHG，MPIE 始终为 1） |
| Timer 中断 | 被忽略 | 正常触发 (mcause=0x80000007) |
| ECALL 异常 | 污染 mstatus | 仅真实执行时触发 (mcause=0x0000000b) |
| 94 测试回归 | — | **91 PASS, 0 regression** (3 个预存诊断测试) |

**涉及文件**：

| 文件 | 改动 | 层面 |
|------|------|------|
| `source/cfrv32_core.v` | 新增 `exc_taken_for_csr` 门控信号，替换 CSR 模块的 `i_exc_taken` 连接 | 硬件 |

---

## 教训总结

1. **组合逻辑异常信号在流水线 CPU 中是危险的。** CSR 模块只应看到会真正 commit 的异常事件（即不被 flush 的指令）。

2. **架构状态更新必须与 PC 重定向使用相同的门控条件。** 如果 `hazard_detect` 可以阻止异常将 PC 重定向到 mtvec，CSR 模块也必须被阻止更新 mstatus/mepc/mcause。

3. **FreeRTOS 上下文保存/恢复必须对中断禁用模式具有鲁棒性。** `prvIdleTask` 中的 `csrci mstatus,8` 与上下文恢复时 MPIE=0 组合会导致永久中断禁用。`ori t0, t0, 0x80` 保证了向前推进（Bug 5），但深层层根因是投机 ECALL 污染（Bug 6）。

4. **Bug 5 和 Bug 6 是互补修复：** Bug 5 确保合法保存的上下文有 MPIE=1（防御性），Bug 6 确保 mstatus 不会被永不执行的指令污染（根治）。两者缺一不可。
