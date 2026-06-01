# CFRV32 FPGA 上板部署指南

本文档记录将 CFRV32 SoC 部署到 ALINX AXU15EG（`xczu15eg-ffvb1156-2-i`）开发板的完整流程。

## 1. 概述

```
main.c → riscv-gcc → firmware.elf → hex2raw.py → code.hex/data.hex
                                                         ↓
cfrv32_fpga_top.v + cfrv32_soc.v + ... → Vivado synth → impl → bitstream → FPGA
                                                         ↑
                                            axu15eg_board.xdc
```

核心文件：

| 文件 | 作用 |
|------|------|
| `source/cfrv32_fpga_top.v` | FPGA 顶层 wrapper（IBUFDS + BUFG + POR + SoC 例化） |
| `source/cfrv32_soc.v` | SoC 顶层（CPU + AHB/APB 总线 + 外设） |
| `xdc/axu15eg_board.xdc` | 板级引脚约束（时钟/LED/UART/按键） |
| `my_soft/main.c` | 用户 C 程序 |
| `my_soft/pre.tcl` | 综合/实现前自动拷贝 hex 文件 |

## 2. 硬件连接

| 信号 | FPGA 引脚 | IO Standard | 板级标签 |
|------|----------|------------|---------|
| 200MHz 差分时钟 P/N | AL8 / AL7 | DIFF_SSTL12 | PL_CLK0 |
| PL 用户按键 | AN12 | LVCMOS33 | PL_KEY |
| PL 用户 LED1 | AM13 | LVCMOS33 | PL_LED1 |
| PL 用户 LED2 | AP12 | LVCMOS33 | PL_LED2 |
| PL UART TX | D10 | LVCMOS33 | PL_UART_TX |
| PL UART RX | D11 | LVCMOS33 | PL_UART_RX |

> **注意**：LED 低电平点亮。`GPIO_OUT = 0` 时 LED 亮，`= 1` 时灭。

## 3. 编译固件

在 Windows 资源管理器中，**双击** `CFRV32\my_soft\build.bat` 即可完成编译。

`build.bat` 内部流程：
1. `make.exe -B` 调用 riscv-gcc 编译 `crt0.S` + `main.c` → `firmware.elf`（`-march=rv32i`，无硬件乘除）
2. `hex2raw.py firmware.elf` 解析 ELF，按 LMA 拆分为：
   - `code.hex` → IRAM（0x00000000）
   - `data.hex` → DRAM（0x00004000）

`main.c` 示例（PL_LED1 每隔 1 秒亮暗切换）：

```c
int main(void) {
    volatile unsigned int *GPIO_DIR = (volatile unsigned int *)0x10000004;
    volatile unsigned int *GPIO_OUT = (volatile unsigned int *)0x10000000;
    volatile unsigned int *MTIME   = (volatile unsigned int *)0x10000200;

    *GPIO_DIR = 0x00000001;    // 仅 GPIO[0] (LED1) 为输出

    while (1) {
        *GPIO_OUT ^= 0x1;      // 翻转 LED1

        unsigned int t0 = *MTIME;
        while ((*MTIME - t0) < 200000000);  // 1 秒 @ 200MHz
    }
}
```

> **仿真提示**：仿真时将 `200000000` 改为 `200`（1μs），否则仿真时间过长。

## 4. Vivado 工程配置

### 4.1 新建工程

- **Project Name**：随意
- **Project Location**：`D:\FPGA\Vivado_Proj\`
- **Part**：`xczu15eg-ffvb1156-2-i`（在 Boards 标签页搜索）

### 4.2 添加源文件

**Add Sources → Add or create design sources** → 添加 `CFRV32/source/` 下**全部** `.v` 文件。

> `apb_mtime.v` 含 `$display`/`$isunknown`，综合请使用剥离了调试代码的 `apb_mtime_synth.v`。如果两个文件都添加到了工程，在 Source 面板右键 `apb_mtime.v` → **Set File Type** → **Simulation Only**。

### 4.3 添加约束文件

**Add Sources → Add or create constraints** → 添加：

```
CFRV32/xdc/axu15eg_board.xdc
```

约束文件核心内容：

```tcl
# 200MHz 差分时钟
create_clock -period 5.000 -name sys_clk -waveform {0.000 2.500} [get_ports i_sys_clk_p]
set_property PACKAGE_PIN AL8  [get_ports i_sys_clk_p]
set_property PACKAGE_PIN AL7  [get_ports i_sys_clk_n]

