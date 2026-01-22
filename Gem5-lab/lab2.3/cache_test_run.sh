#!/bin/bash

# 执行LRU策略测试
./../build/X86/gem5.opt --outdir=results/lru ../configs/deprecated/example/se.py \
--cmd=bin/cache_test --cpu-type=TimingSimpleCPU \
--l1d_size=64kB --l1d_assoc=2 --l2cache --l2_size=256kB --l2_assoc=8 \
--l2-replacement-policy=LRURP

# 执行NMRU策略测试
./../build/X86/gem5.opt --outdir=results/nmru ../configs/deprecated/example/se.py \
--cmd=bin/cache_test --cpu-type=TimingSimpleCPU \
--l1d_size=64kB --l1d_assoc=2 --l2cache --l2_size=256kB --l2_assoc=8 \
--l2-replacement-policy=NMRURP

echo "两条命令执行完成！结果分别在 results/lru 和 results/nmru 目录"