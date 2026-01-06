#include <ap_int.h>
#include <hls_stream.h>
#include <stdint.h>

/**
 * @brief Matrix multiplication accelerator parameters
 * 
 * These parameters define the maximum dimensions supported by the accelerator
 * and are constrained by available FPGA resources (particularly BRAM).
 */
#define MAX_N 64    // Maximum number of rows in matrix A and output C
#define MAX_K 768   // Maximum shared dimension between matrices A and B
#define MAX_M 768   // Maximum number of columns in matrix B and output C

/** 
 * @brief Memory blocking parameter for column-wise processing
 * 
 * For efficient memory usage, matrix B is processed in blocks of BLOCK_M columns.
 * This reduces on-chip memory requirements while maintaining high throughput.
 */
#define BLOCK_M 256

/**
 * @brief Computation tile size for enhanced parallelism
 * 
 * The tile size determines the dimensions of local buffers used during computation.
 * Larger values increase parallelism but require more FPGA resources.
 */
const int TILE_SIZE = 32;

/**
 * @brief Data type definitions for input and output matrices
 * 
 * Using int8_t for inputs enables efficient storage and computation.
 * int32_t for outputs provides sufficient dynamic range for accumulated results.
 */
#define DTYPE_IN int8_t
#define DTYPE_OUT int32_t

