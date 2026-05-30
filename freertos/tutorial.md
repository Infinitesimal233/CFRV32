# CFRV32 FreeRTOS — 移植教程

## 0. 前置阅读

本教程假设你已读过 `../my_soft/tutorial.md`，了解 CFRV32 的内存地图、编译流水线、以及 `code.hex`/`data.hex` 的生成和加载方式。如未读过，请先完成 my_soft 教程再回来。

本移植基于 **FreeRTOS-Kernel V10.6.2** 官方的 `portable/GCC/RISC-V` 移植代码。

---

## 1. 目录结构

```
freertos/
├── build.bat          # 编译 main.c → code.hex + data.hex
├── build_adv.bat      # 编译 main_adv.c → code_adv.hex + data_adv.hex
├── clr.bat            # 清理所有编译产物 (main + adv 共用)
├── run_sim.bat        # 仿真 main.c (SoC 级, 含 UART/GPIO/MTIME)
├── run_sim_adv.bat    # 仿真 main_adv.c (自检测试, 写 tohost)
├── link.lds            # FreeRTOS 链接脚本
├── crt0.S              # 启动代码 (栈, .bss 清零, mtvec, 中断使能)
├── main.c              # Demo: LED 闪烁 + UART 打印 (双任务)
├── main_adv.c          # ★ 进阶测试: 6 项内核功能自检 (写 tohost)
├── FreeRTOSConfig.h    # FreeRTOS 内核配置
├── freertos_risc_v_chip_specific_extensions.h  # 芯片级配置 (CLINT/MTIME)
└── tutorial.md         # ★ 本教程
```

依赖的外部目录：

```
CFRV32/
├── FreeRTOS-Kernel/            # FreeRTOS 内核源码 (需手动 git clone)
│   ├── tasks.c, queue.c, list.c, timers.c
│   ├── portable/GCC/RISC-V/
│   │   ├── port.c, portmacro.h, portASM.S, portContext.h
│   │   └── chip_specific_extensions/  (被本目录的同名 header 覆盖)
│   └── portable/MemMang/heap_4.c
│
├── riscv_mini_gcc/             # RISC-V GCC 工具链
└── my_soft/hex2raw.py          # ELF → code.hex + data.hex
```

---

## 2. FreeRTOS 在 CFRV32 上的运行机制

### 2.1 启动流程

```
复位 → _start (crt0.S)
         │
         ├─ 1. 设 sp = 0x7FF0 (DRAM 顶部)
         │
         ├─ 2. 清零 .bss 段
         │
         ├─ 3. 设置 mtvec → freertos_risc_v_trap_handler
         │     (FreeRTOS portASM.S 实现的中断入口)
         │
         ├─ 4. 使能定时器中断 (MTIE) + 外部中断 (MEIE)
         │
         ├─ 5. 开启全局中断 (mstatus.MIE)
         │
         └─ 6. call main() → 创建任务 → vTaskStartScheduler()
              └─ 设置 mtimecmp 触发第一次 tick
              └─ 调用 xPortStartFirstTask → mret 进入第一个任务
```

**注意**：哈佛架构下 `.data` 已经由 `data.hex` 通过 `$readmemh` 直接加载到 DRAM，启动代码**不执行** ROM→RAM 拷贝（详见第 7 节）。

### 2.2 上下文切换流程

```
Task A 运行中...
  → MTIME 定时器中断 (mtime >= mtimecmp)
    → 硬件自动: mepc ← PC, mcause ← 7, PC ← mtvec
    → freertos_risc_v_trap_handler (portASM.S):
        ├─ 保存 Task A 的 31 个寄存器到 A 的栈
        ├─ 保存 mepc 到栈
        ├─ 切换到 ISR 栈 (加载 xISRStackTop → sp)
        ├─ 调用 xTaskIncrementTick()
        │   └─ 如果需要进行任务切换:
        │       └─ vTaskSwitchContext() 选下一个最高优先级任务
        │       └─ uxSchedulerSuspended = pdFALSE (for portYIELD)
        ├─ Task B 被选中 (假设优先级 > Task A)
        ├─ 恢复 ISR 栈 (sp 切回 Task B 的栈)
        ├─ 恢复 Task B 的 31 个寄存器
        └─ mret → 进入 Task B
```

