`timescale 10ns / 1ns

`define CACHE_SET	8
`define CACHE_WAY	4
`define TAG_LEN		24
`define LINE_LEN	256

module icache_top (
	input	      clk,
	input	      rst,
	
	//CPU interface
	/** CPU instruction fetch request to Cache: valid signal */
	input         from_cpu_inst_req_valid,
	/** CPU instruction fetch request to Cache: address (4 byte alignment) */
	input  [31:0] from_cpu_inst_req_addr,
	/** Acknowledgement from Cache: ready to receive CPU instruction fetch request */
	output        to_cpu_inst_req_ready,
	
	/** Cache responses to CPU: valid signal */
	output        to_cpu_cache_rsp_valid,
	/** Cache responses to CPU: 32-bit Instruction value */
	output [31:0] to_cpu_cache_rsp_data,
	/** Acknowledgement from CPU: Ready to receive Instruction */
	input	      from_cpu_cache_rsp_ready,

	//Memory interface (32 byte aligned address)
	/** Cache sending memory read request: valid signal */
	output        to_mem_rd_req_valid,
	/** Cache sending memory read request: address (32 byte alignment) */
	output [31:0] to_mem_rd_req_addr,
	/** Acknowledgement from memory: ready to receive memory read request */
	input         from_mem_rd_req_ready,

	/** Memory return read data: valid signal of one data beat */
	input         from_mem_rd_rsp_valid,
	/** Memory return read data: 32-bit one data beat */
	input  [31:0] from_mem_rd_rsp_data,
	/** Memory return read data: if current data beat is the last in this burst data transmission */
	input         from_mem_rd_rsp_last,
	/** Acknowledgement from cache: ready to receive current data beat */
	output        to_mem_rd_rsp_ready
);

//TODO: Please add your I-Cache code here

// ==================== 状态定义 ====================
localparam STATE_WAIT      = 4'd0;  // 等待CPU请求
localparam STATE_TAG_RD    = 4'd1;  // 读标记
localparam STATE_CACHE_RD  = 4'd2;  // 读缓存
localparam STATE_RESP      = 4'd3;  // CPU应答
localparam STATE_EVICT     = 4'd4;  // 替换
localparam STATE_MEM_RD    = 4'd5;  // 内存读
localparam STATE_RECV      = 4'd6;  // 接收数据
localparam STATE_REFILL    = 4'd7;  // 重填

reg [3:0] state;
reg [3:0] next_state;

// ==================== 地址分解 ====================
wire [23:0] req_tag = from_cpu_inst_req_addr[31:8];      // 24位tag
wire [2:0]  req_set = from_cpu_inst_req_addr[7:5];       // 3位组地址（8组）
wire [4:0]  req_offset = from_cpu_inst_req_addr[4:0];    // 5位块内偏移

// ==================== 寄存器存储 ====================
reg [23:0] req_tag_reg;      // 存储请求的tag
reg [2:0]  req_set_reg;      // 存储请求的set
reg [4:0]  req_offset_reg;   // 存储请求的offset

// ==================== 循环变量声明 ====================
integer i, j;
integer min_idx;

// ==================== 缓存存储 ====================
// Valid位和LRU计数器
reg valid_ram [0:`CACHE_SET-1][0:`CACHE_WAY-1];
reg [7:0] lru_counter [0:`CACHE_SET-1][0:`CACHE_WAY-1];

// Tag存储器接口信号
wire [23:0] tag_rd_data_0, tag_rd_data_1, tag_rd_data_2, tag_rd_data_3;
reg [2:0] tag_waddr_0, tag_waddr_1, tag_waddr_2, tag_waddr_3;
reg [2:0] tag_raddr_0, tag_raddr_1, tag_raddr_2, tag_raddr_3;
reg tag_wen_0, tag_wen_1, tag_wen_2, tag_wen_3;
reg [23:0] tag_wdata_0, tag_wdata_1, tag_wdata_2, tag_wdata_3;

// 数据存储器接口信号
wire [255:0] data_rd_data_0, data_rd_data_1, data_rd_data_2, data_rd_data_3;
reg [2:0] data_waddr_0, data_waddr_1, data_waddr_2, data_waddr_3;
reg [2:0] data_raddr_0, data_raddr_1, data_raddr_2, data_raddr_3;
reg data_wen_0, data_wen_1, data_wen_2, data_wen_3;
reg [255:0] data_wdata_0, data_wdata_1, data_wdata_2, data_wdata_3;

// ==================== 实例化tag_array模块 ====================
tag_array tag_array_0 (
    .clk(clk),
    .waddr(tag_waddr_0),
    .raddr(tag_raddr_0),
    .wen(tag_wen_0),
    .wdata(tag_wdata_0),
    .rdata(tag_rd_data_0)
);

tag_array tag_array_1 (
    .clk(clk),
    .waddr(tag_waddr_1),
    .raddr(tag_raddr_1),
    .wen(tag_wen_1),
    .wdata(tag_wdata_1),
    .rdata(tag_rd_data_1)
);

tag_array tag_array_2 (
    .clk(clk),
    .waddr(tag_waddr_2),
    .raddr(tag_raddr_2),
    .wen(tag_wen_2),
    .wdata(tag_wdata_2),
    .rdata(tag_rd_data_2)
);

tag_array tag_array_3 (
    .clk(clk),
    .waddr(tag_waddr_3),
    .raddr(tag_raddr_3),
    .wen(tag_wen_3),
    .wdata(tag_wdata_3),
    .rdata(tag_rd_data_3)
);

// ==================== 实例化data_array模块 ====================
data_array data_array_0 (
    .clk(clk),
    .waddr(data_waddr_0),
    .raddr(data_raddr_0),
    .wen(data_wen_0),
    .wdata(data_wdata_0),
    .rdata(data_rd_data_0)
);

data_array data_array_1 (
    .clk(clk),
    .waddr(data_waddr_1),
    .raddr(data_raddr_1),
    .wen(data_wen_1),
    .wdata(data_wdata_1),
    .rdata(data_rd_data_1)
);

data_array data_array_2 (
    .clk(clk),
    .waddr(data_waddr_2),
    .raddr(data_raddr_2),
    .wen(data_wen_2),
    .wdata(data_wdata_2),
    .rdata(data_rd_data_2)
);

data_array data_array_3 (
    .clk(clk),
    .waddr(data_waddr_3),
    .raddr(data_raddr_3),
    .wen(data_wen_3),
    .wdata(data_wdata_3),
    .rdata(data_rd_data_3)
);

// ==================== 命中判断 ====================
reg [1:0] hit_way;          // 命中路径
reg hit;                    // 命中标志
reg [1:0] replace_way;      // 替换路径

// 将tag读取数据组成数组便于处理
wire [23:0] tag_rd_data_array [0:3];
assign tag_rd_data_array[0] = tag_rd_data_0;
assign tag_rd_data_array[1] = tag_rd_data_1;
assign tag_rd_data_array[2] = tag_rd_data_2;
assign tag_rd_data_array[3] = tag_rd_data_3;

// 将data读取数据组成数组
wire [255:0] data_rd_data_array [0:3];
assign data_rd_data_array[0] = data_rd_data_0;
assign data_rd_data_array[1] = data_rd_data_1;
assign data_rd_data_array[2] = data_rd_data_2;
assign data_rd_data_array[3] = data_rd_data_3;

// 查找命中
always @(*) begin
    hit = 1'b0;
    hit_way = 2'b00;
    
    for (i = 0; i < `CACHE_WAY; i = i + 1) begin
        if (valid_ram[req_set_reg][i] && (tag_rd_data_array[i] == req_tag_reg)) begin
            hit = 1'b1;
            hit_way = i[1:0];
        end
    end
