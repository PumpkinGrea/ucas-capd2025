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

#include "mem/cache/replacement_policies/nmru_rp.hh"

#include <cassert>
#include <memory>
#include <random>  // 新增：用于随机选择

#include "params/NMRURP.hh"
#include "sim/cur_tick.hh"

namespace gem5
{

namespace replacement_policy
{

NMRU::NMRU(const Params &p)
  : Base(p),
    // 新增：初始化随机数生成器（固定种子确保可复现）
    rng(std::mt19937(12345)) 
{
}

void
NMRU::invalidate(const std::shared_ptr<ReplacementData>& replacement_data)
{
    std::static_pointer_cast<NMRUReplData>(
        replacement_data)->lastTouchTick = Tick(0);
}

void
NMRU::touch(const std::shared_ptr<ReplacementData>& replacement_data) const
{
    std::static_pointer_cast<NMRUReplData>(
        replacement_data)->lastTouchTick = curTick();
}

void
NMRU::reset(const std::shared_ptr<ReplacementData>& replacement_data) const
{
    std::static_pointer_cast<NMRUReplData>(
        replacement_data)->lastTouchTick = curTick();
}

ReplaceableEntry*
NMRU::getVictim(const ReplacementCandidates& candidates) const
{
    assert(candidates.size() > 0);

    // ===== 真正的NMRU核心逻辑 =====
    // 1. 分离候选集：MRU（最近使用） + 非MRU组
    ReplaceableEntry* mru_entry = candidates[0];
    std::vector<ReplaceableEntry*> non_mru_candidates;

    // 遍历所有候选，找到MRU并收集非MRU条目
    for (const auto& candidate : candidates) {
        Tick candidate_tick = std::static_pointer_cast<NMRUReplData>(
            candidate->replacementData)->lastTouchTick;
        Tick mru_tick = std::static_pointer_cast<NMRUReplData>(
            mru_entry->replacementData)->lastTouchTick;

        // 更新MRU条目
        if (candidate_tick > mru_tick) {
            mru_entry = candidate;
        }
    }

    // 收集所有非MRU条目（核心：排除最近使用的）
    for (const auto& candidate : candidates) {
        if (candidate != mru_entry) {
            non_mru_candidates.push_back(candidate);
        }
    }

    // 2. 核心差异：从非MRU组中**随机选择**牺牲者（而非选最久未用）
    ReplaceableEntry* victim = nullptr;
    if (!non_mru_candidates.empty()) {
        // 随机选一个非MRU条目（NMRU的核心）
        std::uniform_int_distribution<int> dist(0, non_mru_candidates.size() - 1);
        victim = non_mru_candidates[dist(rng)];
    } else {
        // 极端情况：只有1个候选，只能选MRU
        victim = mru_entry;
    }

    return victim;
}

std::shared_ptr<ReplacementData>
NMRU::instantiateEntry()
{
    return std::shared_ptr<ReplacementData>(new NMRUReplData());
}

} // namespace replacement_policy
} // namespace gem5