# PL 用户按键（低有效，设为异步路径）
set_property PACKAGE_PIN AN12 [get_ports i_ext_rst_n]
set_false_path -from [get_ports i_ext_rst_n]

# LED（低速外设，不需要 200MHz 时序）
set_property PACKAGE_PIN AM13 [get_ports o_led1]
set_false_path -to [get_ports {o_led1 o_led2}]

# UART（115200 bps，低速）
set_property PACKAGE_PIN D10  [get_ports o_ser_tx]
set_property PACKAGE_PIN D11  [get_ports i_ser_rx]
set_false_path -to [get_ports {o_ser_tx}]
```

> **为什么 LED 和 UART 要设 false_path？** LVCMOS33 的 OBUF 延迟 ~2.8ns，加上时钟插入延迟 ~3.6ns 已超过 5ns 时钟周期。但这些外设速度极慢（LED 1Hz，UART 115200 bps = 8680ns/bit），不满足 200MHz 时序不影响功能。去掉这些虚假违例后，内部逻辑 fmax ≈ 201 MHz。

### 4.4 拷贝 hex 文件

将每次 build 生成的最新 hex 文件拷贝到 Vivado 工程根目录（`.xpr` 同级）：

```
my_soft/code.hex  →  工程目录/
my_soft/data.hex  →  工程目录/
```

### 4.5 配置 pre-synthesis / pre-implementation 脚本

Vivado 综合和实现的实际工作目录在 `runs/synth_1/`（或 `runs/impl_1/`），而非工程根目录。`$readmemh` 从 runs 目录找 hex 文件，因此每次综合/实现前需要自动拷贝。

#### 步骤 1：拷贝 pre.tcl 到工程目录

`my_soft/` 下已准备好 `pre.tcl`，直接拷到工程根目录（`.xpr` 同级）：

```tcl
# pre.tcl —— 综合/实现前自动拷贝 hex 到 runs 目录
file copy -force "../../code.hex" "./code.hex"
file copy -force "../../data.hex" "./data.hex"
```

`../../` 从 runs 子目录回到工程根目录，所以不需要绝对路径。

#### 步骤 2：在 Vivado 中注册

- **Flow Navigator → Settings → Synthesis** → 找到 **tcl.pre** 栏 → 填入 `pre.tcl`
- **Flow Navigator → Settings → Implementation** → 找到 **tcl.pre** 栏 → 也填入 `pre.tcl`

之后每次点 Run Synthesis 或 Run Implementation，Vivado 自动执行 `pre.tcl` 把 hex 从工程根目录拷到 runs 下。**修改 main.c 后只需重新双击 build.bat + 拷贝 hex 到工程根目录，无需再手动管 runs 目录**。

## 5. 综合与实现

### 5.1 GUI 方式

1. 左侧 Flow Navigator → **Run Synthesis** → 等待完成
2. 打开 Synthesized Design → **Report Timing Summary** 确认 WNS ≥ 0
3. **Run Implementation** → 等待完成
4. **Generate Bitstream**

### 5.2 命令行方式（可选）

```tcl
# impl_fpga.tcl 位于 CFRV32/ 下
vivado -mode batch -source impl_fpga.tcl
```

## 6. 仿真调试

若需在 Vivado GUI 中运行仿真（`tb_led.v`，位于 CFRV32/sim/ ），需要链接 Xilinx 原语库：

1. 左侧 Flow Navigator → 右键 **Simulation** → **Simulation Settings**
2. 弹出窗口选 **Simulation** 标签页
3. 找到 **xelab.more_options** 栏，填入：
   ```
   -L unisims_ver
   ```
4. **OK**，然后重新跑仿真

不加这一项，`IBUFDS` 和 `BUFG` 的仿真模型找不到，时钟不会翻转。

## 7. 上板验证

1. 连接 JTAG 下载器到开发板
2. **Hardware Manager → Open Target → Auto Connect**
3. **Program Device** → 选择生成的 `.bit` 文件
4. 观察 PL_LED1 是否以 1Hz 频率闪烁

## 8. 常见问题

| 现象 | 原因 | 解决 |
|------|------|------|
| LED 常亮，不闪烁 | hex 未加载进 BRAM | 检查 pre.tcl 是否配置，查看 runs/synth_1/ 下有无 code.hex |
| 综合日志：`could not open $readmem data file` | hex 文件不在 runs 目录 | 同上 |
| 仿真找不到 IBUFDS/BUFG | 未链接 unisims 库 | Simulation Settings → xelab.more_options 填入 `-L unisims_ver` |
| 仿真时钟不走 / LED 不翻转 | hex 文件不在 xsim 工作目录 | 把 hex 拷贝到 `工程名.sim/sim_1/behav/xsim/` 下 |
| LED 不亮，完全不亮 | LED2 硬件故障 | 只使用 LED1（`GPIO_OUT` bit0），修改 `main.c` |
| fmax < 150 MHz | OBUF 慢速 IO 拖累时序 | LED/UART 输出加 `set_false_path` |
| LED 闪烁间隔明显偏长 | 用 MTIME（APB 外设）做延时，总线延迟累积 | 换用 `mcycle`（CSR 寄存器），见第 9 节 |

## 9. 精确定时：mcycle 替代 MTIME

### 9.1 问题

最初 LED 闪烁用 MTIME（`0x10000200`）做延时，上板后发现间隔明显超过 1 秒。原因是 MTIME 是 APB 总线外设，每次 `*MTIME` 读取要走完整的总线路径：

```
CPU → AHB Master → bus_mux → APB Bridge → APB Decoder → apb_mtime → 原路返回
```

单次读取约 20+ 个 cycle，在 tight loop 中反复读取延迟会累积。

### 9.2 解决方案：mcycle

CFRV32 的 CSR 模块实现了 `mcycle` 寄存器（RISC-V 标准性能计数器，地址 `0xB00`），每周期 +1，`csrr` 指令 1 周期直接读取，无总线开销。

### 9.3 代码对比

**旧方案（MTIME，误差大）**：

```c
volatile unsigned int *MTIME = (volatile unsigned int *)0x10000200;

