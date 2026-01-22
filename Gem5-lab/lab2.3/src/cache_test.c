#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <time.h>

// 核心配置（按需调整，对应缓存大小）
#define CACHE_SIZE_KB 256          // 目标缓存大小（KB）
#define ARRAY_SIZE (CACHE_SIZE_KB * 1024 * 4)  // 4倍缓存大小，制造替换压力
#define ITERATIONS 1000000         // 迭代次数

// 全局数组（避免编译器优化）
volatile uint8_t data[ARRAY_SIZE];
uint64_t sum = 0;

int main() {
    printf("=== 极简缓存策略测试 (LRU vs NMRU) ===\n");
    printf("缓存大小: %dKB | 测试数组: %luKB | 迭代次数: %d\n",
           CACHE_SIZE_KB, (unsigned long)ARRAY_SIZE/1024, ITERATIONS);

    // 1. 初始化数据
    srand(time(NULL));
    for (int i = 0; i < ARRAY_SIZE; i++) {
        data[i] = rand() % 256;
    }

    // 2. 预热缓存（填充前半部分）
    for (int i = 0; i < ARRAY_SIZE/2; i += 64) { // 按缓存行步长访问
        sum += data[i];
    }

    // 3. 核心测试：交替访问新旧数据（触发替换）
    clock_t start = clock();
    for (int i = 0; i < ITERATIONS; i++) {
        // 访问旧数据（缓存中）+ 新数据（触发替换）
        sum += data[(i*64) % (ARRAY_SIZE/2)];    // 旧数据（前半区）
        sum += data[ARRAY_SIZE/2 + (i*64) % (ARRAY_SIZE/2)]; // 新数据（后半区）
    }
    clock_t end = clock();

    // 4. 结果输出
    printf("测试完成！总耗时: %.2f秒 | sum: %lu\n",
           (double)(end-start)/CLOCKS_PER_SEC, sum);
    return 0;
}