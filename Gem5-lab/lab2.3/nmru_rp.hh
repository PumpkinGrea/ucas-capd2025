/**
 * Copyright (c) 2018-2020 Inria
 * All rights reserved.
 *
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions are
 * met: redistributions of source code must retain the above copyright
 * notice, this list of conditions and the following disclaimer;
 * redistributions in binary form must reproduce the above copyright
 * notice, this list of conditions and the following disclaimer in the
 * documentation and/or other materials provided with the distribution;
 * neither the name of the copyright holders nor the names of its
 * contributors may be used to endorse or promote products derived from
 * this software without specific prior written permission.
 *
 * THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
 * "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
 * LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
 * A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
 * OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
 * SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
 * LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
 * DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
 * THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
 * (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
 * OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 */

/**
 * @file
 * Declaration of a Not Most Recently Used replacement policy.
 * The victim is randomly selected from entries except the most recently used one.
 * （修正：从非最近使用的条目中随机选择牺牲者，而非选最久未用）
 */

#ifndef __MEM_CACHE_REPLACEMENT_POLICIES_NMRU_RP_HH__
#define __MEM_CACHE_REPLACEMENT_POLICIES_NMRU_RP_HH__

// 新增：引入随机数相关头文件
#include <random>
// 新增：引入vector容器（用于存储非MRU候选集）
#include <vector>

#include "mem/cache/replacement_policies/base.hh"

namespace gem5
{

struct NMRURPParams;

namespace replacement_policy
{

class NMRU : public Base
{
  protected:
    /** NMRU-specific implementation of replacement data (复用LRU的结构) */
    struct NMRUReplData : ReplacementData
    {
        /** Tick on which the entry was last touched. */
        Tick lastTouchTick;

        /**
         * Default constructor. Invalidate data.
         */
        NMRUReplData() : lastTouchTick(0) {}
    };

    /**
     * 新增：随机数生成器（用于从非MRU候选集中随机选择牺牲者）
     * mt19937是高性能的伪随机数生成器，确保替换策略的随机性
     */
    mutable std::mt19937 rng;

  public:
    typedef NMRURPParams Params;
    NMRU(const Params &p);
    ~NMRU() = default;

    /**
     * 复用LRU的 invalidate 逻辑：重置最后访问时间戳
     */
    void invalidate(const std::shared_ptr<ReplacementData>& replacement_data)
                                                                    override;

    /**
     * 复用LRU的 touch 逻辑：更新最后访问时间戳为当前tick
     */
    void touch(const std::shared_ptr<ReplacementData>& replacement_data) const
                                                                     override;

    /**
     * 复用LRU的 reset 逻辑：设置最后访问时间戳为当前tick
     */
    void reset(const std::shared_ptr<ReplacementData>& replacement_data) const
                                                                     override;

    /**
     * NMRU核心逻辑：
     * 1. 找到最近使用的条目（MRU）
     * 2. 从所有非MRU条目中**随机选择**一个作为牺牲者
     */
    ReplaceableEntry* getVictim(const ReplacementCandidates& candidates) const
                                                                     override;

    /**
     * 实例化替换数据（复用LRU的结构）
     */
    std::shared_ptr<ReplacementData> instantiateEntry() override;
};

} // namespace replacement_policy
} // namespace gem5

#endif // __MEM_CACHE_REPLACEMENT_POLICIES_NMRU_RP_HH__