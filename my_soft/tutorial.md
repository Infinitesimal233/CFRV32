# CFRV32 my_soft — C 程序开发教程

## 0. 致敬原项目

本教程所依赖的工具链（`riscv_mini_gcc`、`make_tool`、`python_bag`）来自 **MAX_RISCV** 开源项目。感谢原作者为 FPGA+RISC-V 初学者打造了这套"零门槛、零配置"的 Windows 开发环境，省去了安装 RISC-V GCC 工具链的繁琐过程。

> MAX_RISCV 项目定位：基于 PicoRV32 软核 + RV32I 架构，全程无 IP 核，所有文件均为纯 Verilog 源码。

CFRV32 是在 PicoRV32 和 CK_riscv 基础上的自研 5 级流水线 RISC-V 处理器，本教程教你如何**从 C 程序编写到生成 hex 文件**，最终加载到 CFRV32 的 IRAM 和 DRAM 中进行仿真验证，确认通过后再上 FPGA。

> **已知微架构缺陷**：参见 `../CFRV32/BUGLOG.md`。两个数据转发相关的 bug 已于 2026-05-22 修复，`*s++` 和 `s[i++]` 两种循环模式均已验证通过。

---

## 1. 目录结构

```
my_soft/
├── build.bat          # Windows 一键编译脚本 (鼠标双击运行)
├── clr.bat            # 清理编译产物 (双击运行)
├── run_sim.bat        # SoC 级仿真验证脚本 (双击运行, 含 UART/GPIO/MTIME)
├── Makefile            # 编译规则 (build.bat 自动调用, 无需手动操作)
├── link.lds            # 链接脚本 (定义 IRAM/DRAM 内存布局)
├── crt0.S              # 启动代码 (栈初始化 + .data 拷贝 + .bss 清零)
├── main.c              # ★ 用户 C 程序 (主要修改这个文件)
├── hex2raw.py          # ELF → code.hex + data.hex 转换器
└── tutorial.md         # ★ 本教程 (你正在读它)
```

编译产出：

```
code.hex              # IRAM 内容 (.text 段) — 加载到 0x00000000
data.hex              # DRAM 内容 (.rodata + .data 段) — 加载到 0x00004000
firmware.elf          # ELF 可执行文件 (中间产物)
firmware.dump         # 反汇编文件 (调试用)
```

---

## 2. 前置知识：CFRV32 内存地图

CFRV32 是**哈佛架构**，指令存储和数据存储走独立的 BRAM：

```
0x00000000 ┌────────────────────────┐
           │  IRAM (16KB)           │  ← .text (代码) + .rodata (只读数据)
           │  指令存储器              │     code.hex 加载到这里
0x00003FFF ├────────────────────────┤
           │  ... reserved ...      │
0x00004000 ├────────────────────────┤
           │  DRAM (16KB)           │  ← .data (已初始化变量) + .bss (未初始化变量) + 栈
           │  数据存储器              │     data.hex 加载到这里
0x00007FFF ├────────────────────────┤
           │  ... reserved ...      │
           │                        │
0x10000000 ├────────────────────────┤
           │  GPIO  (APB 外设)       │  ← LED 控制
0x10000100 ├────────────────────────┤
           │  UART  (APB 外设)       │  ← 串口收发
0x10000200 ├────────────────────────┤
           │  MTIME (APB 外设)       │  ← 64 位定时器
0x100002FF └────────────────────────┘
```

**关键点**：
- IRAM 和 DRAM **各自独立编址**，不会冲突
- 代码和只读数据在 `0x00000000` 起始的 IRAM
- 变量和栈在 `0x00004000` 起始的 DRAM
- 外设通过 APB 总线访问，地址在 `0x10000000` 以上

---

## 3. 核心文件详解

### 3.1 crt0.S — 启动代码

这是 C 程序运行前的"地基"，负责：

