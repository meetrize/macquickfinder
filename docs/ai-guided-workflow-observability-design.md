# 引导式流程 — 可观测性与验收对齐（GWP Phase 2）

> 状态：已实施（GWP-15~19，2026-12-24）；**2026-12-24 热修**：`judge_unavailable` 假失败（预览页文弱 / shell 互链无 `href=` 字面量 / Judge 超时硬失败）  
> 前提：GWP-01~14 已完成（模式 / 规划 / 节点图 / 规则库）  
> 触发：静态多页站点等任务在「验收收工」节点反复 Judge `missing`，用户无法看见门禁定义、提示词与判定原文  
> 设计权威（v1）：[ai-guided-workflow-design.md](./ai-guided-workflow-design.md)  
> 本阶段计划：[ai-guided-workflow-observability-plan.md](./ai-guided-workflow-observability-plan.md)  
> 验收引擎（仍复用）：[ai-task-acceptance-plan.md](./ai-task-acceptance-plan.md)

---

## 1. 结论

**v1 节点图能变色，但不能解释「为何绿 / 为何红」。**  
设计文档 §8.2 已要求「点击节点展开证据」，实现上仅有 `.help(kind · status)`，且 **accept 节点的 Judge 语义偏 html 图表模板**，与「三页互链」等目标错位，导致假失败循环。

本阶段目标：

1. **验收与目标对齐** — 减少错误 repair 轮次。  
2. **节点 Trace** — 每步可回放：门禁定义、发出的提示、本机证据、Judge 结论。  
3. **节点详情面板** — 悬停摘要 + 点击钉住；说明 / 状态 / 结果三层。  
4. **执行可控** — 失败原因条、强制通过、暂停自动续跑、重跑失败节点。

**非目标：** 通用 BPM 编辑器、第二套验收引擎、向量规则检索、云同步。

---

## 2. 问题根因（已复现场景）

提示词示例：当前目录三页静态站（`index` / `about` / `gallery` + `styles.css`），open 首页并检查互链。

| 现象 | 原因 |
|------|------|
| 分析 / 编码 / 预览变绿，验收长期红 | 前三步靠 `verify.none` / `file_exists` / `open_*`；accept 走 `judge_vision_optional` |
| Judge 反复 `missing` | TAP Judge system 规则面向「有数据图表 / has_data」，未携带节点 `rubric`，且证据常为**单次 open 首页** |
| 用户无法调试 | UI 不展示 verify 规格、续跑 wire 提示、Judge JSON / reason |
| 6 轮仍失败 | repair 证据形态不变 → 再 Judge → 再 missing |

结论：**门禁语义错位 + 证据不足 + 不可观测** 三者叠加；优先修语义，再补 Trace/UI，再补人工收口控件。

---

## 3. 命名与范围

| 概念 | 代码 / 文档 | 中文 UI |
|------|-------------|---------|
| Phase 2 | GWP Observability | （文档）可观测性与验收对齐 |
| 节点轨迹 | `AIWorkflowNodeTrace` | 节点详情内「结果」 |
| 详情面板 | Node Detail Popover | 节点详情 |
| 强制通过 | force-pass node | 强制通过本步 |
| 暂停续跑 | pause auto-continue | 暂停自动续跑 |

Issue 前缀仍为 **`GWP-`**，编号自 **GWP-15** 起；不新造产品模式名。

---

## 4. 落地顺序（产品优先级）

```text
① 验收语义对齐  →  ② 节点 Trace 落库  →  ③ 详情面板 UI  →  ④ 强制通过 / 暂停 / 失败条
```

与用户约定一致：先减少假失败，再让人「看得见」，最后给调试与人工收口。

---

## 5. 验收语义对齐

### 5.1 原则

- **仍扩展 TAP，不另造判定器。** Check / Judge / Vision / repair 路径不变。  
- **节点 `verify.rubric` 必须进入：**  
  - 续跑 / 当前节点执行提示（`guidedWorkflowContinuePrompt` 等）  
  - Judge 的 user（或 system 附录）提示  
- **证据要匹配目标：** 「多页互链」不能只靠单页 `page_text` + 图表型 Judge。

### 5.2 `web_local_html` / 静态多页

对「多 HTML + 互链」类 goal（启发式或规划显式）：

