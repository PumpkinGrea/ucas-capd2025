`timescale 10 ns / 1 ns

`define DATA_WIDTH 32

module shifter (
	input  [`DATA_WIDTH - 1:0] A,
	input  [              4:0] B,
	input  [              1:0] Shiftop,
	output [`DATA_WIDTH - 1:0] Result
);
	// TODO: Please add your logic code here
	assign Result = (Shiftop == 2'b00) ? (A << B) :                    // 逻辑左移
	               (Shiftop == 2'b10) ? (A >> B) :                    // 逻辑右移
	               (Shiftop == 2'b11) ? ($signed(A) >>> B) :          // 算术右移
	               A;                                                 // 默认不移位
endmodule
