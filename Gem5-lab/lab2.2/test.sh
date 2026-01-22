#!/bin/bash
# 每次修改配置参数进行测试，注意每次测试后将输出文件进行改名，防止下一次测试输出覆盖掉
# 配置基础路径
GEM5_ROOT="/workspaces/gem5-lab"
GEM5_OPT="${GEM5_ROOT}/build/X86/gem5.opt"
SE_SCRIPT="./my_se.py"

# 定义三个基准程序
BENCHMARKS=(
    "./bin/bit_bench1"
    "./bin/bit_bench2"
    "./bin/bit_bench3"
)

ISSUE_WIDTH=8
NUM_CPUS=4

# 结果保存目录
RESULT_ROOT="./gem5_results"
mkdir -p ${RESULT_ROOT}

# 循环执行每个基准程序
for idx in "${!BENCHMARKS[@]}"; do
    bench_num=$((idx + 1))
    bench_path="${BENCHMARKS[$idx]}"
    bench_name=$(basename ${bench_path})
    save_dir="${RESULT_ROOT}/${bench_name}"
    mkdir -p ${save_dir}

    echo "========================================"
    echo "开始执行第${bench_num}个基准程序：${bench_name} (num_cpus=${NUM_CPUS})"
    echo "========================================"


    ${GEM5_OPT} ${SE_SCRIPT} \
--cmd ${bench_path} \
--cpu-type O3CPU \
--num-cpus ${NUM_CPUS} \
--mem-size 512MB \
--mem-type DDR3_1600_8x8 \
--caches \
--l1d_size 64kB \
--l1i_size 32kB \
--sys-clock 1GHz \
--cpu-clock 1GHz \
--issue-width ${ISSUE_WIDTH} \
--l2cache \
--l2_size 16MB \
--l2_assoc 8

    # 严格校验：仅当stats.txt存在时才判定执行成功
    if [ -d "./m5out" ] && [ -f "./m5out/stats.txt" ]; then
        # 保存核心文件
        cp "./m5out/stats.txt" "${save_dir}/${bench_name}_stats.txt"
        cp "./m5out/simout" "${save_dir}/${bench_name}_print.out" 2>/dev/null
        cp "./m5out/config.ini" "${save_dir}/${bench_name}_config.ini" 2>/dev/null
        echo "✅ ${bench_name}执行成功！已保存stats.txt/print.out/config.ini"
        
        # 清空m5out避免干扰
        rm -rf ./m5out/*
    else
        echo "❌ ${bench_name}执行失败！未生成有效stats.txt"
        rm -rf ./m5out/*
    fi

    echo -e "\n----------------------------------------\n"
done

echo "🎉 所有基准程序执行完成！结果保存在：${RESULT_ROOT}"