| 手段 | 说明 |
|------|------|
| 确定性 check（优先） | 例如 `file_exists` 覆盖约定文件名；新增或组合 shell/文件内容类 check（如各页存在相对链接指向其余页）——**优先复用/扩展现有 Check 注册表**，避免 Judge 猜 |
| 多 open / 一次 shell 验收 | 规划/续跑提示明确：accept 节点应 `open` 多页或 `shell` 扫描 `href`；Trace 记录结果 |
| Judge 目标感知 | 若仍走 Judge：注入 **goal + 当前节点 rubric**，去掉「必须看到图表数据才 complete」的默认偏见（图表族任务除外） |

内置模板 `AIWorkflowBuiltinTemplates.webLocalHTML` 的 accept：

- `rubric` 改为可覆盖「交付物存在、预览无错误态、**若目标含多页则互链可验证**」；  
- 规划 prompt 要求：多页站点不要只用「打开首页 + 图表 Judge」。

### 5.3 Judge 改造边界

| 做 | 不做 |
|----|------|
| 传入 `plan.goal`、当前 verifying 节点的 `rubric`、`check` 列表 | 为 GWP 单独写第二套 Judge JSON 协议 |
| 按 `taskFamily` / kind 微调规则（html 静态站 vs html_data_viz） | 删除图表场景的 has_data 逻辑 |
| Judge `reason` / raw JSON 写入 Trace | 无证据时假装 complete |

### 5.4 软通过与轮次

- open 成功 + 无错误态 + **所需文件均存在**，且目标未要求数据可视化时：允许 Check 聚合通过或 Judge 倾向 complete。  
- 连续同一 accept 节点 Judge missing 且证据未变：UI 提示「证据未增加，建议强制通过或调整门禁」（实现见控件节）。

---

## 6. 节点 Trace 模型

### 6.1 `AIWorkflowNodeTrace`

挂在 `AIGuidedWorkflowRun` 上：`traces: [String: AIWorkflowNodeTrace]`（key = nodeId）。

```text
AIWorkflowNodeTrace
  nodeId: String
  updatedAt: Date
  // 门禁快照（规划时拷贝，避免事后改定义对不上）
  verifyType, rubric, checkIds[], actionsHint[]
  // 执行
  lastWirePrompt: String?          // 发给模型的本步提示（可截断存储上限）
  lastAssistantExcerpt: String?    // 回复摘要
  relatedMessageIDs: [UUID]        // 关联会话消息
  // 证据与判定
  lastCheckResults: [{ checkId, verdict, detail }]
  lastEvidenceExcerpt: String?     // page_text / shell 摘要
  lastJudgeStatus: complete|missing|unavailable|nil
  lastJudgeReason: String?
  lastJudgeRawJSON: String?        // 可选，调试用
  forcePassed: Bool                // 是否人工强制通过
```

存储上限：单字段建议截断（如 prompt 4k、excerpt 2k），避免会话膨胀；完整原文仍可在关联 message 中查看。

### 6.2 写入时机

| 事件 | 写入 |
|------|------|
| 规划确认 / 开始执行 | 初始化各节点门禁快照 |
| 发送本节点 continue / start prompt | `lastWirePrompt` |
| 助手回合结束 | `lastAssistantExcerpt` + message id |
| Check 评估 | `lastCheckResults` + evidence excerpt |
| Judge 返回 | status / reason / raw |
| 强制通过 | `forcePassed = true`，节点 status=passed |

Run 快照（GWP-13）可选附带 traces 摘要，便于「从历史导入」时回看。

---

## 6.5 AI 对话内展示形态（侧栏统一）

对话面板内与「引导 / 验收过程」相关的 UI 形态盘点：

| 形态 | 触发 | 展示位置（现规则） |
|------|------|-------------------|
| 引导式流程节点图 | `activeGuidedWorkflowRun` | **右侧引导侧栏** `AIGuidanceSidebar` |
| 任务验收 TAP 清单 | `activeAcceptancePlan` 且无流程 Run | **同一侧栏**（与流程互斥，流程优先） |
| 模式 / 技能 / 深度检索建议 | 发送前 Advisor | 对话区横幅（非过程验收） |
| 错误 / 警告 / Toast | 各类失败提示 | 对话区 / 浮层 |
| 联网检索状态 | 流式中 | 助手气泡内 |
| meofind-actions 勾选 | 助手回复含 actions | 气泡下方 |
| 进程管理器 | 工具栏 | Sheet |

侧栏行为：可拖边缘改宽、可折叠（双击分隔条）、内容溢出竖向滚动；宽度/折叠/强制显示写入 `AppPreferences.AI.guidanceSidebar*`。  
流程 Run 与 TAP Plan **随 `AIChatSession` 持久化**；切换历史会话会恢复侧栏内容。顶栏提供「引导侧栏」开关：全新对话也可手动打开（空态说明）。