### 2.3 portYIELD 流程 (任务主动让出 CPU)

```
Task A 调用 vTaskDelay() → portYIELD()
  → ECALL 指令
    → 硬件自动: mepc ← PC (指向 ECALL 下一条), mcause ← 11 (M-mode ECALL)
    → freertos_risc_v_trap_handler:
        ├─ 保存 Task A 上下文
        ├─ 切换到 ISR 栈
        ├─ 根据 mcause==11 判断为 ECALL (不是中断)
        ├─ Task A 状态 → Blocked (vTaskDelay 中)
        ├─ vTaskSwitchContext() → Task B
        └─ mret → 进入 Task B
```

### 2.4 ISR 栈

FreeRTOS 复用 `main()` 的栈作为 ISR 栈（`__freertos_irq_stack_top = 0x7FC0`）。上下文切换期间所有 C 函数（`xTaskIncrementTick`、`vTaskSwitchContext` 等）都在 ISR 栈上执行，**各任务的栈只保存任务自身的寄存器**。

---

## 3. 文件详解

### 3.1 crt0.S — 启动代码

```asm
_start:
    li sp, 0x00007FF0          # 栈顶 = DRAM 末端 (0x8000 - 16)

    # .bss 清零
    la t0, __bss_start
    la t1, __bss_end
    ...

    # 设 mtvec → FreeRTOS trap handler
    la t0, freertos_risc_v_trap_handler
    csrw mtvec, t0

    # 使能定时器中断 + 外部中断
    li t0, 0x880               # MTIE(bit7) + MEIE(bit11)
    csrs mie, t0

    # 开启全局中断
    li t0, 0x8                 # MIE(bit3)
    csrs mstatus, t0

    call main
```

与 bare-metal `my_soft/crt0.S` 的差异：

| 特性 | my_soft crt0.S | FreeRTOS crt0.S |
|------|---------------|-----------------|
| `.data` 拷贝 | 无 (哈佛架构不可用) | 无 (同上) |
| mtvec | 不设置 | → freertos_risc_v_trap_handler |
| 中断使能 | 不开 | MEIE + MTIE + MIE 全开 |
| tohost | main() 返回值写 0x7FFC | 不写 (调度器永不返回) |

### 3.2 link.lds — 链接脚本

```
MEMORY {
    ROM (rx)  : ORIGIN = 0x00000000, LENGTH = 16K   # IRAM
    RAM (rwx) : ORIGIN = 0x00004000, LENGTH = 16K   # DRAM
}

SECTIONS {
    .text   > ROM          # 代码在 IRAM
    .rodata > RAM          # 只读数据在 DRAM
    .data   > RAM AT> ROM  # 已初始化变量: VMA=DRAM, LMA=ROM
    .bss    > RAM          # 未初始化变量: DRAM
}

__freertos_irq_stack_top = ORIGIN(RAM) + LENGTH(RAM) - 64;  # 0x7FC0
```

### 3.3 FreeRTOSConfig.h — 内核配置

| 配置项 | 值 | 说明 |
|--------|----|------|
| `configCPU_CLOCK_HZ` | 200000000 | 仿真时钟 (200MHz) |
| `configTICK_RATE_HZ` | 1000 | FreeRTOS tick = 1ms |
| `configMINIMAL_STACK_SIZE` | 128 | 最小任务栈 (字) |
| `configTOTAL_HEAP_SIZE` | 8192 | 堆大小 (字节) |
| `configMTIME_BASE_ADDRESS` | 0x10000200 | mtime APB 地址 |
| `configMTIMECMP_BASE_ADDRESS` | 0x10000208 | mtimecmp APB 地址 |
| `configUSE_PREEMPTION` | 1 | 抢占式调度 |

### 3.4 frertos_risc_v_chip_specific_extensions.h — 芯片级适配

```c
#define portasmHAS_SIFIVE_CLINT         0   // 无 SiFive CLINT
#define portasmHAS_MTIME                1   // 使用 MTIME (APB 外设)
#define portasmADDITIONAL_CONTEXT_SIZE  0   // 无需额外上下文
```

