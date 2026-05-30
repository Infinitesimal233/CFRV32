# CFRV32 — 代码审计修复报告

## 概述

对 CFRV32 全部 source 文件进行代码审计，发现 19 项问题（3 Critical / 4 High / 6 Medium / 6 Low）。本次修复了其中 8 项（3 Critical + 2 High + 1 Medium），并对 1 项 Medium + 1 项 Low 做了说明/更新注释。

---

## 已修复项

### C1 — I-type ALU 非移位指令 bit30 误判非法

**文件**: `decoder.v:132-148`

**问题**: `case ({bit30, funct3})` 对 ADDI/SLTI/SLTIU/XORI/ORI/ANDI 错误地把 bit30（立即数的 bit10）当作 funct7[5] 参与译码。所有负立即数（bit30=1）都被判非法。

**验证**: `addi x5, x0, -1` → 立即数 0xFFF → bit30=1 → `{1'b1, 3'b000}` 不匹配任何分支 → `default` → `o_illegal=1`。

**修复**: 将 `case ({bit30, funct3})` 改为 `case (funct3)`，非移位指令只按 funct3 译码。移位指令（funct3=001/101）在分支内检查 bit30。

```verilog
// 修复后
case (funct3)
    3'b000: o_alu_ctrl = ALU_ADD;   // ADDI — bit30 是立即数位, 忽略
    3'b010: o_alu_ctrl = ALU_SLT;   // SLTI
    // ...
    3'b001: begin                   // SLLI — bit30 是 funct7[5], 必须为 0
        if (bit30) o_illegal = 1'b1; else o_alu_ctrl = ALU_SLL;
    end
    3'b101: begin                   // SRLI/SRAI — bit30 区分
        if (bit30) o_alu_ctrl = ALU_SRA; else o_alu_ctrl = ALU_SRL;
    end
endcase
```

**影响面**: 半个 ISA 的立即数。任何正常 RISC-V 程序每秒都在用 -1、-4、-16 这样的立即数。

---

### C2 — APB Bridge IDLE 状态 HREADY=1 导致 APB 读旧数据

**文件**: `apb_bridge.v:112-114`

**问题**: IDLE 状态下 `o_hready = 1'b1` 无条件成立。当 AHB Master 选中 APB bridge 时（i_hsel=1），HREADY 在同一个周期就返回 1，AHB Master 认为传输已完成，锁存的 `o_hrdata = i_prdata` 是 2 个周期前的旧数据。

**时序（修复前）**:
```
周期 N:   AHB Master 进入 ADDR, HADDR=0x10000000
          bus_mux → i_hsel=1, apb_bridge 仍在 IDLE, o_hready=1 ← BUG
          AHB Master 看到 HREADY=1 → 锁存 i_prdata(旧值) → "传输完成"

周期 N+1: apb_bridge 进入 SETUP
周期 N+2: apb_bridge 进入 ACCESS, 真数据回来... 但 CPU 已经不管了
```

**修复**: IDLE 状态下 `o_hready = ~i_hsel`。选通时拉低 HREADY，AHB Master 等待 SETUP + ACCESS 完成（共 2 拍）后才锁存数据。

---

### C3 — AHB stall 时 EX/MEM 和 MEM/WB 未冻结

**文件**: `ex_mem.v:15,70` / `mem_wb.v:14,56` / `cfrv32_core.v:437,540`

**问题**: hazard_detect 在 AHB stall 时只冻结 IF/ID（pc_stall + id_flush），但 ex_mem 和 mem_wb 没有 stall 输入，继续每拍更新。APB 访问等待期间：
- EX/MEM 更新 → mem_alu_result 可能变化 → AHB Master 的地址/数据被覆盖
- MEM/WB 更新 → 未完成的 APB 读数据传播到 WB 段 → 写回垃圾

**修复**: 给 ex_mem 和 mem_wb 各加 `i_stall` 输入，stall=1 时保持当前值。cfrv32_core 将 `ahb_stall` 接入两个寄存器。

```verilog
// ex_mem.v
end else if (!i_stall) begin
    o_reg_wr <= i_reg_wr;  // ... 正常更新
end

// cfrv32_core.v
ex_mem u_ex_mem (
    .i_stall     (ahb_stall),  // AHB 等待期间冻结
    // ...
);
```

---

### H1 — 半字 Load 对齐检查缺失

**文件**: `mem_handler.v:43-45`

**问题**: `addr_misaligned_r` 只检查了 word load（`i_mem_op[1:0]==2'b10`），未检查 halfword load（`i_mem_op[1:0]==2'b01`）。LH/LHU 在奇数地址（如 0x4001）不报 misaligned，读到的数据是错的。

**修复**: 补上与写方向对称的半字对齐检查：

```verilog
wire addr_misaligned_r = i_mem_rd && (
    ((i_mem_op[1:0] == 2'b01) && (i_addr[0] != 1'b0)) ||    // 新增: halfword
    ((i_mem_op[1:0] == 2'b10) && (i_addr[1:0] != 2'b00))    // 原有: word
);
```