## 7. 节点详情面板（UI）

### 7.1 交互

- **悬停**：短延迟后显示轻量摘要（状态 + rubric 一行 + 最近失败 reason）。  
- **点击**：钉住 Popover（或面板内展开卡），不因鼠标移出立刻消失。  
- 窄宽：Popover 改为下方展开，避免裁切。

### 7.2 面板三区（用户要求对齐）

1. **说明（默认首页）**  
   - 节点 title / kind  
   - 验收类型白话（「确定性检查」「AI 短轮判定」「需人工确认」）  
   - `rubric`、`checkIds`、`actionsHint`、`dependsOn`  
   - 「本步如何驱动模型」：展示将用于 / 已用于的提示结构说明（可折叠看 `lastWirePrompt`）

2. **状态**  
   - `AIWorkflowNodeStatus` + Run `phase` + TAP round  
   - 是否当前节点、是否 blocked  
   - 最近判定一句话（绿/红 + Judge reason）

3. **结果**  
   - 本节点对话摘要 / 跳转相关气泡（若可行）  
   - Check 明细表  
   - 证据摘录  
   - Judge JSON / reason（复制按钮）

### 7.3 操作（详情内）

- 失败或 verifying：`强制通过本步`（确认 Alert）  
- `重跑本步`（可选，与 P4 控件一起做）  
- `复制证据`（markdown 摘要）

设计文档 v1 §8.2「点击展开证据」以本面板为正式实现。

---

## 8. 执行可控控件

| 控件 | 行为 |
|------|------|
| 失败原因条 | 当前节点 failed / Judge missing 时，进度卡底部显示 `lastJudgeReason` 或 check detail |
| 强制通过 | 标 passed + `forcePassed`；解锁下游；**不**自动写入「高置信规则」除非用户仍选择保存（保存时标注含强制通过） |
| 暂停自动续跑 | Run 级 flag；不发 continue prompt；工具条「继续」 |
| 重跑失败节点 | 将该节点与下游重置为 ready/pending（上游保持 passed），再发本步 prompt |
| 跳过可选节点 | 仅 `required == false`；v1 可只做强制通过 |

偏好（可选）：`workflowPauseAutoContinue` 默认 false。

### 8.1 Phase 3 升级（产品化暂停 → 推进模式）

Phase 2 的「暂停自动续跑」在 Phase 3 升级为显式 **`advanceMode: automatic | manual`**，并增加节点通过后的 **advance gate**、用户补注与设置默认。权威见 [ai-guided-workflow-manual-advance-design.md](./ai-guided-workflow-manual-advance-design.md)；Issue **GWP-20+**。

---

## 9. 与 v1 文档的关系

| v1 条款 | Phase 2 |
|---------|---------|
| §5 verify / kind 词汇表 | 不改枚举；强化 rubric 注入与 check 选型 |
| §6 状态机 | 增 Trace；强制通过仍走 passed |
| §8.2 点击证据 | **本阶段补齐实现** |
| §8.2 暂停续跑 | **本阶段补齐** |
| 规则库 / 指纹 | 不变；强制通过的 Run 保存规则时需提示 |

---

## 10. 风险

| 风险 | 对策 |
|------|------|
| Trace 泄露过长 prompt 占内存 | 截断 + 关联 message id |
| 强制通过滥用导致脏规则 | 保存规则时警示；stats 可记 forcePass |
| Judge 改松导致假绿 | 静态站用文件/链接 check 优先；图表族保留严规则 |
| Popover 挡操作 | 点击钉住 + 显式关闭；窄宽下方展开 |

---

## 11. 文档索引

| 文档 | 用途 |
|------|------|
| 本文 | Phase 2 设计权威 |
| [ai-guided-workflow-observability-plan.md](./ai-guided-workflow-observability-plan.md) | GWP-15~19（已完成） |
| [ai-guided-workflow-manual-advance-design.md](./ai-guided-workflow-manual-advance-design.md) | Phase 3（手动流转 / 补注） |
| [ai-guided-workflow-manual-advance-plan.md](./ai-guided-workflow-manual-advance-plan.md) | GWP-20+ Issue |
| [ai-guided-workflow-design.md](./ai-guided-workflow-design.md) | v1 设计（模式/Schema/规则库） |
| [ai-guided-workflow-plan.md](./ai-guided-workflow-plan.md) | GWP-01~14（已完成） |
| [ai-task-acceptance-plan.md](./ai-task-acceptance-plan.md) | TAP Check/Judge |
| `.cursor/rules/ai-guided-workflow-plan.mdc` | Agent 实现约束 |
