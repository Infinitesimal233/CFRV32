# CFRV32 — 5级流水线 RISC-V 处理器设计规格

## Context

CFRV32 是一个自研的 5 级流水线 RISC-V 处理器项目，参考了 PicoRV32（状态机架构）和 CK_riscv（5级流水线）的设计思路，旨在实现一个**能上 FPGA 跑 C 程序 + 能讲清楚架构深度的轻量级 RV32I 核**。

## 核心定位

5级流水线、哈佛架构、AHB-Lite 总线、完整 M-mode 特权架构、地址兼容现有 MAX_RISCV 工具链。

| 对比维度 | PicoRV32（基准） | CK_riscv（参考） | CFRV32（本项目） |
|---------|-----------------|-----------------|-----------------|
| 执行模型 | 多周期状态机 | 5级流水线 | **5级流水线** |
| 架构 | 冯·诺依曼 | 哈佛 | **哈佛** |
| ISA | RV32I（可裁剪） | RV32I | **RV32I（完整 40+指令）** |
| 寄存器 | 16/32（可配置） | 32 | **32 × 32bit** |
| 总线 | 自定义 6 信号 | 无外部总线（内存内嵌） | **AHB-Lite Master + APB Bridge** |
| 特权架构 | 无 CSR | 无 CSR | **完整 M-mode CSR** |
| 中断 | 可选 IRQ 引脚 | 无 | **MTimer + MEI + MSI** |
| Cache | 无 | 无 | **无**（BRAM 1周期访问） |
| 预估面积 | ~800 LUTs | ~2000-3000 LUTs | **~3000-4000 LUTs** |
| 上板跑 C | ✅ | 不适用（架构设计方向不同） | ✅ |

---

## 1. 流水线架构

```
                    ┌─────────────┐
            flush   │   Hazard    │  forwarding
        ┌───────────┤  Detection  ├───────────────┐
        │           └─────────────┘               │
        ▼                                         │
  ┌────────┐   ┌────────┐   ┌────────┐   ┌────────┐   ┌────────┐
  │   IF   │──▶│   ID   │──▶│   EX   │──▶│  MEM   │──▶│   WB   │
  │  IRAM  │   │Decode  │   │  ALU   │   │  DRAM  │   │RegFile │
  │ (AHB)  │   │RegFile │   │Forward │   │ (AHB)  │   │ Write  │
  └───┬────┘   └───┬────┘   └───┬────┘   └───┬────┘   └───┬────┘
      │            │            │            │            │
    if_id       id_ex        ex_mem      mem_wb

  AHB Master1 (IF) ──── IRAM
  AHB Master2 (MEM) ─── DRAM + APB Bridge → GPIO/UART/TIMER
```

### 各段职责

| 段 | 核心工作 | 产出 |
|----|---------|------|
| **IF** | PC → AHB-Lite 读 IRAM | `instr[31:0]`, `pc+4` |
| **ID** | 译码, 读 RegFile, 立即数生成, 分支解析 | `rs1_data`, `rs2_data`, `imm`, `ctrl_signals` |
| **EX** | ALU 运算, 分支/跳转计算目标地址, forwarding mux | `alu_result`, `branch_target` |
| **MEM** | AHB-Lite 读写 DRAM, 字节/半字/字对齐 | `mem_rdata` |
| **WB** | RegFile 写回（ALU结果 或 内存数据） | — |

---

## 2. 模块拆解（共 20+ 个 .v 文件）