unsigned int t0 = *MTIME;
while ((*MTIME - t0) < 200000000);   // 每轮读数 20+ 周期延迟
```

**新方案（mcycle，精确）**：

```c
unsigned int t0;
asm volatile("csrr %0, cycle" : "=r"(t0));
unsigned int t1;
do {
    asm volatile("csrr %0, cycle" : "=r"(t1));
} while ((t1 - t0) < 200000000);     // 单指令 1 周期，无延迟
```

> `asm volatile` 是 GCC 内联汇编扩展，IDE 的 C 语法检查器可能会报错，但 RISC-V GCC 编译器完全支持。

### 9.4 两种定时器各司其职

| | mcycle (CSR 0xB00) | mtime (APB 0x10000200) |
|------|:---:|:---:|
| 读取延迟 | 1 周期 | ~20+ 周期 |
| 产生中断 | 不能 | `mtime >= mtimecmp` → 触发 IRQ |
| 用途 | 精确软件延时 / 性能计数 | OS tick / FreeRTOS 心跳 |

`mtime` 的正确用途是配合 `mtimecmp` 产生定时器中断，FreeRTOS 的调度心跳依赖于此。软件延时则是 `mcycle` 的活儿。

## 10. UART 回环测试

### 10.1 固件

`main.c` 中注释保留了多个版本，当前激活的是 UART 回环测试：

```c
int main(void) {
    volatile unsigned int *UART_RXDATA = (volatile unsigned int *)0x10000100;
    volatile unsigned int *UART_TXDATA = (volatile unsigned int *)0x10000100;
    volatile unsigned int *UART_STATUS = (volatile unsigned int *)0x10000104;

    while (1) {
        // STATUS bit1 = RX empty (0 = 有数据)
        if ((*UART_STATUS & 0x2) == 0) {
            char c = (char)(*UART_RXDATA & 0xFF);
            *UART_TXDATA = (unsigned int)c;
        }
    }
}
```

行为：等待 PC 发来数据，收到一个字节后原样发回。

### 10.2 硬件连接

AXU15EG 底板有两路 USB-UART（CP2102GM）：一路连 PS 侧，一路连 PL 侧。使用 **PL 侧** 的 Mini USB 接口。

| 信号 | FPGA 引脚 | 板级标签 |
|------|----------|---------|
| PL UART TX | D10 | PL_UART_TX |
| PL UART RX | D11 | PL_UART_RX |

### 10.3 驱动安装

插上 Mini USB 线后，若设备管理器显示 "CP2102N USB to UART Bridge Controller" 带黄色叹号，需安装驱动：

1. 下载 Silicon Labs CP210x 驱动：https://www.silabs.com/developers/usb-to-uart-bridge-vcp-drivers
2. 右键设备 → 更新驱动程序 → 浏览我的电脑 → 选解压后的文件夹
3. 安装后，"端口 (COM 和 LPT)" 下出现 `Silicon Labs CP210x USB to UART Bridge (COMx)`，记下 COM 号

### 10.4 串口助手设置

| 参数 | 值 |
|------|----|
| 波特率 | **115200** |
| 数据位 | 8 |
| 停止位 | 1 |
| 校验位 | 无 |
| 流控 | 无 |

波特率由 `CLK_FREQ / BAUD_RATE = 200,000,000 / 115,200 = 1736` 决定，误差 < 0.007%。数据位（8）、停止位（1）、无校验由 `apb_uart.v` 的 TX/RX 状态机硬件决定，不可软件配置。

### 10.5 验证步骤

1. 编译固件：双击 `my_soft/build.bat`
2. 拷贝 `code.hex` / `data.hex` 到 Vivado 工程根目录
3. 重新生成 bitstream 并下载
4. 打开串口助手，选择对应 COM 口，115200-8-N-1
5. 键盘输入任意字符，观察是否即时回显

上板后成功实现即发即收的 UART 回环，验证了 CPU → AHB → APB Bridge → UART → 物理串口这条链路正常工作。

## 11. 综合测试上板结果

固件使用 `main.c` 中综合测试版（算术 / 位运算 / 递归 / 排序 / LED / 定时器），每项间隔 1 秒（`mcycle` 精确延时），结果通过 UART 打印。

串口助手实际输出：

```
========================================
 CFRV32 — Comprehensive Test Suite
