// =============================================================================
// CFRV32 — 5-Stage Pipelined RISC-V (RV32I) Processor Core
//
// 流水线:
//   IF  →  ID  →  EX  →  MEM  →  WB
//  取指    译码    执行    访存    写回
//
// 架构特征:
//   - 哈佛架构: IRAM (IF 段独立访问) + DRAM (MEM 段独立访问)
//   - 5 级流水线, forwarding + hazard detection
//   - 完整 M-mode CSR (支持 FreeRTOS)
//   - AHB-Lite 总线接口 (MEM 段通过 AHB 访问外设)
//   - 内部 IRAM (16KB) + DRAM (16KB) 均为 BRAM, 1 周期访问
//
// 地址映射:
//   0x00000000 ~ 0x00003FFF : IRAM  (16KB, IF 段取指)
//   0x00004000 ~ 0x00007FFF : DRAM  (16KB, MEM 段访存)
//   0x10000000              : AHB → APB → GPIO
//   0x10000004              : AHB → APB → UART
//   0x10000008              : AHB → APB → TIMER
//
// 中断源:
//   MTI (i_timer_irq): FreeRTOS SysTick
//   MEI (i_ext_irq):  外部中断 (UART/GPIO)
//   MSI (i_soft_irq): 软件中断 (核间通信, 预留)
// =============================================================================