```
CFRV32/
├── source/                   # 所有 RTL 源码
├── cfrv32_core.v             # 顶层核心：例化所有模块，暴露 AHB-Lite 接口
├── cfrv32_csr.v              # M-mode CSR 寄存器文件（独立模块）
│
├── stage_if/
│   ├── if_stage.v            # IF 段顶层
│   ├── pc_reg.v              # 程序计数器（支持 stall/flush/jump）
│   └── if_id.v               # IF/ID 流水线寄存器
│
├── stage_id/
│   ├── id_stage.v            # ID 段顶层
│   ├── decoder.v             # RV32I 指令译码（opcode + funct3 + funct7）
│   ├── regfile.v             # 寄存器堆 32×32（双读口 + 单写口）
│   ├── imm_gen.v             # 立即数生成器（I/S/B/U/J 五种格式）
│   ├── branch_comp.v         # 分支比较器（在 ID 段解析，减少惩罚）
│   └── id_ex.v               # ID/EX 流水线寄存器
│
├── stage_ex/
│   ├── ex_stage.v            # EX 段顶层
│   ├── alu.v                 # ALU（ADD/SUB/SLL/SRL/SRA/SLT/SLTU/XOR/OR/AND）
│   ├── forward_mux.v         # forwarding 多路选择器（4选1）
│   └── ex_mem.v              # EX/MEM 流水线寄存器
│
├── stage_mem/
│   ├── mem_stage.v           # MEM 段顶层
│   ├── mem_handler.v         # 内存访问控制（LB/LH/LW/LBU/LHU/SB/SH/SW）
│   └── mem_wb.v              # MEM/WB 流水线寄存器
│
├── bus/
│   ├── ahb_master.v          # AHB-Lite Master 接口（IF 段和 MEM 段各例化一个）
│   ├── apb_bridge.v          # AHB-to-APB Bridge（高速→低速协议转换）
│   └── bus_mux.v             # MEM 段总线多路选择（DRAM vs APB 地址译码）
│
├── hazard/
│   ├── hazard_detect.v       # 冒险检测：load-use stall, branch flush, CSR stall
│   └── forward_unit.v        # 转发判断：EX/MEM → EX, MEM/WB → EX
│
└── interrupt/
    └── interrupt_ctrl.v      # 中断控制器：MEI/MTI/MSI 优先级仲裁
```

---

## 3. 总线架构

### 为什么 AXI 不需要？

| 对比 | AXI | AHB-Lite |
|------|-----|---------|
| 通道数 | 5（AR/R/AW/W/B） | 1套地址+数据 |
| 传输方式 | 乱序、outstanding、burst | 顺序、单拍 |
| 信号数 | ~100+ | ~30 |
| 适用核 | 超标量、多核、有 DMA | 单发射顺序核 |
| 实现难度 | 3-6个月 | 1-2周 |

CFRV32 是单发射、顺序执行的 RV32I 核，每个周期最多 1 次内存访问。AHB-Lite 完全满足带宽需求，AXI 在此场景下增加的复杂度没有收益。

### 为什么需要 APB？

UART (115200 bps) 和 GPIO 的时序在 ns 级无关紧要，不需要流水线总线：

```
CPU (AHB-Lite Master x2)
  │
  ├── AHB Bus1 ──── IRAM (IF 段取指)
  │
  └── AHB Bus2 ──── DRAM (MEM 段访存)
                   ──── AHB-to-APB Bridge ──── UART  (APB Slave)
                                            ──── GPIO  (APB Slave)
                                            ──── TIMER (APB Slave)
```

- IRAM 和 DRAM 各走独立的 AHB 总线 → 哈佛架构可同时取指+访存无冲突
- 低速外设经 AHB-to-APB Bridge 挂在 DRAM 的 AHB 总线上 → 标准 SoC 做法

### 地址映射（完全兼容现有 MAX_RISCV 工具链）

```
0x0000_0000 ~ 0x0000_3FFF : IRAM (4096×32bit, 16KB)
0x0000_4000 ~ 0x0000_7FFF : DRAM (4096×32bit, 16KB)
0x1000_0000 : APB → GPIO
0x1000_0004 : APB → UART
0x1000_0008 : APB → TIMER
```

与现有 `link.lds`、`main.c`、`build.bat` 完全兼容，无需任何修改。

---

## 4. M-mode 特权架构

### CSR 寄存器（最小必需集合）