========================================

[1] Arithmetic: 3 + 5 * 7 = 38 (expected: 38)
[2] Bitwise: 0x0F & 0x35 = 0x00000005 (expected: 0x05)
[3] Fibonacci: fib(10) = 55 (expected: 55)
[4] Sort: 0 1 2 3 4 5 6 7 8 9 (expected: 0-9)
[5] LED1 blink 3 times...
    done
[6] Timer: delta = 200000006 cycles (expected: ~200000000)

=== All tests passed in this round! ===
```

| 测试项 | 实际值 | 预期值 | 结果 |
|------|------|------|:---:|
| 算术 `3 + 5 * 7` | 38 | 38 | 通过 |
| 位运算 `0x0F & 0x35` | 0x05 | 0x05 | 通过 |
| 递归 `fib(10)` | 55 | 55 | 通过 |
| 冒泡排序 10 元素 | 0-9 升序 | 0-9 | 通过 |
| LED1 闪烁 3 次 | 肉眼观察正常 | 亮灭交替 | 通过 |
| MTIME 定时器 delta | 200,000,006 | ~200,000,000 | 通过（误差 6 周期 = 30ns） |

所有测试通过。Timer 仅差 6 个 cycle，`mcycle` 定时的精度得到充分验证。以上结果由 CFRV32 SoC 在 ALINX AXU15EG 开发板上 200MHz 频率实际运行产生。

## 12. FreeRTOS 基础 Demo 上板结果

固件使用 `freertos/main.c`（双任务：LED 500ms 闪烁 + UART "Hello" 每 2s），在 FreeRTOS V10.6.2 调度下并行运行。

串口助手实际输出（每 2 秒一行）：

```
Hello
Hello
Hello
...
```

LED 500ms 交替闪烁，**持续运行稳定**（> 10 分钟），FreeRTOS 调度器正常。

### 12.1 已知问题：长字符串 UART 输出导致调度器冻结

在调试过程中发现，当 UART 每次输出字符串较长（如 ~40 字符/次，含 `tick=` 扩展内容和 mtime 诊断信息）时，FreeRTOS 调度器会在一定时间后冻结（LED 停止闪烁、UART 停止输出）。

排查过程：

| 实验 | UART 输出 | 结果 |
|------|----------|------|
| 裸机综合测试（my_soft） | ~100 字符/次，连续输出 | 正常运行（无 FreeRTOS） |
| LED 单任务（无 UART） | 无 | > 30 分钟稳定 |
| 最少输出 ".\r\n"（3 字符/2s） | 极短 | 正常运行 |
| "Hello\r\n"（7 字符/2s） | 短 | 正常运行 |
| `\r\n[...] tick=[0-9] [...]`（~40 字符/2s） | 较长 | ~20 秒冻结 |
| mtime 诊断版（~50 字符/1s） | 长 | ~10 秒冻结 |

规律：**单次 UART 输出字符串越长，冻结越快**。裸机下不受影响，说明问题与 FreeRTOS 的 1kHz 定时器中断有关。

初步推测为 APB 总线竞态：定时器 ISR 中的 mtimecmp 写入与任务中的 UART TX FIFO 写入共享 APB 总线，密集冲突时导致总线状态机进入异常状态。

尝试过的缓解措施：

| 措施 | 效果 |
|------|------|
| UART 字符间插入 nop 延迟 | 寿命延长 ~4 倍，未根治 |
| UART 写期间关全局中断（`csrci mstatus, 8`） | 无效 |
| 关闭 FreeRTOS 软件定时器（`configUSE_TIMERS=0`） | 反而更快冻结 |

**当前结论**：短字符串 UART 输出（如 "Hello" 级别，约 10 字符以内）在 FreeRTOS 下稳定运行。长字符串输出存在未解决的 APB 总线问题，待后续在 RTL 层面修复 AHB Master 或 APB Bridge 的中断恢复逻辑。

### 12.1 续：根因定位与修复（2026-06-01）

后续测试中，裸机程序（无 FreeRTOS、无定时器中断）同样触发了长 UART 字符串冻结。推翻了之前的"定时器 ISR 冲突"假设——问题**与中断无关**。

**可能原因**：`ahb_master.v` 中 AHB 请求锁存窗口存在 1 拍盲区。

AHB Master 状态机为 3 态：`IDLE → ADDR → DONE → IDLE`。原代码仅在 `state == IDLE` 时锁存 CPU 的 `i_cpu_req`：

```verilog
// 原代码（有 bug）
end else if (state == IDLE && i_cpu_req) begin
    req_write <= i_cpu_write;
    ...