这个文件位于 `freertos/` 目录，在 Makefile 的 include 路径中排在 FreeRTOS-Kernel 之前，覆盖官方同名文件。

### 3.5 main.c — Demo 程序

两个 FreeRTOS 任务：

- **vLEDTask**：每 500ms 翻转 GPIO[0]，模拟 LED 闪烁
- **vUARTTask**：每 2s 通过 UART 打印心跳信息

FreeRTOS 调度器永不返回，testbench 通过"无死锁 + 指令数充足"判定 PASS/FAIL。

### 3.6 main_adv.c — 进阶自检测试

14 个任务覆盖 FreeRTOS 六项内核功能，**自检测试**（写 `tohost` 报告结果）：

| 测试 | 功能 | 验证方式 |
|------|------|---------|
| T1 | **Queue** (队列) | 生产者→消费者，8 项序列比对 |
| T2 | **Mutex** (互斥锁) | 2 任务各递增 5 次，最终计数 = 10 |
| T3 | **Counting Semaphore** (计数信号量) | 4 workers 竞争 3 slots |
| T4 | **One-shot Timer** (单次定时器) | 回调触发次数检查 |
| T5 | **Task Notification** (任务通知) | ISR 定时器通知任务接收 |
| T6 | **Dynamic Task** (动态任务) | 创建子任务→子任务写标记→子任务自删除 |

**判定规则**：

```c
TOHOST_ADDR = (errors == 0 && done == 0x3F) ? 0 : error_bitmask;
```

| 结果 | tohost 值 | 说明 |
|------|----------|------|
| **PASS** | `0x00000000` | 全部 6 项通过 |
| **FAIL** | `0x000000XX` | XX 为失败测试的位掩码 (T1=bit0, T2=bit1, ...) |
| **TIMEOUT** | 未见 tohost | 仿真超时或任务卡死 |

编译运行：

```bash
# 双击 build_adv.bat  → 生成 code_adv.hex + data_adv.hex
# 双击 run_sim_adv.bat → 仿真 + 显示 TOHOST 结果
```

---

## 4. 平台适配细节

### 4.1 ECALL 作为系统调用 (portYIELD)

`portmacro.h` 中定义：

```c
#define portYIELD()  __asm volatile( "ecall" )
```

CFRV32 的 M-mode ECALL 触发 mcause=11 异常，trap handler 中检查 mcause：
- mcause=11 (ECALL) → 非中断上下文，调 `vTaskSwitchContext`，MRET 回到新任务
- mcause=7 (MTimer IRQ) → 中断上下文，先 `xTaskIncrementTick` 再判断是否需要切换

### 4.2 定时器 (SysTick)

FreeRTOS 的 tick 由 APB MTIME 模块提供，地址 `0x10000200`（mtime）/ `0x10000208`（mtimecmp）。

- `vPortSetupTimerInterrupt()` (port.c)：读 mtime，加 tick 间隔 (200MHz/1000 = 200000)，写回 mtimecmp
- 当 mtime ≥ mtimecmp 时，`apb_mtime.o_irq` 拉高，触发机器定时器中断 (mcause=7)
- ISR 中 `xTaskIncrementTick()` 处理 tick 逻辑后，重设 mtimecmp 为 mtime + 200000

### 4.3 哈佛架构与 .data 初始化

**这是 CFRV32 FreeRTOS 移植中最重要的设计决策。**

标准 RISC-V FreeRTOS 的启动代码会从 ROM 拷贝 `.data` 到 RAM：

```asm
la t0, _data_lma        # ROM 中的 LMA
la t1, _data_start      # RAM 中的 VMA
# lw t2, 0(t0)          # ← 哈佛架构下失败! (bus_mux 不路由 IRAM 读)
# sw t2, 0(t1)          #    读的都是 0
```

CFRV32 是哈佛架构，数据通路只路由到 DRAM 或 APB，不路由到 IRAM。等价于 **CPU 的 load/store 指令看不到 IRAM**。

**解决方案**：不在软件中拷贝。`data.hex` 由 `hex2raw.py` 按 VMA 生成，`$readmemh` 在仿真初始化时直接把数据加载到 DRAM 数组。FPGA 上则通过 BRAM INIT 属性在配置阶段加载。两阶段都是"免费"的——不需要运行时指令。

