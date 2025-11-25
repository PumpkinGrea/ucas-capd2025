`timescale 10 ns / 1 ns

`define DATA_WIDTH 32

module alu(
	input  [`DATA_WIDTH - 1:0]  A,
	input  [`DATA_WIDTH - 1:0]  B,
	input  [              2:0]  ALUop,
	output                      Overflow,
	output                      CarryOut,
	output                      Zero,
	output [`DATA_WIDTH - 1:0]  Result
);
	// TODO: Please add your logic design here
	wire [`DATA_WIDTH - 1:0] adder_B;
	wire adder_CarryIn;
	wire [`DATA_WIDTH - 1:0] adder_Result;
	wire adder_Overflow;
	wire adder_CarryOut;

	assign adder_B = (ALUop == 3'b010) ? B : (ALUop == 3'b110 || ALUop == 3'b111) ? ~B :  {`DATA_WIDTH{1'b0}};
	assign adder_CarryIn = (ALUop == 3'b010) ? 1'b0 : (ALUop == 3'b110 || ALUop == 3'b111) ? 1'b1 : 1'b0;
	assign {adder_CarryOut, adder_Result} = A + adder_B + adder_CarryIn;
	assign adder_Overflow = (A[`DATA_WIDTH-1] == adder_B[`DATA_WIDTH-1]) && (adder_Result[`DATA_WIDTH-1] != A[`DATA_WIDTH-1]);
	reg [`DATA_WIDTH - 1:0] result_reg;
	wire slt_result;
	
	// 有符号比较逻辑
	wire signed_slt_result = (A[`DATA_WIDTH-1] && !B[`DATA_WIDTH-1]) ? 1'b1 :  
	                        (!A[`DATA_WIDTH-1] && B[`DATA_WIDTH-1]) ? 1'b0 : 
	                        adder_Result[`DATA_WIDTH-1];
	
	// 无符号比较逻辑 (sltu)
	wire unsigned_slt_result = (A < B) ? 1'b1 : 1'b0;
	
	assign slt_result = (ALUop == 3'b111) ? signed_slt_result :  // slt: 有符号比较
	                   (ALUop == 3'b011) ? unsigned_slt_result : // sltu: 无符号比较
	                   1'b0;

	always @(*) begin
		case (ALUop)
			3'b000: result_reg = A & B;        // 按位与
			3'b001: result_reg = A | B;        // 按位或
			3'b010: result_reg = adder_Result; // 算术加法
			3'b011: result_reg = { {`DATA_WIDTH-1{1'b0}}, slt_result }; // sltu: 无符号比较
			3'b100: result_reg = A ^ B;        // xor: 异或
			3'b101: result_reg = ~(A | B);     // nor: 或非
			3'b110: result_reg = adder_Result; // 算术减法
			3'b111: result_reg = { {`DATA_WIDTH-1{1'b0}}, slt_result }; // slt: 有符号比较
			default: result_reg = {`DATA_WIDTH{1'b0}}; 
		endcase
	end
	
	assign Result = result_reg;
	assign Overflow = (ALUop == 3'b010 || ALUop == 3'b110) ? adder_Overflow : 1'b0;
	assign CarryOut = (ALUop == 3'b010) ? adder_CarryOut : (ALUop == 3'b110 || ALUop == 3'b111) ? ~adder_CarryOut :1'b0;
	assign Zero = (result_reg == {`DATA_WIDTH{1'b0}});
endmodule