end

// 替换策略：LRU（使用计数器，值最小的替换）
always @(*) begin
    replace_way = 2'b00;
    
    if (!valid_ram[req_set_reg][0]) replace_way = 2'b00;
    else if (!valid_ram[req_set_reg][1]) replace_way = 2'b01;
    else if (!valid_ram[req_set_reg][2]) replace_way = 2'b10;
    else if (!valid_ram[req_set_reg][3]) replace_way = 2'b11;
    else begin
        // 所有路都有效，找LRU计数器最小的
        min_idx = 0;
        for (i = 1; i < `CACHE_WAY; i = i + 1) begin
            if (lru_counter[req_set_reg][i] < lru_counter[req_set_reg][min_idx]) begin
                min_idx = i;
            end
        end
        replace_way = min_idx[1:0];
    end
end

// ==================== 数据选择 ====================
wire [255:0] selected_data;
wire [31:0] cache_data;

// 根据hit_way选择对应的数据
assign selected_data = data_rd_data_array[hit_way];

// 根据offset选择32位数据
assign cache_data = selected_data[{req_offset_reg[4:2], 5'b0} +: 32];

// ==================== 状态机 ====================
always @(posedge clk or posedge rst) begin
    if (rst) begin
        state <= STATE_WAIT;
	    req_tag_reg <= 24'b0;
        req_set_reg <= 3'b0;
        req_offset_reg <= 5'b0;
    end else begin
        state <= next_state;
	// 在WAIT状态锁存请求信息
        if (state == STATE_WAIT && from_cpu_inst_req_valid) begin
            req_tag_reg <= req_tag;
            req_set_reg <= req_set;
            req_offset_reg <= req_offset;
	end
    end
end

always @(*) begin
    case (state)
        STATE_WAIT: begin
            if (from_cpu_inst_req_valid) begin
                next_state = STATE_TAG_RD;
            end else begin
                next_state = STATE_WAIT;
            end
        end
        
        STATE_TAG_RD: begin
            if (hit) begin
                next_state = STATE_CACHE_RD;
            end else begin
                next_state = STATE_EVICT;
            end
        end
        
        STATE_CACHE_RD: begin
            next_state = STATE_RESP;
        end
        
        STATE_RESP: begin
            if (from_cpu_cache_rsp_ready) begin
                next_state = STATE_WAIT;
            end else begin
                next_state = STATE_RESP;
            end
        end
        
        STATE_EVICT: begin
            next_state = STATE_MEM_RD;
        end
        
        STATE_MEM_RD: begin
            if (from_mem_rd_req_ready) begin
                next_state = STATE_RECV;
            end else begin
                next_state = STATE_MEM_RD;
            end
        end
        
        STATE_RECV: begin
            if (from_mem_rd_rsp_valid && from_mem_rd_rsp_last) begin
                next_state = STATE_REFILL;
            end else begin
                next_state = STATE_RECV;
            end
        end
        
        STATE_REFILL: begin
            next_state = STATE_RESP;
        end
        
        default: begin
            next_state = STATE_WAIT;
        end
    endcase
end

// ==================== 控制信号 ====================
assign to_cpu_inst_req_ready = (state == STATE_WAIT);
assign to_cpu_cache_rsp_valid = (state == STATE_RESP);
assign to_cpu_cache_rsp_data = cache_data;

assign to_mem_rd_req_valid = (state == STATE_MEM_RD);
assign to_mem_rd_req_addr = {from_cpu_inst_req_addr[31:5], 5'b00000}; // 32字节对齐

assign to_mem_rd_rsp_ready = (state == STATE_RECV);

// ==================== 缓存访问控制 ====================
always @(*) begin
    // 默认值
    tag_wen_0 = 1'b0; tag_wen_1 = 1'b0; tag_wen_2 = 1'b0; tag_wen_3 = 1'b0;
    tag_waddr_0 = 3'b0; tag_waddr_1 = 3'b0; tag_waddr_2 = 3'b0; tag_waddr_3 = 3'b0;
    tag_wdata_0 = 24'b0; tag_wdata_1 = 24'b0; tag_wdata_2 = 24'b0; tag_wdata_3 = 24'b0;
    tag_raddr_0 = 3'b0; tag_raddr_1 = 3'b0; tag_raddr_2 = 3'b0; tag_raddr_3 = 3'b0;
    
    data_wen_0 = 1'b0; data_wen_1 = 1'b0; data_wen_2 = 1'b0; data_wen_3 = 1'b0;
    data_waddr_0 = 3'b0; data_waddr_1 = 3'b0; data_waddr_2 = 3'b0; data_waddr_3 = 3'b0;
    data_wdata_0 = 256'b0; data_wdata_1 = 256'b0; data_wdata_2 = 256'b0; data_wdata_3 = 256'b0;
    data_raddr_0 = 3'b0; data_raddr_1 = 3'b0; data_raddr_2 = 3'b0; data_raddr_3 = 3'b0;
    
    case (state)
        STATE_TAG_RD: begin
            // 设置所有路的读取地址
            tag_raddr_0 = req_set_reg;
            tag_raddr_1 = req_set_reg;
            tag_raddr_2 = req_set_reg;
            tag_raddr_3 = req_set_reg;
            
            data_raddr_0 = req_set_reg;
            data_raddr_1 = req_set_reg;
            data_raddr_2 = req_set_reg;
            data_raddr_3 = req_set_reg;
        end
        
        STATE_REFILL: begin
            // 更新替换路的tag和数据
            case (replace_way)
                2'b00: begin
                    tag_wen_0 = 1'b1;
                    tag_waddr_0 = req_set_reg;
                    tag_wdata_0 = req_tag_reg;
                    
                    data_wen_0 = 1'b1;
                    data_waddr_0 = req_set_reg;
                    data_wdata_0 = refill_data;
                end
                2'b01: begin
                    tag_wen_1 = 1'b1;
                    tag_waddr_1 = req_set_reg;
                    tag_wdata_1 = req_tag_reg;
                    
                    data_wen_1 = 1'b1;
                    data_waddr_1 = req_set_reg;
                    data_wdata_1 = refill_data;
                end
                2'b10: begin
                    tag_wen_2 = 1'b1;
                    tag_waddr_2 = req_set_reg;
                    tag_wdata_2 = req_tag_reg;
                    
                    data_wen_2 = 1'b1;
                    data_waddr_2 = req_set_reg;
                    data_wdata_2 = refill_data;
                end
                2'b11: begin
                    tag_wen_3 = 1'b1;
                    tag_waddr_3 = req_set_reg;
                    tag_wdata_3 = req_tag_reg;
                    
                    data_wen_3 = 1'b1;
                    data_waddr_3 = req_set_reg;
                    data_wdata_3 = refill_data;
                end
            endcase
        end
    endcase
end

// ==================== 数据接收和缓存更新 ====================
reg [2:0] burst_counter;
reg [`LINE_LEN-1:0] refill_data;

