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
  wire [69:0] inst_retire;

// TODO: Please add your custom CPU code here
/*
// ==================== 流水线寄存器定义 ====================
	
	// IF/ID流水线寄存器
	reg [31:0] if_id_pc;
	reg [31:0] if_id_instruction;
	reg        if_id_valid;
	
	// ID/EX流水线寄存器
	reg [31:0] id_ex_pc;
	reg [31:0] id_ex_imm;
	reg [31:0] id_ex_rs1_data;
	reg [31:0] id_ex_rs2_data;
	reg [4:0]  id_ex_rd;
	reg [4:0]  id_ex_rs1;
	reg [4:0]  id_ex_rs2;
	reg [2:0]  id_ex_funct3;
	reg [6:0]  id_ex_funct7;
	reg [6:0]  id_ex_opcode;
	// 控制信号
	reg        id_ex_alu_src;
	reg        id_ex_mem_to_reg;
	reg        id_ex_reg_write;
	reg        id_ex_mem_read;
	reg        id_ex_mem_write;
	reg        id_ex_branch;
	reg        id_ex_jump;
	reg        id_ex_jal;
	reg        id_ex_jalr;
	reg        id_ex_lui;
	reg        id_ex_auipc;
	reg        id_ex_use_shift;
	reg [2:0]  id_ex_alu_op;
	reg        id_ex_valid;
	
	// EX/MEM流水线寄存器
	reg [31:0] ex_mem_pc;
	reg [31:0] ex_mem_alu_result;
	reg [31:0] ex_mem_rs2_data;
	reg [4:0]  ex_mem_rd;
	reg [2:0]  ex_mem_funct3;
	reg        ex_mem_mem_to_reg;
	reg        ex_mem_reg_write;
	reg        ex_mem_mem_read;
	reg        ex_mem_mem_write;
	reg        ex_mem_jal;
	reg        ex_mem_jalr;
	reg        ex_mem_lui;
	reg        ex_mem_auipc;
	reg        ex_mem_valid;
	
	// MEM/WB流水线寄存器
	reg [31:0] mem_wb_pc;
	reg [31:0] mem_wb_alu_result;
	reg [31:0] mem_wb_read_data;
	reg [4:0]  mem_wb_rd;
	reg        mem_wb_mem_to_reg;
	reg        mem_wb_reg_write;
	reg        mem_wb_jal;
	reg        mem_wb_jalr;
	reg        mem_wb_lui;
	reg        mem_wb_auipc;
	reg        mem_wb_valid;

// ==================== 各阶段信号定义 ====================
	
	// IF阶段信号
	reg [31:0] pc_reg;
	wire [31:0] pc_plus_4 = pc_reg + 4;
	wire [31:0] next_pc;
	
	// AXI总线控制信号
	reg        if_busy;
	reg        mem_busy;
	wire       if_ready;
	wire       mem_ready;
	
	// IF阶段握手信号
	assign PC = pc_reg;
	assign Inst_Req_Valid = !if_busy && !stall_if;
	assign Inst_Ready = if_ready;
	
	// MEM阶段握手信号
	assign Address = ex_mem_alu_result;
	assign MemRead = ex_mem_mem_read && ex_mem_valid && !mem_busy;
	assign MemWrite = ex_mem_mem_write && ex_mem_valid && !mem_busy;
	assign Read_data_Ready = 1'b1;  // 总是准备好接收数据
	
	// ID阶段信号
	wire [31:0] id_instruction = if_id_instruction;
	wire [6:0]  id_opcode = id_instruction[6:0];
	wire [4:0]  id_rd = id_instruction[11:7];
	wire [2:0]  id_funct3 = id_instruction[14:12];
	wire [4:0]  id_rs1 = id_instruction[19:15];
	wire [4:0]  id_rs2 = id_instruction[24:20];
	wire [6:0]  id_funct7 = id_instruction[31:25];
	
	// 立即数生成
	wire [31:0] id_imm_i = {{21{id_instruction[31]}}, id_instruction[30:20]};
	wire [31:0] id_imm_s = {{21{id_instruction[31]}}, id_instruction[30:25], id_instruction[11:7]};
	wire [31:0] id_imm_b = {{20{id_instruction[31]}}, id_instruction[7], id_instruction[30:25], id_instruction[11:8], 1'b0};
	wire [31:0] id_imm_u = {id_instruction[31:12], 12'b0};
	wire [31:0] id_imm_j = {{12{id_instruction[31]}}, id_instruction[19:12], id_instruction[20], id_instruction[30:21], 1'b0};
	wire [4:0]  id_shamt = id_instruction[24:20];
	
	// 寄存器文件信号
	wire [31:0] id_rs1_data, id_rs2_data;
	wire        rf_wen;
	wire [4:0]  rf_waddr;
	wire [31:0] rf_wdata;
	
	assign RF_wen = rf_wen;
	assign RF_waddr = rf_waddr;
	assign RF_wdata = rf_wdata;
	
	// 控制信号
	wire        id_alu_src, id_mem_to_reg, id_reg_write;
	wire        id_mem_read, id_mem_write, id_branch, id_jump;
	wire        id_jal, id_jalr, id_lui, id_auipc, id_use_shift;
	wire [2:0]  id_alu_op;
	
	// 数据前递信号
	wire [1:0]  forward_a, forward_b;
	wire [31:0] ex_alu_src_a, ex_alu_src_b;
	wire [31:0] ex_rs1_data_fwd, ex_rs2_data_fwd;
	
	// 冒险检测信号
	wire        stall_if, stall_id, flush_if, flush_id;
	
	// EX阶段信号
	wire [31:0] ex_alu_result;
	wire        ex_alu_zero;
	wire [31:0] ex_shift_result;
	wire        ex_use_shift = id_ex_use_shift;
	wire [31:0] ex_execute_result = ex_use_shift ? ex_shift_result : ex_alu_result;
	
	// 分支判断
	wire        ex_branch_taken;
	wire [31:0] ex_branch_target = id_ex_pc + id_ex_imm;
	wire [31:0] ex_jump_target = id_ex_pc + id_ex_imm;
	wire [31:0] ex_jalr_target = ex_rs1_data_fwd + id_ex_imm;
	
	// MEM阶段信号
	wire [31:0] mem_load_data;
	wire [1:0]  mem_addr_low = ex_mem_alu_result[1:0];
	
	// WB阶段信号
	wire [31:0] wb_final_result;

// ==================== 模块实例化 ====================
	
	// 寄存器文件
	reg_file rf(
		.clk(clk),
		.waddr(rf_waddr),
		.raddr1(id_rs1),
		.raddr2(id_rs2),
		.wen(rf_wen),
		.wdata(rf_wdata),
		.rdata1(id_rs1_data),
		.rdata2(id_rs2_data)
	);
	
	// ALU
	alu alu_unit(
		.A(ex_alu_src_a),
		.B(ex_alu_src_b),
		.ALUop(id_ex_alu_op),
		.Overflow(),
		.CarryOut(),
		.Zero(ex_alu_zero),
		.Result(ex_alu_result)
	);
	
	// 移位器
	shifter shift_unit(
		.A(id_ex_rs1_data),
		.B((id_ex_opcode == 7'b0010011) ? id_shamt : id_ex_rs2_data[4:0]),
		.Shiftop((id_ex_funct3 == 3'b001) ? 2'b00 : 
		        (id_ex_funct3 == 3'b101 && id_ex_funct7 == 7'b0000000) ? 2'b10 : 
		        (id_ex_funct3 == 3'b101 && id_ex_funct7 == 7'b0100000) ? 2'b11 : 2'b00),
		.Result(ex_shift_result)
	);
	
	// 控制单元
	control_unit ctrl(
		.opcode(id_opcode),
		.funct3(id_funct3),
		.funct7(id_funct7),
		.alu_src(id_alu_src),
		.mem_to_reg(id_mem_to_reg),
		.reg_write(id_reg_write),
		.mem_read(id_mem_read),
		.mem_write(id_mem_write),
		.branch(id_branch),
		.jump(id_jump),
		.jal(id_jal),
		.jalr(id_jalr),
		.lui(id_lui),
		.auipc(id_auipc),
		.use_shift(id_use_shift),
		.alu_op(id_alu_op)
	);

// ==================== 冒险检测单元 ====================
	
	// 数据冒险检测
	wire data_hazard = (id_ex_reg_write && id_ex_rd != 0) && 
	                  ((id_ex_rd == id_rs1) || (id_ex_rd == id_rs2));
	
	// 控制冒险检测
	wire control_hazard = (id_ex_branch && ex_branch_taken) || id_ex_jal || id_ex_jalr;
	
	// 产生暂停和刷新信号
	assign stall_if = data_hazard || if_busy;
	assign stall_id = data_hazard;
	assign flush_if = control_hazard;
	assign flush_id = control_hazard;

// ==================== 前递单元 ====================
	
	assign forward_a = (ex_mem_reg_write && ex_mem_rd != 0 && ex_mem_rd == id_ex_rs1) ? 2'b01 :
	                  (mem_wb_reg_write && mem_wb_rd != 0 && mem_wb_rd == id_ex_rs1) ? 2'b10 :
	                  2'b00;
	
	assign forward_b = (ex_mem_reg_write && ex_mem_rd != 0 && ex_mem_rd == id_ex_rs2) ? 2'b01 :
	                  (mem_wb_reg_write && mem_wb_rd != 0 && mem_wb_rd == id_ex_rs2) ? 2'b10 :
	                  2'b00;
	
	assign ex_rs1_data_fwd = (forward_a == 2'b01) ? ex_mem_alu_result :
	                        (forward_a == 2'b10) ? wb_final_result :
	                        id_ex_rs1_data;
	
	assign ex_rs2_data_fwd = (forward_b == 2'b01) ? ex_mem_alu_result :
	                        (forward_b == 2'b10) ? wb_final_result :
	                        id_ex_rs2_data;
	
// ==================== 分支判断逻辑 ====================
	
	assign ex_branch_taken = id_ex_branch && (
		(id_ex_funct3 == 3'b000 && ex_alu_zero) ||
		(id_ex_funct3 == 3'b001 && !ex_alu_zero) ||
		(id_ex_funct3 == 3'b100 && ex_alu_result[31]) ||
		(id_ex_funct3 == 3'b101 && !ex_alu_result[31]) ||
		(id_ex_funct3 == 3'b110 && ex_alu_result[31]) ||
		(id_ex_funct3 == 3'b111 && !ex_alu_result[31])
	);
	
// ==================== 下一条PC计算 ====================
	
	assign next_pc = (id_ex_jalr) ? ex_jalr_target & ~32'b1 :
	                (id_ex_jal) ? ex_jump_target :
	                (ex_branch_taken) ? ex_branch_target :
	                pc_plus_4;

// ==================== AXI总线接口处理 ====================
	
	// IF阶段握手处理
	assign if_ready = Inst_Valid && !stall_if;
	
	always @(posedge clk or posedge rst) begin
		if (rst) begin
			if_busy <= 1'b0;
		end else begin
			if (Inst_Req_Valid && Inst_Req_Ready) begin
				if_busy <= 1'b1;
			end else if (Inst_Valid && Inst_Ready) begin
				if_busy <= 1'b0;
			end
		end
	end
	
	// MEM阶段握手处理
	assign mem_ready = Mem_Req_Ready;
	
	always @(posedge clk or posedge rst) begin
		if (rst) begin
			mem_busy <= 1'b0;
		end else begin
			if ((MemRead || MemWrite) && Mem_Req_Ready) begin
				mem_busy <= 1'b1;
			end else if (Read_data_Valid && Read_data_Ready) begin
				mem_busy <= 1'b0;
			end
		end
	end
	
	// 存储数据准备
	assign Write_strb = ex_mem_mem_write ? (
		(ex_mem_funct3 == 3'b010) ? 4'b1111 : // SW
		(ex_mem_funct3 == 3'b001) ? (
			(mem_addr_low[1] == 1'b0) ? 4'b0011 : 4'b1100
		) : // SH
		(ex_mem_funct3 == 3'b000) ? (
			(mem_addr_low == 2'b00) ? 4'b0001 :
			(mem_addr_low == 2'b01) ? 4'b0010 :
			(mem_addr_low == 2'b10) ? 4'b0100 :
			4'b1000
		) : // SB
		4'b0000
	) : 4'b0000;
	
	assign Write_data = (ex_mem_funct3 == 3'b000) ? {4{ex_mem_rs2_data[7:0]}} :
	                   (ex_mem_funct3 == 3'b001) ? {2{ex_mem_rs2_data[15:0]}} :
	                   ex_mem_rs2_data;
	
	// 加载数据处理
	wire [7:0]  loaded_byte;
	wire [15:0] loaded_halfword;
	
	assign loaded_byte = (mem_addr_low == 2'b00) ? Read_data[7:0] :
	                    (mem_addr_low == 2'b01) ? Read_data[15:8] :
	                    (mem_addr_low == 2'b10) ? Read_data[23:16] :
	                    Read_data[31:24];
	
	assign loaded_halfword = (mem_addr_low[1] == 1'b0) ? Read_data[15:0] :
	                        Read_data[31:16];
	
	assign mem_load_data = (ex_mem_funct3 == 3'b000) ? {{24{loaded_byte[7]}}, loaded_byte} :    // LB
	                      (ex_mem_funct3 == 3'b001) ? {{16{loaded_halfword[15]}}, loaded_halfword} : // LH
	                      (ex_mem_funct3 == 3'b010) ? Read_data :                                // LW
	                      (ex_mem_funct3 == 3'b100) ? {24'b0, loaded_byte} :                     // LBU
	                      (ex_mem_funct3 == 3'b101) ? {16'b0, loaded_halfword} :                 // LHU
	                      32'b0;

// ==================== 写回数据计算 ====================
	
	assign wb_final_result = (mem_wb_jal || mem_wb_jalr) ? mem_wb_pc + 4 :
	                        (mem_wb_lui) ? mem_wb_alu_result :
	                        (mem_wb_auipc) ? mem_wb_alu_result :
	                        (mem_wb_mem_to_reg) ? mem_wb_read_data :
	                        mem_wb_alu_result;
	
	assign rf_wen = mem_wb_reg_write && mem_wb_valid;
	assign rf_waddr = mem_wb_rd;
	assign rf_wdata = wb_final_result;

// ==================== ALU输入选择 ====================
	
	wire [31:0] selected_imm = (id_ex_opcode == 7'b0100011) ? id_ex_imm :  // S-type
	                          (id_ex_opcode == 7'b1100011) ? id_ex_imm :  // B-type
	                          (id_ex_opcode == 7'b1101111) ? id_ex_imm :  // J-type
	                          id_ex_imm;                                 // I-type
	
	assign ex_alu_src_a = ex_rs1_data_fwd;
	assign ex_alu_src_b = id_ex_alu_src ? selected_imm : ex_rs2_data_fwd;

// ==================== 流水线寄存器更新 ====================
	
	// PC寄存器更新
	always @(posedge clk or posedge rst) begin
		if (rst) begin
			pc_reg <= 32'h00000000;
		end else if (!stall_if) begin
			pc_reg <= next_pc;
		end
	end
	
	// IF/ID流水线寄存器
	always @(posedge clk or posedge rst) begin
		if (rst) begin
			if_id_pc <= 32'b0;
			if_id_instruction <= 32'b0;
			if_id_valid <= 1'b0;
		end else if (flush_if) begin
			if_id_pc <= 32'b0;
			if_id_instruction <= 32'b0;
			if_id_valid <= 1'b0;
		end else if (!stall_id && if_ready) begin
			if_id_pc <= pc_reg;
			if_id_instruction <= Instruction;
			if_id_valid <= 1'b1;
		end
	end
	
	// ID/EX流水线寄存器
	always @(posedge clk or posedge rst) begin
		if (rst) begin
			id_ex_pc <= 32'b0;
			id_ex_imm <= 32'b0;
			id_ex_rs1_data <= 32'b0;
			id_ex_rs2_data <= 32'b0;
			id_ex_rd <= 5'b0;
			id_ex_rs1 <= 5'b0;
			id_ex_rs2 <= 5'b0;
			id_ex_funct3 <= 3'b0;
			id_ex_funct7 <= 7'b0;
			id_ex_opcode <= 7'b0;
			id_ex_alu_src <= 1'b0;
			id_ex_mem_to_reg <= 1'b0;
			id_ex_reg_write <= 1'b0;
			id_ex_mem_read <= 1'b0;
			id_ex_mem_write <= 1'b0;
			id_ex_branch <= 1'b0;
			id_ex_jump <= 1'b0;
			id_ex_jal <= 1'b0;
			id_ex_jalr <= 1'b0;
			id_ex_lui <= 1'b0;
			id_ex_auipc <= 1'b0;
			id_ex_use_shift <= 1'b0;
			id_ex_alu_op <= 3'b0;
			id_ex_valid <= 1'b0;
		end else if (flush_id) begin
			id_ex_pc <= 32'b0;
			id_ex_imm <= 32'b0;
			id_ex_rs1_data <= 32'b0;
			id_ex_rs2_data <= 32'b0;
			id_ex_rd <= 5'b0;
			id_ex_rs1 <= 5'b0;
			id_ex_rs2 <= 5'b0;
			id_ex_funct3 <= 3'b0;
			id_ex_funct7 <= 7'b0;
			id_ex_opcode <= 7'b0;
			id_ex_alu_src <= 1'b0;
			id_ex_mem_to_reg <= 1'b0;
			id_ex_reg_write <= 1'b0;
			id_ex_mem_read <= 1'b0;
			id_ex_mem_write <= 1'b0;
			id_ex_branch <= 1'b0;
			id_ex_jump <= 1'b0;
			id_ex_jal <= 1'b0;
			id_ex_jalr <= 1'b0;
			id_ex_lui <= 1'b0;
			id_ex_auipc <= 1'b0;
			id_ex_use_shift <= 1'b0;
			id_ex_alu_op <= 3'b0;
			id_ex_valid <= 1'b0;
		end else begin
			id_ex_pc <= if_id_pc;
			// 选择正确的立即数
			id_ex_imm <= (id_opcode == 7'b0100011) ? id_imm_s :  // S-type
			            (id_opcode == 7'b1100011) ? id_imm_b :  // B-type
			            (id_opcode == 7'b1101111) ? id_imm_j :  // J-type
			            (id_opcode == 7'b0010111 || id_opcode == 7'b0110111) ? id_imm_u :  // U-type
			            id_imm_i;  // I-type
			id_ex_rs1_data <= id_rs1_data;
			id_ex_rs2_data <= id_rs2_data;
			id_ex_rd <= id_rd;
			id_ex_rs1 <= id_rs1;
			id_ex_rs2 <= id_rs2;
			id_ex_funct3 <= id_funct3;
			id_ex_funct7 <= id_funct7;
			id_ex_opcode <= id_opcode;
			id_ex_alu_src <= id_alu_src;
			id_ex_mem_to_reg <= id_mem_to_reg;
			id_ex_reg_write <= id_reg_write;
			id_ex_mem_read <= id_mem_read;
			id_ex_mem_write <= id_mem_write;
			id_ex_branch <= id_branch;
			id_ex_jump <= id_jump;
			id_ex_jal <= id_jal;
			id_ex_jalr <= id_jalr;
			id_ex_lui <= id_lui;
			id_ex_auipc <= id_auipc;
			id_ex_use_shift <= id_use_shift;
			id_ex_alu_op <= id_alu_op;
			id_ex_valid <= if_id_valid;
		end
	end
	
	// EX/MEM流水线寄存器
	always @(posedge clk or posedge rst) begin
		if (rst) begin
			ex_mem_pc <= 32'b0;
			ex_mem_alu_result <= 32'b0;
			ex_mem_rs2_data <= 32'b0;
			ex_mem_rd <= 5'b0;
			ex_mem_funct3 <= 3'b0;
			ex_mem_mem_to_reg <= 1'b0;
			ex_mem_reg_write <= 1'b0;
			ex_mem_mem_read <= 1'b0;
			ex_mem_mem_write <= 1'b0;
			ex_mem_jal <= 1'b0;
			ex_mem_jalr <= 1'b0;
			ex_mem_lui <= 1'b0;
			ex_mem_auipc <= 1'b0;
			ex_mem_valid <= 1'b0;
		end else begin
			ex_mem_pc <= id_ex_pc;
			ex_mem_alu_result <= ex_execute_result;
			ex_mem_rs2_data <= ex_rs2_data_fwd;
			ex_mem_rd <= id_ex_rd;
			ex_mem_funct3 <= id_ex_funct3;
			ex_mem_mem_to_reg <= id_ex_mem_to_reg;
			ex_mem_reg_write <= id_ex_reg_write;
			ex_mem_mem_read <= id_ex_mem_read;
			ex_mem_mem_write <= id_ex_mem_write;
			ex_mem_jal <= id_ex_jal;
			ex_mem_jalr <= id_ex_jalr;
			ex_mem_lui <= id_ex_lui;
			ex_mem_auipc <= id_ex_auipc;
			ex_mem_valid <= id_ex_valid;
		end
	end
	
	// MEM/WB流水线寄存器
	always @(posedge clk or posedge rst) begin
		if (rst) begin
			mem_wb_pc <= 32'b0;
			mem_wb_alu_result <= 32'b0;
			mem_wb_read_data <= 32'b0;
			mem_wb_rd <= 5'b0;
			mem_wb_mem_to_reg <= 1'b0;
			mem_wb_reg_write <= 1'b0;
			mem_wb_jal <= 1'b0;
			mem_wb_jalr <= 1'b0;
			mem_wb_lui <= 1'b0;
			mem_wb_auipc <= 1'b0;
			mem_wb_valid <= 1'b0;
		end else begin
			mem_wb_pc <= ex_mem_pc;
			mem_wb_alu_result <= ex_mem_alu_result;
			mem_wb_read_data <= Read_data_Valid ? mem_load_data : 32'b0;
			mem_wb_rd <= ex_mem_rd;
			mem_wb_mem_to_reg <= ex_mem_mem_to_reg;
			mem_wb_reg_write <= ex_mem_reg_write;
			mem_wb_jal <= ex_mem_jal;
			mem_wb_jalr <= ex_mem_jalr;
			mem_wb_lui <= ex_mem_lui;
			mem_wb_auipc <= ex_mem_auipc;
			mem_wb_valid <= ex_mem_valid;
		end
	end

// ==================== 指令退休信息 ====================
	
	assign inst_retire = {rf_wen, rf_waddr, rf_wdata, mem_wb_pc};
	*/
endmodule
/*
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
*/