end
```

当 CPU 密集背靠背写 UART（~160 次 `sw` 指令在 800ns 内连续冲击 APB 总线）时，上一次传输进入 DONE 态的同一拍，下一次 CPU 请求已到达——但 state 是 DONE 不是 IDLE，请求被吞掉。该次 UART 写永远没发到 APB 总线上，后续事务排队等一个不会来的 `HREADY`，总线卡死。

裸机综合测试大量输出但从未冻结的原因是：它边算边打印（算术→打印→递归→打印→排序→打印），UART 写之间有计算间隔，不构成密集背靠背冲击。

**修复**（`ahb_master.v`，仅 2 处改动）：

1. 锁存窗口从 `state == IDLE` 扩展为 `(state == IDLE || state == DONE)`：
   ```verilog
   end else if ((state == IDLE || state == DONE) && i_cpu_req) begin
   ```

2. 状态机 DONE 态直通 ADDR，跳过 IDLE 空拍：
   ```verilog
   DONE: begin
       if (i_cpu_req) state_next = ADDR;
       else           state_next = IDLE;
   end
   ```

该修复不影响已有指令集测试（它们不涉及密集 APB 背靠背写，不会走到竞态窗口）。

#### 补充根因：UART TX FIFO 无背压

AHB master DONE 盲区修复缓解了冻结但未根治——长 UART 输出（> 250 字符）仍会在多轮后冻结。进一步定位到 `apb_uart.v` 的 `o_pready` 信号：

```verilog
// 原代码：永远就绪，TX FIFO 满时任然接受 APB 写，数据静默丢弃
assign o_pready = i_psel && i_penable;
```

当 UART 在 tight loop 中密集写（如 16 个 hex 值连续输出），TX FIFO（256 字节）被填满后，后续写入被 MYFIFOD 静默丢弃。CPU 以为数据发出去了，实际丢了。几轮累积后 FIFO 的读写指针错位，导致后续 APB 事务的握手顺序混乱，系统冻结。

**修复**（`apb_uart.v`，1 处改动）：

```verilog
assign o_pready = i_psel && i_penable &&
    // 写 TXDATA 且 FIFO 满时拉低 o_pready → CPU stall → 等 UART 发完至少一个字节
    !(i_pwrite && (i_paddr[5:2] == 4'd0) && txfifo_full);
```

只在 CPU 写 TXDATA 寄存器时生效——FIFO 有空间才回就绪，满了就把 APB 桥和整个流水线 stall 住。这是 AMBA 协议的标准背压机制，同 GPIO/MTIME 等其他 APB 外设一致。

联合 AHB master DONE 盲区修复后，UART 长字符串输出冻结问题彻底解决。

### 12.2 FreeRTOS 高级测试（main_adv.c）

`freertos/main_adv.c` 覆盖 6 项 FreeRTOS 内核特性，分 7 轮上板验证（Part 1-6 逐项测试，Part 7 全量测试）。UART 输出仅使用短标记（`P`=通过 / `F`+hex=失败），每轮额外输出约 10 字符的诊断标记，避免了长字符串 APB 冻结问题。

**上板结果**（2026-05-30）：

| 轮次 | 测试 | 输出 | 结果 |
|:---:|------|------|:---:|
| Part 1 | T1 Queue | `S 1 K T M p c P` | PASS |
| Part 2 | T2 Mutex | 首次失败 → 定位到 FreeRTOS RV32 移植层缺陷 → 修复后 PASS |
| Part 3 | T3 Counting Semaphore | `S 1 K T M 0 1 P` | PASS |
| Part 4 | T4 One-shot Timer | `S 4 K T M 4 P` | PASS |
| Part 5 | T5 Task Notification | `S 1 K T M 5 P` | PASS |
| Part 6 | T6 Dynamic Task | `S 6 K T M 6 P` | PASS |
| **Part 7** | **全部 6 项** | `S A K T M p c 4 5 a b 0 1 6 P` | **PASS** |

**发现并修复的缺陷**：

| 缺陷 | 根因 | 修复 |
|------|------|------|
| `xSemaphoreCreateMutex()` 导致 CPU 异常 | FreeRTOS RV32 移植层在临界区内执行 `ecall` yield 时，`portContext.h` 强制 `MPIE=1` 导致 `mret` 后中断被意外打开，破坏临界区原子性，损坏 mutex 状态 | `queue.c` 中将 mutex disinherit 触发的 yield 推迟到 `taskEXIT_CRITICAL()` 之后（改动约 5 行） |
| 全量测试后 LED 心跳停止 | T5 周期性定时器（40ms）在测试结束后持续运行，timer daemon（优先级 4）饿死了 heartbeat（优先级 3） | Monitor 输出结果后 `xTimerStop` + `xTimerDelete` 关停定时器 |

13 个并发任务在 12KB heap 下稳定运行，所有诊断标记按预期输出，FreeRTOS 调度器正常工作。

## 致谢

- **MAX_RISCV** 开源项目提供了 Windows 环境下零配置的 RISC-V GCC 工具链和 Python 运行时
- **ALINX** AXU15EG 开发板参考设计提供了 FPGA 顶层和约束文件的起点
- **FreeRTOS-Kernel** V10.6.2 提供了 RTOS 内核和 RISC-V 移植层
- **riscv-tests** 官方测试套件提供了指令级验证基准
- **PicoRV32** 和 **CK_riscv** 的设计为 CFRV32 的架构决策提供了有价值的参考
