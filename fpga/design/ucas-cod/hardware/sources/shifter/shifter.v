`timescale 10 ns / 1 ns

`define DATA_WIDTH 32

module shifter (
	input  [`DATA_WIDTH - 1:0] A,
	input  [              4:0] B,
	input  [              1:0] Shiftop,
	output [`DATA_WIDTH - 1:0] Result
);
	// TODO: Please add your logic code here

	// 手动实现算术右移
	wire [`DATA_WIDTH - 1:0] arithmetic_shift;
	wire [4:0] shift_amount = B[4:0];
	
	// 算术右移：如果是负数，高位补1；如果是正数，高位补0
	assign arithmetic_shift = (A[`DATA_WIDTH-1]) ? 
	                        (({`DATA_WIDTH{1'b1}} << (`DATA_WIDTH - shift_amount)) | (A >> shift_amount)) :
	                        (A >> shift_amount);

	assign Result = (Shiftop == 2'b00) ? (A << B) :                   // 逻辑左移
	               (Shiftop == 2'b10) ? (A >> B) :                    // 逻辑右移
	               (Shiftop == 2'b11) ? arithmetic_shift :            // 算术右移
	               A;                                                 // 默认不移位
endmodule