**hex2raw.py 的 LMA 填充**：虽然软件不拷贝，但工具链仍然会填充 ROM 中 LMA 对应的位置（当 `p_paddr != p_vaddr` 时），这是为了兼容未来可能的冯诺依曼模式或 FPGA BRAM 双端口初始化需求。

参考 Bug 3 (见 `../buglog.md`)。

---

## 5. 操作步骤

### 步骤 1：获取 FreeRTOS-Kernel 源码

```bash
cd CFRV32 && git clone --depth 1 --branch V10.6.2 \
  https://github.com/FreeRTOS/FreeRTOS-Kernel.git
```

> 如果已克隆，跳过此步。FreeRTOS-Kernel 目录在 `CFRV32/` 下。

### 步骤 2：双击 `build.bat` 编译

```
build.bat 自动完成:
  ┌──────────────────────────────────┐
  │ [Clean] 删除旧编译产物            │
  │                                  │
  │ [1/3] 直接调用 RISC-V GCC        │
  │   ├── ASM: crt0.S + portASM.S    │
  │   ├── CC:  main.c                │
  │   ├── CC:  FreeRTOS 内核源文件    │
  │   │   (tasks.c, queue.c, list.c, │
  │   │    timers.c, port.c, heap_4.c)│
  │   ├── LD:  firmware.elf          │
  │   └── OBJDUMP: firmware.dump     │
  │                                  │
  │ [2/3] python hex2raw.py          │
  │   → 解析 ELF PT_LOAD 段          │
  │   → 按地址分 ROM/RAM             │
  │   → 生成 code.hex + data.hex     │
  └──────────────────────────────────┘
```

> **不再依赖 make** — build.bat 直接调用 `riscv-none-embed-gcc`，无需安装 MSYS2/MinGW。

编译产物大小参考：

| 段 | 大小 | 说明 |
|----|------|------|
| `.text` | ~8KB | FreeRTOS 内核 + 启动 + demo 代码 |
| `.rodata` + `.data` | ~0.5KB | 全局变量初始值 |
| `.bss` | ~8KB | FreeRTOS heap (8192 字节) + 内核状态 |
| 栈 | ~0.5KB | 任务栈 × 2 + ISR 栈 |

### 步骤 3：双击 `run_sim.bat` 仿真

```
run_sim.bat 自动完成:
  ┌──────────────────────────────────┐
  │ Vivado 自动检测                   │
  │   (2023.2 / 2024.1 / 2024.2 / PATH)│
  │                                  │
  │ [Clean] rmdir xsim.dir           │
  │   清除旧的 elaboration 快照       │
  │                                  │
  │ [1/3] xvlog (call xvlog ...)     │
  │   编译全部 RTL + SoC + 外设       │
  │                                  │
  │ [2/3] xelab (call xelab ...)     │
  │   加载 code.hex → IRAM           │
  │   加载 data.hex → DRAM           │
  │                                  │
  │ [3/3] xsim --runall              │
  │   SoC 仿真, 500k 周期 (2.5ms)     │
  │   UART loopback + GPIO + MTIME   │
  │   监控: 超时/死锁检测             │
  │   ~200k 周期首次 tick 中断        │
  └──────────────────────────────────┘
```

> **注意**：所有 Vivado 命令使用 `call` 前缀。因为 `xvlog`/`xelab`/`xsim` 是 `.bat` 包装器，不加 `call` 会导致控制权转移，脚本直接退出。详见 Q6。

**注意**：FreeRTOS 的 `main()` 永不返回（`vTaskStartScheduler` 是无限循环），所以 testbench 不会收到 tohost 写入。判定规则为：

| 结果 | 条件 |
|------|------|
| **PASS** | 500k 周期内无死锁 (PC 不卡死 120+ 周期) + 指令退休 ≥ 50 条 |
| **FAIL** | 死锁、超时、PC 跳变异常 |

仿真日志自动拷贝到 `freertos/` 目录：
- `xsim_soc.log` — 仿真结果
- `xelab_soc.log` — Elaboration 日志 (在 testbench\)
- `xvlog_soc.log` — 编译日志 (在 testbench\)

### 步骤 4：查看仿真结果

**Demo (main.c)**：