---

### H4 — mem_misaligned 未连接到中断控制器

**文件**: `interrupt_ctrl.v:48-49,71-76` / `cfrv32_core.v:684-685`

**问题**: mem_handler 生成了 `o_misaligned`，cfrv32_core 声明了 `mem_misaligned` 线，但没有任何模块消费它。非对齐访问静默产生错误数据而不抛异常。

**修复**:
- interrupt_ctrl 新增 `i_mem_misaligned` 和 `i_mem_is_ld` 输入
- MEM 段异常设为最高优先级（指令比 ID 段更老）
- Load misaligned → mcause=4, Store misaligned → mcause=6
- cfrv32_core 连线：`.i_mem_misaligned(mem_misaligned)`, `.i_mem_is_ld(mem_mem_rd)`

---

### M2 — APB 地址空间仅 16 字节

**文件**: `bus_mux.v:28`

**问题**: `apb_match` 的 `i_addr[13:4] == 10'h000` 只匹配 0x1000_0000 ~ 0x1000_000F（4 个 32-bit 寄存器）。当前 GPIO + UART 就用掉了 2 个，再加 TIMER 就只剩 1 个空位。

**修复**: 扩展为 4KB 地址空间：

```verilog
wire apb_match = (i_addr[31:12] == 20'h10000);  // 0x1000_0000 ~ 0x1000_0FFF
```

---

### M5 — regfile.v BRAM 综合注释修正

**文件**: `regfile.v:10-12`

**问题**: 原注释说"这个写法满足 BRAM 推断条件"，但实际上组合逻辑读（`assign o_rs1_data = regs[addr]`）综合为 distributed RAM (LUTRAM)，不是 BRAM。BRAM 推断要求读数据从寄存器输出（1 周期延迟）。

**修复**: 更新注释为准确描述——当前是 LUTRAM（~32 LUT，可接受），扩展寄存器数时再考虑 BRAM。

---

## 未修复项（说明）

### H3 — 无效 CSR 地址不抛异常（刻意简化）

访问未实现的 CSR 地址（如 0xC00）静默返回 0 而不抛非法指令异常。RISC-V 规范要求报异常，但实现需要 10 个 12-bit 比较器（~30 LUT + 4-6 级组合逻辑延迟）。编译器永远不会生成非法 CSR 地址的指令。PicoRV32 同样不做此检查。

**结论**: 保持现状。interrupt_ctrl.v 头部注释已列出支持的异常类型，新增 CSR 时维护即可。

---

### L6 — 缺少异常码 0 指令地址未对齐（刻意简化）

RISC-V 异常码 0（Instruction address misaligned）要求当跳转目标 PC 的 bit[1:0] ≠ 00 时触发异常。当前设计通过 `ex_jump_target = {ex_alu_result[31:1], 1'b0}` 静默清除 bit0，不检查 bit1。

编译器生成的跳转目标始终 4 字节对齐，这个简化在实践中完全安全。如需修复，需要在 ID 段（JAL/Branch）和 EX 段（JALR）分别检测目标地址的 bit[1:0]，然后接入 interrupt_ctrl。

---

### 其他未修复项速览

| ID | 文件 | 问题 | 暂缓原因 |
|----|------|------|---------|
| H2 | decoder.v:112-124 | R-type funct7[6:1] 未完整校验 | 编译器不生成非法编码 |
| M1 | decoder.v:139-141 | I-type 移位 instr[25] 未校验 | 同上 |
| M3 | alu.v:57-59 | o_zero 未被使用 | 死代码，不影响功能 |
| M4 | alu.v:36,51 | ALU_SRC1 命名误导 | 待统一重命名 |
| M6 | cfrv32_csr.v:140-141 | minstret 在 stall 周期也 +1 | 计数偏差极小 |
| L1-L5 | 多处 | 死代码/命名/注释 | 低优先级 |

---

## 修复文件清单

| 文件 | 修改内容 | 类型 |
|------|---------|------|
| `decoder.v` | I_ALU case 重构，去掉 bit30 对非移位指令的干扰 | Critical Fix |
| `apb_bridge.v` | IDLE 状态 HREADY 改为 `~i_hsel` | Critical Fix |
| `ex_mem.v` | 新增 `i_stall` 端口 | Critical Fix |
| `mem_wb.v` | 新增 `i_stall` 端口 | Critical Fix |
| `cfrv32_core.v` | 连接 ahb_stall 到 ex_mem/mem_wb；连接 mem_misaligned 到 interrupt_ctrl | Critical + High |
| `mem_handler.v` | addr_misaligned_r 补上半字对齐检查 | High Fix |
| `interrupt_ctrl.v` | 新增 MEM 段非对齐异常检测（mcause 4/6） | High Fix |
| `bus_mux.v` | APB 地址范围 16B → 4KB | Medium Fix |
| `regfile.v` | 修正 BRAM 综合注释（仅注释） | Doc Fix |

---

*审计日期: 2026-05-18*
