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

/* The following signal is leveraged for behavioral simulation, 
* which is delivered to testbench.
*
* STUDENTS MUST CONTROL LOGICAL BEHAVIORS of THIS SIGNAL.
*
* inst_retired (70-bit): detailed information of the retired instruction,
* mainly including (in order) 
* { 
*   reg_file write-back enable  (69:69,  1-bit),
*   reg_file write-back address (68:64,  5-bit), 
*   reg_file write-back data    (63:32, 32-bit),  
*   retired PC                  (31: 0, 32-bit)
* }
*
*/

// TODO: Please add your custom CPU code here

// 状态定义
	parameter S_RESET     = 4'd0;
	parameter S_FETCH     = 4'd1;
	parameter S_DECODE    = 4'd2;
	parameter S_EXECUTE   = 4'd3;
	parameter S_MEM_ADDR  = 4'd4;
	parameter S_MEM_READ  = 4'd5;
	parameter S_MEM_WRITE = 4'd6;
	parameter S_WB        = 4'd7;
	parameter S_BRANCH    = 4'd8;
	parameter S_JALR      = 4'd9;
	parameter S_JAL       = 4'd10;
	
	reg [3:0] current_state, next_state;

// PC和流水线寄存器
	reg [31:0] pc_reg;
	reg [31:0] if_id_pc;
	reg [31:0] if_id_instruction;
	reg [31:0] id_ex_pc;
	reg [31:0] id_ex_imm;
	reg [31:0] id_ex_rs1_data;
	reg [31:0] id_ex_rs2_data;
	reg [4:0]  id_ex_rd;
	reg [2:0]  id_ex_funct3;
	reg [6:0]  id_ex_opcode;
	reg [6:0]  id_ex_funct7;
	reg [4:0]  id_ex_shamt;
	reg [69:0] inst_retire_reg;
	
	// 控制信号
	reg alu_src;
	reg mem_to_reg;
	reg reg_write;
	reg branch;
	reg jump;
	reg jal;
	reg jalr;
	reg lui;
	reg auipc;
	reg mem_read;
	reg mem_write;
	reg [2:0] alu_op;
	reg [1:0] shift_op;
	reg use_shift;
	
	// 握手信号
	reg inst_req_valid_reg;
	reg inst_ready_reg;
	reg read_data_ready_reg;
	
	// 内部连线（wire类型）
	wire [6:0] opcode;
	wire [4:0] rd;
	wire [2:0] funct3;
	wire [4:0] rs1;
	wire [4:0] rs2;
	wire [6:0] funct7;
	
	// 立即数
	wire [31:0] imm_i;
	wire [31:0] imm_s;
	wire [31:0] imm_b;
	wire [31:0] imm_u;
	wire [31:0] imm_j;
	wire [4:0]  shamt;
	
	// 寄存器文件信号
	wire [31:0] rs1_data;
	wire [31:0] rs2_data;
	wire RF_wen;     
	wire [4:0] RF_waddr; 
	wire [31:0] RF_wdata;
	
	// ALU信号
	wire [31:0] alu_result;
	wire alu_zero;
	wire alu_overflow;
	wire alu_carry;
	
	// 移位器信号
	wire [31:0] shift_result;
	
	// PC计算信号
	wire [31:0] pc_plus_4;
	wire [31:0] branch_target;
	wire [31:0] jump_target;
	wire [31:0] jalr_target;
	reg [31:0] next_pc; 
	
	// 立即数选择
	wire [31:0] selected_imm;
	
	// 执行结果
	wire [31:0] execute_result;
	
	// 加载数据
	wire [31:0] load_data;
	wire [7:0]  loaded_byte;
	wire [15:0] loaded_halfword;
	
	// 分支判断
	wire branch_taken;
	
	// 存储器接口
	wire [1:0] mem_addr_low;
	
	// 写回数据（改为wire，用assign赋值）
	wire [31:0] wb_data;

// 连接输出
	assign Inst_Req_Valid = inst_req_valid_reg;
	assign Inst_Ready = inst_ready_reg;
	assign Read_data_Ready = read_data_ready_reg;
	assign PC = pc_reg;
	assign inst_retire = inst_retire_reg;

// 提取指令字段
	assign opcode = if_id_instruction[6:0];
	assign rd = if_id_instruction[11:7];
	assign funct3 = if_id_instruction[14:12];
	assign rs1 = if_id_instruction[19:15];
	assign rs2 = if_id_instruction[24:20];
	assign funct7 = if_id_instruction[31:25];