```
1. 设置栈指针 sp = 0x7FF0 (DRAM 最顶端)
       │
2. 拷贝 .data 段: ROM(LMA) → RAM(VMA)
   如果不做这一步，全局变量的初始值全是乱的
       │
3. 清零 .bss 段
   未初始化全局变量必须从 0 开始
       │
4. call main
   终于进入你的 C 代码了
       │
5. main() 返回 → 写入 tohost (0x7FFC)
   testbench 检测到此地址写入:
     值 = 0 → TEST PASSED
     值 ≠ 0 → TEST FAILED
```

### 3.2 link.lds — 链接脚本

定义各段在内存中的放置位置：

| 段 | 内容 | 存放位置 |
|----|------|---------|
| `.text` | 编译后的机器指令 | IRAM (0x00000000) |
| `.rodata` | 只读数据 (如字符串常量、const 变量) | DRAM (0x00004000), 由 data.hex 加载 |
| `.data` | 已初始化全局变量 | DRAM (0x00004000), 初始值从 ROM 拷贝 |
| `.bss` | 未初始化全局变量 | DRAM, 启动时清零 |

链接脚本为 crt0.S 提供了以下符号（标号）：

| 符号 | 含义 |
|------|------|
| `_data_lma` | .data 段在 ROM 中的加载地址 |
| `_data_start` | .data 段在 RAM 中的 VMA 起始 |
| `_data_end` | .data 段在 RAM 中的 VMA 结束 |
| `__bss_start` | .bss 段起始地址 |
| `__bss_end` | .bss 段结束地址 |
| `_stack_top` | 栈顶地址 (DRAM 最末端) |

### 3.3 main.c — 用户程序

这是你唯一需要修改的文件。示例程序演示了：
- UART 串口输出（通过直接写入 `0x10000100` 地址）
- GPIO/LED 闪烁（通过写入 `0x10000000` 地址）
- 定时器读取（从 `0x10000200` 读 mtime，或用 `csrr cycle` 读 CSR）
- 基本 C 语言特性：算术、位运算、递归、排序、循环

当前 `main.c` 通过 `#if 0 ... #endif` 保留了多个版本的主函数，编译时只有**最后一个未被 `#if 0` 包裹的 `main()`** 会生效。

### 3.4 仿真 vs 上板的代码差异

仿真和上板对 `main()` 的要求**截然不同**：

| | 仿真版 | 上板版 |
|------|------|------|
| 主循环 | `return 0`（函数返回） | `while (1)`（死循环） |
| 延时 | 短（如 200 cycles = 1μs） | 长（如 200,000,000 = 1s） |
| 验证方式 | tohost=0 自动判定 PASS/FAIL | 肉眼观察 LED / 串口助手 |
| 编译宏 | `-DSIMULATION` | 不需要（或手动处理） |

**仿真版示例**（快速验证逻辑）：

```c
int main(void) {
    volatile unsigned int *GPIO_OUT = (volatile unsigned int *)0x10000000;
    volatile unsigned int *GPIO_DIR = (volatile unsigned int *)0x10000004;
    *GPIO_DIR = 0x01;

    *GPIO_OUT = 0x0;   // LED 亮
    // 纯 CPU 延时，很短 (仿真友好)
    for (volatile int i = 0; i < 10000; i++);
    *GPIO_OUT = 0x1;   // LED 灭

    return 0;  // → tohost=0 → TEST PASSED
}
```

**上板版示例**（死循环 + 精确定时）：

```c
int main(void) {
    volatile unsigned int *GPIO_OUT = (volatile unsigned int *)0x10000000;
    volatile unsigned int *GPIO_DIR = (volatile unsigned int *)0x10000004;
    *GPIO_DIR = 0x01;

    while (1) {
        *GPIO_OUT ^= 0x1;    // 翻转 LED

        // 用 mcycle (CSR) 精确定时 1 秒 — 无总线延迟
        unsigned int t0;
        asm volatile("csrr %0, cycle" : "=r"(t0));
        unsigned int t1;
        do {
            asm volatile("csrr %0, cycle" : "=r"(t1));
        } while ((t1 - t0) < 200000000);
    }
}
```