extern "C"
{
    /**
     * @brief Matrix multiplication accelerator with persistent on-chip storage
     * 
     * This function implements an optimized matrix multiplication (C = A×B) where:
     * - Matrix A can be persistent in on-chip memory between calls
     * - Processing is tiled and blocked for optimal FPGA resource utilization
     * - Computation is highly parallelized within each tile
     * 
     * @param A Input matrix A [N×K] (row-major)
     * @param B Input matrix B [K×M] (row-major)
     * @param C Output matrix C [N×M] (row-major)
     * @param N Number of rows in matrix A and output C
     * @param K Shared dimension between matrices A and B
     * @param M Number of columns in matrix B and output C
     * @param update_A Flag to control reloading of matrix A (1=reload, 0=reuse)
     */
    void mmult_accel(const DTYPE_IN *A, const DTYPE_IN *B, DTYPE_OUT *C,
                     int N, int K, int M, int update_A)
    {
        //********************************************************************
        // AXI Memory Interface Configuration:
        // Connects matrices A, B, C to external memory through separate channels
        // with specified depth limits for memory transfers
        //********************************************************************
        #pragma HLS INTERFACE m_axi port = A offset = slave bundle = gmemA depth = MAX_N * MAX_K
        #pragma HLS INTERFACE m_axi port = B offset = slave bundle = gmemB depth = MAX_K * MAX_M
        #pragma HLS INTERFACE m_axi port = C offset = slave bundle = gmemC depth = MAX_N * MAX_M

        //********************************************************************
        // AXI-Lite Control Interface Configuration:
        // Provides host control over function parameters and execution state
        //********************************************************************
        #pragma HLS INTERFACE s_axilite port = A bundle = control
        #pragma HLS INTERFACE s_axilite port = B bundle = control
        #pragma HLS INTERFACE s_axilite port = C bundle = control
        #pragma HLS INTERFACE s_axilite port = N bundle = control
        #pragma HLS INTERFACE s_axilite port = K bundle = control
        #pragma HLS INTERFACE s_axilite port = M bundle = control
        #pragma HLS INTERFACE s_axilite port = update_A bundle = control
        #pragma HLS INTERFACE s_axilite port = return bundle = control

        //********************************************************************
        // Persistent On-Chip Storage for Matrix A:
        // Static allocation ensures data persistence across function calls
        // Dual-port BRAM implementation enables parallel access
        //********************************************************************
        static DTYPE_IN A_bram[MAX_N][MAX_K];
        #pragma HLS BIND_STORAGE variable=A_bram type=ram_2p impl=bram

        // Conditionally reload matrix A from external memory to on-chip BRAM
        // This optimization allows reusing A across multiple calculations
        if(update_A)
        {
            copy_A:
            for (int i = 0; i < N; i++) {
                for (int k = 0; k < K; k++) {
                    #pragma HLS PIPELINE II=1
                    A_bram[i][k] = A[i * K + k];
                }
            }
        }

        //********************************************************************
        // Block-based Processing of Matrix B:
        // Process matrix B in column blocks to optimize memory usage
        // Each block is loaded into on-chip BRAM for efficient access
        //********************************************************************

	    /*TODO: Please add your logic design here*/
	    // 1. 定义片上 BRAM 存储 B 的列分块数据（K行 × BLOCK_M列）
        DTYPE_IN B_bram[MAX_K][BLOCK_M];
        // 绑定为双端口BRAM，确保并行读写（匹配A常驻片上的并行计算）
        #pragma HLS BIND_STORAGE variable=B_bram type=ram_2p impl=bram
        // 对B_bram做二维分区：K维度循环分区（匹配A的K分区），列维度块分区（匹配子块）
        #pragma HLS ARRAY_PARTITION variable=B_bram dim=1 cyclic factor=16
        #pragma HLS ARRAY_PARTITION variable=B_bram dim=2 block_factor=16

        // 2. 定义片上C分块缓存（N行 × BLOCK_M列），存储当前B列块的计算结果
        DTYPE_OUT C_block[MAX_N][BLOCK_M];
        // 对C_block做全维度块分区（核心：让每个子块元素可并行存取）
        #pragma HLS ARRAY_PARTITION variable=C_block dim=1 block_factor=16
        #pragma HLS ARRAY_PARTITION variable=C_block dim=2 block_factor=16
        // 强制绑定为寄存器+BRAM混合存储（高频访问的子块自动映射到寄存器）
        #pragma HLS BIND_STORAGE variable=C_block type=ram_2p impl=bram

        // 3. 16×16子块大小（核心：细粒度计算单元）
        #define SUB_TILE_SIZE 16

        // 4. 按BLOCK_M列分块遍历B矩阵（仅对B做列分块，A常驻片上）
        block_loop:
        for (int b_col = 0; b_col < M; b_col += BLOCK_M) {
            #pragma HLS PIPELINE II=1  // 块级流水线：重叠不同B块的计算/读写
            // 计算当前B列块的实际列数（最后一个块可能不足BLOCK_M）
            int curr_block_m = (b_col + BLOCK_M > M) ? (M - b_col) : BLOCK_M;

            // -------------------------- 步骤1：加载当前B列块到片上BRAM --------------------------
            load_B_block:
            for (int k = 0; k < K; k++) {
                #pragma HLS PIPELINE II=1  // 流水线：每周期加载1个数据，最大化DDR→BRAM吞吐
                #pragma HLS UNROLL factor=8  // 展开8路，匹配AXI带宽
                for (int m = 0; m < curr_block_m; m++) {
                    // B矩阵行优先存储：B[k][m+b_col] = B[k*M + (m+b_col)]
                    B_bram[k][m] = B[k * M + (m + b_col)];
                }
            }

            // -------------------------- 步骤2：初始化当前C分块为0 --------------------------
            init_C_block:
            for (int i = 0; i < N; i++) {
                #pragma HLS PIPELINE II=1  // 流水线清零，无延迟
                #pragma HLS UNROLL factor=16  // 按行分区展开，16路并行清零
                for (int m = 0; m < curr_block_m; m++) {
                    C_block[i][m] = 0;
                }
            }

            // -------------------------- 步骤3：16×16子块细粒度计算（核心） --------------------------
            // 遍历16×16子块的行维度（A的行/C的行）
            sub_tile_i:
            for (int st_i = 0; st_i < N; st_i += SUB_TILE_SIZE) {
                #pragma HLS PIPELINE II=1  // 子块行流水线
                // 当前子块的实际行数（边界处理）
                int curr_st_i = (st_i + SUB_TILE_SIZE > N) ? (N - st_i) : SUB_TILE_SIZE;

                // 遍历16×16子块的列维度（B的列/C的列）
                sub_tile_m:
                for (int st_m = 0; st_m < curr_block_m; st_m += SUB_TILE_SIZE) {
                    #pragma HLS PIPELINE II=1  // 子块列流水线
                    // 当前子块的实际列数（边界处理）
                    int curr_st_m = (st_m + SUB_TILE_SIZE > curr_block_m) ? (curr_block_m - st_m) : SUB_TILE_SIZE;

                    // -------------------------- 3.1 子块内乘累加计算（核心流水线优化） --------------------------
                    compute_sub_tile:
                    for (int i = 0; i < curr_st_i; i++) {
                        #pragma HLS PIPELINE II=1  // 强制单周期启动（核心！）
                        #pragma HLS UNROLL factor=16  // 按行展开16路，匹配数组分区
                        for (int m = 0; m < curr_st_m; m++) {
                            // 16×16子块内乘累加（核心MAC操作）
                            mac:
                            for (int k = 0; k < K; k++) {
                                #pragma HLS UNROLL factor=16  // 展开16路MAC，匹配DSP并行度
                                #pragma HLS PIPELINE II=1     // MAC流水线：单周期完成1次乘累加
                                // 乘累加：C_block[st_i+i][st_m+m] += A_bram[st_i+i][k] * B_bram[k][st_m+m]
                                C_block[st_i + i][st_m + m] += (DTYPE_OUT)A_bram[st_i + i][k] * (DTYPE_OUT)B_bram[k][st_m + m];
                            }
                        }
                    }
                }
            }

            // -------------------------- 步骤4：将当前C分块写回DDR --------------------------
            write_C_block:
            for (int i = 0; i < N; i++) {
                #pragma HLS PIPELINE II=1  // 流水线：每周期写1个数据，匹配计算吞吐
                #pragma HLS UNROLL factor=8  // 展开8路，提升写回速度
                for (int m = 0; m < curr_block_m; m++) {
                    // C矩阵行优先存储：C[i][m+b_col] = C_block[i][m]
                    C[i * M + (m + b_col)] = C_block[i][m];
                }
            }
        }

    }
}