| CSR | 地址 | 用途 | 必要性 |
|-----|------|------|--------|
| `mstatus` | 0x300 | 状态寄存器（MIE/MPIE/MPP） | **必须** |
| `mtvec` | 0x305 | 中断/异常入口地址 | **必须** |
| `mepc` | 0x341 | 异常返回 PC | **必须** |
| `mcause` | 0x342 | 异常原因码 | **必须** |
| `mtval` | 0x343 | 异常附加值（非法指令/地址） | 强烈建议 |
| `mie` | 0x304 | 中断使能（MTIE/MEIE/MSIE） | **必须** |
| `mip` | 0x344 | 中断挂起（MTIP/MEIP/MSIP） | **必须** |
| `mscratch` | 0x340 | 临时存储（FreeRTOS 上下文切换用） | FreeRTOS 需要 |

### CSR 指令

| 指令 | 说明 |
|------|------|
| `CSRRW/CSRRS/CSRRC` | CSR 寄存器读写 |
| `CSRRWI/CSRRSI/CSRRCI` | CSR 立即数读写 |
| `ECALL` | 环境调用（系统调用） |
| `EBREAK` | 断点异常 |
| `MRET` | 异常返回（mepc → PC） |

### 中断源

| 中断 | mcause 值 | 用途 |
|------|-----------|------|
| 机器定时器中断 (MTI) | 0x80000007 | FreeRTOS SysTick |
| 机器外部中断 (MEI) | 0x8000000B | UART RX/TX, GPIO |
| ECALL (from M) | 0x0000000B | 系统调用 |
| 非法指令 | 0x00000002 | 调试/安全 |

### 中断/异常流程

```
1. 异常发生 → 硬件自动:
   - mstatus.MPIE ← mstatus.MIE
   - mstatus.MIE  ← 0（关全局中断）
   - mepc ← 当前 PC（或 PC+4，取决于异常类型）
   - mcause ← 异常原因码
   - mtval ← 附加信息（如有）
   - PC ← mtvec（跳转到中断入口）

2. 中断服务程序（软件）:
   - 保存上下文（软件压栈 x1-x31）
   - 读 mcause 判断异常类型
   - 读 mip 判断中断来源
   - 执行处理逻辑
   - 恢复上下文

3. MRET 指令 → 硬件自动:
   - mstatus.MIE ← mstatus.MPIE
   - mstatus.MPIE ← 1
   - PC ← mepc
```

### 中断优先级

| 优先级 | 中断源 | mcause |
|-------|--------|--------|
| 1 (最高) | 机器外部中断 (MEI) | 0x8000000B |
| 2 | 机器定时器中断 (MTI) | 0x80000007 |
| 3 (最低) | 机器软件中断 (MSI) | 0x80000003 |

---

## 5. 为什么不实现 Cache

| 原因 | 详细 |
|------|------|
| **内存太小** | IRAM 16KB, DRAM 16KB，Cache 控制器面积可能超过内存本身 |
| **BRAM 1 cycle** | FPGA Block RAM 本身就是 1 周期延迟，和 L1 Cache 一样快 |
| **FreeRTOS 不需要** | 裸机和 RTOS 的内存工作集完全在 BRAM 内，无 miss |
| **架构决策说明** | "这是一个面向微控制器的轻量级 RV32I 核，内存全部由 FPGA Block RAM 实现，1 周期延迟。Cache 适用于片外 DRAM 场景（延迟 >100 周期），在 BRAM 场景下 Cache 只会引入不必要的 tag 比较延迟和功耗开销。" |

---

## 6. 验证策略

### 阶段1：模块级仿真
- `alu.v`：穷举所有 alu_ctl 组合，比对预期结果
- `decoder.v`：遍历所有 RV32I 指令，验证控制信号
- `regfile.v`：读写冲突、forwarding bypass 测试
- `csr.v`：CSR 读写权限测试

### 阶段2：单指令流水线仿真
- 在 testbench 中用 `$readmemh` 加载 `.hex` 测试文件
- 逐条验证 ADD/LW/SW/BEQ/JAL 等指令的流水线波形

### 阶段3：RISC-V 官测
- `riscv-tests` (rv32ui-p-*): 逐条基础指令测试
- 判断标准：PC 到达 pass 地址 = 通过，PC 卡住 = 失败

