#include <stdio.h>
#include <time.h>
#include <stdint.h>

#define TEST_ITERATIONS 500000  // 50w次迭代
#define TEST_DATA 0x123456789ABCDEF0

// 方法1：暴力遍历每一位统计1的个数
static inline uint8_t count_bits_brute(uint64_t num) {
    uint8_t count = 0;
    while (num) {
        count += num & 1;
        num >>= 1;
    }
    return count;
}

// 方法2：快速算法（分治统计，效率更高）
static inline uint8_t count_bits_fast(uint64_t num) {
    num = num - ((num >> 1) & 0x5555555555555555);
    num = (num & 0x3333333333333333) + ((num >> 2) & 0x3333333333333333);
    num = (num + (num >> 4)) & 0x0F0F0F0F0F0F0F0F;
    num = num + (num >> 8);
    num = num + (num >> 16);
    num = num + (num >> 32);
    return num & 0x7F;
}

int main() {
    uint64_t test_num = TEST_DATA;
    uint64_t total_count = 0;
    clock_t start, end;
    double time_brute, time_fast;

    // 测试暴力法
    start = clock();
    for (uint64_t i = 0; i < TEST_ITERATIONS; i++) {
        total_count += count_bits_brute(test_num + i);
    }
    end = clock();
    time_brute = (double)(end - start) / CLOCKS_PER_SEC;

    // 测试快速法
    start = clock();
    for (uint64_t i = 0; i < TEST_ITERATIONS; i++) {
        total_count += count_bits_fast(test_num + i);
    }
    end = clock();
    time_fast = (double)(end - start) / CLOCKS_PER_SEC;

    // 输出结果
    printf("=== 位统计（汉明重量）基准测试 ===\n");
    printf("迭代次数: %llu\n", (unsigned long long)TEST_ITERATIONS);
    printf("暴力遍历法耗时: %.4f 秒 | 吞吐量: %.2f 次/秒\n", 
           time_brute, TEST_ITERATIONS / time_brute);
    printf("快速分治法耗时: %.4f 秒 | 吞吐量: %.2f 次/秒\n", 
           time_fast, TEST_ITERATIONS / time_fast);
    printf("加速比: %.2f 倍\n", time_brute / time_fast);
    printf("总计数（防优化）: %llu\n", (unsigned long long)total_count);

    return 0;
}