# CFRV32 — APB 写 → CSR 读 时序竞争修复

## 背景

`mtime_irq_diag2` 中断诊断测试失败。该测试执行流程：

1. 设置 mtimecmp = 5000
2. 开启定时器中断（mie.MTIE = 1）
3. 轮询等待 mtime >= mtimecmp → 触发中断
4. ISR 中清除 MTIMECMP（APB 写）→ 立即读 MIP CSR（csrrw）→ 检查 MTIP 已清除
5. 若 MTIP 仍为 1 → 测试失败

## 根因

APB 写操作通过 Verilog NBA（Non-Blocking Assignment）在时钟上升沿更新硬件状态。CSR 读是组合逻辑，在同一时钟周期的 active events 队列中执行，**早于 NBA 队列**，因此读到的是更新前的旧值。

具体时序：

```
posedge clk:
  active events: CSR 读 MIP → mip_reg 还是旧值 → MTIP=1 → 误判
  NBA events:    APB bridge → mtime.o_irq → i_mip_pins → MIP 更新（太晚了）
```

之前通过软件插入 2 个 NOP 规避了此问题，但软件 workaround 不优雅。

## 修复方案

### 1. AHB Master 写信号缓冲（[ahb_master.v](source/ahb_master.v)）

**问题**：CPU 流水线在 APB 事务期间可能推进，导致 `i_cpu_write/addr/wdata` 变化，破坏正在进行的 AHB 写事务。

**修复**：在总线事务开始时（IDLE → ADDR 跳变）锁存写控制信号，后续使用锁存值驱动总线。

```verilog
reg        req_write;
reg [31:0] req_addr;
reg [31:0] req_wdata;
reg  [1:0] req_size;

always @(posedge i_hclk or negedge i_hreset_n) begin
    if (!i_hreset_n) begin
        req_write <= 1'b0;
        req_addr  <= 32'd0;
        req_wdata <= 32'd0;
        req_size  <= 2'b0;
    end else if (state == IDLE && i_cpu_req) begin
        req_write <= i_cpu_write;
        req_addr  <= i_cpu_addr;
        req_wdata <= i_cpu_wdata;
        req_size  <= i_cpu_size;
    end
end
```

### 2. EX/MEM stall 策略调整（[cfrv32_core.v](source/cfrv32_core.v)）

**原有问题**：`ex_mem_stall` 有 override 逻辑，允许 APB store 提前离开 MEM 段。

**修复**：移除 override，APB store 在 MEM 段完整等待事务完成。CSR 指令被 `apb_csr_hazard` 机制 stall 在 ID 段，等 APB ack + NBA 触发后才进入 EX 段读 MIP。

```verilog
// 改前：ex_mem_stall = ahb_stall && !(ex_apb_wr && dec_csr_sel)
// 改后：
assign ex_mem_stall = ahb_stall;
```

### 3. 寄存器堆仿真初始化（[regfile.v](source/regfile.v)）

**问题**：Verilog 仿真中 `regs[0:31]` 默认为 X 态。BLT 分支比较读取未初始化寄存器时产生 X，导致轮询循环提前退出。

**修复**：添加 `initial` 块清零全部寄存器。

```verilog
integer k;
initial begin
    for (k = 0; k < 32; k = k + 1)
        regs[k] = 32'd0;
end
```

此问题在 2-NOP 版本中被掩盖（不同 NOP 数量改变了寄存器写时序），0-NOP 版本暴露了它。

## 验证结果

### mtime_irq_diag2 测试

```
*** MTIME IRQ DIAG2 TEST PASSED ***
tohost = 0
cycles = 562
t5 (loop counter): 1 → 43, timer fired at iteration 43
MTIMECMP cleared, MTIP verified low after ISR
0 NOPs required (纯 RTL 修复，无需软件 workaround)
```

### 全量回归测试（73/73 通过）

| 测试组 | 数量 | 结果 |
|--------|------|------|
| RV32I 基础指令（add/sub/sll/...） | 30 | 全部 tohost=0 |
| 分支/跳转（beq/bne/blt/jal/jalr） | 10 | 全部 tohost=0 |
| Load/Store（lb/lh/lw/sb/sh/sw） | 9 | 全部 tohost=0 |
| 特权/CSR（csr/scall/illegal/mcsr/zicntr） | 5 | 全部 tohost=0 |
| C 程序（test1–test10） | 10 | 全部通过 |
| 诊断测试（min_lh/sanity/common diag） | 19 | 全部通过 |

所有通过均为 tohost=0 功能性通过（自检上报），非超时退出。IPC 范围 0.779–0.998。

## 涉及文件

| 文件 | 改动量 | 改动类型 |
|------|--------|---------|
| `source/ahb_master.v` | +20 行 | 写信号缓冲寄存器 + AHB 输出改用锁存值 |
| `source/cfrv32_core.v` | -2 行 | `ex_mem_stall` 简化 |
| `source/regfile.v` | +6 行 | 仿真初始化 initial 块 |

测试汇编 `mtime_irq_diag2.S` 无需修改（已是 0-NOP 版本）。

## 关键洞见

1. **APB 桥是跨时钟域桥梁**，写操作通过 NBA 生效有一个时钟周期的延迟。CSR 读在 active events 阶段，APB 写在 NBA 阶段，这是 Verilog 仿真语义决定的，硬件综合后无此问题。

2. **`apb_csr_hazard` 机制**是正确解法：stall CSR 指令在 ID 段，等 APB store 完成（ack）+ NBA 触发（下一 active events）后再推进。相比插入 NOP，这是硬件层面的 clean fix。

3. **仿真 X 传播是常见的隐藏陷阱**。`regfile` 未初始化在综合时无影响（FPGA 寄存器上电值确定），但仿真中 X 会导致分支比较、forwarding 等组合逻辑产生 X，表现为随机的测试失败。