```
Total cycles   = 500000
Instructions   = ~580000
Final PC       = 0x00001f64
timer_irq      = 1              ← 定时器中断在工作
mtimecmp      = {00000000, 00030D40}  ← ~200k ticks 定时器触发
GPIO_OUT       = 0x00000001     ← LED 任务在翻转
*** TEST PASSED ***
```

**进阶测试 (main_adv.c)**：

```
TOHOST: write detected at cycle 384712
TOHOST: value = 0x00000000 (0)
TOHOST: *** TEST PASSED (self-reported) ***
Final PC       = 0x00003F80
Total cycles   = 384712
Instructions   = ~350000
*** TEST PASSED ***
```

> 如果 TOHOST 非零，其十六进制值对应失败测试的位掩码 (T1=bit0, ..., T6=bit5)。

也可以通过波形文件 `dump_soc.vcd` 观察上下文切换的精确时序。

### 步骤 5（可选）：进阶自检测试

```bash
# 双击 build_adv.bat  → 编译 main_adv.c → code_adv.hex + data_adv.hex
# 双击 run_sim_adv.bat → 仿真 → 自动显示 TOHOST 结果
```

`main_adv.c` 包含 6 项内核功能测试，自检通过则写 `tohost=0`，失败写错误位掩码。适合验证移植完整性和回归测试。

### 步骤 6：清理

双击 `clr.bat` 清理所有编译产物（main.c 和 main_adv.c 的 `.hex`、`.elf`、`.o`、`.log` 等），以及 `testbench\*.log`。

---

## 6. 波形调试

### 6.1 VCD 波形

testbench 自动生成 `dump_soc.vcd`，包含所有层级信号。关键信号：

| 信号 | 含义 | 调试用途 |
|------|------|---------|
| `dbg_pc` | 当前 PC | 跟踪代码执行, 发现异常跳转 |
| `dbg_instr` | 当前指令编码 | 验证取指 |
| `rf_sp` | 寄存器 x2 (sp) | 跟踪栈切换 (任务栈 ↔ ISR 栈) |
| `core_mcause` | 异常原因 | 区分 ECALL/中断/非法指令 |
| `core_mepc` | 异常返回地址 | 验证 MRET 目标 |
| `dbg_timer_irq` | 定时器中断线 | 查看 tick 时序 |
| `ser_tx` | UART 发送线 | 验证 UART 输出 |

### 6.2 testbench 探针

tb_cfrv32_soc.sv 已内置 ISR 栈探针：

```
[ISR_STK_WR]  cycle=12653  addr=0x00007FBC  val=0x00000a44  sp=0x7FC0
  ↑ ISR 栈写入: 向 0x7FBC (ra slot) 存入返回地址
[ISR_STK_AREA] cycle=12653  addr=0x00007FB4  val=0x000003FF  sp=0x7FC0
  ↑ ISR 栈区域 (0x7FB0-0x7FFF) 的任何写入都会被记录
```

---

## 7. 如何扩展

### 7.1 增加新任务

在 `main.c` 中添加：

```c
static void vMyTask(void *pvParameters) {
    for (;;) {
        // 业务逻辑
        vTaskDelay(pdMS_TO_TICKS(100));
    }
}

// 在 main() 中创建:
xTaskCreate(vMyTask, "MyTask", configMINIMAL_STACK_SIZE, NULL,
            configMAX_PRIORITIES - 3, NULL);
```

### 7.2 使用队列

```c
#include "queue.h"

QueueHandle_t xQueue = xQueueCreate(16, sizeof(uint32_t));

// 任务 A 发送:
uint32_t val = 42;
xQueueSend(xQueue, &val, portMAX_DELAY);

// 任务 B 接收:
xQueueReceive(xQueue, &val, portMAX_DELAY);
```

### 7.3 调整时钟频率

`FreeRTOSConfig.h` 中改 `configCPU_CLOCK_HZ`：
- 仿真 (200MHz): 保持当前值
- FPGA (50MHz): 改为 50000000，同时调整 `port.c` 中的 tick 间隔计算

---

## 8. 常见问题