### 阶段4：C 程序仿真
- 编译 `main.c` → `.hex` → `$readmemh` 加载
- 仿真跑通 LED 闪烁 + UART 输出

### 阶段5：FreeRTOS 仿真
- 双任务调度（LED + UART）
- 验证定时器中断 + 上下文切换

### 阶段6：FPGA 上板
- 集成到 `top.v`（替换 PicoRV32 例化）
- 通过 AHB-Lite → APB Bridge 接 GPIO/UART/TIMER
- 上板验证：LED/串口/定时器

---

## 7. 实现顺序

```
第 1 步：搭建骨架
  ├── cfrv32_core.v（顶层接口定义）
  ├── pc_reg.v, if_id.v（最简 IF 段）
  ├── regfile.v, decoder.v, imm_gen.v（ID 段）
  └── 目标：ADD/ADDI 单指令能流过 IF→ID

第 2 步：补全执行通路
  ├── alu.v, id_ex.v, ex_stage.v（EX 段）
  ├── ex_mem.v, mem_handler.v, mem_stage.v（MEM 段）
  ├── mem_wb.v（WB 段）
  └── 目标：完整 5 级流水线，所有 R-type/I-type 指令通过

第 3 步：分支和跳转
  ├── branch_comp.v（ID 段分支解析）
  ├── hazard_detect.v（branch flush 逻辑）
  └── 目标：JAL/JALR/BEQ/BNE/BLT/BGE/BLTU/BGEU 正确

第 4 步：load/store
  ├── mem_handler.v 完善对齐逻辑（LB/LH/LW/LBU/LHU/SB/SH/SW）
  └── 目标：内存访问全部通过，包含非对齐地址测试

第 5 步：forwarding + 冒险
  ├── forward_unit.v（EX/MEM → EX, MEM/WB → EX）
  ├── hazard_detect.v 补充 load-use stall
  └── 目标：IPC 接近 1，大部分数据冒险被 forwarding 消除

第 6 步：AHB-Lite 总线
  ├── ahb_master.v（IF 段和 MEM 段各例化一个）
  ├── apb_bridge.v（AHB-to-APB 协议转换）
  ├── bus_mux.v（DRAM vs APB 地址译码）
  └── 目标：CPU 通过标准 AHB-Lite 协议访问 IRAM/DRAM/外设

第 7 步：CSR + 中断
  ├── cfrv32_csr.v（mstatus/mtvec/mepc/mcause/mtval/mie/mip/mscratch）
  ├── interrupt_ctrl.v（MEI/MTI/MSI 优先级）
  └── 目标：ECALL 异常进入中断服务程序，MRET 正确返回

第 8 步：SoC 集成
  ├── 在 top.v 中例化 CFRV32（替换 PicoRV32）
  ├── AHB-Lite → APB Bridge 连接现有 GPIO/UART/TIMER
  ├── 编译 main.c → 上板
  └── 目标：C 程序在 FPGA 上正确运行，LED/UART 正常工作

第 9 步（可选）：FreeRTOS 移植
  └── 目标：双任务 LED + UART 在 FPGA 上同时运行
```

---

## 8. 关键技术参数

| 参数 | 值 |
|------|----|
| ISA | RV32I (40+ 指令) |
| 流水线 | 5 级 (IF→ID→EX→MEM→WB) |
| 寄存器 | 32 × 32bit |
| PC 复位值 | 0x00000000 |
| IRAM | 16KB (4096×32bit) |
| DRAM | 16KB (4096×32bit) |
| 总线 | AHB-Lite（IRAM/DRAM 各独立一条） |
| 外设总线 | APB（经 AHB-to-APB Bridge） |
| CSR | mstatus/mtvec/mepc/mcause/mtval/mie/mip/mscratch |
| 中断 | MTI (定时器) + MEI (外部) + MSI (软件) |
| 异常 | ECALL/EBREAK/非法指令 |
| 面积预期 | ~3000-4000 LUTs (Cyclone IV) |
| 频率预期 | ~50-75 MHz (Cyclone IV) |
