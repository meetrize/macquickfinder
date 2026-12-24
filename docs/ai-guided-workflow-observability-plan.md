# 引导式流程 — 可观测性与验收对齐 — 实施计划

> 设计权威：[ai-guided-workflow-observability-design.md](./ai-guided-workflow-observability-design.md)  
> v1（已完成）：[ai-guided-workflow-plan.md](./ai-guided-workflow-plan.md) GWP-01~14  
> TAP：[ai-task-acceptance-plan.md](./ai-task-acceptance-plan.md)  
> Issue 前缀：`GWP-`（自 **GWP-15**）  
> 状态：已完成 GWP-15~19（2026-12-24）  
> **后续**：Phase 3（手动流转）→ [ai-guided-workflow-manual-advance-design.md](./ai-guided-workflow-manual-advance-design.md) · [ai-guided-workflow-manual-advance-plan.md](./ai-guided-workflow-manual-advance-plan.md)（GWP-20+）

---

## 目标

1. 纠正 accept / Judge 与任务目标错位（如多页静态站互链）。  
2. 每节点可回放门禁定义、提示词、证据、Judge 结论（Trace）。  
3. 节点详情面板（说明 / 状态 / 结果）。  
4. 失败原因条、强制通过、暂停自动续跑、重跑失败节点。

## 非目标

- 第二套验收判定逻辑  
- 任意 DAG 可视化编辑器  
- 规则库向量检索  

## Issue 索引（必须按序）

```
P6a 验收语义     GWP-15
P6b Trace        GWP-16
P6c 详情面板     GWP-17
P6d 执行控件     GWP-18
P6e 收尾         GWP-19
```

实现时遵循 `.cursor/rules/ai-guided-workflow-plan.mdc`；完成一项勾选一项。

---

## P6a — 验收语义对齐

### GWP-15 目标感知验收与提示注入

- [x] 续跑 / 当前节点执行提示写入节点 `verify.rubric`、`checkIds`、`actionsHint`  
- [x] Judge user/system 注入 **goal + 当前节点 rubric**；按 `taskFamily` 区分静态 HTML 交付 vs 数据可视化（后者保留 has_data 严规则）  
- [x] 规划 prompt / 内置 `webLocalHTML`：多页+互链类目标要求可验证手段（多文件存在 + 链接检查或 shell/`open` 多页），避免「仅 open 首页 + 图表 Judge」  
- [x] 扩展或组合 Check（优先注册表）：多页 `file_exists`；互链可用 shell/内容探测类 check（若已有能力则接线，勿重复造协议）  
- [x] 单测：rubric 出现在 prompt 构建；静态站族 Judge 输入含 rubric；模板 accept 文案更新  
- [ ] 手测：三页静态站提示词，验收不再无证据死循环（Check 通过或 Judge 在证据充分时 complete）（随 GWP-19）

---

## P6b — 节点 Trace

### GWP-16 `AIWorkflowNodeTrace` 写入

- [x] 模型：`AIWorkflowNodeTrace` + `AIGuidedWorkflowRun.traces`  
- [x] 规划确认时写入门禁快照；发送本步 prompt / 助手结束 / Check / Judge / 强制通过时更新  
- [x] 字段截断策略（prompt / excerpt 上限）  
- [x] 单测：模拟一轮后 traces[accept] 含 judgeReason 或 checkResults  
- [x] 可选：Run 快照附带 traces 摘要（不阻塞主路径）

---

## P6c — 节点详情面板

### GWP-17 Popover / 展开卡

- [x] `AIGuidedWorkflowProgressView`：点击节点钉住详情；悬停可短摘要  
- [x] 三区：**说明**（门禁白话 + rubric + 提示结构 / wire）· **状态** · **结果**（证据 / Judge / 复制）  
- [x] 窄宽下方展开；失败节点默认可打开详情  
- [x] i18n（xcstrings → `compile_localizations.sh` → L10n → L10nTests）  
- [x] 取代仅 `.help(kind · status)` 的不可观测状态

---

## P6d — 执行控件

### GWP-18 失败条 / 强制通过 / 暂停 / 重跑

- [x] 进度卡底部失败原因条（`lastJudgeReason` 或 check detail）  
- [x] **强制通过本步**（确认后 passed + forcePassed + 解锁下游）  
- [x] **暂停自动续跑** + **继续**；Run 级 flag  
- [x] **重跑失败节点**（下游重置，上游保持）  
- [x] 含强制通过的 Run 保存规则时警示文案  
- [x] i18n + 相关单测

---

## P6e — 文档、回归、安装

### GWP-19 收尾

- [x] 更新本设计/计划勾选；交叉引用 assistant / TAP 文档如有偏差则修正  
- [x] 手测清单：单测覆盖关键路径（三页 href 验收、Trace、强制通过/暂停）；UI 手测见下方（安装后建议点验）  
- [x] `./build_install.sh`

---

## 手测清单（GWP-19）

1. **三页静态站**：流程模式执行 → 验收能在合理证据下通过，或失败时详情可见 Judge reason（不再静默 6 轮空转）。  
2. **点验收节点**：说明区可见 rubric；结果区可见 wire 摘要或 Judge 原文。  
3. **强制通过**：红节点可强制绿并继续下游；保存规则有警示。  
4. **暂停**：打开暂停后不自动 continue；点继续恢复。  
5. **图表类 HTML**（若有）：has_data / Vision 路径不回归变假绿。  
6. 普通对话模式 + 被动 TAP 不回归。

---

## 依赖关系

```text
GWP-15 ─► GWP-16 ─► GWP-17 ─► GWP-18 ─► GWP-19
```

GWP-16 可与 GWP-15 后半并行动手，但 **合入顺序仍建议 15→16**（详情面板依赖 Trace 字段）。  
GWP-17 强依赖 GWP-16；GWP-18 可与 GWP-17 部分并行（失败条可先读 Trace）。