> **为什么上板版要用死循环？** 裸机环境没有操作系统，`main()` 返回后 CPU 会执行未定义的代码区域。上板时必须用 `while(1)` 保持程序持续运行。仿真版用 `return 0` 是因为 testbench 会检测 `tohost` 地址写入来判定测试结果。

> **为什么上板延时选 `mcycle` 而非 `mtime`？** `mtime` 是 APB 总线外设，每次读取约 20+ 周期延迟，tight loop 中累积误差明显。`mcycle` 是 CPU 内部 CSR 寄存器，`csrr` 指令 1 周期直接读取，延时精确。

### 3.5 hex2raw.py — ELF 解析 + hex 生成

直接从 ELF 文件解析 `PT_LOAD` 段，按**地址**自动分配到 ROM 或 RAM 区域，一步生成两个 hex 文件。

```
firmware.elf (ELF 可执行文件)
      │
      ▼
  hex2raw.py
      │
      ├── 解析 ELF program headers
      │   ├── PT_LOAD p_vaddr=0x00000xxx → ROM 区域 → code.hex
      │   └── PT_LOAD p_vaddr=0x00004xxx → RAM 区域 → data.hex
      │
      └── 输出: 每行一个 32-bit hex word (little-endian)
```

**优点**：不再依赖 objcopy 提取段，地址信息直接从 ELF 读取，不会因为 link.lds 和 objcopy 参数不一致而导致数据错位。

### 3.6 编译流水线

整个编译分两步，由 `build.bat` 串联：

**第一步：Makefile（生成 ELF）**

```
crt0.S ─┐
         ├── gcc -c ──→ crt0.o ─┐
main.c ─┘                        ├── gcc ──→ firmware.elf ──→ objdump -D → firmware.dump
                        main.o ─┘
```

**第二步：hex2raw.py（ELF → hex）**

```
firmware.elf ──── hex2raw.py ──┬── code.hex  (→ IRAM @ 0x00000000)
                               └── data.hex  (→ DRAM @ 0x00004000)
```

不再经过 objcopy + binary 中间步骤，hex2raw.py 直接从 ELF 的 program headers 中读取段地址和数据。

---

## 4. 操作步骤

### 步骤 1：编写 C 程序

打开 `main.c`，修改你的业务逻辑。外设寄存器通过宏直接映射：

```c
// GPIO — LED 控制 (bit0-bit5)
#define GPIO_REG   (*(volatile unsigned int*)0x10000000)

// UART — 发送一个字符
#define UART_TX    (*(volatile unsigned int*)0x10000100)

// 定时器 — 读 64 位计数器低 32 位
#define MTIME_LO   (*(volatile unsigned int*)0x10000200)

int main(void) {
    // 点亮 LED
    GPIO_REG = 0x3F;  // bit0-5 = 1

    // 通过 UART 输出字符
    UART_TX = 'H';

    return 0;  // 返回 0 = 测试通过
}
```

**注意事项：**
- 裸机环境，没有 `printf`/`malloc`/标准库。需要自己实现 `uart_puts()` 等函数
- 栈在 DRAM 最顶端（`0x7FF0`），注意不要溢出
- **仿真版** `main()` 用 `return 0` 结束，返回值写入 `tohost`（`0x7FFC`）→ testbench 自动判定 PASS/FAIL
- **上板版** `main()` 用 `while(1)` 死循环，通过肉眼观察或串口助手验证。详解见 3.4 节
- `*s++` 和 `s[i++]` 两种字符串遍历方式均可使用（此前存在的 load-branch 转发 bug 已修复，见 `../BUGLOG.md`）

### 步骤 2：双击 `build.bat` 编译

```
build.bat 自动完成:
  ┌──────────────────────────────────┐
  │ [1/2] make -B                    │
  │   ├── gcc 编译 crt0.S + main.c   │
  │   ├── 链接生成 firmware.elf      │
  │   └── objdump 反汇编 (可选)       │
  │                                  │
  │ [2/2] python hex2raw.py          │
  │   → 解析 ELF program headers     │
  │   → 按地址分 ROM / RAM           │
  │   → 生成 code.hex + data.hex     │
  └──────────────────────────────────┘
```