always @(posedge clk or posedge rst) begin
    if (rst) begin
        burst_counter <= 3'b000;
        refill_data <= `LINE_LEN'b0;
        
        // 初始化缓存
        for (i = 0; i < `CACHE_SET; i = i + 1) begin
            for (j = 0; j < `CACHE_WAY; j = j + 1) begin
                valid_ram[i][j] <= 1'b0;
                lru_counter[i][j] <= 8'b0;
            end
        end
    end else begin
        case (state)
            STATE_WAIT: begin
                burst_counter <= 3'b000;
                refill_data <= `LINE_LEN'b0;
            end
            
            STATE_TAG_RD: begin
                // 更新LRU计数器（如果命中）
                if (hit) begin
                    for (i = 0; i < `CACHE_WAY; i = i + 1) begin
                        if (i == hit_way) begin
                            lru_counter[req_set_reg][i] <= 8'hFF; // 最大优先级
                        end else if (lru_counter[req_set_reg][i] > 0) begin
                            lru_counter[req_set_reg][i] <= lru_counter[req_set_reg][i] - 1;
                        end
                    end
                end
            end
            
            STATE_RECV: begin
                if (from_mem_rd_rsp_valid) begin
                    // 接收数据，32位为一拍，共8拍
                    case (burst_counter)
                        3'b000: refill_data[31:0] <= from_mem_rd_rsp_data;
                        3'b001: refill_data[63:32] <= from_mem_rd_rsp_data;
                        3'b010: refill_data[95:64] <= from_mem_rd_rsp_data;
                        3'b011: refill_data[127:96] <= from_mem_rd_rsp_data;
                        3'b100: refill_data[159:128] <= from_mem_rd_rsp_data;
                        3'b101: refill_data[191:160] <= from_mem_rd_rsp_data;
                        3'b110: refill_data[223:192] <= from_mem_rd_rsp_data;
                        3'b111: refill_data[255:224] <= from_mem_rd_rsp_data;
                    endcase
                    
                    if (from_mem_rd_rsp_last) begin
                        burst_counter <= 3'b000;
                    end else begin
                        burst_counter <= burst_counter + 1;
                    end
                end
            end
            
            STATE_REFILL: begin
                // 更新缓存行
                valid_ram[req_set_reg][replace_way] <= 1'b1;
                
                // 更新LRU计数器
                lru_counter[req_set_reg][replace_way] <= 8'hFF;
                for (i = 0; i < `CACHE_WAY; i = i + 1) begin
                    if (i != replace_way && lru_counter[req_set_reg][i] > 0) begin
                        lru_counter[req_set_reg][i] <= lru_counter[req_set_reg][i] - 1;
                    end
                end
            end
        endcase
    end
end

endmodule