// 立即数生成
	assign imm_i = {{21{if_id_instruction[31]}}, if_id_instruction[30:20]};
	assign imm_s = {{21{if_id_instruction[31]}}, if_id_instruction[30:25], if_id_instruction[11:7]};
	assign imm_b = {{20{if_id_instruction[31]}}, if_id_instruction[7], if_id_instruction[30:25], if_id_instruction[11:8], 1'b0};
	assign imm_u = {if_id_instruction[31:12], 12'b0};
	assign imm_j = {{12{if_id_instruction[31]}}, if_id_instruction[19:12], if_id_instruction[20], if_id_instruction[30:21], 1'b0};
	assign shamt = if_id_instruction[24:20];

// 计算地址
	assign pc_plus_4 = pc_reg + 4;
	assign branch_target = id_ex_pc + imm_b;
	assign jump_target = id_ex_pc + imm_j;
	assign jalr_target = id_ex_rs1_data + id_ex_imm;

// ALU输入选择
	assign alu_src_a = id_ex_rs1_data;
	assign alu_src_b = alu_src ? id_ex_imm : id_ex_rs2_data;

// 执行结果选择
	assign execute_result = use_shift ? shift_result : alu_result;
	
// 分支条件判断
	assign branch_taken = branch && (
		(id_ex_funct3 == 3'b000 && alu_zero) ||        // BEQ
		(id_ex_funct3 == 3'b001 && !alu_zero) ||       // BNE
		(id_ex_funct3 == 3'b100 && alu_result[0]) ||   // BLT
		(id_ex_funct3 == 3'b101 && !alu_result[0]) ||  // BGE
		(id_ex_funct3 == 3'b110 && alu_result[0]) ||   // BLTU
		(id_ex_funct3 == 3'b111 && !alu_result[0])     // BGEU
	);

// 加载数据处理
	assign loaded_byte = (execute_result[1:0] == 2'b00) ? Read_data[7:0] :
						(execute_result[1:0] == 2'b01) ? Read_data[15:8] :
						(execute_result[1:0] == 2'b10) ? Read_data[23:16] :
						Read_data[31:24];
	
	assign loaded_halfword = (execute_result[1] == 1'b0) ? Read_data[15:0] :
							Read_data[31:16];
	
	assign load_data = (id_ex_funct3 == 3'b000) ? {{24{loaded_byte[7]}}, loaded_byte} :    // LB
					  (id_ex_funct3 == 3'b001) ? {{16{loaded_halfword[15]}}, loaded_halfword} : // LH
					  (id_ex_funct3 == 3'b010) ? Read_data :                                // LW
					  (id_ex_funct3 == 3'b100) ? {24'b0, loaded_byte} :                     // LBU
					  (id_ex_funct3 == 3'b101) ? {16'b0, loaded_halfword} :                  // LHU
					  32'b0;
	
// 写回数据选择
	assign wb_data = (jal || jalr) ? id_ex_pc + 4 :       // JAL/JALR
					(lui) ? id_ex_imm :                   // LUI
					(auipc) ? (id_ex_pc + id_ex_imm) :    // AUIPC
					(mem_to_reg) ? load_data :           // Load指令
					execute_result;

// 寄存器写使能和地址
	assign RF_wen = reg_write && (id_ex_rd != 5'b0);
	assign RF_waddr = id_ex_rd;
	assign RF_wdata = wb_data;
	
// 存储器接口
	assign mem_addr_low = execute_result[1:0];

// Write_strb生成
	assign Write_strb = mem_write ? (
		(id_ex_funct3 == 3'b010) ? 4'b1111 : // SW
		(id_ex_funct3 == 3'b001) ? (        // SH
			(mem_addr_low[1] == 1'b0) ? 4'b0011 : 4'b1100
		) :
		(id_ex_funct3 == 3'b000) ? (        // SB
			(mem_addr_low == 2'b00) ? 4'b0001 :
			(mem_addr_low == 2'b01) ? 4'b0010 :
			(mem_addr_low == 2'b10) ? 4'b0100 :
			4'b1000
		) :
		4'b1111
	) : 4'b0000;
	
	assign Write_data = (id_ex_funct3 == 3'b000) ? {4{id_ex_rs2_data[7:0]}} :  // SB
					   (id_ex_funct3 == 3'b001) ? {2{id_ex_rs2_data[15:0]}} : // SH
					   id_ex_rs2_data;                                        // SW
	
	assign Address = execute_result;

// 握手信号
	assign Inst_Req_Valid = inst_req_valid_reg;
	assign Inst_Ready = inst_ready_reg;
	assign Read_data_Ready = read_data_ready_reg;
	
// 输出PC
	assign PC = pc_reg;
	
// inst_retire输出
	assign inst_retire = inst_retire_reg;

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
		.CarryOut(alu_carry),
		.Zero(alu_zero),
		.Result(alu_result)
	);
	
	shifter shift_unit(
		.A(id_ex_rs1_data),
		.B((id_ex_opcode == 7'b0010011) ? id_ex_shamt : id_ex_rs2_data[4:0]),
		.Shiftop(shift_op),
		.Result(shift_result)
	);

// 状态转移逻辑
	always @(posedge clk or posedge rst) begin
		if (rst) begin
			current_state <= S_RESET;
			pc_reg <= 32'h00000000;
			if_id_pc <= 32'h0;
			if_id_instruction <= 32'h0;
			id_ex_pc <= 32'h0;
			id_ex_imm <= 32'h0;
			id_ex_rs1_data <= 32'h0;
			id_ex_rs2_data <= 32'h0;
			id_ex_rd <= 5'h0;
			id_ex_funct3 <= 3'h0;
			id_ex_opcode <= 7'h0;
			id_ex_funct7 <= 7'h0;
			id_ex_shamt <= 5'h0;
			inst_retire_reg <= 70'h0;
			inst_req_valid_reg <= 1'b0;
			inst_ready_reg <= 1'b0;
			read_data_ready_reg <= 1'b0;
		end else begin
			current_state <= next_state;
			
			// 流水线寄存器更新
			case (current_state)
				S_FETCH: begin
					if (Inst_Req_Ready && Inst_Req_Valid) begin
						// 更新PC
						pc_reg <= next_pc;
					end
					
					if (Inst_Valid && Inst_Ready) begin
						if_id_pc <= pc_reg;
						if_id_instruction <= Instruction;
					end
				end
				
				S_DECODE: begin
					// 解码阶段寄存器更新
					id_ex_pc <= if_id_pc;
					id_ex_imm <= selected_imm;
					id_ex_rs1_data <= rs1_data;
					id_ex_rs2_data <= rs2_data;
					id_ex_rd <= rd;
					id_ex_funct3 <= funct3;
					id_ex_opcode <= opcode;
					id_ex_funct7 <= funct7;
					id_ex_shamt <= shamt;
				end
				
				S_WB: begin
					// 更新inst_retire
					inst_retire_reg <= {RF_wen, RF_waddr, RF_wdata, id_ex_pc};
				end
				
				S_BRANCH, S_JAL, S_JALR: begin
					// 跳转时清空流水线
					if_id_instruction <= 32'h0;
					id_ex_pc <= 32'h0;
					id_ex_imm <= 32'h0;
					id_ex_rs1_data <= 32'h0;
					id_ex_rs2_data <= 32'h0;
					id_ex_rd <= 5'h0;
					id_ex_funct3 <= 3'h0;
					id_ex_opcode <= 7'h0;
					id_ex_funct7 <= 7'h0;
					id_ex_shamt <= 5'h0;
				end
			endcase
		end
	end
	
// 下一个状态逻辑
	always @(*) begin
		case (current_state)
			S_RESET: begin
				next_state = S_FETCH;
				inst_req_valid_reg = 1'b1;
				inst_ready_reg = 1'b1;
				read_data_ready_reg = 1'b0;
			end
			
			S_FETCH: begin
				if (Inst_Req_Ready && Inst_Req_Valid && Inst_Valid && Inst_Ready) begin
					next_state = S_DECODE;
				end else begin
					next_state = S_FETCH;
				end
			end
			
			S_DECODE: begin
				// 根据指令类型确定下一个状态
				case (opcode)
					7'b1100011: next_state = S_BRANCH;  // 分支指令
					7'b1101111: next_state = S_JAL;     // JAL
					7'b1100111: next_state = S_JALR;    // JALR
					7'b0000011: next_state = S_MEM_ADDR; // 加载指令
					7'b0100011: next_state = S_MEM_ADDR; // 存储指令
					default: next_state = S_EXECUTE;    // 其他指令
				endcase
			end
			
			S_EXECUTE: begin
				next_state = S_WB;
			end
			
			S_MEM_ADDR: begin
				case (opcode)
					7'b0000011: next_state = S_MEM_READ;  // 加载
					7'b0100011: next_state = S_MEM_WRITE; // 存储
					default: next_state = S_EXECUTE;
				endcase
			end
			
			S_MEM_READ: begin
				if (Read_data_Valid && Read_data_Ready) begin
					next_state = S_WB;
				end else begin
					next_state = S_MEM_READ;
				end
			end
			
			S_MEM_WRITE: begin
				if (Mem_Req_Ready) begin
					next_state = S_WB;
				end else begin
					next_state = S_MEM_WRITE;
				end
			end
			
			S_WB: begin
				next_state = S_FETCH;
			end
			
			S_BRANCH, S_JAL, S_JALR: begin
				next_state = S_FETCH;
			end
			
			default: next_state = S_RESET;
		endcase
	end

// 立即数选择
	assign selected_imm = (opcode == 7'b0100011) ? imm_s :  // 存储指令
			(opcode == 7'b1100011) ? imm_b :  // 分支指令
			(opcode == 7'b1101111) ? imm_j :  // JAL
			(opcode == 7'b1100111) ? imm_i :  // JALR
			(opcode == 7'b0010111) ? imm_u :  // AUIPC
			(opcode == 7'b0110111) ? imm_u :  // LUI
			imm_i;  // 默认

// 控制信号生成
	always @(*) begin
		// 默认值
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
		shift_op = 2'b00;
		
		case (current_state)
			S_DECODE: begin
				case (opcode)
					7'b0110111: begin  // LUI
						lui = 1'b1;
						reg_write = 1'b1;
					end
					
					7'b0010111: begin  // AUIPC
						auipc = 1'b1;
						reg_write = 1'b1;
						alu_op = 3'b010;
					end
					
					7'b1101111: begin  // JAL
						jal = 1'b1;
						jump = 1'b1;
						reg_write = 1'b1;
						alu_op = 3'b010;
					end
					
					7'b1100111: begin  // JALR
						jalr = 1'b1;
						jump = 1'b1;
						reg_write = 1'b1;
						alu_src = 1'b1;
						alu_op = 3'b010;
					end
					
					7'b1100011: begin  // 分支指令
						branch = 1'b1;
						case (funct3)
							3'b000, 3'b001: alu_op = 3'b110; // BEQ, BNE
							3'b100, 3'b101: alu_op = 3'b111; // BLT, BGE
							3'b110, 3'b111: alu_op = 3'b011; // BLTU, BGEU
						endcase
					end
					
					7'b0000011: begin  // 加载指令
						alu_src = 1'b1;
						mem_to_reg = 1'b1;
						reg_write = 1'b1;
						mem_read = 1'b1;
						alu_op = 3'b010;
					end
					
					7'b0100011: begin  // 存储指令
						alu_src = 1'b1;
						mem_write = 1'b1;
						alu_op = 3'b010;
					end
					
					7'b0010011: begin  // 立即数运算
						alu_src = 1'b1;
						reg_write = 1'b1;
						case (funct3)
							3'b000: alu_op = 3'b010; // ADDI
							3'b010: alu_op = 3'b111; // SLTI
							3'b011: alu_op = 3'b011; // SLTIU
							3'b100: alu_op = 3'b100; // XORI
							3'b110: alu_op = 3'b001; // ORI
							3'b111: alu_op = 3'b000; // ANDI
							3'b001: begin  // SLLI
								use_shift = 1'b1;
								alu_op = 3'b000;
								shift_op = 2'b00;
							end
							3'b101: begin  // SRLI/SRAI
								use_shift = 1'b1;
								alu_op = 3'b000;
								shift_op = (funct7 == 7'b0100000) ? 2'b11 : 2'b10;
							end
						endcase
					end
					
					7'b0110011: begin  // 寄存器运算
						reg_write = 1'b1;
						case (funct3)
							3'b000: begin  // ADD/SUB
								alu_op = (funct7 == 7'b0100000) ? 3'b110 : 3'b010;
							end
							3'b001: begin  // SLL
								use_shift = 1'b1;
								alu_op = 3'b000;
								shift_op = 2'b00;
							end
							3'b010: alu_op = 3'b111; // SLT
							3'b011: alu_op = 3'b011; // SLTU
							3'b100: alu_op = 3'b100; // XOR
							3'b101: begin  // SRL/SRA
								use_shift = 1'b1;
								alu_op = 3'b000;
								shift_op = (funct7 == 7'b0100000) ? 2'b11 : 2'b10;
							end
							3'b110: alu_op = 3'b001; // OR
							3'b111: alu_op = 3'b000; // AND
						endcase
					end
				endcase
			end
			
			S_EXECUTE, S_MEM_ADDR: begin
				// 保持控制信号
			end
			
			S_MEM_READ: begin
				read_data_ready_reg = 1'b1;
			end
			
			S_MEM_WRITE: begin
				// 等待存储器就绪
			end
		endcase
	end

// 下一条PC选择
	always @(*) begin
		case (current_state)
			S_BRANCH: begin
				next_pc = branch_taken ? branch_target : pc_plus_4;
			end
			
			S_JALR: begin
				next_pc = jalr_target & ~32'b1;
			end
			
			S_JAL: begin
				next_pc = jump_target;
			end
			
			default: begin
				next_pc = pc_plus_4;
			end
		endcase
	end
	
// 存储器控制信号
	assign MemRead = mem_read && (current_state == S_MEM_READ);
	assign MemWrite = mem_write && (current_state == S_MEM_WRITE);

endmodule
