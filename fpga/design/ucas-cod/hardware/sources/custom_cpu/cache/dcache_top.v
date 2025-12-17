`timescale 10ns / 1ns

`define CACHE_SET	8
`define CACHE_WAY	4
`define TAG_LEN		24
`define LINE_LEN	256

module dcache_top (
	input	      clk,
	input	      rst,
  
	//CPU interface
	/** CPU memory/IO access request to Cache: valid signal */
	input         from_cpu_mem_req_valid,
	/** CPU memory/IO access request to Cache: 0 for read; 1 for write (when req_valid is high) */
	input         from_cpu_mem_req,
	/** CPU memory/IO access request to Cache: address (4 byte alignment) */
	input  [31:0] from_cpu_mem_req_addr,
	/** CPU memory/IO access request to Cache: 32-bit write data */
	input  [31:0] from_cpu_mem_req_wdata,
	/** CPU memory/IO access request to Cache: 4-bit write strobe */
	input  [ 3:0] from_cpu_mem_req_wstrb,
	/** Acknowledgement from Cache: ready to receive CPU memory access request */
	output        to_cpu_mem_req_ready,
		
	/** Cache responses to CPU: valid signal */
	output        to_cpu_cache_rsp_valid,
	/** Cache responses to CPU: 32-bit read data */
	output [31:0] to_cpu_cache_rsp_data,
	/** Acknowledgement from CPU: Ready to receive read data */
	input         from_cpu_cache_rsp_ready,
		
	//Memory/IO read interface
	/** Cache sending memory/IO read request: valid signal */
	output        to_mem_rd_req_valid,
	/** Cache sending memory read request: address
	  * 4 byte alignment for I/O read 
	  * 32 byte alignment for cache read miss */
	output [31:0] to_mem_rd_req_addr,
        /** Cache sending memory read request: burst length
	  * 0 for I/O read (read only one data beat)
	  * 7 for cache read miss (read eight data beats) */
	output [ 7:0] to_mem_rd_req_len,
        /** Acknowledgement from memory: ready to receive memory read request */
	input	      from_mem_rd_req_ready,

	/** Memory return read data: valid signal of one data beat */
	input	      from_mem_rd_rsp_valid,
	/** Memory return read data: 32-bit one data beat */
	input  [31:0] from_mem_rd_rsp_data,
	/** Memory return read data: if current data beat is the last in this burst data transmission */
	input	      from_mem_rd_rsp_last,
	/** Acknowledgement from cache: ready to receive current data beat */
	output        to_mem_rd_rsp_ready,

	//Memory/IO write interface
	/** Cache sending memory/IO write request: valid signal */
	output        to_mem_wr_req_valid,
	/** Cache sending memory write request: address
	  * 4 byte alignment for I/O write 
	  * 4 byte alignment for cache write miss
          * 32 byte alignment for cache write-back */
	output [31:0] to_mem_wr_req_addr,
        /** Cache sending memory write request: burst length
          * 0 for I/O write (write only one data beat)
          * 0 for cache write miss (write only one data beat)
          * 7 for cache write-back (write eight data beats) */
	output [ 7:0] to_mem_wr_req_len,
        /** Acknowledgement from memory: ready to receive memory write request */
	input         from_mem_wr_req_ready,

	/** Cache sending memory/IO write data: valid signal for current data beat */
	output        to_mem_wr_data_valid,
	/** Cache sending memory/IO write data: current data beat */
	output [31:0] to_mem_wr_data,
	/** Cache sending memory/IO write data: write strobe
	  * 4'b1111 for cache write-back 
	  * other values for I/O write and cache write miss according to the original CPU request*/ 
	output [ 3:0] to_mem_wr_data_strb,
	/** Cache sending memory/IO write data: if current data beat is the last in this burst data transmission */
	output        to_mem_wr_data_last,
	/** Acknowledgement from memory/IO: ready to receive current data beat */
	input	      from_mem_wr_data_ready
);

  //TODO: Please add your D-Cache code here
// ==================== 状态定义 ====================
localparam STATE_IDLE        = 4'd0;   // 空闲状态，等待CPU请求
localparam STATE_TAG_RD      = 4'd1;   // 读取标记
localparam STATE_HIT_CHECK   = 4'd2;   // 命中检查
localparam STATE_CACHE_RD    = 4'd3;   // 缓存读命中
localparam STATE_CACHE_WR    = 4'd4;   // 缓存写命中
localparam STATE_RESP        = 4'd5;   // 响应CPU
localparam STATE_DIRTY_CHECK = 4'd6;   // 检查脏块
localparam STATE_WB_REQ      = 4'd7;   // 写回请求
localparam STATE_WB_DATA     = 4'd8;   // 写回数据传输
localparam STATE_MEM_RD_REQ  = 4'd9;   // 内存读请求
localparam STATE_MEM_RD_DATA = 4'd10;  // 内存读数据
localparam STATE_REFILL      = 4'd11;  // 重填缓存
localparam STATE_IO_RD_REQ   = 4'd12;  // IO读请求
localparam STATE_IO_RD_DATA  = 4'd13;  // IO读数据
localparam STATE_IO_WR_REQ   = 4'd14;  // IO写请求
localparam STATE_IO_WR_DATA  = 4'd15;  // IO写数据

// ==================== 状态寄存器 ====================
reg [3:0] state, next_state;

// ==================== 地址分解 ====================
wire [23:0] req_tag = from_cpu_mem_req_addr[31:8];      // 24位tag
wire [2:0]  req_set = from_cpu_mem_req_addr[7:5];       // 3位组地址（8组）
wire [4:0]  req_offset = from_cpu_mem_req_addr[4:0];    // 5位块内偏移

// ==================== 请求信息寄存器 ====================
reg [23:0] req_tag_reg;      // 存储请求的tag
reg [2:0]  req_set_reg;      // 存储请求的set
reg [4:0]  req_offset_reg;   // 存储请求的offset
reg        req_type_reg;     // 0:读, 1:写
reg [31:0] req_wdata_reg;    // 写入数据
reg [3:0]  req_wstrb_reg;    // 写使能
reg [31:0] req_addr_reg;     // 完整地址

// ==================== 不可缓存区域判断 ====================
// 地址0x00-0x1F和IO空间(0x4000_0000以上)不可缓存
wire is_non_cacheable;
assign is_non_cacheable = (from_cpu_mem_req_addr < 32'h0000_0020) ||  // 0x00-0x1F
                          (from_cpu_mem_req_addr >= 32'h4000_0000);   // ≥0x4000_0000

// ==================== 循环变量声明 ====================
integer i, j;
integer min_idx;

// ==================== 缓存存储结构 ====================
// Valid位、Dirty位和LRU计数器
reg valid_ram [0:`CACHE_SET-1][0:`CACHE_WAY-1];
reg dirty_ram [0:`CACHE_SET-1][0:`CACHE_WAY-1];  // 脏位标记
reg [7:0] lru_counter [0:`CACHE_SET-1][0:`CACHE_WAY-1];

// ==================== 存储模块接口信号 ====================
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

// ==================== 实例化存储模块 ====================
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

// ==================== 数据选择数组 ====================
wire [23:0] tag_rd_data_array [0:3];
assign tag_rd_data_array[0] = tag_rd_data_0;
assign tag_rd_data_array[1] = tag_rd_data_1;
assign tag_rd_data_array[2] = tag_rd_data_2;
assign tag_rd_data_array[3] = tag_rd_data_3;

wire [255:0] data_rd_data_array [0:3];
assign data_rd_data_array[0] = data_rd_data_0;
assign data_rd_data_array[1] = data_rd_data_1;
assign data_rd_data_array[2] = data_rd_data_2;
assign data_rd_data_array[3] = data_rd_data_3;

// ==================== 命中判断逻辑 ====================
reg [1:0] hit_way;          // 命中路径
reg hit;                    // 命中标志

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

// ==================== 替换策略逻辑 ====================
reg [1:0] replace_way;      // 替换路径
reg replace_dirty;          // 替换块是否为脏
reg [23:0] replace_tag;     // 被替换块的tag
reg found_invalid;          // 是否找到无效块

// LRU替换策略：优先替换无效块，否则替换LRU计数器最小的
always @(*) begin
    // 初始化
    replace_way = 2'b00;
    replace_dirty = 1'b0;
    replace_tag = 24'b0;
    found_invalid = 1'b0;
    
    // 查找无效块 - 使用优先级编码
    found_invalid = 1'b0;
    if (!valid_ram[req_set_reg][0]) begin
        replace_way = 2'b00;
        replace_dirty = dirty_ram[req_set_reg][0];
        replace_tag = tag_rd_data_array[0];
        found_invalid = 1'b1;
    end else if (!valid_ram[req_set_reg][1]) begin
        replace_way = 2'b01;
        replace_dirty = dirty_ram[req_set_reg][1];
        replace_tag = tag_rd_data_array[1];
        found_invalid = 1'b1;
    end else if (!valid_ram[req_set_reg][2]) begin
        replace_way = 2'b10;
        replace_dirty = dirty_ram[req_set_reg][2];
        replace_tag = tag_rd_data_array[2];
        found_invalid = 1'b1;
    end else if (!valid_ram[req_set_reg][3]) begin
        replace_way = 2'b11;
        replace_dirty = dirty_ram[req_set_reg][3];
        replace_tag = tag_rd_data_array[3];
        found_invalid = 1'b1;
    end
    
    // 如果没有无效块，找LRU计数器最小的
    if (!found_invalid) begin
        // 比较四个way的LRU计数器
        if (lru_counter[req_set_reg][1] < lru_counter[req_set_reg][0]) begin
            if (lru_counter[req_set_reg][2] < lru_counter[req_set_reg][1]) begin
                if (lru_counter[req_set_reg][3] < lru_counter[req_set_reg][2]) begin
                    replace_way = 2'b11; // way3最小
                end else begin
                    replace_way = 2'b10; // way2最小
                end
            end else begin
                if (lru_counter[req_set_reg][3] < lru_counter[req_set_reg][1]) begin
                    replace_way = 2'b11; // way3最小
                end else begin
                    replace_way = 2'b01; // way1最小
                end
            end
        end else begin
            if (lru_counter[req_set_reg][2] < lru_counter[req_set_reg][0]) begin
                if (lru_counter[req_set_reg][3] < lru_counter[req_set_reg][2]) begin
                    replace_way = 2'b11; // way3最小
                end else begin
                    replace_way = 2'b10; // way2最小
                end
            end else begin
                if (lru_counter[req_set_reg][3] < lru_counter[req_set_reg][0]) begin
                    replace_way = 2'b11; // way3最小
                end else begin
                    replace_way = 2'b00; // way0最小
                end
            end
        end
        
        replace_dirty = dirty_ram[req_set_reg][replace_way];
        replace_tag = tag_rd_data_array[replace_way];
    end
end

// ==================== 数据选择逻辑 ====================
wire [255:0] selected_data;
reg [31:0] cache_data;

// 根据hit_way选择对应的数据
assign selected_data = data_rd_data_array[hit_way];

// 根据offset选择32位数据
always @(*) begin
    cache_data = 32'b0;
    case (req_offset_reg[4:2])
        3'b000: cache_data = selected_data[31:0];
        3'b001: cache_data = selected_data[63:32];
        3'b010: cache_data = selected_data[95:64];
        3'b011: cache_data = selected_data[127:96];
        3'b100: cache_data = selected_data[159:128];
        3'b101: cache_data = selected_data[191:160];
        3'b110: cache_data = selected_data[223:192];
        3'b111: cache_data = selected_data[255:224];
    endcase
end

// ==================== 数据合并逻辑 ====================
// 用于写命中时更新缓存行
reg [255:0] merged_data;
always @(*) begin
    merged_data = selected_data;
    // 根据offset和wstrb合并数据
    case (req_offset_reg[4:2])
        3'b000: begin
            if (req_wstrb_reg[0]) merged_data[7:0]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) merged_data[15:8]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) merged_data[23:16] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) merged_data[31:24] = req_wdata_reg[31:24];
        end
        3'b001: begin
            if (req_wstrb_reg[0]) merged_data[39:32]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) merged_data[47:40]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) merged_data[55:48] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) merged_data[63:56] = req_wdata_reg[31:24];
        end
        3'b010: begin
            if (req_wstrb_reg[0]) merged_data[71:64]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) merged_data[79:72]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) merged_data[87:80] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) merged_data[95:88] = req_wdata_reg[31:24];
        end
        3'b011: begin
            if (req_wstrb_reg[0]) merged_data[103:96]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) merged_data[111:104]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) merged_data[119:112] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) merged_data[127:120] = req_wdata_reg[31:24];
        end
        3'b100: begin
            if (req_wstrb_reg[0]) merged_data[135:128]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) merged_data[143:136]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) merged_data[151:144] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) merged_data[159:152] = req_wdata_reg[31:24];
        end
        3'b101: begin
            if (req_wstrb_reg[0]) merged_data[167:160]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) merged_data[175:168]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) merged_data[183:176] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) merged_data[191:184] = req_wdata_reg[31:24];
        end
        3'b110: begin
            if (req_wstrb_reg[0]) merged_data[199:192]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) merged_data[207:200]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) merged_data[215:208] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) merged_data[223:216] = req_wdata_reg[31:24];
        end
        3'b111: begin
            if (req_wstrb_reg[0]) merged_data[231:224]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) merged_data[239:232]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) merged_data[247:240] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) merged_data[255:248] = req_wdata_reg[31:24];
        end
    endcase
end

// ==================== 状态机 ====================
always @(posedge clk) begin
    if (rst) begin
        state <= STATE_IDLE;
        req_tag_reg <= 24'b0;
        req_set_reg <= 3'b0;
        req_offset_reg <= 5'b0;
        req_type_reg <= 1'b0;
        req_wdata_reg <= 32'b0;
        req_wstrb_reg <= 4'b0;
        req_addr_reg <= 32'b0;
    end else begin
        state <= next_state;
        
        // 在IDLE状态锁存请求信息
        if (state == STATE_IDLE && from_cpu_mem_req_valid && to_cpu_mem_req_ready) begin
            req_tag_reg <= req_tag;
            req_set_reg <= req_set;
            req_offset_reg <= req_offset;
            req_type_reg <= from_cpu_mem_req;
            req_wdata_reg <= from_cpu_mem_req_wdata;
            req_wstrb_reg <= from_cpu_mem_req_wstrb;
            req_addr_reg <= from_cpu_mem_req_addr;
        end
    end
end

always @(*) begin
    next_state = state;
    
    case (state)
        STATE_IDLE: begin
            if (from_cpu_mem_req_valid) begin
                // 判断是否为不可缓存地址
                if (is_non_cacheable) begin
                    if (from_cpu_mem_req == 1'b0) begin
                        // IO读
                        next_state = STATE_IO_RD_REQ;
                    end else begin
                        // IO写
                        next_state = STATE_IO_WR_REQ;
                    end
                end else begin
                    // 可缓存地址
                    next_state = STATE_TAG_RD;
                end
            end
        end
        
        STATE_TAG_RD: begin
            // 等待一个周期让tag RAM读取数据
            next_state = STATE_HIT_CHECK;
        end
        
        STATE_HIT_CHECK: begin
            if (hit) begin
                // 命中
                if (req_type_reg == 1'b0) begin
                    // 读命中
                    next_state = STATE_CACHE_RD;
                end else begin
                    // 写命中
                    next_state = STATE_CACHE_WR;
                end
            end else begin
                // 未命中
                next_state = STATE_DIRTY_CHECK;
            end
        end
        
        STATE_CACHE_RD: begin
            next_state = STATE_RESP;
        end
        
        STATE_CACHE_WR: begin
            next_state = STATE_IDLE;
        end
        
        STATE_RESP: begin
            if (from_cpu_cache_rsp_ready) begin
                next_state = STATE_IDLE;
            end
        end
        
        STATE_DIRTY_CHECK: begin
            if (replace_dirty) begin
                next_state = STATE_WB_REQ;
            end else begin
                // 直接读取内存
                if (req_type_reg == 1'b0) begin
                    // 读缺失
                    next_state = STATE_MEM_RD_REQ;
                end else begin
                    // 写缺失（write-allocate）
                    next_state = STATE_MEM_RD_REQ;
                end
            end
        end
        
        STATE_WB_REQ: begin
            if (from_mem_wr_req_ready) begin
                next_state = STATE_WB_DATA;
            end
        end
        
        STATE_WB_DATA: begin
            if (write_back_done) begin
                // 写回完成后读取内存
                if (req_type_reg == 1'b0) begin
                    next_state = STATE_MEM_RD_REQ;
                end else begin
                    next_state = STATE_MEM_RD_REQ;
                end
            end
        end
        
        STATE_MEM_RD_REQ: begin
            if (from_mem_rd_req_ready) begin
                next_state = STATE_MEM_RD_DATA;
            end
        end
        
        STATE_MEM_RD_DATA: begin
            if (mem_rd_data_done) begin
                next_state = STATE_REFILL;
            end
        end
        
        STATE_REFILL: begin
            if (req_type_reg == 1'b0) begin
                next_state = STATE_RESP;  // 读缺失需要响应
            end else begin
                next_state = STATE_IDLE;  // 写缺失直接完成
            end
        end
        
        STATE_IO_RD_REQ: begin
            if (from_mem_rd_req_ready) begin
                next_state = STATE_IO_RD_DATA;
            end
        end
        
        STATE_IO_RD_DATA: begin
            if (from_mem_rd_rsp_valid) begin
                next_state = STATE_RESP;
            end
        end
        
        STATE_IO_WR_REQ: begin
            if (from_mem_wr_req_ready) begin
                next_state = STATE_IO_WR_DATA;
            end
        end
        
        STATE_IO_WR_DATA: begin
            if (from_mem_wr_data_ready) begin
                next_state = STATE_IDLE;
            end
        end
        
        default: begin
            next_state = STATE_IDLE;
        end
    endcase
end

// ==================== 控制信号 ====================
assign to_cpu_mem_req_ready = (state == STATE_IDLE);
assign to_cpu_cache_rsp_valid = (state == STATE_RESP);

// 响应数据选择：缓存数据或IO读数据
reg [31:0] io_read_data_reg;
assign to_cpu_cache_rsp_data = (is_non_cacheable && state == STATE_RESP) ? io_read_data_reg : cache_data;

// 内存读接口
assign to_mem_rd_req_valid = (state == STATE_MEM_RD_REQ) || (state == STATE_IO_RD_REQ);
assign to_mem_rd_req_addr = (state == STATE_IO_RD_REQ) ? req_addr_reg : 
                           {req_tag_reg, req_set_reg, 5'b00000};
assign to_mem_rd_req_len = (state == STATE_IO_RD_REQ) ? 8'd0 : 8'd7; // IO读:1拍, 缓存行:8拍
assign to_mem_rd_rsp_ready = (state == STATE_MEM_RD_DATA) || (state == STATE_IO_RD_DATA);

// 内存写接口
assign to_mem_wr_req_valid = (state == STATE_WB_REQ) || (state == STATE_IO_WR_REQ);
assign to_mem_wr_req_addr = (state == STATE_WB_REQ) ? 
                           {replace_tag, req_set_reg, 5'b00000} : 
                           req_addr_reg;
assign to_mem_wr_req_len = (state == STATE_WB_REQ) ? 8'd7 : 8'd0;

// 写数据接口控制
reg [2:0] wb_counter;
reg write_back_done;
reg mem_rd_data_done;
reg [2:0] rd_burst_counter;
reg [255:0] refill_data_reg;
reg [255:0] write_back_data;

assign to_mem_wr_data_valid = (state == STATE_WB_DATA) || (state == STATE_IO_WR_DATA);
assign to_mem_wr_data_last = (state == STATE_WB_DATA) ? (wb_counter == 3'd7) : 1'b1;
assign to_mem_wr_data_strb = (state == STATE_WB_DATA) ? 4'b1111 : req_wstrb_reg;

// 写回数据选择
reg [31:0] wb_mux_data;
always @(*) begin
    wb_mux_data = 32'b0;
    if (state == STATE_WB_DATA) begin
        case (wb_counter)
            3'd0: wb_mux_data = write_back_data[31:0];
            3'd1: wb_mux_data = write_back_data[63:32];
            3'd2: wb_mux_data = write_back_data[95:64];
            3'd3: wb_mux_data = write_back_data[127:96];
            3'd4: wb_mux_data = write_back_data[159:128];
            3'd5: wb_mux_data = write_back_data[191:160];
            3'd6: wb_mux_data = write_back_data[223:192];
            3'd7: wb_mux_data = write_back_data[255:224];
        endcase
    end
end

assign to_mem_wr_data = (state == STATE_WB_DATA) ? wb_mux_data : req_wdata_reg;

// ==================== 缓存访问控制 ====================
reg [255:0] final_refill_data; // 最终重填数据（可能合并了写数据）

always @(*) begin

    tag_wen_0 = 1'b0; tag_wen_1 = 1'b0; tag_wen_2 = 1'b0; tag_wen_3 = 1'b0;
    data_wen_0 = 1'b0; data_wen_1 = 1'b0; data_wen_2 = 1'b0; data_wen_3 = 1'b0;
    
    tag_waddr_0 = 3'b0; tag_waddr_1 = 3'b0; tag_waddr_2 = 3'b0; tag_waddr_3 = 3'b0;
    data_waddr_0 = 3'b0; data_waddr_1 = 3'b0; data_waddr_2 = 3'b0; data_waddr_3 = 3'b0;
    
    tag_raddr_0 = req_set_reg;
    tag_raddr_1 = req_set_reg;
    tag_raddr_2 = req_set_reg;
    tag_raddr_3 = req_set_reg;
    
    data_raddr_0 = req_set_reg;
    data_raddr_1 = req_set_reg;
    data_raddr_2 = req_set_reg;
    data_raddr_3 = req_set_reg;

    tag_wdata_0 = 24'b0; tag_wdata_1 = 24'b0; tag_wdata_2 = 24'b0; tag_wdata_3 = 24'b0;
    data_wdata_0 = 256'b0; data_wdata_1 = 256'b0; data_wdata_2 = 256'b0; data_wdata_3 = 256'b0;
    // 计算写缺失时的数据合并
    final_refill_data = refill_data_reg;
    if (req_type_reg == 1'b1 && state == STATE_REFILL) begin
        // 写缺失：合并内存数据和写数据
        case (req_offset_reg[4:2])
            3'b000: begin
                if (req_wstrb_reg[0]) final_refill_data[7:0]   = req_wdata_reg[7:0];
                if (req_wstrb_reg[1]) final_refill_data[15:8]  = req_wdata_reg[15:8];
                if (req_wstrb_reg[2]) final_refill_data[23:16] = req_wdata_reg[23:16];
                if (req_wstrb_reg[3]) final_refill_data[31:24] = req_wdata_reg[31:24];
            end
            3'b001: begin
                if (req_wstrb_reg[0]) final_refill_data[39:32]   = req_wdata_reg[7:0];
                if (req_wstrb_reg[1]) final_refill_data[47:40]  = req_wdata_reg[15:8];
                if (req_wstrb_reg[2]) final_refill_data[55:48] = req_wdata_reg[23:16];
                if (req_wstrb_reg[3]) final_refill_data[63:56] = req_wdata_reg[31:24];
            end
            3'b010: begin
                if (req_wstrb_reg[0]) final_refill_data[71:64]   = req_wdata_reg[7:0];
                if (req_wstrb_reg[1]) final_refill_data[79:72]  = req_wdata_reg[15:8];
                if (req_wstrb_reg[2]) final_refill_data[87:80] = req_wdata_reg[23:16];
                if (req_wstrb_reg[3]) final_refill_data[95:88] = req_wdata_reg[31:24];
            end
            3'b011: begin
                if (req_wstrb_reg[0]) final_refill_data[103:96]   = req_wdata_reg[7:0];
                if (req_wstrb_reg[1]) final_refill_data[111:104]  = req_wdata_reg[15:8];
                if (req_wstrb_reg[2]) final_refill_data[119:112] = req_wdata_reg[23:16];
                if (req_wstrb_reg[3]) final_refill_data[127:120] = req_wdata_reg[31:24];
            end
            3'b100: begin
                if (req_wstrb_reg[0]) final_refill_data[135:128]   = req_wdata_reg[7:0];
                if (req_wstrb_reg[1]) final_refill_data[143:136]  = req_wdata_reg[15:8];
                if (req_wstrb_reg[2]) final_refill_data[151:144] = req_wdata_reg[23:16];
                if (req_wstrb_reg[3]) final_refill_data[159:152] = req_wdata_reg[31:24];
            end
            3'b101: begin
                if (req_wstrb_reg[0]) final_refill_data[167:160]   = req_wdata_reg[7:0];
                if (req_wstrb_reg[1]) final_refill_data[175:168]  = req_wdata_reg[15:8];
                if (req_wstrb_reg[2]) final_refill_data[183:176] = req_wdata_reg[23:16];
                if (req_wstrb_reg[3]) final_refill_data[191:184] = req_wdata_reg[31:24];
            end
            3'b110: begin
                if (req_wstrb_reg[0]) final_refill_data[199:192]   = req_wdata_reg[7:0];
                if (req_wstrb_reg[1]) final_refill_data[207:200]  = req_wdata_reg[15:8];
                if (req_wstrb_reg[2]) final_refill_data[215:208] = req_wdata_reg[23:16];
                if (req_wstrb_reg[3]) final_refill_data[223:216] = req_wdata_reg[31:24];
            end
            3'b111: begin
                if (req_wstrb_reg[0]) final_refill_data[231:224]   = req_wdata_reg[7:0];
                if (req_wstrb_reg[1]) final_refill_data[239:232]  = req_wdata_reg[15:8];
                if (req_wstrb_reg[2]) final_refill_data[247:240] = req_wdata_reg[23:16];
                if (req_wstrb_reg[3]) final_refill_data[255:248] = req_wdata_reg[31:24];
            end
        endcase
    end
    
    case (state)
        STATE_TAG_RD: begin
            // 读取所有路的tag和数据
            tag_raddr_0 = req_set_reg;
            tag_raddr_1 = req_set_reg;
            tag_raddr_2 = req_set_reg;
            tag_raddr_3 = req_set_reg;
            
            data_raddr_0 = req_set_reg;
            data_raddr_1 = req_set_reg;
            data_raddr_2 = req_set_reg;
            data_raddr_3 = req_set_reg;
        end
        
        STATE_CACHE_WR: begin
            // 写命中：更新数据和脏位
            case (hit_way)
                2'b00: begin
                    data_wen_0 = 1'b1;
                    data_waddr_0 = req_set_reg;
                    data_wdata_0 = merged_data;
                end
                2'b01: begin
                    data_wen_1 = 1'b1;
                    data_waddr_1 = req_set_reg;
                    data_wdata_1 = merged_data;
                end
                2'b10: begin
                    data_wen_2 = 1'b1;
                    data_waddr_2 = req_set_reg;
                    data_wdata_2 = merged_data;
                end
                2'b11: begin
                    data_wen_3 = 1'b1;
                    data_waddr_3 = req_set_reg;
                    data_wdata_3 = merged_data;
                end
            endcase
        end
        
        STATE_REFILL: begin
            // 重填缓存行，更新替换路的tag和数据
            case (replace_way)
                2'b00: begin
                    tag_wen_0 = 1'b1;
                    tag_waddr_0 = req_set_reg;
                    tag_wdata_0 = req_tag_reg;
                    
                    data_wen_0 = 1'b1;
                    data_waddr_0 = req_set_reg;
                    data_wdata_0 = final_refill_data;
                end
                2'b01: begin
                    tag_wen_1 = 1'b1;
                    tag_waddr_1 = req_set_reg;
                    tag_wdata_1 = req_tag_reg;
                    
                    data_wen_1 = 1'b1;
                    data_waddr_1 = req_set_reg;
                    data_wdata_1 = final_refill_data;
                end
                2'b10: begin
                    tag_wen_2 = 1'b1;
                    tag_waddr_2 = req_set_reg;
                    tag_wdata_2 = req_tag_reg;
                    
                    data_wen_2 = 1'b1;
                    data_waddr_2 = req_set_reg;
                    data_wdata_2 = final_refill_data;
                end
                2'b11: begin
                    tag_wen_3 = 1'b1;
                    tag_waddr_3 = req_set_reg;
                    tag_wdata_3 = req_tag_reg;
                    
                    data_wen_3 = 1'b1;
                    data_waddr_3 = req_set_reg;
                    data_wdata_3 = final_refill_data;
                end
            endcase
        end

	default: begin

    	end
    endcase
end

// ==================== 数据接收和缓存更新 ====================
always @(posedge clk) begin
    if (rst) begin
        rd_burst_counter <= 3'b000;
        refill_data_reg <= `LINE_LEN'b0;
        io_read_data_reg <= 32'b0;
        wb_counter <= 3'b000;
        write_back_data <= `LINE_LEN'b0;
        write_back_done <= 1'b0;
        mem_rd_data_done <= 1'b0;
        
        // 初始化缓存
        for (i = 0; i < `CACHE_SET; i = i + 1) begin
            for (j = 0; j < `CACHE_WAY; j = j + 1) begin
                valid_ram[i][j] <= 1'b0;
                dirty_ram[i][j] <= 1'b0;
                lru_counter[i][j] <= 8'b0;
            end
        end
    end else begin
        // 写回数据传输控制
        if (state == STATE_WB_DATA) begin
            if (from_mem_wr_data_ready) begin
                if (wb_counter == 3'd7) begin
                    wb_counter <= 3'b000;
                    write_back_done <= 1'b1;
                end else begin
                    wb_counter <= wb_counter + 1;
                    write_back_done <= 1'b0;
                end
            end
        end else begin
            write_back_done <= 1'b0;
        end
        
        // 内存读数据接收控制
        if (state == STATE_MEM_RD_DATA) begin
            if (from_mem_rd_rsp_valid && to_mem_rd_rsp_ready) begin
                // 接收数据
                case (rd_burst_counter)
                    3'b000: refill_data_reg[31:0] <= from_mem_rd_rsp_data;
                    3'b001: refill_data_reg[63:32] <= from_mem_rd_rsp_data;
                    3'b010: refill_data_reg[95:64] <= from_mem_rd_rsp_data;
                    3'b011: refill_data_reg[127:96] <= from_mem_rd_rsp_data;
                    3'b100: refill_data_reg[159:128] <= from_mem_rd_rsp_data;
                    3'b101: refill_data_reg[191:160] <= from_mem_rd_rsp_data;
                    3'b110: refill_data_reg[223:192] <= from_mem_rd_rsp_data;
                    3'b111: refill_data_reg[255:224] <= from_mem_rd_rsp_data;
                endcase
                
                if (from_mem_rd_rsp_last) begin
                    rd_burst_counter <= 3'b000;
                    mem_rd_data_done <= 1'b1;
                end else begin
                    rd_burst_counter <= rd_burst_counter + 1;
                    mem_rd_data_done <= 1'b0;
                end
            end
        end else if (state == STATE_IO_RD_DATA) begin
            if (from_mem_rd_rsp_valid && to_mem_rd_rsp_ready) begin
                io_read_data_reg <= from_mem_rd_rsp_data;
            end
        end else begin
            mem_rd_data_done <= 1'b0;
        end
        
        // LRU计数器更新和脏位更新
        case (state)
            STATE_HIT_CHECK: begin
                // 更新LRU计数器（如果命中）
                if (hit) begin
                    for (i = 0; i < `CACHE_WAY; i = i + 1) begin
                        if (i[1:0] == hit_way) begin
                            lru_counter[req_set_reg][i] <= 8'hFF; // 最大优先级
                        end else if (lru_counter[req_set_reg][i] > 0) begin
                            lru_counter[req_set_reg][i] <= lru_counter[req_set_reg][i] - 1;
                        end
                    end
                end
            end
            
            STATE_CACHE_WR: begin
                // 写命中，设置脏位
                dirty_ram[req_set_reg][hit_way] <= 1'b1;
            end
            
            STATE_DIRTY_CHECK: begin
                // 保存被替换块的数据用于写回
                if (replace_dirty) begin
                    write_back_data <= data_rd_data_array[replace_way];
                end
            end
            
            STATE_REFILL: begin
                // 更新缓存行的有效位
                valid_ram[req_set_reg][replace_way] <= 1'b1;
                
                // 更新脏位
                if (req_type_reg == 1'b0) begin
                    // 读缺失：脏位清0
                    dirty_ram[req_set_reg][replace_way] <= 1'b0;
                end else begin
                    // 写缺失：脏位置1（写分配策略）
                    dirty_ram[req_set_reg][replace_way] <= 1'b1;
                end
                
                // 更新LRU计数器
                lru_counter[req_set_reg][replace_way] <= 8'hFF;
                for (i = 0; i < `CACHE_WAY; i = i + 1) begin
                    if (i[1:0] != replace_way && lru_counter[req_set_reg][i] > 0) begin
                        lru_counter[req_set_reg][i] <= lru_counter[req_set_reg][i] - 1;
                    end
                end
            end
            
            default: begin
                // 保持其他状态
            end
        endcase
    end
end

// ==================== 调试代码 ====================


endmodule