若编译失败，查看 `log.txt` 中的错误信息。

### 步骤 3：双击 `run_sim.bat` 仿真验证

`run_sim.bat` 自动完成 Vivado XSim SoC 级仿真全流程（含 UART/GPIO/MTIME 外设）：

```
run_sim.bat 自动完成:
  ┌──────────────────────────────────┐
  │ [1/3] xvlog                      │
  │   编译 CFRV32 全部 .v 源码 +     │
  │   APB 外设 + cfrv32_soc.v +      │
  │   SoC testbench tb_cfrv32_soc.sv │
  │                                  │
  │ [2/3] xelab                      │
  │   加载 code.hex → IRAM           │
  │   加载 data.hex → DRAM           │
  │   (通过 generic_top 参数传入)     │
  │                                  │
  │ [3/3] xsim --runall              │
  │   运行 SoC 仿真 (UART loopback,   │
  │   真实 mtime 计数, GPIO 输出)     │
  │   监控 tohost 地址 (0x7FFC)       │
  │   输出 PASS 或 FAIL              │
  └──────────────────────────────────┘
```

仿真日志会自动拷贝一份到 `my_soft\xsim_soc.log`，无需到 testbench 目录翻找。

### 步骤 4：查看仿真结果

仿真结束后结果直接显示在命令行，同时日志已保存到 `my_soft\xsim_soc.log`：

```
TOHOST: value = 0x00000000 (0)       ← ★ main() 返回 0
TOHOST: *** TEST PASSED ***
Final PC       = 0x00000060
Total cycles   = 15852
```

**判定规则**（testbench 内置）：

| 结果 | 条件 | 含义 |
|------|------|------|
| **PASS** | `tohost = 0` | main() 正常返回 0，所有逻辑正确 |
| **FAIL** | `tohost ≠ 0` | main() 返回非 0 值，程序自检失败 |
| **FAIL** | 超时或死锁 | PC 卡死 60+ 周期，或超 200,000 周期未结束 |

---

## 5. 编译选项说明

| 选项 | 值 | 含义 |
|------|----|------|
| `-march=rv32i` | RV32I | 只用 RV32I 基础整数指令集（CFRV32 支持的） |
| `-mabi=ilp32` | ILP32 | 32 位 int/long/pointer |
| `-mcmodel=medlow` | medlow | 代码和数据都在 32 位地址空间低 2GB |
| `-O2` | 等级 2 | 中等优化，平衡速度和代码大小 |
| `-nostartfiles` | | 不使用系统 crt0（用自己的） |
| `-nodefaultlibs` | | 不链接默认库 |
| `-lc -lgcc` | | 但保留 libc 和 libgcc 基础支持 |
| `-ffunction-sections` | | 每个函数独立段，配合 `--gc-sections` 去除未用代码 |
| `-fdata-sections` | | 每个数据对象独立段 |
| `--gc-sections` | | 垃圾收集未引用的段 |
| `--print-memory-usage` | | 链接时打印各段内存占用 |
| `-DSIMULATION` | | 定义 SIMULATION 宏，启用短延时（仿真模式） |

---

## 6. 常见问题

### Q1: 双击 build.bat 窗口一闪而过？

**A1**: 检查是否有中文路径。整个项目必须放在纯英文、无空格路径下（如 `D:\max_riscv`）。

### Q2: 编译报错 "undefined reference"？

**A2**: 你调用了标准库函数（如 `printf`、`malloc`），但裸机环境下这些不存在。需自己实现（参考 main.c 中的 `uart_putc`、`uart_puts`）。

### Q3: 仿真时 tohost 不为 0？

**A3**: 检查：
1. `main()` 是否正确地 `return 0`
2. 程序是否真的执行到了 `_exit`（可能是中间死循环或异常）
3. 打开 `my_soft\xsim_soc.log`，搜索 `TOHOST` 查看 tohost 实际写入值和出错周期

### Q4: 代码超过 16KB IRAM 怎么办？

**A4**: 修改 `link.lds` 中的 IRAM LENGTH（当前 16KB），同时调整 CFRV32 核内的 BRAM 深度参数。

