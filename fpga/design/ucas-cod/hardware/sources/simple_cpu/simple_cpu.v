`timescale 10ns / 1ns

module simple_cpu(
	input             clk,
	input             rst,

	output [31:0]     PC,
	input  [31:0]     Instruction,

	output [31:0]     Address,
	output            MemWrite,
	output [31:0]     Write_data,
	output [ 3:0]     Write_strb,

	input  [31:0]     Read_data,
	output            MemRead
);

	// THESE THREE SIGNALS ARE USED IN OUR TESTBENCH
	// PLEASE DO NOT MODIFY SIGNAL NAMES
	// AND PLEASE USE THEM TO CONNECT PORTS
	// OF YOUR INSTANTIATION OF THE REGISTER FILE MODULE
	wire			RF_wen;
	wire [4:0]		RF_waddr;
	wire [31:0]		RF_wdata;

	// TODO: PLEASE ADD YOUR CODE BELOW

	// 指令解码相关信号
	wire [6:0] opcode = Instruction[6:0];    // opcode在低位
	wire [4:0] rd = Instruction[11:7];       // rd位置
	wire [2:0] funct3 = Instruction[14:12];  // funct3
	wire [4:0] rs1 = Instruction[19:15];     // rs1
	wire [4:0] rs2 = Instruction[24:20];     // rs2
	wire [6:0] funct7 = Instruction[31:25];  // funct7

	// 立即数格式
	wire [31:0] imm_i = {{21{Instruction[31]}}, Instruction[30:20]};
	wire [31:0] imm_s = {{21{Instruction[31]}}, Instruction[30:25], Instruction[11:7]};
	wire [31:0] imm_b = {{20{Instruction[31]}}, Instruction[7], Instruction[30:25], Instruction[11:8], 1'b0};
	wire [31:0] imm_u = {Instruction[31:12], 12'b0};
	wire [31:0] imm_j = {{12{Instruction[31]}}, Instruction[19:12], Instruction[20], Instruction[30:21], 1'b0};
	wire [4:0]  shamt = Instruction[24:20];  // 移位位数

	// 寄存器文件信号
	wire [31:0] rs1_data, rs2_data;

	// ALU信号
	wire [31:0] alu_result;
	wire alu_zero, alu_overflow, alu_carry;
	wire [2:0] alu_op;

	// 移位器信号
	wire [31:0] shift_result;
	wire [1:0] shift_op;
	wire use_shift;

	// 控制信号
	wire alu_src, mem_to_reg, reg_write;
	wire branch, jump, jal, jalr, lui, auipc;
	wire mem_read, mem_write;

	// PC相关信号
	reg [31:0] pc_reg;
	wire [31:0] pc_plus_4 = pc_reg + 4;
	wire [31:0] branch_target = pc_reg + imm_b;
	wire [31:0] jump_target = pc_reg + imm_j;
	wire [31:0] jalr_target = rs1_data + imm_i;
	wire [31:0] next_pc;

	// 寄存器写地址选择
	assign RF_waddr = rd;

	// 最终结果选择：ALU结果或移位器结果
	wire [31:0] execute_result = use_shift ? shift_result : alu_result;

	// 加载数据的符号扩展和零扩展处理
	wire [31:0] load_data;

	// 字节选择逻辑
	wire [7:0] loaded_byte;
	assign loaded_byte = (Address[1:0] == 2'b00) ? Read_data[7:0] :
			(Address[1:0] == 2'b01) ? Read_data[15:8] :
			(Address[1:0] == 2'b10) ? Read_data[23:16] :
			Read_data[31:24];

	// 半字选择逻辑  
	wire [15:0] loaded_halfword;
	assign loaded_halfword = (Address[1] == 1'b0) ? Read_data[15:0] :
				Read_data[31:16];

	assign load_data = (funct3 == 3'b000) ? {{24{loaded_byte[7]}}, loaded_byte} :    // LB: 有符号字节加载
			(funct3 == 3'b001) ? {{16{loaded_halfword[15]}}, loaded_halfword} :   // LH: 有符号半字加载
			(funct3 == 3'b010) ? Read_data :                                // LW: 字加载
			(funct3 == 3'b100) ? {24'b0, loaded_byte} :                  // LBU: 无符号字节加载
			(funct3 == 3'b101) ? {16'b0, loaded_halfword} :                 // LHU: 无符号半字加载
			32'b0;

	// 寄存器写数据选择
	assign RF_wdata = (jal || jalr) ? pc_plus_4 :       // jal/jalr: 返回地址
	                 (lui) ? imm_u :                    // lui: 立即数
	                 (auipc) ? (pc_reg + imm_u) :       // auipc: PC + 立即数
	                 (mem_to_reg) ? load_data :         // 加载指令: 内存数据
	                 (use_shift) ? shift_result :       // 移位指令: 移位器结果
	                 alu_result;                        // 其他: ALU结果

	// 寄存器写使能
	assign RF_wen = reg_write && (rd != 5'b0);  // x0寄存器不能写

	// ALU输入选择
	wire [31:0] alu_src_a = rs1_data;

	wire [31:0] selected_imm;
	assign selected_imm = (opcode == 7'b0100011) ? imm_s :  // 存储指令用imm_s
                     		(opcode == 7'b1100011) ? imm_b :  // 分支指令用imm_b  
                     		(opcode == 7'b1101111) ? imm_j :  // JAL指令用imm_j
                     		(opcode == 7'b1100111) ? imm_i :  // JALR指令用imm_i
                     		(opcode == 7'b0010111) ? imm_u :  // AUIPC指令用imm_u
                     		(opcode == 7'b0110111) ? imm_u :  // LUI指令用imm_u
                     		imm_i;                            // 默认用imm_i

	wire [31:0] alu_src_b = (alu_src) ? selected_imm : rs2_data;

	// 移位器输入
	assign shift_op = (funct3 == 3'b001) ? 2'b00 :                    // SLLI, SLL
	                 (funct3 == 3'b101 && funct7 == 7'b0000000) ? 2'b10 : // SRLI, SRL
	                 (funct3 == 3'b101 && funct7 == 7'b0100000) ? 2'b11 : // SRAI, SRA
	                 2'b00;
	
	// 分支条件判断
	wire branch_taken = branch && (
		(funct3 == 3'b000 && alu_zero) ||        // BEQ: 相等
		(funct3 == 3'b001 && !alu_zero) ||       // BNE: 不相等
		(funct3 == 3'b100 && alu_result[0]) ||   // BLT: 有符号小于
		(funct3 == 3'b101 && !alu_result[0]) ||  // BGE: 有符号大于等于
		(funct3 == 3'b110 && alu_result[0]) ||   // BLTU: 无符号小于
		(funct3 == 3'b111 && !alu_result[0])     // BGEU: 无符号大于等于
	);

	// 下一条PC选择
	assign next_pc = (jalr) ? (rs1_data + imm_i) & ~32'b1 :  // JALR
	                (jal) ? pc_reg + imm_j :                 // JAL
	                (branch_taken) ? pc_reg + imm_b :        // 分支
	                pc_plus_4;                              // 默认

	// 存储器接口
	wire [1:0] mem_addr_low = execute_result[1:0];

	// Write_strb的组合逻辑生成
	assign Write_strb = MemWrite ? (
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
	
	assign Write_data = (funct3 == 3'b000) ? {4{rs2_data[7:0]}} :  // SB
	                   (funct3 == 3'b001) ? {2{rs2_data[15:0]}} : // SH
	                   rs2_data;                                  // SW
	
	assign Address = execute_result;

	// 实例化模块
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
		.CarryOut(alu_carryout),
		.Zero(alu_zero),
		.Result(alu_result)
	);
	
	shifter shift_unit(
		.A(rs1_data),
		.B((opcode == 7'b0010011) ? shamt : rs2_data[4:0]), // 立即数移位用shamt，寄存器移位用rs2[4:0]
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
		.mem_read(MemRead),
		.mem_write(MemWrite),
		.branch(branch),
		.jump(jump),
		.jal(jal),
		.jalr(jalr),
		.lui(lui),
		.auipc(auipc),
		.use_shift(use_shift),
		.alu_op(alu_op)
	);

	// PC寄存器
	always @(posedge clk or posedge rst) begin
		if (rst) pc_reg <= 32'h00000000;
		else pc_reg <= next_pc;
	end
	
	assign PC = pc_reg;

endmodule

// 控制单元
module control_unit(
	input [6:0] opcode,      // 7位opcode
	input [2:0] funct3,      // funct3
	input [6:0] funct7,      // funct7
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
		alu_op = 3'b010;   // 默认使用ADD操作	
		case (opcode)
			// LUI指令
			7'b0110111: begin
				lui = 1'b1;
				reg_write = 1'b1;
			end
			
			// AUIPC指令
			7'b0010111: begin
				auipc = 1'b1;
				reg_write = 1'b1;
				alu_op = 3'b010;  // ADD
			end
			
			// JAL指令
			7'b1101111: begin
				jal = 1'b1;
				jump = 1'b1;
				reg_write = 1'b1;
				alu_op = 3'b010;  // ADD
			end
			
			// JALR指令
			7'b1100111: begin
				jalr = 1'b1;
				jump = 1'b1;
				reg_write = 1'b1;
				alu_src = 1'b1;
				alu_op = 3'b010;  // ADD
			end
			
			// 分支指令 (6条)
    			7'b1100011: begin
        		branch = 1;
        		case (funct3)
            			3'b000, 3'b001: alu_op = 3'b110; // BEQ, BNE: 减法
            			3'b100, 3'b101: alu_op = 3'b111; // BLT, BGE: 有符号比较
            			3'b110, 3'b111: alu_op = 3'b011; // BLTU, BGEU: 无符号比较
        		endcase
    			end
			
			// 加载指令 (5条)
			7'b0000011: begin
				alu_src = 1'b1;
				mem_to_reg = 1'b1;
				reg_write = 1'b1;
				mem_read = 1'b1;
				alu_op = 3'b010;  // ADD
			end
			
			// 存储指令 (3条)
			7'b0100011: begin
				alu_src = 1'b1;
				mem_write = 1'b1;
				alu_op = 3'b010;  // ADD
			end
			
			// 立即数运算指令 (12条)
			7'b0010011: begin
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
			
			// 寄存器运算指令 (11条)
			7'b0110011: begin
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
				// 所有信号保持默认值，确保安全
			end
		endcase
	end
endmodule
