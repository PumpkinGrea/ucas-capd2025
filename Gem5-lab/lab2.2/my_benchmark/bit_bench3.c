#include <stdio.h>
#include <time.h>
#include <stdint.h>

#define TEST_ITERATIONS 800000  // 80w次迭代
// 模拟寄存器位域定义（示例：0-7位=状态位，8-15位=配置位，16-31位=数据位）
#define STATUS_MASK 0x000000FF
#define CONFIG_MASK 0x0000FF00
#define DATA_MASK   0x00FF0000
#define STATUS_SHIFT 0
#define CONFIG_SHIFT 8
#define DATA_SHIFT   16

// 提取指定位域
static inline uint32_t extract_field(uint32_t reg, uint32_t mask, uint8_t shift) {
    return (reg & mask) >> shift;
}

// 设置指定位域
static inline uint32_t set_field(uint32_t reg, uint32_t mask, uint8_t shift, uint32_t value) {
    return (reg & ~mask) | ((value << shift) & mask);
}

int main() {
    uint32_t reg = 0x12345678;
    uint32_t status, config, data;
    clock_t start, end;
    double elapsed_time;

    // 开始计时
    start = clock();

    // 核心掩码操作循环
    for (uint64_t i = 0; i < TEST_ITERATIONS; i++) {
        // 提取位域
        status = extract_field(reg, STATUS_MASK, STATUS_SHIFT);
        config = extract_field(reg, CONFIG_MASK, CONFIG_SHIFT);
        data   = extract_field(reg, DATA_MASK,   DATA_SHIFT);
        
        // 修改并设置位域
        status ^= i & 0xFF;
        config = (config + 1) & 0xFF;
        data = (data * 3) & 0xFF;
        
        reg = set_field(reg, STATUS_MASK, STATUS_SHIFT, status);
        reg = set_field(reg, CONFIG_MASK, CONFIG_SHIFT, config);
        reg = set_field(reg, DATA_MASK,   DATA_SHIFT,   data);
    }

    // 结束计时
    end = clock();
    elapsed_time = (double)(end - start) / CLOCKS_PER_SEC;

    // 输出结果
    printf("=== 位掩码批量操作基准测试 ===\n");
    printf("迭代次数: %llu\n", (unsigned long long)TEST_ITERATIONS);
    printf("耗时: %.4f 秒\n", elapsed_time);
    printf("吞吐量: %.2f 掩码操作/秒\n", TEST_ITERATIONS / elapsed_time);
    printf("最终寄存器值: 0x%08X\n", reg);

    return 0;
}