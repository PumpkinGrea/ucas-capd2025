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

	wire signed_slt_result;
	wire unsigned_slt_result;

	// 加法器输入选择
	assign adder_B = (ALUop == 3'b010) ? B :        // ADD: B
	                 (ALUop == 3'b110 || ALUop == 3'b111 || ALUop == 3'b011) ? ~B : // SUB/SLT/SLTU: ~B
	                 {`DATA_WIDTH{1'b0}};           // 其他: 0
	
	assign adder_CarryIn = (ALUop == 3'b010) ? 1'b0 :  // ADD: 0
	                       (ALUop == 3'b110 || ALUop == 3'b111 || ALUop == 3'b011) ? 1'b1 : // SUB/SLT/SLTU: 1
	                       1'b0;                      // 其他: 0

	assign {adder_CarryOut, adder_Result} = A + adder_B + {32'b0, adder_CarryIn};
	// 溢出检测（仅对有符号加减法）
	assign adder_Overflow = (ALUop == 3'b010 || ALUop == 3'b110) ? 
	                       (A[`DATA_WIDTH-1] == adder_B[`DATA_WIDTH-1]) && 
	                       (adder_Result[`DATA_WIDTH-1] != A[`DATA_WIDTH-1]) : 
	                       1'b0;

	// 有符号比较逻辑
	assign signed_slt_result = (A[`DATA_WIDTH-1] && !B[`DATA_WIDTH-1]) ? 1'b1 :  // A负B正
	                          (!A[`DATA_WIDTH-1] && B[`DATA_WIDTH-1]) ? 1'b0 :  // A正B负
	                          // 符号相同，使用减法结果的符号位
	                          adder_Result[`DATA_WIDTH-1];
	
	// 无符号比较逻辑
	assign unsigned_slt_result = ~adder_CarryOut;
	
	wire slt_result = (ALUop == 3'b111) ? signed_slt_result :  // slt: 有符号比较
	                  (ALUop == 3'b011) ? unsigned_slt_result : // sltu: 无符号比较
	                  1'b0;

	// 逻辑运算
	wire [`DATA_WIDTH - 1:0] result_and = A & B;
	wire [`DATA_WIDTH - 1:0] result_or = A | B;
	wire [`DATA_WIDTH - 1:0] result_xor = A ^ B;
	wire [`DATA_WIDTH - 1:0] result_nor = ~(A | B);
	wire [`DATA_WIDTH - 1:0] result_slt = { {`DATA_WIDTH-1{1'b0}}, slt_result };
	
	wire [`DATA_WIDTH - 1:0] result_final;
	
	assign result_final = (ALUop == 3'b000) ? result_and :  // AND
	                     (ALUop == 3'b001) ? result_or :   // OR
	                     (ALUop == 3'b010) ? adder_Result : // ADD
	                     (ALUop == 3'b011) ? result_slt :   // SLTU
	                     (ALUop == 3'b100) ? result_xor :   // XOR
	                     (ALUop == 3'b101) ? result_nor :   // NOR
	                     (ALUop == 3'b110) ? adder_Result : // SUB
	                     (ALUop == 3'b111) ? result_slt :   // SLT
	                     {`DATA_WIDTH{1'b0}};              // 默认

	assign Result = result_final;
   
	assign CarryOut = (ALUop == 3'b010) ? adder_CarryOut :  // ADD: 直接进位
	                  (ALUop == 3'b110) ? ~adder_CarryOut : // SUB: 借位取反
	                  1'b0;                                // 其他: 0
	
	assign Overflow = adder_Overflow;
	assign Zero = (result_final == {`DATA_WIDTH{1'b0}});
endmodule
