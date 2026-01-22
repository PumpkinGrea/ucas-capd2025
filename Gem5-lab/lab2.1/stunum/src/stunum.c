#include <stdio.h>
#include <stdlib.h>  // 用于atoll函数解析字符串为数字

// 简化版质因数分解函数（无math库依赖）
void primeFactorization(unsigned long long num) {
    unsigned long long temp = num;
    printf("%llu = ", num);

    // 处理因数2（偶数）
    while (temp % 2 == 0) {
        printf("2 ");
        temp /= 2;
        if (temp > 1) printf("× ");
    }

    // 处理奇数因数（从3开始，步长2），用i*i <= temp替代sqrt(temp)
    for (unsigned long long i = 3; i * i <= temp; i += 2) {
        while (temp % i == 0) {
            printf("%llu ", i);
            temp /= i;
            if (temp > 1) printf("× ");
        }
    }

    // 剩余大于1的数本身是质数
    if (temp > 1) {
        printf("%llu", temp);
    }
}

int main(int argc, char *argv[]) {  // 新增argc和argv接收命令行参数
    unsigned long long inputNum;
    // 默认值（可根据需要修改）
    const unsigned long long DEFAULT_NUM = 780282310805202; //202508013282087

    // 解析命令行参数
    if (argc > 1) {
        // 将字符串参数转换为unsigned long long（atoll返回long long，需强转）
        long long temp = atoll(argv[1]);
        // 校验参数合法性
        if (temp < 2 || (unsigned long long)temp != temp) {
            printf("错误：传入的参数必须是≥2的正整数！\n");
            printf("使用示例：%s 123456\n", argv[0]);
            printf("未传入参数时，默认分解数字：%llu\n", DEFAULT_NUM);
            return 1;
        }
        inputNum = (unsigned long long)temp;
        printf("正在分解命令行传入的数字：%llu\n", inputNum);
    } else {
        // 未传入参数，使用默认值
        inputNum = DEFAULT_NUM;
        printf("未传入参数，使用默认数字：%llu\n", inputNum);
    }

    // 调用分解函数
    primeFactorization(inputNum);
    printf("\n");
    return 0;
}