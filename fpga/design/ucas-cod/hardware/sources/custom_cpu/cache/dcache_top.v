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
localparam STATE_IDLE        = 4'd0;   // 空闲状态
localparam STATE_TAG_RD      = 4'd1;   // 读标记
localparam STATE_CACHE_RD    = 4'd2;   // 读缓存数据
localparam STATE_CACHE_WR    = 4'd3;   // 写缓存
localparam STATE_RESP        = 4'd4;   // 响应CPU
localparam STATE_CHECK_MISS  = 4'd5;   // 检查未命中
localparam STATE_WRITE_BACK  = 4'd6;   // 写回
localparam STATE_EVICT       = 4'd7;   // 替换
localparam STATE_MEM_RD      = 4'd8;   // 内存读
localparam STATE_RECV        = 4'd9;   // 接收内存数据
localparam STATE_REFILL      = 4'd10;  // 重填缓存
localparam STATE_IO_RD       = 4'd11;  // IO读
localparam STATE_IO_WR       = 4'd12;  // IO写

reg [3:0] state;
reg [3:0] next_state;

// ==================== 地址分解 ====================
wire [23:0] req_tag = from_cpu_mem_req_addr[31:8];      // 24位tag
wire [2:0]  req_set = from_cpu_mem_req_addr[7:5];       // 3位组地址（8组）
wire [4:0]  req_offset = from_cpu_mem_req_addr[4:0];    // 5位块内偏移

// ==================== 寄存器存储 ====================
reg [23:0] req_tag_reg;      // 存储请求的tag
reg [2:0]  req_set_reg;      // 存储请求的set
reg [4:0]  req_offset_reg;   // 存储请求的offset
reg        req_type_reg;     // 0:读, 1:写
reg [31:0] req_wdata_reg;    // 写入数据
reg [3:0]  req_wstrb_reg;    // 写使能

