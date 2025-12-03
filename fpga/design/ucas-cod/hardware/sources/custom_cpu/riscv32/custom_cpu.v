`timescale 10ns / 1ns

module custom_cpu(
	input         clk,
	input         rst,

	//Instruction request channel
	output [31:0] PC,
	output        Inst_Req_Valid,
	input         Inst_Req_Ready,

	//Instruction response channel
	input  [31:0] Instruction,
	input         Inst_Valid,
	output        Inst_Ready,

	//Memory request channel
	output [31:0] Address,
	output        MemWrite,
	output [31:0] Write_data,
	output [ 3:0] Write_strb,
	output        MemRead,
	input         Mem_Req_Ready,

	//Memory data response channel
	input  [31:0] Read_data,
	input         Read_data_Valid,
	output        Read_data_Ready,

	input         intr,

	output [31:0] cpu_perf_cnt_0,
	output [31:0] cpu_perf_cnt_1,
	output [31:0] cpu_perf_cnt_2,
	output [31:0] cpu_perf_cnt_3,
	output [31:0] cpu_perf_cnt_4,
	output [31:0] cpu_perf_cnt_5,
	output [31:0] cpu_perf_cnt_6,
	output [31:0] cpu_perf_cnt_7,
	output [31:0] cpu_perf_cnt_8,
	output [31:0] cpu_perf_cnt_9,
	output [31:0] cpu_perf_cnt_10,
	output [31:0] cpu_perf_cnt_11,
	output [31:0] cpu_perf_cnt_12,
	output [31:0] cpu_perf_cnt_13,
	output [31:0] cpu_perf_cnt_14,
	output [31:0] cpu_perf_cnt_15,

	output [69:0] inst_retire
);

// ==================== 状态定义 ====================
localparam STATE_INIT         = 4'd0;  // 初始状态
localparam STATE_FETCH        = 4'd1;  // 取指阶段
localparam STATE_FETCH_WAIT   = 4'd2;  // 指令等待阶段
localparam STATE_DECODE       = 4'd3;  // 译码阶段
localparam STATE_EXECUTE      = 4'd4;  // 执行阶段
localparam STATE_MEM_READ     = 4'd5;  // 内存读阶段
localparam STATE_MEM_WRITE    = 4'd6;  // 内存写阶段
localparam STATE_MEM_WAIT     = 4'd7;  // 内存数据等待阶段
localparam STATE_WRITE_BACK   = 4'd8;  // 写回阶段

reg [3:0] state;
reg [3:0] next_state;

    // ==================== 寄存器 ====================
reg [31:0] pc_reg;
reg [31:0] pc_cur_reg;      // 当前指令的PC值
reg [31:0] pc_plus_4_reg;   // 当前指令的PC+4值
reg [31:0] ir_reg;          // 指令寄存器
reg [31:0] alu_result_reg;
reg [31:0] rs1_data_reg;
reg [31:0] rs2_data_reg;
reg [31:0] imm_reg;
reg [31:0] mem_data_reg;    // 内存读取的数据寄存器

// ==================== PC相关信号 ====================
wire [31:0] pc_plus_4 = pc_cur_reg + 4;
wire [31:0] branch_target = pc_cur_reg + imm_b;
wire [31:0] jump_target = pc_cur_reg + imm_j;
wire [31:0] jalr_target = rs1_data_reg + imm_i;

    // ==================== 指令解码信号 ====================
    wire [6:0] opcode = ir_reg[6:0];
    wire [4:0] rd = ir_reg[11:7];
    wire [2:0] funct3 = ir_reg[14:12];
    wire [4:0] rs1 = ir_reg[19:15];
    wire [4:0] rs2 = ir_reg[24:20];
    wire [6:0] funct7 = ir_reg[31:25];

    // 立即数格式
    wire [31:0] imm_i = {{21{ir_reg[31]}}, ir_reg[30:20]};
    wire [31:0] imm_s = {{21{ir_reg[31]}}, ir_reg[30:25], ir_reg[11:7]};
    wire [31:0] imm_b = {{20{ir_reg[31]}}, ir_reg[7], ir_reg[30:25], ir_reg[11:8], 1'b0};
    wire [31:0] imm_u = {ir_reg[31:12], 12'b0};
    wire [31:0] imm_j = {{12{ir_reg[31]}}, ir_reg[19:12], ir_reg[20], ir_reg[30:21], 1'b0};
    wire [4:0]  shamt = ir_reg[24:20];

    // ==================== 寄存器文件信号 ====================
    wire [31:0] rs1_data, rs2_data;
    wire        RF_wen;
    wire [4:0]  RF_waddr;
    wire [31:0] RF_wdata;

    // ==================== ALU信号 ====================
    wire [31:0] alu_result;
    wire        alu_zero, alu_overflow, alu_carry;
    wire [2:0]  alu_op;
    
    // ==================== 移位器信号 ====================
    wire [31:0] shift_result;
    wire [1:0]  shift_op;
    wire        use_shift;
    
    // ==================== 控制信号 ====================
    wire        alu_src, mem_to_reg, reg_write;
    wire        branch, jump, jal, jalr, lui, auipc;
    wire        mem_read, mem_write;
    
    // ==================== PC相关信号 ====================
    wire [31:0] pc_plus_4 = pc_reg + 4;
    wire [31:0] branch_target = pc_reg + imm_b;
    wire [31:0] jump_target = pc_reg + imm_j;
    wire [31:0] jalr_target = rs1_data_reg + imm_i;
    
    // ==================== 分支条件判断 ====================
    wire branch_taken = branch && (
        (funct3 == 3'b000 && alu_zero) ||        // BEQ: 相等
        (funct3 == 3'b001 && !alu_zero) ||       // BNE: 不相等
        (funct3 == 3'b100 && alu_result[0]) ||   // BLT: 有符号小于
        (funct3 == 3'b101 && !alu_result[0]) ||  // BGE: 有符号大于等于
        (funct3 == 3'b110 && alu_result[0]) ||   // BLTU: 无符号小于
        (funct3 == 3'b111 && !alu_result[0])     // BGEU: 无符号大于等于
    );

    // ==================== 加载数据处理 ====================
    wire [1:0] mem_addr_low = alu_result_reg[1:0];
    wire [31:0] load_data;
    
    // 字节选择逻辑
    wire [7:0] loaded_byte;
    assign loaded_byte = (mem_addr_low == 2'b00) ? Read_data[7:0] :
                        (mem_addr_low == 2'b01) ? Read_data[15:8] :
                        (mem_addr_low == 2'b10) ? Read_data[23:16] :
                        Read_data[31:24];
    
    // 半字选择逻辑  
    wire [15:0] loaded_halfword;
    assign loaded_halfword = (mem_addr_low[1] == 1'b0) ? Read_data[15:0] :
                            Read_data[31:16];
    
    assign load_data = (funct3 == 3'b000) ? {{24{loaded_byte[7]}}, loaded_byte} :    // LB
                      (funct3 == 3'b001) ? {{16{loaded_halfword[15]}}, loaded_halfword} : // LH
                      (funct3 == 3'b010) ? Read_data :                              // LW
                      (funct3 == 3'b100) ? {24'b0, loaded_byte} :                   // LBU
                      (funct3 == 3'b101) ? {16'b0, loaded_halfword} :               // LHU
                      32'b0;
    
    // ==================== ALU输入选择 ====================
    wire [31:0] alu_src_a = rs1_data_reg;
    wire [31:0] alu_src_b = (alu_src) ? imm_reg : rs2_data_reg;
    
    // ==================== 移位器输入 ====================
    assign shift_op = (funct3 == 3'b001) ? 2'b00 :                    // SLLI, SLL
                     (funct3 == 3'b101 && funct7 == 7'b0000000) ? 2'b10 : // SRLI, SRL
                     (funct3 == 3'b101 && funct7 == 7'b0100000) ? 2'b11 : // SRAI, SRA
                     2'b00;
    
    // ==================== 寄存器写数据选择 ====================
    assign RF_wdata = (jal || jalr) ? pc_plus_4 :       // jal/jalr: 返回地址
                     (lui) ? imm_u :                    // lui: 立即数
                     (auipc) ? (pc_reg + imm_u) :       // auipc: PC + 立即数
                     (mem_to_reg) ? mem_data_reg :      // 加载指令: 内存数据
                     (use_shift) ? shift_result :       // 移位指令: 移位器结果
                     alu_result_reg;                    // 其他: ALU结果
    
    assign RF_waddr = rd;
    assign RF_wen = (state == STATE_WRITE_BACK) && reg_write && (rd != 5'b0);

    // ==================== 存储器接口 ====================
    assign Address = alu_result_reg;
    
    // Write_strb的组合逻辑生成
    assign Write_strb = (state == STATE_MEM_WRITE && MemWrite) ? (
        (funct3 == 3'b010) ? 4'b1111 : // SW: 字存储
        (funct3 == 3'b001) ? ( // SH: 半字存储
            (mem_addr_low[1] == 1'b0) ? 4'b0011 : 4'b1100
        ) :
        (funct3 == 3'b000) ? ( // SB: 字节存储
            (mem_addr_low == 2'b00) ? 4'b0001 :
            (mem_addr_low == 2'b01) ? 4'b0010 :
            (mem_addr_low == 2'b10) ? 4'b0100 :
            4'b1000
        ) :
        4'b1111
    ) : 4'b0000;
    
    assign Write_data = (funct3 == 3'b000) ? {4{rs2_data_reg[7:0]}} :  // SB
                       (funct3 == 3'b001) ? {2{rs2_data_reg[15:0]}} : // SH
                       rs2_data_reg;                                  // SW


// ==================== 模块实例化 ====================
reg_file rf(
    .clk(clk),
    .waddr(RF_waddr),
    .raddr1(rs1),
    .raddr2(rs2),
    .wen(RF_wen),
    .wdata(RF_wdata),
    .rdata1(rs1_data),
    .rdata2(rs2_data)
);

alu alu_unit(
    .A(alu_src_a),
    .B(alu_src_b),
    .ALUop(alu_op),
    .Overflow(alu_overflow),
    .CarryOut(alu_carry),
    .Zero(alu_zero),
    .Result(alu_result)
);

shifter shift_unit(
    .A(rs1_data),
    .B((opcode == 7'b0010011) ? shamt : rs2_data[4:0]),
    .Shiftop(shift_op),
    .Result(shift_result)
);

control_unit ctrl(
    .opcode(opcode),
    .funct3(funct3),
    .funct7(funct7),
    .alu_src(alu_src),
    .mem_to_reg(mem_to_reg),
    .reg_write(reg_write),
    .mem_read(mem_read),
    .mem_write(mem_write),
    .branch(branch),
    .jump(jump),
    .jal(jal),
    .jalr(jalr),
    .lui(lui),
    .auipc(auipc),
    .use_shift(use_shift),
    .alu_op(alu_op)
);

// ==================== 状态机 ====================
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state <= STATE_INIT;
        end else begin
            state <= next_state;
        end
    end
    
    // 状态转移逻辑
    always @(*) begin
        case (state)
            STATE_INIT: begin
                next_state = STATE_FETCH;
            end
            
            STATE_FETCH: begin
                if (Inst_Req_Ready) begin
                    next_state = STATE_FETCH_WAIT;
                end else begin
                    next_state = STATE_FETCH;
                end
            end
            
            STATE_FETCH_WAIT: begin
                if (Inst_Valid) begin
                    next_state = STATE_DECODE;
                end else begin
                    next_state = STATE_FETCH_WAIT;
                end
            end
            
            STATE_DECODE: begin
                next_state = STATE_EXECUTE;
            end
            
            STATE_EXECUTE: begin
                // 根据指令类型决定下一个状态
                if (branch) begin
                    next_state = STATE_FETCH;       // B型指令返回取指
                end else if (mem_read) begin
                    next_state = STATE_MEM_READ;    // Load指令进入内存读
                end else if (mem_write) begin
                    next_state = STATE_MEM_WRITE;   // Store指令进入内存写
                end else begin
                    next_state = STATE_WRITE_BACK;  // 其他指令进入写回
                end
            end
            
            STATE_MEM_WRITE: begin
                if (Mem_Req_Ready) begin
                    next_state = STATE_FETCH;
                end else begin
                    next_state = STATE_MEM_WRITE;
                end
            end
            
            STATE_MEM_READ: begin
                if (Mem_Req_Ready) begin
                    next_state = STATE_MEM_WAIT;
                end else begin
                    next_state = STATE_MEM_READ;
                end
            end
            
            STATE_MEM_WAIT: begin
                if (Read_data_Valid) begin
                    next_state = STATE_WRITE_BACK;
                end else begin
                    next_state = STATE_MEM_WAIT;
                end
            end
            
            STATE_WRITE_BACK: begin
                next_state = STATE_FETCH;
            end
            
            default: begin
                next_state = STATE_INIT;
            end
        endcase
    end
    
    // ==================== PC更新逻辑 ====================
 always @(posedge clk or posedge rst) begin
    if (rst) begin
        pc_reg <= 32'h00000000;
    end else begin
        case (state)
            STATE_EXECUTE: begin
                // B型指令在执行阶段更新PC
                if (branch) begin
                    if (branch_taken) begin
                        pc_reg <= pc_cur_reg + imm_b;  // 分支跳转
                    end else begin
                        pc_reg <= pc_plus_4_reg;       // 顺序执行
                    end
                end
            end
            
            STATE_MEM_WRITE: begin
                // S型指令在内存写阶段更新PC
                if (mem_write) begin
                    pc_reg <= pc_plus_4_reg;
                end
            end
            
            STATE_WRITE_BACK: begin
                // 其他指令（R型、I型、U型、J型）在写回阶段更新PC
                if (!branch && !mem_write) begin
                    if (jalr) begin
                        pc_reg <= (rs1_data_reg + imm_i) & ~32'b1;  // JALR指令
                    end else if (jal) begin
                        pc_reg <= pc_cur_reg + imm_j;               // JAL指令
                    end else if (lui || auipc) begin
                        // LUI和AUIPC指令：PC+4
                        pc_reg <= pc_plus_4_reg;
                    end else if (reg_write && !mem_to_reg) begin
                        // R型和I型运算指令：PC+4
                        pc_reg <= pc_plus_4_reg;
                    end else if (mem_read && mem_to_reg) begin
                        // Load指令：PC+4
                        pc_reg <= pc_plus_4_reg;
                    end
                end
            end
            
            default: begin
                // 其他状态不更新PC
            end
        endcase
    end
end
    
    // ==================== 寄存器更新逻辑 ====================
always @(posedge clk or posedge rst) begin
    if (rst) begin
        pc_reg <= 32'h00000000;
        pc_cur_reg <= 32'h00000000;
        pc_plus_4_reg <= 32'h00000000;
        ir_reg <= 32'b0;
        alu_result_reg <= 32'b0;
        rs1_data_reg <= 32'b0;
        rs2_data_reg <= 32'b0;
        imm_reg <= 32'b0;
        mem_data_reg <= 32'b0;
    end else begin
        case (state)
            STATE_FETCH: begin
                // 保存当前PC值
                pc_cur_reg <= pc_reg;
                pc_plus_4_reg <= pc_reg + 4;
            end
            
            STATE_FETCH_WAIT: begin
                if (Inst_Valid) begin
                    ir_reg <= Instruction;
                end
            end
            
            STATE_DECODE: begin
                // 锁存寄存器读出的数据
                rs1_data_reg <= rs1_data;
                rs2_data_reg <= rs2_data;
                
                // 根据指令类型选择立即数
                case (opcode)
                    7'b0100011: imm_reg <= imm_s;  // Store指令
                    7'b1100011: imm_reg <= imm_b;  // Branch指令
                    7'b1101111: imm_reg <= imm_j;  // JAL指令
                    7'b1100111: imm_reg <= imm_i;  // JALR指令
                    7'b0010111: imm_reg <= imm_u;  // AUIPC指令
                    7'b0110111: imm_reg <= imm_u;  // LUI指令
                    default: imm_reg <= imm_i;     // 其他指令（I型）
                endcase
            end
            
            STATE_EXECUTE: begin
                // 锁存ALU或移位器结果
                if (use_shift) begin
                    alu_result_reg <= shift_result;
                end else begin
                    alu_result_reg <= alu_result;
                end
            end
            
            STATE_MEM_WAIT: begin
                if (Read_data_Valid) begin
                    mem_data_reg <= load_data;
                end
            end
            
            default: begin
                // 其他状态保持寄存器值不变
            end
        endcase
    end
end
    
    // ==================== 输出信号 ====================
    assign PC = pc_reg;
    
    // 指令请求通道
    assign Inst_Req_Valid = (state == STATE_FETCH);
    assign Inst_Ready = (state == STATE_FETCH_WAIT || state == STATE_INIT);
    
    // 内存请求通道
    assign MemRead = (state == STATE_MEM_READ);
    assign MemWrite = (state == STATE_MEM_WRITE);
    
    // 内存数据响应通道
    assign Read_data_Ready = (state == STATE_MEM_WAIT || state == STATE_INIT);
    
    // 指令退役信息
    assign inst_retire = {RF_wen, RF_waddr, RF_wdata, pc_reg};

endmodule

// ==================== 控制单元 ====================
module control_unit(
    input [6:0] opcode,
    input [2:0] funct3,
    input [6:0] funct7,
    output reg alu_src,
    output reg mem_to_reg,
    output reg reg_write,
    output reg mem_read,
    output reg mem_write,
    output reg branch,
    output reg jump,
    output reg jal,
    output reg jalr,
    output reg lui,
    output reg auipc,
    output reg use_shift,
    output reg [2:0] alu_op
);
    
    always @(*) begin    
        alu_src = 1'b0;
        mem_to_reg = 1'b0;
        reg_write = 1'b0;
        mem_read = 1'b0;
        mem_write = 1'b0;
        branch = 1'b0;
        jump = 1'b0;
        jal = 1'b0;
        jalr = 1'b0;
        lui = 1'b0;
        auipc = 1'b0;
        use_shift = 1'b0;
        alu_op = 3'b010;
        
        case (opcode)
            7'b0110111: begin // LUI
                lui = 1'b1;
                reg_write = 1'b1;
                alu_op = 3'b010;
            end
            
            7'b0010111: begin // AUIPC
                auipc = 1'b1;
                reg_write = 1'b1;
                alu_src = 1'b1;
                alu_op = 3'b010;
            end
            
            7'b1101111: begin // JAL
                jal = 1'b1;
                jump = 1'b1;
                reg_write = 1'b1;
                alu_src = 1'b1;
                alu_op = 3'b010;
            end
            
            7'b1100111: begin // JALR
                jalr = 1'b1;
                jump = 1'b1;
                reg_write = 1'b1;
                alu_src = 1'b1;
                alu_op = 3'b010;
            end
            
            7'b1100011: begin // 分支指令
                branch = 1'b1;
                case (funct3)
                    3'b000, 3'b001: alu_op = 3'b110; // BEQ, BNE: 减法
                    3'b100, 3'b101: alu_op = 3'b111; // BLT, BGE: 有符号比较
                    3'b110, 3'b111: alu_op = 3'b011; // BLTU, BGEU: 无符号比较
		    default: alu_op = 3'b110;
                endcase
            end
            
            7'b0000011: begin // 加载指令
                alu_src = 1'b1;
                mem_to_reg = 1'b1;
                reg_write = 1'b1;
                mem_read = 1'b1;
                alu_op = 3'b010;  // ADD
            end
            
            7'b0100011: begin // 存储指令
                alu_src = 1'b1;
                mem_write = 1'b1;
                alu_op = 3'b010;  // ADD
            end
            
            7'b0010011: begin // 立即数运算指令
                alu_src = 1'b1;
                reg_write = 1'b1;
                case (funct3)
                    3'b000: alu_op = 3'b010; // ADDI
                    3'b010: alu_op = 3'b111; // SLTI
                    3'b011: alu_op = 3'b011; // SLTIU
                    3'b100: alu_op = 3'b100; // XORI
                    3'b110: alu_op = 3'b001; // ORI
                    3'b111: alu_op = 3'b000; // ANDI
                    3'b001: begin // SLLI
                        use_shift = 1'b1;
                        alu_op = 3'b000; // 移位指令ALUop不重要
                    end
                    3'b101: begin // SRLI/SRAI
                        use_shift = 1'b1;
                        alu_op = 3'b000; // 移位指令ALUop不重要
                    end
                endcase
            end
            
            7'b0110011: begin // 寄存器运算指令
                reg_write = 1'b1;
                case (funct3)
                    3'b000: begin // ADD/SUB
                        if (funct7 == 7'b0100000) 
                            alu_op = 3'b110; // SUB
                        else 
                            alu_op = 3'b010; // ADD
                    end
                    3'b001: begin // SLL
                        use_shift = 1'b1;
                        alu_op = 3'b000;
                    end
                    3'b010: alu_op = 3'b111; // SLT
                    3'b011: alu_op = 3'b011; // SLTU
                    3'b100: alu_op = 3'b100; // XOR
                    3'b101: begin // SRL/SRA
                        use_shift = 1'b1;
                        alu_op = 3'b000;
                    end
                    3'b110: alu_op = 3'b001; // OR
                    3'b111: alu_op = 3'b000; // AND
                endcase
            end
	    default: begin
		alu_src = 1'b0;
		mem_to_reg = 1'b0;
		reg_write = 1'b0;
		mem_read = 1'b0;
		mem_write = 1'b0;
		branch = 1'b0;
		jump = 1'b0;
		jal = 1'b0;
		jalr = 1'b0;
		lui = 1'b0;
		auipc = 1'b0;
		use_shift = 1'b0;
		alu_op = 3'b010;
	     end
        endcase
    end
endmodule
