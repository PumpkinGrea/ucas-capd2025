#include <stdio.h>
#include <time.h>
#include <stdint.h>

// 配置测试规模
#define TEST_ITERATIONS 1000000  // 100w次迭代
#define TEST_VALUE 0xAAAAAAAA      // 测试用固定值

int main() {
    uint64_t a = TEST_VALUE;
    uint64_t b = ~TEST_VALUE;
    uint64_t result = 0;
    clock_t start, end;
    double elapsed_time;

    // 开始计时
    start = clock();

    // 核心位运算循环（混合基础位操作）
    for (uint64_t i = 0; i < TEST_ITERATIONS; i++) {
        result ^= (a & b) | (a << 1) | (b >> 2);
        a ^= result;
        b = ~a;
    }

    // 结束计时
    end = clock();
    elapsed_time = (double)(end - start) / CLOCKS_PER_SEC;

    // 输出结果（避免编译器优化掉循环）
    printf("=== 基础位运算基准测试 ===\n");
    printf("迭代次数: %llu\n", (unsigned long long)TEST_ITERATIONS);
    printf("耗时: %.4f 秒\n", elapsed_time);
    printf("吞吐量: %.2f 操作/秒\n", TEST_ITERATIONS / elapsed_time);
    printf("最终结果（防优化）: 0x%llX\n", (unsigned long long)result);

    return 0;
}