// ==================== 不可缓存区域判断 ====================
// 地址0x00-0x1F和IO空间(0x4000以上)不可缓存
wire is_non_cacheable;
assign is_non_cacheable = (from_cpu_mem_req_addr[31:0] <= 32'h0000_001F) || 
                          (from_cpu_mem_req_addr[31:12] >= 20'h400);

// ==================== 循环变量声明 ====================
integer i, j;

// ==================== 缓存存储 ====================
// Valid位、Dirty位和LRU计数器
reg valid_ram [0:`CACHE_SET-1][0:`CACHE_WAY-1];
reg dirty_ram [0:`CACHE_SET-1][0:`CACHE_WAY-1];  // 脏位标记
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

// ==================== 命中判断 ====================
reg [1:0] hit_way;          // 命中路径
reg hit;                    // 命中标志
reg [1:0] replace_way;      // 替换路径
reg is_dirty;               // 替换块是否为脏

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

// 替换策略：LRU，优先替换无效块，然后选择LRU计数器最小的
always @(*) begin
    replace_way = 2'b00;
    is_dirty = 1'b0;
    
    // 查找无效块
    for (i = 0; i < `CACHE_WAY; i = i + 1) begin
        if (!valid_ram[req_set_reg][i]) begin
            replace_way = i[1:0];
            is_dirty = 1'b0;
            break;
        end
    end
    
    // 如果没有无效块，选择LRU计数器最小的
    if (valid_ram[req_set_reg][0] && valid_ram[req_set_reg][1] && 
        valid_ram[req_set_reg][2] && valid_ram[req_set_reg][3]) begin
        integer min_idx = 0;
        for (i = 1; i < `CACHE_WAY; i = i + 1) begin
            if (lru_counter[req_set_reg][i] < lru_counter[req_set_reg][min_idx]) begin
                min_idx = i;
            end
        end
        replace_way = min_idx[1:0];
        is_dirty = dirty_ram[req_set_reg][min_idx];
    end
end

// ==================== 数据选择和处理 ====================
wire [255:0] selected_data;
reg [31:0] cache_data;
reg [255:0] modified_data;

// 根据hit_way选择对应的数据
assign selected_data = data_rd_data_array[hit_way];

// 根据offset选择32位数据
always @(*) begin
    case (req_offset_reg[4:2])
        3'b000: cache_data = selected_data[31:0];
        3'b001: cache_data = selected_data[63:32];
        3'b010: cache_data = selected_data[95:64];
        3'b011: cache_data = selected_data[127:96];
        3'b100: cache_data = selected_data[159:128];
        3'b101: cache_data = selected_data[191:160];
        3'b110: cache_data = selected_data[223:192];
        3'b111: cache_data = selected_data[255:224];
        default: cache_data = selected_data[31:0];
    endcase
end

// 生成修改后的数据（写命中时）
always @(*) begin
    modified_data = selected_data;
    
    // 根据写使能更新数据
    case (req_offset_reg[4:2])
        3'b000: begin
            if (req_wstrb_reg[0]) modified_data[7:0]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) modified_data[15:8]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) modified_data[23:16] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) modified_data[31:24] = req_wdata_reg[31:24];
        end
        3'b001: begin
            if (req_wstrb_reg[0]) modified_data[39:32]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) modified_data[47:40]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) modified_data[55:48] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) modified_data[63:56] = req_wdata_reg[31:24];
        end
        3'b010: begin
            if (req_wstrb_reg[0]) modified_data[71:64]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) modified_data[79:72]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) modified_data[87:80] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) modified_data[95:88] = req_wdata_reg[31:24];
        end
        3'b011: begin
            if (req_wstrb_reg[0]) modified_data[103:96]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) modified_data[111:104]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) modified_data[119:112] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) modified_data[127:120] = req_wdata_reg[31:24];
        end
        3'b100: begin
            if (req_wstrb_reg[0]) modified_data[135:128]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) modified_data[143:136]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) modified_data[151:144] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) modified_data[159:152] = req_wdata_reg[31:24];
        end
        3'b101: begin
            if (req_wstrb_reg[0]) modified_data[167:160]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) modified_data[175:168]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) modified_data[183:176] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) modified_data[191:184] = req_wdata_reg[31:24];
        end
        3'b110: begin
            if (req_wstrb_reg[0]) modified_data[199:192]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) modified_data[207:200]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) modified_data[215:208] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) modified_data[223:216] = req_wdata_reg[31:24];
        end
        3'b111: begin
            if (req_wstrb_reg[0]) modified_data[231:224]   = req_wdata_reg[7:0];
            if (req_wstrb_reg[1]) modified_data[239:232]  = req_wdata_reg[15:8];
            if (req_wstrb_reg[2]) modified_data[247:240] = req_wdata_reg[23:16];
            if (req_wstrb_reg[3]) modified_data[255:248] = req_wdata_reg[31:24];
        end
    endcase
end

// ==================== 状态机 ====================
always @(posedge clk or posedge rst) begin
    if (rst) begin
        state <= STATE_IDLE;
        req_tag_reg <= 24'b0;
        req_set_reg <= 3'b0;
        req_offset_reg <= 5'b0;
        req_type_reg <= 1'b0;
        req_wdata_reg <= 32'b0;
        req_wstrb_reg <= 4'b0;
    end else begin
        state <= next_state;
        
        // 在IDLE状态锁存请求信息
        if (state == STATE_IDLE && from_cpu_mem_req_valid) begin
            req_tag_reg <= req_tag;
            req_set_reg <= req_set;
            req_offset_reg <= req_offset;
            req_type_reg <= from_cpu_mem_req;
            req_wdata_reg <= from_cpu_mem_req_wdata;
            req_wstrb_reg <= from_cpu_mem_req_wstrb;
        end
    end
end