module cfrv32_core #(
    parameter PC_START   = 32'h00000000,
    parameter IRAM_DEPTH = 4096,        // 16KB = 4096 × 32bit
    parameter DRAM_DEPTH = 4096,        // 16KB = 4096 × 32bit
    parameter IRAM_HEX_FILE = "",
    parameter DRAM_HEX_FILE = ""
) (
    input           i_clk,
    input           i_rst_n,

    // ---- 中断输入 ----
    input           i_timer_irq,        // 定时器中断 (MTI)
    input           i_ext_irq,          // 外部中断 (MEI)
    input           i_soft_irq,         // 软件中断 (MSI)

    // ---- AHB-Lite Master 接口 (MEM 段 → 外设) ----
    output [31:0]   o_ahb_haddr,
    output          o_ahb_hwrite,
    output  [2:0]   o_ahb_hsize,
    output [31:0]   o_ahb_hwdata,
    input  [31:0]   i_ahb_hrdata,
    input           i_ahb_hready,
    input           i_ahb_hresp,

    // ---- 调试输出 ----
    output [31:0]   o_dbg_pc,
    output [31:0]   o_dbg_instr,
    output          o_dbg_stall,
    output          o_dbg_mem_wr,       // MEM 段 store 使能 (tohost 检测)
    output [31:0]   o_dbg_mem_addr,     // MEM 段访存地址 (tohost 检测)
    output [31:0]   o_dbg_mem_wdata     // MEM 段写数据 (tohost 检测)
);

    // ========================================================================
    //  Signal Declaration — 所有内部信号
    // ========================================================================

    // ---- IRAM / DRAM ----
    (* ram_style = "block" *) reg [31:0] iram [0:IRAM_DEPTH-1];
    reg [31:0] iram_rdata;             // IRAM 读数据 (延迟 1 周期后的指令码)
    (* ram_style = "block" *) reg [31:0] dram [0:DRAM_DEPTH-1];
    reg [31:0] dram_rdata;             // DRAM 读数据

    // 仿真初始化: 先全零，再 $readmemh 覆盖 (Vivado 综合为 BRAM INIT)
    integer i;
    initial begin
        for (i = 0; i < IRAM_DEPTH; i = i + 1)
            iram[i] = 32'h00000000;
        if (IRAM_HEX_FILE != "")
            $readmemh(IRAM_HEX_FILE, iram);
    end
    integer j;
    initial begin
        for (j = 0; j < DRAM_DEPTH; j = j + 1)
            dram[j] = 32'h00000000;
        if (DRAM_HEX_FILE != "")
            $readmemh(DRAM_HEX_FILE, dram);
    end

    // ---- PC 相关 ----
    wire [31:0] pc;                    // 当前程序计数器值 (IF 段输出)
    reg  [31:0] pc_plus4;              // pc + 4 (顺序地址)
    wire        pc_stall;              // PC 停顿 (load-use 冲突 / AHB 等待 / post-APB CSR hazard)
    wire        hzd_pc_stall;          // hazard_detect 产生的 pc_stall
    wire        hzd_id_flush;          // hazard_detect 产生的 id_flush
    wire        ex_mem_stall;          // ex_mem 的 stall (ahb_stall 但不包括 apb_csr_hazard)
    wire        pc_flush;              // PC 刷新 (跳转/异常时丢弃 IF 段的取指)
    wire [31:0] pc_next_mux;           // 非顺序 PC 来源: mtvec / mepc / jump_target / branch_target
    wire [31:0] pc_next;               // 下一个 PC 值 (flush ? pc_next_mux : pc_plus4)
    wire [1:0]  pc_source;             // PC 来源编码: 00=pc+4, 01=branch, 10=jump, 11=exc/mret
    wire        exc_sel;               // 1=异常(→mtvec), 0=MRET(→mepc)

    // 分支/跳转目标
    wire [31:0] branch_target;         // PC + B-imm (EX 段)
    wire [31:0] jump_target;           // JAL/JALR 目标
    wire [31:0] id_jump_target;        // JAL: PC + J-imm (ID 段)
    wire [31:0] ex_jump_target;        // JALR: rs1+imm (EX 段 ALU)
    wire [31:0] ex_branch_target;      // PC + B-imm (EX 段)

    // 取指地址跟踪 (解决 BRAM 同步读延迟: iram_rdata 比 pc 晚 1 周期)
    reg  [31:0] fetch_pc;              // IF 段锁存的 PC (与 iram_rdata 对齐)

    // ---- IF/ID 流水线 ----
    wire [31:0] id_pc;                 // ID 段指令对应的 PC
    wire [31:0] id_instr;              // ID 段指令码

    // ---- ID 段信号 ----
    wire [4:0] id_rs1_addr;            // rs1 源寄存器地址 (instr[19:15])
    wire [4:0] id_rs2_addr;            // rs2 源寄存器地址 (instr[24:20])
    wire [4:0] id_rd_addr;             // rd 目标寄存器地址 (instr[11:7])

    // Decoder 输出
    wire [3:0] dec_alu_ctrl;           // ALU 操作码 (4-bit)
    wire       dec_reg_wr;             // 寄存器写使能
    wire       dec_mem2reg;            // WB 来源: 0=mem_rdata, 1=alu_result
    wire       dec_mem_wr;             // 内存写使能
    wire       dec_mem_rd;             // 内存读使能
    wire [2:0] dec_mem_op;             // 内存访问类型 (funct3: byte/half/word/signed)
    wire       dec_alu_src;            // ALU 操作数2 来源: 0=rs2, 1=imm
    wire [2:0] dec_branch_type;        // 分支类型 (BEQ/BNE/BLT/BGE/BLTU/BGEU)
    wire       dec_branch;             // 分支指令标志
    wire       dec_jump;               // JAL 指令标志
    wire       dec_jalr;               // JALR 指令标志
    wire       dec_pc_sel;             // AUIPC: ALU src1 选 PC
    wire       dec_link_sel;           // JAL/JALR: WB 写 pc+4 到 rd
    wire       dec_csr_sel;            // CSR 操作指令标志
    wire       dec_ecall;              // ECALL 指令标志
    wire       dec_ebreak;             // EBREAK 指令标志
    wire       dec_mret;               // MRET 指令标志
    wire       dec_illegal;            // 非法指令标志

    // Register File
    wire [31:0] rf_rs1_data;           // 寄存器 rs1 读数据
    wire [31:0] rf_rs2_data;           // 寄存器 rs2 读数据
    wire [1:0]  forwardD;              // ID 段 rs2 转发选择 (MEM/WB → ID bypass)

    // Immediate
    wire [31:0] id_imm;                // ID 段立即数 (32-bit 扩展后)

    // Branch (resolved in EX stage)
    wire ex_branch_taken;              // EX 段分支成立 (from branch_comp)

    // ---- ID/EX 流水线 ----
    wire        ex_reg_wr, ex_mem2reg, ex_mem_wr, ex_mem_rd, ex_alu_src; // EX 段控制信号
    wire [2:0]  ex_mem_op;             // EX 段内存访问类型
    wire [3:0]  ex_alu_ctrl;           // EX 段 ALU 操作码
    wire        ex_jalr;               // EX 段指令是 JALR
    wire        ex_pc_sel;             // EX 段: ALU src1 选 PC
    wire        ex_link_sel;           // EX 段: WB 写 pc+4 (JAL/JALR)
    wire        ex_branch;             // EX 段指令是 B-type
    wire [2:0]  ex_branch_type;        // EX 段分支类型 (funct3)
    wire [31:0] ex_pc;                 // ID 段 PC (随流水线传到 EX)
    wire        ex_csr_sel;            // EX 段指令是 CSR 操作
    wire [31:0] ex_csr_rdata;          // ID 段锁存的 CSR 读数据 (随流水线传递)
    wire [31:0] ex_rs1_data, ex_rs2_data, ex_imm; // EX 段 rs1/rs2/立即数
    wire [4:0]  ex_rd_addr, ex_rs1_addr, ex_rs2_addr; // EX 段寄存器地址

    // ---- EX 段信号 ----
    wire [31:0] fwdA_out;              // rs1 转发结果 (经过 forward_muxA)
    wire [31:0] fwdB_out;              // rs2 转发结果 (经过 forward_muxB)
    wire [31:0] ex_alu_data1;          // ALU 操作数1 = ex_alu_src ? ex_imm : fwdB_out
    wire [31:0] ex_alu_result;         // ALU 运算结果
    wire        ex_alu_zero;           // ALU 零标志 (用于分支判断)
    wire [31:0] ex_alu_src1;           // ALU src1 (pc_sel ? ex_pc : fwdA_out)
    wire [31:0] ex_link_pc;            // pc+4 (JAL/JALR 返回地址)

    // ---- EX/MEM 流水线 ----
    wire        mem_reg_wr, mem_mem2reg, mem_mem_wr, mem_mem_rd; // MEM 段控制信号
    wire [2:0]  mem_mem_op;            // MEM 段内存访问类型
    wire [31:0] mem_alu_result;        // MEM 段 ALU 结果 (地址 或 运算结果)
    wire [31:0] mem_rs2_data;          // Store 数据 (经过 forwardB 转发)
    wire [4:0]  mem_rd_addr;           // MEM 段目标寄存器地址
    wire [31:0] mem_link_pc;           // MEM 段: JAL/JALR 返回地址
    wire        mem_link_sel;          // MEM 段: WB 选 link_pc
    wire        mem_csr_sel;           // MEM 段 CSR 指令标志
    wire [31:0] mem_csr_rdata;         // EX 段锁存的 CSR 读数据

    // ---- MEM 段信号 ----
    wire [31:0] mem_pc;                // MEM 段指令 PC (随 ex_mem 流水线传递)
    wire mem_valid_req;                // 访存请求有效 (mem_wr || mem_rd)
    wire bus_sel_dram;                 // 地址译码命中 DRAM (0x00004000-0x00007FFF)
    wire bus_sel_apb;                  // 地址译码命中 APB (0x10000000-0x1000000F)
    wire bus_addr_fault;               // 地址译码未命中任何区域
    wire dram_cs;                      // DRAM 片选 (valid_req && sel_dram)
    wire ahb_cpu_ack;                  // AHB 传输完成 (单拍握手)
    wire [31:0] ahb_cpu_rdata;         // AHB 总线返回的读数据
    wire ahb_cpu_hready;               // AHB hready 信号 (1=总线空闲)
    wire [31:0] mem_rdata_raw;         // 读数据原始值 (DRAM 或 AHB 返回)
    wire [31:0] mem_rdata;             // 读数据 (mem_handler 对齐/符号扩展后)
    wire [31:0] mem_wdata_out;         // 写数据 (mem_handler 对齐后)
    wire [3:0]  wstrb_from_handler;    // 字节写使能 (mem_handler 生成)
    wire mem_misaligned;               // 地址未对齐标志

    // ---- MEM/WB 流水线 ----
    wire        wb_reg_wr, wb_mem2reg; // WB 段控制信号
    wire [31:0] wb_mem_rdata;          // WB 段 load 数据 (来自内存)
    wire [31:0] wb_alu_result;         // WB 段 ALU 结果
    wire [4:0]  wb_rd_addr;            // WB 段目标寄存器地址
    wire [31:0] wb_link_pc;            // WB 段: JAL/JALR 返回地址
    wire        wb_link_sel;           // WB 段: 选 link_pc (JAL/JALR)
    wire        wb_csr_sel;            // WB 段 CSR 指令标志
    wire [31:0] wb_csr_rdata;          // MEM 段锁存的 CSR 读数据
    wire [2:0]  wb_mem_op;             // WB 段 mem_op (load 对齐提取)
    wire [1:0]  wb_addr_low;           // WB 段地址低 2 位 (load 对齐提取)

    // ---- WB 段信号 ----
    wire [31:0] wb_result;             // mem2reg 选择结果: alu_result 或 mem_rdata
    wire [31:0] wb_wr_data;            // 最终写回寄存器堆的数据 (CSR 指令优先)

    // ---- Hazard / Forward ----
    wire if_flush;                     // IF 段刷新 (跳转/异常 → 注入 NOP)
    wire id_flush;                     // ID 段刷新 (跳转/异常 → id_ex 注入 bubble)
    wire ahb_stall;                    // AHB 总线等待 (APB 访问期间 hready=0)
    wire [1:0] forwardA, forwardB, forwardC; // 转发选择: 0=无转发, 1=WB, 2=EX/MEM, 3=MEM

    // ---- CSR / 中断 ----
    wire [11:0] csr_addr;              // CSR 地址 (instr[31:20])
    wire [2:0]  csr_op;                // CSR 操作类型 (instr[14:12]): 001=RW, 010=RS, 011=RC
    wire [31:0] csr_wdata;             // CSR 写数据 (rs1 或 uimm[4:0])
    wire        csr_wr;                // CSR 写使能 (dec_csr_sel)
    wire [31:0] csr_rdata;             // CSR 读数据 (输出到 id_ex, 随流水线传递)
    wire        csr_wr_ex;             // CSR 写使能 — 由 id_ex 寄存 (EX 段使用)
    wire [11:0] csr_addr_ex;           // CSR 地址 — 由 id_ex 寄存 (EX 段使用)
    wire [31:0] csr_wdata_ex;          // CSR 写数据 — 由 id_ex 寄存 (EX 段使用)
    wire  [2:0] csr_op_ex;             // CSR 操作码 — 由 id_ex 寄存 (EX 段使用)
    wire        exc_taken;             // 异常/中断触发标志
    wire [31:0] exc_cause;             // mcause 值 (异常/中断原因码)
    wire [31:0] exc_tval;              // mtval 值 (非法指令等附加信息)
    wire [31:0] mstatus, mtvec, mepc, mcause, mtval, mie, mip_from_csr, mscratch; // CSR 寄存器
    wire [31:0] mip_to_ctrl;           // mip 合并外部中断后, 送入 interrupt_ctrl
    wire [31:0] mip_pins;               // 中断硬件引脚编码为 MIP bit 格式 (送入 CSR)
    wire        csr_illegal;            // 1=CSR 地址非法 (送入 interrupt_ctrl 触发异常)


    // ========================================================================
    //  IF Stage — Instruction Fetch
    // ========================================================================

    // IRAM 同步读 (BRAM, 1 周期延迟)
    // if_flush 时将 NOP 写入 iram_rdata，防止已取指但尚未进入 IF/ID 的
    // 指令在下一个周期"渗入"流水线（同步 BRAM 取指→译码有 1 拍窗口）
    always @(posedge i_clk) begin
        if (if_flush)
            iram_rdata <= 32'h00000013;  // NOP (addi x0, x0, 0)
        else if (!pc_stall)
            iram_rdata <= iram[pc[31:2]];
    end

    // 取指地址跟踪: fetch_pc 始终与 iram_rdata 对齐
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n)
            fetch_pc <= 32'h00000000;
        else if (pc_flush)
            fetch_pc <= pc_next;
        else if (!pc_stall)
            fetch_pc <= pc;
    end

    // PC+4 加法器
    always @(*) begin
        pc_plus4 = pc + 32'd4;
    end

    // PC 来源多路选择
    assign pc_next_mux = (pc_source == 2'b11) ? (exc_sel ? mtvec : mepc) :
                         (pc_source == 2'b10) ? jump_target :
                         (pc_source == 2'b01) ? branch_target :
                                                pc_plus4;

    // pc_flush: 当 PC 需要跳转时有效
    assign pc_flush = (pc_source != 2'b00);

    assign pc_next = pc_flush ? pc_next_mux : pc_plus4;

    pc_reg u_pc_reg (
        .i_clk      (i_clk),
        .i_rst_n    (i_rst_n),
        .i_pc_stall (pc_stall),
        .i_pc_flush (pc_flush),
        .i_pc_next  (pc_next),
        .o_pc       (pc)
    );

    // IF/ID 流水线寄存器 (使用 fetch_pc 而非 pc, 保持 PC 与指令对齐)
    if_id u_if_id (
        .i_clk      (i_clk),
        .i_rst_n    (i_rst_n),
        .i_if_flush (if_flush),
        .i_stall    (pc_stall),
        .i_pc       (fetch_pc),
        .i_instr    (iram_rdata),
        .o_pc       (id_pc),
        .o_instr    (id_instr)
    );

    // ========================================================================
    //  ID Stage — Instruction Decode
    // ========================================================================

    // 指令字段提取
    assign id_rs1_addr = id_instr[19:15];
    assign id_rs2_addr = id_instr[24:20];
    assign id_rd_addr  = id_instr[11:7];

    // Decoder
    decoder u_decoder (
        .i_instr        (id_instr),
        .o_alu_ctrl     (dec_alu_ctrl),
        .o_reg_wr       (dec_reg_wr),
        .o_mem2reg      (dec_mem2reg),
        .o_mem_wr       (dec_mem_wr),
        .o_mem_rd       (dec_mem_rd),
        .o_mem_op       (dec_mem_op),
        .o_alu_src      (dec_alu_src),
        .o_branch_type  (dec_branch_type),
        .o_branch       (dec_branch),
        .o_jump         (dec_jump),
        .o_jalr         (dec_jalr),
        .o_pc_sel       (dec_pc_sel),
        .o_link_sel     (dec_link_sel),
        .o_csr_sel      (dec_csr_sel),
        .o_ecall        (dec_ecall),
        .o_ebreak       (dec_ebreak),
        .o_mret         (dec_mret),
        .o_illegal      (dec_illegal)
    );

    // Register File
    regfile u_regfile (
        .i_clk      (i_clk),
        .i_rst_n    (i_rst_n),
        .i_wr_en    (wb_reg_wr),
        .i_wr_addr  (wb_rd_addr),
        .i_wr_data  (wb_wr_data),
        .i_rs1_addr (id_rs1_addr),
        .i_rs2_addr (id_rs2_addr),
        .o_rs1_data (rf_rs1_data),
        .o_rs2_data (rf_rs2_data),
        .i_forwardD (forwardD)
    );

    // Immediate Generator
    imm_gen u_imm_gen (
        .i_instr (id_instr),
        .o_imm   (id_imm)
    );

    // CSR 操作数转发: EX/MEM → ID (WB→ID 由 regfile 的 forwardD 处理)
    wire ex_fwd_valid  = ex_reg_wr  && (ex_rd_addr  != 5'd0);
    wire mem_fwd_valid = mem_reg_wr && (mem_rd_addr != 5'd0) && !mem_mem_rd;
    wire [31:0] ex_fwd_data  = ex_csr_sel  ? ex_csr_rdata  : ex_alu_result;
    wire [31:0] mem_fwd_data = mem_csr_sel ? mem_csr_rdata : mem_alu_result;
    wire [31:0] csr_rs1_data = (ex_fwd_valid  && id_rs1_addr == ex_rd_addr)  ? ex_fwd_data :
                                (mem_fwd_valid && id_rs1_addr == mem_rd_addr) ? mem_fwd_data :
                                rf_rs1_data;

    // JAL 目标: PC + J-type 立即数 (JAL 不需要寄存器, ID 段即可算出)
    assign id_jump_target = id_pc + id_imm;

    // ========================================================================
    //  ID/EX Pipeline Register
    // ========================================================================

    id_ex u_id_ex (
        .i_clk       (i_clk),
        .i_rst_n     (i_rst_n),
        .i_flush     (id_flush),
        .i_stall     (ahb_stall),
        .i_reg_wr    (dec_reg_wr),
        .i_mem2reg   (dec_mem2reg),
        .i_mem_wr    (dec_mem_wr),
        .i_mem_rd    (dec_mem_rd),
        .i_mem_op    (dec_mem_op),
        .i_alu_src   (dec_alu_src),
        .i_alu_ctrl  (dec_alu_ctrl),
        .i_jalr      (dec_jalr),
        .i_pc_sel    (dec_pc_sel),
        .i_link_sel  (dec_link_sel),
        .i_branch    (dec_branch),
        .i_branch_type (dec_branch_type),
        .i_csr_sel   (dec_csr_sel),
        .i_csr_rdata (csr_rdata),
        .i_csr_wr    (csr_wr && !exc_taken),
        .i_csr_addr  (csr_addr),
        .i_csr_wdata (csr_wdata),
        .i_csr_op    (csr_op),
        .i_pc        (id_pc),
        .i_rs1_data  (rf_rs1_data),
        .i_rs2_data  (rf_rs2_data),
        .i_imm       (id_imm),
        .i_rd_addr   (id_rd_addr),
        .i_rs1_addr  (id_rs1_addr),
        .i_rs2_addr  (id_rs2_addr),
        .o_reg_wr    (ex_reg_wr),
        .o_mem2reg   (ex_mem2reg),
        .o_mem_wr    (ex_mem_wr),
        .o_mem_rd    (ex_mem_rd),
        .o_mem_op    (ex_mem_op),
        .o_alu_src   (ex_alu_src),
        .o_alu_ctrl  (ex_alu_ctrl),
        .o_jalr      (ex_jalr),
        .o_pc_sel    (ex_pc_sel),
        .o_link_sel  (ex_link_sel),
        .o_branch    (ex_branch),
        .o_branch_type (ex_branch_type),
        .o_csr_sel   (ex_csr_sel),
        .o_csr_rdata (ex_csr_rdata),
        .o_pc        (ex_pc),
        .o_rs1_data  (ex_rs1_data),
        .o_rs2_data  (ex_rs2_data),
        .o_imm       (ex_imm),
        .o_rd_addr   (ex_rd_addr),
        .o_rs1_addr  (ex_rs1_addr),
        .o_rs2_addr  (ex_rs2_addr),
        .o_csr_wr_ex   (csr_wr_ex),
        .o_csr_addr_ex (csr_addr_ex),
        .o_csr_wdata_ex(csr_wdata_ex),
        .o_csr_op_ex   (csr_op_ex)
    );

    // ========================================================================
    //  EX Stage — Execute
    // ========================================================================

    // Forwarding Mux A (rs1 或 转发值)
    forward_mux u_forwardA (
        .i_sel          (forwardA),
        .i_data0_id_ex  (ex_rs1_data),
        .i_data1_wb     (wb_wr_data),
        .i_data2_ex_mem (mem_fwd_data),
        .i_data3_mem    (mem_rdata_raw),
        .o_data         (fwdA_out)
    );

    // Forwarding Mux B (rs2 或 imm 或 转发值)
    forward_mux u_forwardB (
        .i_sel          (forwardB),
        .i_data0_id_ex  (ex_rs2_data),
        .i_data1_wb     (wb_wr_data),
        .i_data2_ex_mem (mem_fwd_data),
        .i_data3_mem    (mem_rdata_raw),
        .o_data         (fwdB_out)
    );

    // ALU src1: AUIPC 选 PC，否则选 forwarding mux A 输出
    assign ex_alu_src1 = ex_pc_sel ? ex_pc : fwdA_out;

    assign ex_alu_data1 = ex_alu_src ? ex_imm : fwdB_out;

    // ALU
    alu u_alu (
        .i_alu_ctrl (ex_alu_ctrl),
        .i_data0    (ex_alu_src1),
        .i_data1    (ex_alu_data1),
        .i_shamt    (ex_imm[4:0]),
        .o_result   (ex_alu_result),
        .o_zero     (ex_alu_zero)
    );

    // JAL/JALR 返回地址: pc+4
    assign ex_link_pc = ex_pc + 32'd4;

    // JALR target = ALU result (rs1 + imm, least bit cleared)
    assign ex_jump_target = {ex_alu_result[31:1], 1'b0};

    // Branch resolution in EX: use forwarded register values from forward_mux A/B
    branch_comp u_branch_comp (
        .i_rs1_data     (fwdA_out),
        .i_rs2_data     (fwdB_out),
        .i_branch_type  (ex_branch_type),
        .o_branch_taken (ex_branch_taken)
    );

    // Branch target: PC + B-type immediate
    assign ex_branch_target = ex_pc + ex_imm;

    // branch_target (for PC next mux): from EX stage
    assign branch_target = ex_branch_target;

    // Jump target mux: JALR (EX stage) or JAL (ID stage)
    assign jump_target = ex_jalr ? ex_jump_target : id_jump_target;

    // ========================================================================
    //  EX/MEM Pipeline Register
    // ========================================================================

    ex_mem u_ex_mem (
        .i_clk       (i_clk),
        .i_rst_n     (i_rst_n),
        .i_stall     (ex_mem_stall),
        .i_pc        (ex_pc),
        .i_reg_wr    (ex_reg_wr),
        .i_mem2reg   (ex_mem2reg),
        .i_mem_wr    (ex_mem_wr),
        .i_mem_rd    (ex_mem_rd),
        .i_mem_op    (ex_mem_op),
        .i_alu_result(ex_alu_result),
        .i_rs2_data  (fwdB_out),        // 使用转发过的 rs2
        .i_link_pc   (ex_link_pc),
        .i_link_sel  (ex_link_sel),
        .i_csr_sel   (ex_csr_sel),
        .i_csr_rdata (ex_csr_rdata),
        .i_rd_addr   (ex_rd_addr),
        .o_pc        (mem_pc),
        .o_reg_wr    (mem_reg_wr),
        .o_mem2reg   (mem_mem2reg),
        .o_mem_wr    (mem_mem_wr),
        .o_mem_rd    (mem_mem_rd),
        .o_mem_op    (mem_mem_op),
        .o_alu_result(mem_alu_result),
        .o_rs2_data  (mem_rs2_data),
        .o_link_pc   (mem_link_pc),
        .o_link_sel  (mem_link_sel),
        .o_csr_sel   (mem_csr_sel),
        .o_csr_rdata (mem_csr_rdata),
        .o_rd_addr   (mem_rd_addr)
    );

    // ========================================================================
    //  MEM Stage — Memory Access
    // ========================================================================

    // MEM 段访存请求有效
    assign mem_valid_req = mem_mem_wr || mem_mem_rd;

    // Bus Mux
    bus_mux u_bus_mux (
        .i_addr       (mem_alu_result),
        .i_cpu_req    (mem_valid_req),
        .o_sel_dram   (bus_sel_dram),
        .o_sel_apb    (bus_sel_apb),
        .o_addr_fault (bus_addr_fault)
    );

    // DRAM 同步读写
    assign dram_cs = mem_valid_req && bus_sel_dram;

    always @(posedge i_clk) begin
        if (dram_cs && mem_mem_wr && |wstrb_from_handler) begin
            if (wstrb_from_handler[0]) dram[mem_alu_result[13:2]][ 7: 0] <= mem_wdata_out[ 7: 0];
            if (wstrb_from_handler[1]) dram[mem_alu_result[13:2]][15: 8] <= mem_wdata_out[15: 8];
            if (wstrb_from_handler[2]) dram[mem_alu_result[13:2]][23:16] <= mem_wdata_out[23:16];
            if (wstrb_from_handler[3]) dram[mem_alu_result[13:2]][31:24] <= mem_wdata_out[31:24];
        end
        if (dram_cs)
            dram_rdata <= dram[mem_alu_result[13:2]];
    end

    // AHB Master 内部连线 (未寄存)
    wire [31:0] ahb_haddr_raw;
    wire        ahb_hwrite_raw;
    wire  [2:0] ahb_hsize_raw;
    wire [31:0] ahb_hwdata_raw;

    // AHB-Lite Master (APB 外设路径)
    ahb_master u_ahb_master (
        .i_hclk       (i_clk),
        .i_hreset_n   (i_rst_n),
        .i_cpu_req    (bus_sel_apb && mem_valid_req),
        .i_cpu_write  (mem_mem_wr),
        .i_cpu_size   (mem_mem_op[1:0]),
        .i_cpu_addr   (mem_alu_result),
        .i_cpu_wdata  (mem_rs2_data),
        .o_cpu_ack    (ahb_cpu_ack),
        .o_cpu_rdata  (ahb_cpu_rdata),
        .o_cpu_hready (ahb_cpu_hready),
        .o_haddr      (ahb_haddr_raw),
        .o_hwrite     (ahb_hwrite_raw),
        .o_hsize      (ahb_hsize_raw),
        .o_hburst     (),
        .o_hprot      (),
        .o_htrans     (),
        .o_hwdata     (ahb_hwdata_raw),
        .i_hready     (i_ahb_hready),
        .i_hresp      (i_ahb_hresp),
        .i_hrdata     (i_ahb_hrdata)
    );

    // AHB outputs — direct combinational path to on-chip APB bridge
    // (No OBUF registers needed; the bridge is internal fabric, not I/O pads)
    assign o_ahb_haddr  = ahb_haddr_raw;
    assign o_ahb_hwrite = ahb_hwrite_raw;
    assign o_ahb_hsize  = ahb_hsize_raw;
    assign o_ahb_hwdata = ahb_hwdata_raw;

    // Debug: trace store data through the pipeline
    // 读数据来源: DRAM 直接读 vs AHB 返回
    assign mem_rdata_raw = bus_sel_dram ? dram_rdata : ahb_cpu_rdata;

    // Mem Handler
    mem_handler u_mem_handler (
        .i_addr       (mem_alu_result),
        .i_wdata      (mem_rs2_data),
        .i_rdata_raw  (mem_rdata_raw),
        .i_mem_op     (mem_mem_op),
        .i_mem_wr     (mem_mem_wr),
        .i_mem_rd     (mem_mem_rd),
        .o_rdata      (mem_rdata),
        .o_wdata      (mem_wdata_out),
        .o_wstrb      (wstrb_from_handler),
        .o_misaligned (mem_misaligned)
    );

    // ========================================================================
    //  MEM/WB Pipeline Register
    // ========================================================================

    mem_wb u_mem_wb (
        .i_clk       (i_clk),
        .i_rst_n     (i_rst_n),
        .i_stall     (ahb_stall),
        .i_reg_wr    (mem_reg_wr),
        .i_mem2reg   (mem_mem2reg),
        .i_mem_rdata (mem_rdata),
        .i_alu_result(mem_alu_result),
        .i_link_pc   (mem_link_pc),
        .i_link_sel  (mem_link_sel),
        .i_csr_sel   (mem_csr_sel),
        .i_csr_rdata (mem_csr_rdata),
        .i_rd_addr   (mem_rd_addr),
        .i_mem_op    (mem_mem_op),
        .i_addr_low  (mem_alu_result[1:0]),
        .o_reg_wr    (wb_reg_wr),
        .o_mem2reg   (wb_mem2reg),
        .o_mem_rdata (wb_mem_rdata),
        .o_alu_result(wb_alu_result),
        .o_link_pc   (wb_link_pc),
        .o_link_sel  (wb_link_sel),
        .o_csr_sel   (wb_csr_sel),
        .o_csr_rdata (wb_csr_rdata),
        .o_rd_addr   (wb_rd_addr),
        .o_mem_op    (wb_mem_op),
        .o_addr_low  (wb_addr_low)
    );

    // ========================================================================
    //  WB Stage — Write Back
    // ========================================================================

    // Load 数据提取: 同步 BRAM 的数据在 WB 段才到达 (MEM 段出地址, WB 段出数据)
    // dram_rdata 是 1 周期前 MEM 段地址对应的 DRAM 值
    wire is_load_wb = !wb_mem2reg && wb_reg_wr;     // mem2reg=0 且写寄存器 = load
    wire [31:0] wb_load_rdata;
    assign wb_load_rdata =
        (wb_mem_op[1:0] == 2'b00) ? (  // LB / LBU
            (wb_addr_low == 2'b00) ? (wb_mem_op[2] ? {24'b0, dram_rdata[ 7: 0]} : {{24{dram_rdata[ 7]}}, dram_rdata[ 7: 0]}) :
            (wb_addr_low == 2'b01) ? (wb_mem_op[2] ? {24'b0, dram_rdata[15: 8]} : {{24{dram_rdata[15]}}, dram_rdata[15: 8]}) :
            (wb_addr_low == 2'b10) ? (wb_mem_op[2] ? {24'b0, dram_rdata[23:16]} : {{24{dram_rdata[23]}}, dram_rdata[23:16]}) :
                                     (wb_mem_op[2] ? {24'b0, dram_rdata[31:24]} : {{24{dram_rdata[31]}}, dram_rdata[31:24]})) :
        (wb_mem_op[1:0] == 2'b01) ? (  // LH / LHU
            wb_addr_low[1] ?
                (wb_mem_op[2] ? {16'b0, dram_rdata[31:16]} : {{16{dram_rdata[31]}}, dram_rdata[31:16]}) :
                (wb_mem_op[2] ? {16'b0, dram_rdata[15: 0]} : {{16{dram_rdata[15]}}, dram_rdata[15: 0]})) :
                                      // LW (2'b10) or default
        dram_rdata;

    // mem2reg=1: WB from ALU result; mem2reg=0: WB from memory data
    // APB loads: data arrived via AHB in MEM stage, already in wb_mem_rdata.
    // DRAM loads: BRAM has 1-cycle latency, data arrives in WB as dram_rdata.
    wire wb_is_apb = (wb_alu_result[31:12] == 20'h10000);
    assign wb_result  = wb_mem2reg ? wb_alu_result :
                        (is_load_wb && wb_is_apb) ? wb_mem_rdata :
                        is_load_wb ? wb_load_rdata :
                                     wb_mem_rdata;

    // WB 数据优先级: JAL/JALR (pc+4) > CSR > ALU/mem
    assign wb_wr_data = wb_link_sel ? wb_link_pc :
                        wb_csr_sel  ? wb_csr_rdata :
                                      wb_result;

    // ========================================================================
    //  Hazard Detection Unit
    // ========================================================================

    // AHB stall: APB 访问进行中且未收到 ack (不用 hready, 避免 DONE 状态 livelock)
    assign ahb_stall = bus_sel_apb && mem_valid_req && !ahb_cpu_ack;

    // APB store in EX or MEM stage: when a store to APB peripheral is in-flight,
    // a CSR instruction in ID would read stale peripheral state (the APB write
    // NBA fires at posedge, but CSR read is combinatorial during active events).
    // Kill the CSR read in ID and replay it after the store completes.
    //
    // Pipeline behavior during hazard:
    //   pc_stall=1 → IF/ID holds csrrw, id_flush=1 → id_ex gets NOP
    //   ex_mem_stall=ahb_stall → when store is in EX (ahb_stall=0), store advances
    //     to MEM normally; when store is in MEM (ahb_stall=1), EX (NOP) stalls.
    //     No useful instruction is lost — the store itself advances from EX to MEM,
    //     and csrrw replays after the APB transaction completes + NBA fires.
    //
    //   AHB master buffers write signals at transaction start (ahb_master.v),
    //   so the bus transaction is decoupled from CPU pipeline state.
    wire ex_apb_wr  = ex_mem_wr && (ex_alu_result[31:12] == 20'h10000);
    wire mem_apb_wr = mem_mem_wr && bus_sel_apb;
    wire apb_csr_hazard = (mem_apb_wr || ex_apb_wr) && dec_csr_sel;

    // Only flush id_ex when the instruction currently in EX can be
    // captured by ex_mem.  When ex_mem is stalled (ahb_stall=1),
    // flushing would destroy a valid store instruction that is
    // blocked from advancing — so we suppress the kill in that case.
    wire apb_csr_flush = apb_csr_hazard && !(ex_apb_wr && ex_mem_stall);

    assign pc_stall   = hzd_pc_stall || apb_csr_hazard;
    assign id_flush   = hzd_id_flush || apb_csr_flush;

    assign ex_mem_stall = ahb_stall;

    hazard_detect u_hazard_detect (
        .i_clk              (i_clk),
        .i_rst_n            (i_rst_n),
        .i_id_rs1_addr      (id_rs1_addr),
        .i_id_rs2_addr      (id_rs2_addr),
        .i_id_jump          (dec_jump),
        .i_id_jalr          (dec_jalr),
        .i_id_branch        (dec_branch),
        .i_ex_mem_rd        (ex_mem_rd),
        .i_ex_rd_addr       (ex_rd_addr),
        .i_ex_jalr          (ex_jalr),
        .i_ex_branch        (ex_branch),
        .i_ex_branch_taken  (ex_branch_taken),
        .i_mem_mem_rd       (mem_mem_rd),
        .i_mem_rd_addr      (mem_rd_addr),
        .i_ex_csr_wr        (csr_wr_ex),
        .i_mem_csr_sel      (mem_csr_sel),
        .i_id_csr_sel       (dec_csr_sel),
        .i_csr_op           (csr_op),
        .i_ahb_stall        (ahb_stall),
        .i_exc_taken        (exc_taken),
        .i_mret_exec        (dec_mret),
        .o_pc_stall         (hzd_pc_stall),
        .o_if_flush         (if_flush),
        .o_id_flush         (hzd_id_flush),
        .o_pc_source        (pc_source),
        .o_exc_sel          (exc_sel)
    );

    // ========================================================================
    //  Forwarding Unit
    // ========================================================================

    forward_unit u_forward_unit (
        .i_ex_rs1_addr          (ex_rs1_addr),
        .i_ex_rs2_addr          (ex_rs2_addr),
        .i_ex_mem_rd_addr       (mem_rd_addr),
        .i_ex_mem_reg_wr        (mem_reg_wr),
        .i_ex_mem_mem_rd        (mem_mem_rd),
        .i_mem_wb_rd_addr       (wb_rd_addr),
        .i_mem_wb_reg_wr        (wb_reg_wr),
        .i_mem_already_wb_rd    (5'd0),
        .i_mem_already_reg_wr   (1'b0),
        .i_ex_mem_mem_wr        (mem_mem_wr),
        .i_ex_mem_alu_result    (mem_alu_result),
        .i_mem_wb_alu_result    (wb_alu_result),
        .i_id_rs1_addr          (id_rs1_addr),
        .i_id_rs2_addr          (id_rs2_addr),
        .o_forwardA             (forwardA),
        .o_forwardB             (forwardB),
        .o_forwardC             (forwardC),
        .o_forwardD             (forwardD)
    );

    // ========================================================================
    //  CSR and Interrupt
    // ========================================================================

    assign csr_addr  = id_instr[31:20];
    assign csr_op    = id_instr[14:12];
    assign csr_wdata = (csr_op[2]) ? {27'd0, id_rs1_addr} : csr_rs1_data;
    // CSR 写抑制 (RISC-V Privileged Spec):
    //   CSRRS/CSRRC:   rs1=x0  → 不写 (只读)
    //   CSRRWI/CSRRSI/CSRRCI: uimm=0 → 不写 (只读)
    //   注: CSRRW 没有写抑制! rs1=x0 时写入值 0
    wire csr_write_suppress = (csr_op == 3'b010 && id_rs1_addr == 5'd0)  // CSRRS  rs1=x0
                           || (csr_op == 3'b011 && id_rs1_addr == 5'd0)  // CSRRC  rs1=x0
                           || (csr_op == 3'b101 && id_instr[19:15] == 5'd0) // CSRRWI uimm=0
                           || (csr_op == 3'b110 && id_instr[19:15] == 5'd0) // CSRRSI uimm=0
                           || (csr_op == 3'b111 && id_instr[19:15] == 5'd0); // CSRRCI uimm=0
    assign csr_wr = dec_csr_sel && !csr_write_suppress;

    // mip_to_ctrl: 将 CSR 内的软件可读写 mip 值与外部中断引脚合并
    assign mip_to_ctrl = {mip_from_csr[31:12],
                          i_ext_irq,       // bit 11: MEIP
                          mip_from_csr[10:8],
                          i_timer_irq,     // bit 7:  MTIP
                          mip_from_csr[6:4],
                          i_soft_irq,      // bit 3:  MSIP
                          mip_from_csr[2:0]};

    // mip_pins: 将中断引脚编码为 MIP bit 格式，送入 CSR 模块用于 MIP 读 overlay
    assign mip_pins = {20'd0, i_ext_irq, 3'd0, i_timer_irq, 3'd0, i_soft_irq, 3'd0};

    // exc_pc: 根据异常来源选择正确的 PC
    //   MEM 段异常 (mem_misaligned) → 使用 MEM 段 PC (mem_pc)
    //   ID 段异常 (ecall/ebreak/illegal) → 使用 ID 段 PC (id_pc)
    //   中断 (mcause[31]=1) → 使用 fetch_pc (irAM_rdata 对齐的 PC)
    //   必须用 fetch_pc 而非 pc, 因为 pc 会比 fetch_pc 超前一条指令。
    //   若中断发生在取指和解码之间, 用 pc 会丢失已取指但未进入 ID 的指令。
    wire is_interrupt = exc_cause[31];
    wire [31:0] exc_pc = mem_misaligned ? mem_pc :
                         is_interrupt    ? fetch_pc :
                                           id_pc;

    // Gate exc_taken to CSR: suppress exception entry when a taken branch in EX
    // will flush the instruction that triggered exc_taken (e.g. speculative ECALL
    // fetched after a BGEU that resolves as taken).  Also suppress when a CSR
    // write is pending in EX (consistent with hazard_detect exc_csr_hazard).
    // Without this gate, mstatus is corrupted (MIE/MPIE cleared) even though the
    // PC never actually redirects to mtvec.
    wire exc_taken_for_csr = exc_taken && !(ex_branch && ex_branch_taken) && !csr_wr_ex;

    cfrv32_csr u_csr (
        .i_clk       (i_clk),
        .i_rst_n     (i_rst_n),
        .i_csr_wr    (csr_wr_ex),
        .i_csr_addr  (csr_addr),
        .i_csr_waddr (csr_addr_ex),
        .i_csr_op    (csr_op),
        .i_csr_wop   (csr_op_ex),
        .i_csr_wdata (csr_wdata_ex),
        .o_csr_rdata (csr_rdata),
        .o_csr_illegal (csr_illegal),
        .i_exc_taken (exc_taken_for_csr),
        .i_exc_pc    (exc_pc),
        .i_exc_cause (exc_cause),
        .i_exc_tval  (exc_tval),
        .i_mret_exec (dec_mret),
        .i_retired   (wb_reg_wr),
        .i_mip_pins  (mip_pins),
        .o_mstatus   (mstatus),
        .o_mtvec     (mtvec),
        .o_mepc      (mepc),
        .o_mcause    (mcause),
        .o_mtval     (mtval),
        .o_mie       (mie),
        .o_mip       (mip_from_csr),
        .o_mscratch  (mscratch)
    );

    interrupt_ctrl u_int_ctrl (
        .i_clk           (i_clk),
        .i_rst_n         (i_rst_n),
        .i_mstatus       (mstatus),
        .i_mie           (mie),
        .i_mip           (mip_to_ctrl),
        .i_mem_misaligned     (mem_misaligned),
        .i_mem_is_ld         (mem_mem_rd),
        .i_illegal_instr     (dec_illegal || (dec_csr_sel && csr_illegal)),
        .i_illegal_instr_val (id_instr),
        .i_ecall         (dec_ecall),
        .i_ebreak        (dec_ebreak),
        .o_exc_taken     (exc_taken),
        .o_exc_cause     (exc_cause),
        .o_exc_tval      (exc_tval)
    );

    // ========================================================================
    //  Debug Outputs (registered to break combinational OBUF paths)
    // ========================================================================

    reg [31:0] dbg_pc, dbg_instr;
    reg        dbg_stall, dbg_mem_wr;
    reg [31:0] dbg_mem_addr, dbg_mem_wdata;

    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            dbg_pc        <= 32'd0;
            dbg_instr     <= 32'd0;
            dbg_stall     <= 1'b0;
            dbg_mem_wr    <= 1'b0;
            dbg_mem_addr  <= 32'd0;
            dbg_mem_wdata <= 32'd0;
        end else begin
            dbg_pc        <= pc;
            dbg_instr     <= id_instr;
            dbg_stall     <= pc_stall;
            dbg_mem_wr    <= mem_mem_wr && mem_valid_req && bus_sel_dram;
            dbg_mem_addr  <= mem_alu_result;
            dbg_mem_wdata <= mem_wdata_out;
        end
    end

    assign o_dbg_pc       = dbg_pc;
    assign o_dbg_instr    = dbg_instr;
    assign o_dbg_stall    = dbg_stall;
    assign o_dbg_mem_wr   = dbg_mem_wr;
    assign o_dbg_mem_addr = dbg_mem_addr;
    assign o_dbg_mem_wdata = dbg_mem_wdata;


endmodule