### Q1: 仿真显示 TIMEOUT？
**A**: 可能是代码大小超了。检查 `firmware.dump` 中 `.text` 段大小是否 > 16KB，适当裁减 `FreeRTOSConfig.h` 中的 `INCLUDE_*` 宏。

### Q2: 编译报 "undefined reference to xTaskCreate"？
**A**: 检查 `FreeRTOS-Kernel` 目录是否在 `CFRV32/` 下，以及 `build.bat` 中 `FREERTOS` 路径是否正确 (`..\FreeRTOS-Kernel`)。

### Q3: PC 卡死在某个地址？
**A**: 在 `xsim_soc.log` 中搜索 `TRAP`、`RESTART`、`DEADLOCK` 关键字。常见原因：
- 栈溢出（`configMINIMAL_STACK_SIZE` 太小）
- 中断未使能（`mie`/`mstatus.MIE` 没设对）
- mtimecmp 未正确写入

### Q4: 为什么 main() 不写 tohost？
**A**: FreeRTOS 调度器是死循环。testbench 改用"无死锁 + 指令数充足"判定通过。

### Q5: 双击 run_sim.bat 窗口一闪而过 / 没有任何日志文件？

**A**: 这是 cmd.exe 的经典问题。Vivado 的 `xvlog`/`xelab`/`xsim` 是 `.bat` 包装脚本（位于 `C:\Xilinx\Vivado\20XX.X\bin\`）。在 cmd.exe 中，从一个 `.bat` 调用另一个 `.bat` 时，**必须使用 `call` 前缀**，否则控制权将永久转移，被调用的脚本退出时整个 cmd 窗口也随之关闭。

脚本中已正确使用 `call xvlog`、`call xelab`、`call xsim`。如果你在自定义脚本中遇到此问题，检查是否遗漏了 `call`。

另一个可能：旧的 `xsim.dir` 工作库损坏。脚本启动时会执行 `rmdir /S /Q xsim.dir` 自动清理。

### Q6: data.hex 正确但全局变量初始值是 0？
**A**: 参见 Bug 3。确认：
1. `crt0.S` 中没有 `.data` 拷贝循环（哈佛架构下会导致覆盖）
2. `hex2raw.py` 版本已包含 LMA 填充（用于兼容性，非运行时依赖）

---

## 9. 与 my_soft 的对比

| 对比维度 | my_soft (裸机) | freertos (RTOS) |
|---------|---------------|-----------------|
| 调度模型 | 单循环 + 中断 | 抢占式多任务 |
| mtvec | 不设 | → freertos_risc_v_trap_handler |
| 中断 | 可选 | 必需 (MTIE + MEIE) |
| 栈 | 1 个 (main 栈) | 2+ 个任务栈 + 1 个 ISR 栈 |
| tohost | main() 返回值 | main_adv.c 写 tohost; main.c 不写 |
| 判定 | tohost==0 → PASS | main_adv.c: tohost==0; main.c: 无死锁+指令计数 |
| 代码量 | ~1KB | ~10KB |
| 数据量 | ~0.5KB | ~9KB (含 heap) |

### main.c vs main_adv.c

| 对比维度 | main.c (Demo) | main_adv.c (进阶) |
|---------|--------------|-------------------|
| 任务数 | 2 | 14 |
| 覆盖功能 | LED + UART | Queue, Mutex, Semaphore, Timer, Notification, Dynamic Task |
| 判定方式 | 无死锁+指令计数 | 自检 → tohost=0 (PASS) / error_mask (FAIL) |
| 仿真时长 | ~500k 周期 | ~400k 周期 (提前结束) |
| 编译命令 | `build.bat` | `build_adv.bat` |
| 仿真命令 | `run_sim.bat` | `run_sim_adv.bat` |

---

## 10. 参考链接

- **FreeRTOS-Kernel**: https://github.com/FreeRTOS/FreeRTOS-Kernel
- **CFRV32 Bug 修复记录**: `../BUGLOG.md`
- **CFRV32 设计规格**: `../cfrv32_design_spec.md`
- **CFRV32 裸机教程**: `../my_soft/tutorial.md`
- **RISC-V 特权架构**: 《RISC-V Privileged Architecture》v1.10+

---

*教程版本: 2026-05-23 (updated) | CFRV32 项目 | FreeRTOS V10.6.2*