always @(*) begin
    case (state)
        STATE_IDLE: begin
            if (from_cpu_mem_req_valid) begin
                if (is_non_cacheable) begin
                    // 不可缓存地址直接旁路
                    if (from_cpu_mem_req == 1'b0) begin
                        next_state = STATE_IO_RD;
                    end else begin
                        next_state = STATE_IO_WR;
                    end
                end else begin
                    next_state = STATE_TAG_RD;
                end
            end else begin
                next_state = STATE_IDLE;
            end
        end
        
        STATE_TAG_RD: begin
            if (hit) begin
                if (req_type_reg == 1'b0) begin
                    next_state = STATE_CACHE_RD;
                end else begin
                    next_state = STATE_CACHE_WR;
                end
            end else begin
                next_state = STATE_CHECK_MISS;
            end
        end
        
        STATE_CACHE_RD: begin
            next_state = STATE_RESP;
        end
        
        STATE_CACHE_WR: begin
            next_state = STATE_RESP;
        end
        
        STATE_RESP: begin
            if (from_cpu_cache_rsp_ready) begin
                next_state = STATE_IDLE;
            end else begin
                next_state = STATE_RESP;
            end
        end
        
        STATE_CHECK_MISS: begin
            if (is_dirty) begin
                next_state = STATE_WRITE_BACK;
            end else begin
                next_state = STATE_EVICT;
            end
        end
        
        STATE_WRITE_BACK: begin
            // 等待写回完成
            if (write_back_done) begin
                next_state = STATE_EVICT;
            end else begin
                next_state = STATE_WRITE_BACK;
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
            if (req_type_reg == 1'b0) begin
                next_state = STATE_RESP;
            end else begin
                // 写缺失，重填后立即写
                next_state = STATE_CACHE_WR;
            end
        end
        
        STATE_IO_RD: begin
            if (from_mem_rd_req_ready) begin
                next_state = STATE_RECV;
            end else begin
                next_state = STATE_IO_RD;
            end
        end
        
        STATE_IO_WR: begin
            if (from_mem_wr_req_ready) begin
                next_state = STATE_RESP;
            end else begin
                next_state = STATE_IO_WR;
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
assign to_cpu_cache_rsp_data = (is_non_cacheable && state == STATE_RESP) ? io_read_data : cache_data;

// 内存读接口
assign to_mem_rd_req_valid = (state == STATE_MEM_RD) || (state == STATE_IO_RD);
assign to_mem_rd_req_addr = (state == STATE_MEM_RD) ? 
                           {req_tag_reg, req_set_reg, 5'b00000} : 
                           from_cpu_mem_req_addr;
assign to_mem_rd_req_len = (state == STATE_MEM_RD) ? 8'd7 : 8'd0; // 缓存行:8拍, IO:1拍
assign to_mem_rd_rsp_ready = (state == STATE_RECV);

// 内存写接口
reg write_back_done;
reg [2:0] write_back_counter;
reg [255:0] write_back_data;

assign to_mem_wr_req_valid = (state == STATE_WRITE_BACK) || (state == STATE_IO_WR);
assign to_mem_wr_req_addr = (state == STATE_WRITE_BACK) ? 
                           {evicted_tag, req_set_reg, 5'b00000} : 
                           from_cpu_mem_req_addr;
assign to_mem_wr_req_len = (state == STATE_WRITE_BACK) ? 8'd7 : 8'd0;

assign to_mem_wr_data_valid = (state == STATE_WRITE_BACK) && !write_back_done;
assign to_mem_wr_data_last = (write_back_counter == 3'b111);
assign to_mem_wr_data_strb = (state == STATE_WRITE_BACK) ? 4'b1111 : req_wstrb_reg;

// 写回数据选择
always @(*) begin
    case (write_back_counter)
        3'b000: to_mem_wr_data = write_back_data[31:0];
        3'b001: to_mem_wr_data = write_back_data[63:32];
        3'b010: to_mem_wr_data = write_back_data[95:64];
        3'b011: to_mem_wr_data = write_back_data[127:96];
        3'b100: to_mem_wr_data = write_back_data[159:128];
        3'b101: to_mem_wr_data = write_back_data[191:160];
        3'b110: to_mem_wr_data = write_back_data[223:192];
        3'b111: to_mem_wr_data = write_back_data[255:224];
        default: to_mem_wr_data = write_back_data[31:0];
    endcase
end

// ==================== 缓存访问控制 ====================
reg [23:0] evicted_tag;  // 被替换的tag

always @(*) begin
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
        
        STATE_CACHE_WR: begin
            // 写命中：更新数据和脏位
            case (hit_way)
                2'b00: begin
                    data_wen_0 = 1'b1;
                    data_waddr_0 = req_set_reg;
                    data_wdata_0 = modified_data;
                end
                2'b01: begin
                    data_wen_1 = 1'b1;
                    data_waddr_1 = req_set_reg;
                    data_wdata_1 = modified_data;
                end
                2'b10: begin
                    data_wen_2 = 1'b1;
                    data_waddr_2 = req_set_reg;
                    data_wdata_2 = modified_data;
                end
                2'b11: begin
                    data_wen_3 = 1'b1;
                    data_waddr_3 = req_set_reg;
                    data_wdata_3 = modified_data;
                end
            endcase
        end
        
        STATE_CHECK_MISS: begin
            // 保存被替换的tag
            evicted_tag <= tag_rd_data_array[replace_way];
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
reg [255:0] refill_data;
reg [31:0] io_read_data;

// IO写数据
assign to_mem_wr_data = (state == STATE_IO_WR) ? req_wdata_reg : 32'b0;

always @(posedge clk or posedge rst) begin
    if (rst) begin
        burst_counter <= 3'b000;
        refill_data <= `LINE_LEN'b0;
        io_read_data <= 32'b0;
        write_back_counter <= 3'b000;
        write_back_done <= 1'b0;
        write_back_data <= `LINE_LEN'b0;
        
        // 初始化缓存
        for (i = 0; i < `CACHE_SET; i = i + 1) begin
            for (j = 0; j < `CACHE_WAY; j = j + 1) begin
                valid_ram[i][j] <= 1'b0;
                dirty_ram[i][j] <= 1'b0;
                lru_counter[i][j] <= 8'b0;
            end
        end
    end else begin
        case (state)
            STATE_IDLE: begin
                burst_counter <= 3'b000;
                write_back_counter <= 3'b000;
                write_back_done <= 1'b0;
            end
            
            STATE_TAG_RD: begin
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
                if (hit) begin
                    dirty_ram[req_set_reg][hit_way] <= 1'b1;
                end
            end
            
            STATE_CHECK_MISS: begin
                // 获取被替换块的数据
                write_back_data <= data_rd_data_array[replace_way];
            end
            
            STATE_WRITE_BACK: begin
                // 写回脏块
                if (from_mem_wr_data_ready && !write_back_done) begin
                    if (write_back_counter == 3'b111) begin
                        write_back_done <= 1'b1;
                        write_back_counter <= 3'b000;
                    end else begin
                        write_back_counter <= write_back_counter + 1;
                    end
                end
            end
            
            STATE_RECV: begin
                if (from_mem_rd_rsp_valid) begin
                    if (is_non_cacheable) begin
                        // IO读，只接收一拍数据
                        io_read_data <= from_mem_rd_rsp_data;
                    end else begin
                        // 缓存行读，接收8拍数据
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
            end
            
            STATE_REFILL: begin
                // 更新缓存行
                valid_ram[req_set_reg][replace_way] <= 1'b1;
                
                if (req_type_reg == 1'b0) begin
                    // 读缺失：脏位清0
                    dirty_ram[req_set_reg][replace_way] <= 1'b0;
                end else begin
                    // 写缺失：脏位置1（写分配）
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
                // 保持状态
            end
        endcase
    end
end



endmodule