### Q5: 全局变量初始值不对？

**A5**: 确认 crt0.S 的 `.data` 段拷贝逻辑没有被跳过。检查 `_data_lma` 和 `_data_start` 是否在 objdump 中指向正确地址。

### Q6: 如何用其他 C 文件？

**A6**: 在 Makefile 的 `C_SRCS` 后面追加：

```makefile
C_SRCS := main.c my_utils.c my_driver.c
```

### Q7: 仿真用的 testbench 和官测不一样？

**A7**: `run_sim.bat` 使用 `tb_cfrv32_soc`（SoC 级 testbench），包含真实 UART loopback、GPIO、MTIME 外设，与上板行为一致。官测 `_run_all_tests.sh` 会根据测试类型自动路由到 `tb_cfrv32_core`（裸核）或 `tb_cfrv32_soc`（SoC）。

---

## 7. 与原始 soft 目录的对比

| 对比维度 | `my_soft/` (本教程) | `soft/` (原 max_riscv) |
|---------|--------------------|------------------------|
| 目标处理器 | **CFRV32** (自研 5 级流水线) | PicoRV32 (状态机) |
| 输出格式 | `code.hex` + `data.hex` (hex 文本) | `romEX.v` (Verilog ROM 模块) |
| 转换方式 | ELF 直接解析 (按地址分 ROM/RAM) | Intel HEX → Verilog (定深 1024) |
| 加载方式 | `$readmemh` 加载到 IRAM/DRAM | FPGA BRAM initial block |
| 启动代码 | crt0.S (含 .data 拷贝 + .bss 清零) | start.S (仅设 sp + j main) |
| 退出机制 | tohost 写入 (0=PASS) | 无 (死循环) |
| 内存架构 | 哈佛 (IRAM + DRAM 独立) | 冯·诺依曼 (统一地址空间) |
| 链接脚本 | .rodata 在 ROM, .data LMA/VMA 分离 | .rodata/.data 均在 ROM |

---

## 8. 进阶话题

### 8.1 自定义外设地址

CFRV32 的 APB 地址空间在 `0x10000000 - 0x10000FFF`，每 256 字节一个从机。若要新增外设，在 `main.c` 中直接映射：

```c
// 假设在 0x10000300 地址有一个 SPI 控制器
#define SPI_CTRL   (*(volatile unsigned int*)0x10000300)
#define SPI_DATA   (*(volatile unsigned int*)0x10000304)
```

### 8.2 使用定时器作为延时

```c
unsigned int delay_us(unsigned int us) {
    unsigned int start = MTIME_LO;
    unsigned int target = start + us * 50;  // 50MHz → 每微秒 50 ticks
    while ((int)(MTIME_LO - target) < 0);   // 处理溢出
    return 0;
}
```

### 8.3 中断处理 (FreeRTOS 移植预备)

CFRV32 支持 M-mode 中断。当软件准备就绪时，crt0.S 可以扩展为：

```asm
    # 设置 mtvec 指向陷阱处理函数
    la t0, trap_handler
    csrw mtvec, t0
    # 开启全局中断
    li t0, 0x8          # MIE bit
    csrs mstatus, t0
```

### 8.4 调试技巧

- 查看反汇编：打开 `firmware.dump`，确认指令生成正确
- 查看段大小：链接时会通过 `--print-memory-usage` 打印各段占用
- 波形调试：在 testbench 中加入 `$dumpfile` + `$dumpvars` 生成 VCD 波形

---

## 9. 参考链接

- **CFRV32 Bug 修复记录**: 见 `../BUGLOG.md`（id_ex stall/flush 优先级 + MEM load→ID branch stall）
- **CFRV32 设计规格**: 见 `cfrv32_design_spec.md`
- **RISC-V 官测套件**: `CFRV32/riscv_tests/`
- **全量测试脚本**: `CFRV32/testbench/_run_all_tests.sh`（覆盖 94 个测试，自动路由 core/soc testbench）

---

*教程版本: 2026-05-23 | CFRV32 项目 | 向 MAX_RISCV 原作者致敬*
