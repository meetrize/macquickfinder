# 引导式流程（GWP）— 实施计划

> 设计权威：[ai-guided-workflow-design.md](./ai-guided-workflow-design.md)  
> 复用验收引擎：[ai-task-acceptance-plan.md](./ai-task-acceptance-plan.md)  
> Issue 前缀：`GWP-`  
> 状态：已完成 GWP-01~14（2026-12-23）  
> **后续**：Phase 2（可观测性）✅ GWP-15~19 → [ai-guided-workflow-observability-plan.md](./ai-guided-workflow-observability-plan.md)；Phase 3（手动流转）→ [ai-guided-workflow-manual-advance-design.md](./ai-guided-workflow-manual-advance-design.md) · [ai-guided-workflow-manual-advance-plan.md](./ai-guided-workflow-manual-advance-plan.md)（GWP-20+）

---

## 目标

在 AI 面板增加任务模式 **「流程」**（`AIChatMode.workflow`）：发送后强制规划 → 节点图展示 → 逐步验证变色 → 成功流程可固化到 **流程规则库**；相似任务优先命中规则库，亦可在线重分析。

## 非目标（本计划范围外）

- 通用 BPM / 多 Agent 编排器  
- 规则库云同步  
- 向量语义检索（GWP-12 仅预留接口说明）  
- 替换普通模式的被动 TAP

---

## Issue 索引

```
P1  模式与强制验收     GWP-01 → GWP-02 → GWP-03
P2  Schema 与规划       GWP-04 → GWP-05 → GWP-06
P3  节点图 UI           GWP-07 → GWP-08
P4  规则库与设置        GWP-09 → GWP-10 → GWP-11
P5  相似检索与打磨      GWP-12 → GWP-13 → GWP-14
```

完成一项勾选一项；实现时遵循 `.cursor/rules/ai-guided-workflow-plan.mdc`。  
**GWP-01~14 已全部完成。** Phase 2（GWP-15~19）已完成。新工作请打开 Phase 3 计划，从 **GWP-20** 起做。

---

## P1 — 模式与强制验收

### GWP-01 任务模式「流程」

- [x] `AIChatMode` 增加 `workflow`（title/subtitle/systemImage/preferredSlot）  
- [x] i18n：`ai.mode.workflow` + 副标题；`compile_localizations.sh` + `L10n` + `L10nTests`  
- [x] 模式选择器展示；`AppPreferences.AI.lastChatMode` 可持久化  
- [x] `AIModeAdvisor`：交付类启发式建议切换到 `workflow`（不静默劫持）

### GWP-02 流程模式强制验收

- [x] `AIChatMode.workflow` 下发送：即使全局 `taskAcceptanceEnabled == false`，本次 Run 仍走验收  
- [x] 偏好说明文案：设置 → 任务验收区补充「流程模式始终验收」  
- [x] 会话级 `activeGuidedWorkflowRun`（或等价）与现有 `activeAcceptancePlan` 生命周期对齐：清会话 / 关面板可取消

### GWP-03 测试与安装

- [x] 模式枚举 / Advisor 单测  
- [x] `./build_install.sh`

---

## P2 — Schema 与规划管线

### GWP-04 数据模型

- [x] `AIWorkflowDefinition` / `AIWorkflowNode` / `AIWorkflowEdge` / 节点状态枚举  
- [x] `AIGuidedWorkflowRun`（状态机：planning → … → completed）  
- [x] 与 `AITaskAcceptancePlan` 的投影/同步策略（文档 + 代码注释写清）  
- [x] `schemaVersion`；非法 JSON 可诊断错误

### GWP-05 在线拆解

- [x] 规划专用 prompt：词汇表 + 只输出 JSON + 节点数约束  
- [x] `AIWorkflowPlanner`：调用 `completeOnce`（或流式后解析）→ 校验 Schema → 一次重试 → 降级内置模板  
- [x] 流程模式发送路径：先 planning，再进入 awaiting_user_confirm（或自动开始偏好）

### GWP-06 逐步推进

- [x] 按 `dependsOn` 解锁 `ready`；v1 串行执行  
- [x] 本机动作结果更新当前节点；复用 Checks / Judge / Vision / repair·advance·synthesize  
- [x] 禁止未通过 required 节点时 synthesize 收工  
- [x] 单测：依赖解锁、失败不整图重置、轮次耗尽

---

## P3 — 节点图 UI

### GWP-07 进度视图

- [x] `AIGuidedWorkflowProgressView`：节点 + 连线；状态色 / Symbol  
- [x] 窄宽垂直降级；底部 goal + round + 来源标签  
- [x] 点击节点看证据摘要；`human_gate` 确认按钮  
- [x] 流程模式挂载此视图；普通 TAP 保持现有清单或 compact

### GWP-08 规划确认卡

- [x] 草案预览 +「按此执行 / 重新在线分析」  
- [x] i18n 全文案；`compile_localizations` + L10nTests  
- [x] `./build_install.sh`

---

## P4 — 流程规则库与设置

### GWP-09 存储与 Store

- [x] `AIWorkflowRule` + `AIWorkflowRuleStore`（Application Support JSON）  
- [x] 内置只读规则（可从现有 TAP templates 映射若干 `taskFamily`）  
- [x] API：list / get / upsert / setEnabled / delete / importFromRun

### GWP-10 固化与采用

- [x] Run 成功提示保存；偏好 `workflowAutoSaveOnSuccess`  
- [x] 规划阶段：`workflowPreferRuleLibrary` 时先检索再决定是否调用 LLM  
- [x] 「另存 / 更新已有」冲突处理

### GWP-11 设置页管理

- [x] AI 设置侧栏「流程规则库」：列表、启用、删除、详情预览、从成功 Run 导入  
- [x] 相关偏好开关  
- [x] i18n + 单测 + `./build_install.sh`

---

## P5 — 相似检索与收尾

### GWP-12 指纹检索

- [x] `TaskFingerprint` + Jaccard / family 排序  
- [x] 多候选时 UI 可切换  
- [x] 文档注明 v2 可接向量；本 Issue 不做嵌入模型

### GWP-13 历史 Run 快照

- [x] 成功/失败 Run 摘要可回看（最小：最近 N 条，供导入规则）  
- [x] 与会话消息的关联 id（可选）

### GWP-14 文档、回归、安装

- [x] 更新 `ai-assistant-design.md` § 任务模式 / TAP 交叉引用  
- [x] 更新 `ai-assistant-plan.md` 索引  
- [x] 端到端手测清单（见下）  
- [x] `./build_install.sh`

---

## 手测清单（GWP-14）

1. 选「流程」，提示「做一个本地 HTML 展示页」→ 出现规划草案 → 执行后节点依次变色 → 未 open 不能收工。  
2. 页内错误文案 → 当前节点红 → repair → 通过后变绿。  
3. 成功后保存规则 → 设置页可见 → 第二次相似提示命中规则库（可不经 LLM 规划）。  
4. 选「重新在线分析」可忽略规则。  
5. 普通「对话」模式仍可闲聊；被动 TAP 行为不回归。  
6. 窄 AI 面板节点图可垂直阅读。

---

## 依赖关系

```text
GWP-01 ─┬─► GWP-02 ─► GWP-03
        └─► GWP-04 ─► GWP-05 ─► GWP-06 ─► GWP-07 ─► GWP-08
                         │
                         └─► GWP-09 ─► GWP-10 ─► GWP-11 ─► GWP-12 ─► GWP-13 ─► GWP-14
```

P1 可与 GWP-04 前期并行；规则库（P4）依赖定义模型（GWP-04），但可在图 UI（P3）之后再做完整设置页。
