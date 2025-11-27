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
	wire [5:0] opcode = Instruction[31:26];
	wire [5:0] funct = Instruction[5:0];
	wire [4:0] rs = Instruction[25:21];
	wire [4:0] rt = Instruction[20:16];
	wire [4:0] rd = Instruction[15:11];
	wire [4:0] shamt = Instruction[10:6];
	wire [15:0] immediate = Instruction[15:0];
	wire [25:0] target = Instruction[25:0];

	// 符号扩展和零扩展
	wire [31:0] sign_ext_imm = {{16{immediate[15]}}, immediate};
	wire [31:0] zero_ext_imm = {16'b0, immediate};

	// 寄存器文件信号
	wire [31:0] rs_data, rt_data;

	// ALU信号
	wire [31:0] alu_result;
	wire alu_zero, alu_overflow, alu_carry;
	wire [2:0] alu_op;

	// 移位器信号
	wire [31:0] shift_result;
	wire [1:0] shift_op;
	wire use_shift;

	// 控制信号
	wire reg_dst, alu_src, mem_to_reg, reg_write;
	wire branch, jump, jal, jr, jalr, lui;
	wire mem_read, mem_write;

	// PC相关信号
	reg [31:0] pc_reg;
	wire [31:0] pc_plus_4 = pc_reg + 4;
	wire [31:0] branch_target = pc_plus_4 + (sign_ext_imm << 2);
	wire [31:0] jump_target = {pc_plus_4[31:28], target, 2'b00};
	wire [31:0] next_pc;

	// movn/movz条件
	wire movz_cond = (opcode == 6'b000000 && funct == 6'b001011); // movn
	wire movn_cond = (opcode == 6'b000000 && funct == 6'b001010); // movz

	// 寄存器写地址选择
	assign RF_waddr = (jal) ? 5'd31 :                    // jal: $ra
	                 (jalr) ? 5'd31 :                   // jalr: $ra  
	                 (reg_dst) ? rd : rt;               // R-type: rd, I-type: rt

	// 最终结果选择：ALU结果或移位器结果
	wire [31:0] execute_result = use_shift ? shift_result : alu_result;

	// 寄存器写数据选择
	assign RF_wdata = (jal || jalr) ? pc_plus_4 :       // jal/jalr: 返回地址
	                 (lui) ? {immediate, 16'b0} :       // lui: 立即数放到高16位
	                 (mem_to_reg) ? Read_data :     // 加载指令: 内存数据
	                 alu_result;                        // 其他: ALU结果

	// 寄存器写使能 (movn/movz有特殊条件)
	assign RF_wen = reg_write && 
	               ((~movz_cond && ~movn_cond) ||       // 普通指令
	                (movz_cond && (rt_data == 0)) ||    // movz: rt=0时写
	                (movn_cond && (rt_data != 0)));     // movn: rt≠0时写

	// ALU输入选择
	wire [31:0] alu_src_a = rs_data;
	wire [31:0] alu_src_b = alu_src ? 
	                       ((opcode == 6'b001100 || opcode == 6'b001101 || opcode == 6'b001110) ? 
	                        zero_ext_imm : sign_ext_imm) : rt_data;

	// 移位器输入
	wire [31:0] shift_A;
	wire [4:0] shift_B;
	
	// 移位器输入选择
	assign shift_A = (opcode == 6'b000000 && 
	                 (funct == 6'b000000 || funct == 6'b000011 || funct == 6'b000010)) ? 
	                 rt_data :  // sll/sra/srl: 移位rt_data
	                 rs_data;   // sllv/srav/srlv: 移位rs_data
	                 
	assign shift_B = (opcode == 6'b000000 && 
	                 (funct == 6'b000000 || funct == 6'b000011 || funct == 6'b000010)) ? 
	                 shamt :    // sll/sra/srl: 使用shamt
	                 rt_data[4:0]; // sllv/srav/srlv: 使用rt_data低5位

	// 分支条件判断
	wire branch_taken;
	wire bne_cond = (opcode == 6'b000101) && (rs_data != rt_data);
	wire beq_cond = (opcode == 6'b000100) && (rs_data == rt_data);
	wire bgez_cond = (opcode == 6'b000001 && rt == 5'b00001) && ($signed(rs_data) >= 0);
	wire bgtz_cond = (opcode == 6'b000111 && rt == 5'b00000) && ($signed(rs_data) > 0);
	wire blez_cond = (opcode == 6'b000110 && rt == 5'b00000) && ($signed(rs_data) <= 0);
	wire bltz_cond = (opcode == 6'b000001 && rt == 5'b00000) && ($signed(rs_data) < 0);
	
	assign branch_taken = (opcode == 6'b000101 && bne_cond) ||
	                     (opcode == 6'b000100 && beq_cond) ||
	                     (opcode == 6'b000001 && rt == 5'b00001 && bgez_cond) ||
	                     (opcode == 6'b000111 && bgtz_cond) ||
	                     (opcode == 6'b000110 && blez_cond) ||
	                     (opcode == 6'b000001 && rt == 5'b00000 && bltz_cond);

	// 下一条PC选择
	assign next_pc = (jr || jalr) ? rs_data :           // jr/jalr: 寄存器值
	                (jump || jal) ? jump_target :       // j/jal: 跳转目标
	                (branch_taken) ? branch_target :    // 分支: 分支目标
	                pc_plus_4;                         // 默认: PC+4

	// 存储器接口
	wire [1:0] mem_addr_low = execute_result[1:0];

	// Write_strb的组合逻辑生成
	assign Write_strb = MemWrite ? (
		(opcode == 6'b101011) ? 4'b1111 : // sw
		(opcode == 6'b101000) ? ( // sb
			(mem_addr_low == 2'b00) ? 4'b0001 :
			(mem_addr_low == 2'b01) ? 4'b0010 :
			(mem_addr_low == 2'b10) ? 4'b0100 :
			4'b1000
		) :
		(opcode == 6'b101001) ? ( // sh
			(mem_addr_low[1] == 1'b0) ? 4'b0011 : 4'b1100
		) :
		4'b1111 // 其他存储指令默认全使能
	) : 4'b0000; // 非写操作时禁用所有字节使能
	
	assign Write_data = rt_data;
	assign Address = execute_result;

	// 实例化模块
	reg_file rf(
		.clk(clk),
		.waddr(RF_waddr),
		.raddr1(rs),
		.raddr2(rt),
		.wen(RF_wen),
		.wdata(RF_wdata),
		.rdata1(rs_data),
		.rdata2(rt_data)
	);
	
	alu alu_unit(
		.A(alu_src_a),
		.B(alu_src_b),
		.ALUop(alu_op),
		.Zero(alu_zero),
		.Result(alu_result)
	);
	
	shifter shift_unit(
		.A(shift_A),
		.B(shift_B),
		.Shiftop(shift_op),
		.Result(shift_result)
	);

	control_unit ctrl(
		.opcode(opcode),
		.funct(funct),
		.rt(rt),
		.reg_dst(reg_dst),
		.alu_src(alu_src),
		.mem_to_reg(mem_to_reg),
		.reg_write(reg_write),
		.mem_read(MemRead),
		.mem_write(MemWrite),
		.branch(branch),
		.jump(jump),
		.jal(jal),
		.jr(jr),
		.jalr(jalr),
		.lui(lui),
		.alu_op(alu_op)
	);

	// PC寄存器
	always @(posedge clk or posedge rst) begin
		if (rst) pc_reg <= 32'h00000000;
		else pc_reg <= next_pc;
	end
	
	assign PC = pc_reg;
	assign MemWrite = mem_write;
	assign MemRead = mem_read;

endmodule

// 控制单元
module control_unit(
	input [5:0] opcode,
	input [5:0] funct,
	input [4:0] rt,
	output reg reg_dst,
	output reg alu_src,
	output reg mem_to_reg,
	output reg reg_write,
	output reg mem_read,
	output reg mem_write,
	output reg branch,
	output reg jump,
	output reg jal,
	output reg jr,
	output reg jalr,
	output reg lui,
	output reg use_shift,
	output reg [1:0] shift_op,
	output reg [2:0] alu_op
);
	always @(*) begin
		// 默认值
		reg_dst = 1'b0;
		alu_src = 1'b0;
		mem_to_reg = 1'b0;
		reg_write = 1'b0;
		mem_read = 1'b0;
		mem_write = 1'b0;
		branch = 1'b0;
		jump = 1'b0;
		jal = 1'b0;
		jr = 1'b0;
		jalr = 1'b0;
		lui = 1'b0;
		use_shift = 1'b0;
		shift_op = 2'b00;
		alu_op = 3'b000;
		
		case (opcode)
			// R-type指令
			6'b000000: begin
				reg_dst = 1'b1;
				reg_write = 1'b1;
				case (funct)
					6'b100001: begin alu_op = 3'b010; end // addu
					6'b100011: begin alu_op = 3'b110; end // subu
					6'b100100: begin alu_op = 3'b000; end // and
					6'b100101: begin alu_op = 3'b001; end // or
					6'b100111: begin alu_op = 3'b101; end // nor
					6'b100110: begin alu_op = 3'b100; end // xor
					6'b101010: begin alu_op = 3'b111; end // slt
					6'b101011: begin alu_op = 3'b011; end // sltu
					6'b000000: begin use_shift = 1'b1; shift_op = 2'b00; end // sll
					6'b000100: begin use_shift = 1'b1; shift_op = 2'b00; end // sllv
					6'b000011: begin use_shift = 1'b1; shift_op = 2'b11; end // sra
					6'b000111: begin use_shift = 1'b1; shift_op = 2'b11; end // srav
					6'b000010: begin use_shift = 1'b1; shift_op = 2'b10; end // srl
					6'b000110: begin use_shift = 1'b1; shift_op = 2'b10; end // srlv
					6'b001000: begin jr = 1'b1; reg_write = 1'b0; end // jr
					6'b001001: begin jalr = 1'b1; end // jalr
					6'b001011, 6'b001010: begin end // movn/movz
					default: reg_write = 1'b0;
				endcase
			end
			
			// I-type指令
			6'b001001: begin alu_src=1; reg_write=1; alu_op=3'b010; end // addiu
			6'b001100: begin alu_src=1; reg_write=1; alu_op=3'b000; end // andi
			6'b001101: begin alu_src=1; reg_write=1; alu_op=3'b001; end // ori
			6'b001110: begin alu_src=1; reg_write=1; alu_op=3'b100; end // xori
			6'b001010: begin alu_src=1; reg_write=1; alu_op=3'b111; end // slti
			6'b001011: begin alu_src=1; reg_write=1; alu_op=3'b011; end // sltiu
			6'b000100: branch=1; // beq
			6'b000101: branch=1; // bne
			6'b000001: branch=1; // bgez/bltz
			6'b000111: branch=1; // bgtz
			6'b000110: branch=1; // blez
			6'b100011: begin alu_src=1; mem_to_reg=1; reg_write=1; mem_read=1; alu_op=3'b010; end // lw
			6'b101011: begin alu_src=1; mem_write=1; alu_op=3'b010; end // sw
			6'b100000, 6'b100001, 6'b100100, 6'b100101, 6'b100010, 6'b100110: 
			          begin alu_src=1; mem_to_reg=1; reg_write=1; mem_read=1; alu_op=3'b010; end // 加载指令
			6'b101000, 6'b101001, 6'b101010, 6'b101110: 
			          begin alu_src=1; mem_write=1; alu_op=3'b010; end // 存储指令
			
			// J-type指令
			6'b000010: jump = 1'b1; // j
			6'b000011: begin jump=1; jal=1; reg_write=1; end // jal
			
			// 其他指令
			6'b001111: begin lui=1; reg_write=1; end // lui
		endcase
	end
endmodule