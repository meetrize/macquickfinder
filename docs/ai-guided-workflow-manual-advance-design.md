# 引导式流程 — 手动流转与节点成果干预（GWP Phase 3）

> 状态：已实施（GWP-20~24，2026-12-24）  
> 前提：GWP-01~19（流程模式 / 规则库 / 可观测侧栏 / 强制通过·暂停）  
> 触发：用户希望默认自动连跑之外，支持「节点完成后改成果 → 再手动推进下一节点」  
> 关联：[ai-guided-workflow-design.md](./ai-guided-workflow-design.md) · [ai-guided-workflow-observability-design.md](./ai-guided-workflow-observability-design.md)  
> 实施计划：[ai-guided-workflow-manual-advance-plan.md](./ai-guided-workflow-manual-advance-plan.md)

---

## 1. 结论：想法是否合理

**合理，且应作为 Phase 2「暂停自动续跑」的正式产品化，而不是另起一套编排器。**

当前已有 `pauseAutoContinue`（失败条旁暂停 / 继续），但：

| 现状 | 缺口 |
|------|------|
| 暂停是 Run 级临时 flag | 无「默认手动」偏好；与设置页未对齐 |
| 继续 = 原样发下一节点 prompt | **不能改本节点成果**再带着修正进入下一步 |
| UI 弱 | 侧栏无清晰「自动 / 手动」模式切换与「推进下一步」主按钮 |
| 干预点单一 | 仅卡在自动 continue；节点刚通过时用户来不及改文件 / 改说明 |

用户提案的核心——**自动连跑可切手动；每步交付后可改成果再放行**——正好补齐「人机共编交付」场景（改 HTML 文案、改脚本、补链接后再验收）。

### 1.1 需要纠偏 / 补充的点

1. **「修改节点成果」要定义清楚，避免变成通用 IDE**  
   可干预范围：  
   - **本步文本成果全文**（分析/方案等；写入 Trace `editedOutcomeText`，注入下一节点 wire）  
   - **本步交付物文件全文**（html/css/js/md 等文本文件；侧栏编辑并写回磁盘）  
   - **用户补注**（额外指令，写入下一节点 prompt）  
   - 非文本文件：侧栏「打开交付物」  
   **不做**：通用多文件 IDE、任意工程浏览器、重放任意 DAG。

2. **自动 / 手动是「推进策略」，不是第二种流程 Schema**  
   节点图、Check/Judge、规则库不变；只改变「节点 `passed` 之后是否立刻 `continueGuidedWorkflow`」。

3. **与现有控件合并，勿叠两套暂停**  
   将 `pauseAutoContinue` 升级为显式 `advanceMode: automatic | manual`；手动模式等价于「每步通过后必停」；自动模式下仍可用「立即暂停」打断。

4. **门禁时机要统一**  
   在「本节点验证通过 → 即将调度下一节点」插入 **advance gate**；失败 repair、规划确认仍走原路径（规划确认已有 awaiting_user_confirm）。

5. **流式中不可改、不可推进**  
   `isStreaming` 时禁用「推进下一步 / 保存补注」；可允许「请求中断」（停流 + 切入手动）。

---

## 2. 命名

| 层 | 英文 / 代码 | 中文 UI |
|----|-------------|---------|
| 推进模式 | `AIWorkflowAdvanceMode` = `automatic` \| `manual` | **自动流转** / **手动流转** |
| 设置默认 | `workflowDefaultAdvanceMode` | 设置 → AI → 流程：默认推进方式 |
| Run 覆盖 | `AIGuidedWorkflowRun.advanceMode` | 侧栏分段开关（覆盖默认，仅本 Run） |
| 通过后门禁 | advance gate / `awaitingAdvance` | （状态）等待推进 |
| 用户补注 | `userAmendment`（挂 Trace） | 本步补注 |
| 主按钮 | Continue to next node | **推进下一步** |
| 打断 | Interrupt / Pause auto | **暂停自动** / **中断并改手动** |

Issue 前缀仍为 **`GWP-`**，自 **GWP-20** 起。

---

## 3. 目标与非目标

### 3.1 目标

1. 设置中可配置：**默认自动流转** 或 **默认手动流转**（新 Run 继承）。  
2. 侧栏可随时切换本 Run 的自动 / 手动；切换立即生效（自动→手动：取消待发 continue；手动→自动：若当前正停在 gate 可一键连跑或仅影响后续）。  
3. 节点 **验证通过后**：  
   - 自动：行为与现网一致（可短暂展示「已通过 → 下一步」）。  
   - 手动：进入 **等待推进**，展示本步成果摘要 + 补注编辑 +「推进下一步」。  
4. 用户补注进入 `guidedWorkflowContinuePrompt` / start 下一节点 wire，并写入 Trace。  
5. 随时可中断：停自动续跑、停流式（若进行中）、切入手动。  
6. 与侧栏持久化一致：`advanceMode`、等待中的 `userAmendment` 随会话保存。

### 3.2 非目标

- 节点图可视化拖拽重排  
- 在侧栏内完整编辑多文件工程  
- 并行节点的复杂合并门禁  
- 替换 `human_gate`（人工门禁节点仍保留；手动流转是**全局推进策略**）

---

## 4. 用户体验

### 4.1 侧栏（流程进行中）

```text
┌ 引导式流程 · 规则库 ──────────────┐
│ [ 自动流转 | 手动流转 ]   ⏸/继续   │  ← 分段控件 + 紧急暂停
│ 分析 ✓ → 编码 ✓ → 预览 ✓ → 验收… │
│                                    │
│ ┌ 当前：编码实现 · 已通过 ───────┐ │
│ │ 成果摘要 / 证据 / 动作列表      │ │
│ │ 本步补注：[多行可编辑 ⌘V…]      │ │
│ │ [打开交付物] [刷新证据]         │ │
│ │          [推进下一步]（手动时）  │ │
│ └────────────────────────────────┘ │
└────────────────────────────────────┘
```

- **自动流转**：通过后自动发下一节点；侧栏可显示「即将继续…」短状态；「暂停自动」→ 切入手动并停在当前 gate。  
- **手动流转**：通过后停住；必须点「推进下一步」（可带补注）。  
- **中断**：流式中显示「停止生成」；停止后保持当前节点态，切入手动便于改完再推。

### 4.2 设置页

位置：设置 → AI → 流程规则 / 流程偏好区（与「规划后自动开始」并列）。

| 偏好键 | 默认 | 说明 |
|--------|------|------|
| `workflowDefaultAdvanceMode` | `automatic` | 新 Run 的推进模式 |
| （保留）`workflowAutoStartAfterPlan` | false | 仅影响**规划确认→开始**，与节点间流转正交 |

文案需写清二者区别，避免用户混淆「自动开始」与「自动流转」。

### 4.3 与「强制通过 / 重跑 / 暂停」关系

| 控件 | 与手动流转 |
|------|------------|
| 强制通过 | 标 passed 后：自动模式继续；手动模式进 advance gate |
| 重跑本步 | 清下游；执行后仍按当前 advanceMode 决定是否自动下一步 |
| 暂停自动 | 等价于切到手动（或 `automatic` + 临时 pause；产品上建议**直接切手动**，少概念） |
| human_gate 节点 | 仍要点「确认本步」；确认后同样走 advanceMode |

---

## 5. 运行时状态机补充

在现有 `running ⇄ verifying → …` 上增加：

```text
… → verifying → passed
                  ├─ advanceMode == automatic → schedule continue (现逻辑)
                  └─ advanceMode == manual    → phase = awaiting_advance
                                                （current 保持刚通过的节点或 next ready）
awaiting_advance → 用户「推进下一步」→ running（发 continue）
                 → 用户改补注 / 改文件 → 仍停在 awaiting_advance
```

建议新增相位：`awaiting_advance`（或复用扩展 `pauseAutoContinue` + UI 推导；**推荐显式 phase**，便于侧栏与持久化）。

`keepsForcedAcceptance` 对 `awaiting_advance` 应为 true。

### 5.1 Trace 扩展

```text
AIWorkflowNodeTrace
  …
  userAmendment: String?     // 用户补注（截断上限同 excerpt）
  awaitingAdvance: Bool      // 本步已通过、卡在 gate
  amendedAt: Date?
```

下一节点 wire 增加：

```text
## User amendment from previous node
{userAmendment or "(none)"}
```

并提示模型：以补注与磁盘最新文件为准，勿覆盖用户已改内容 unless asked。

---

## 6. 「修改成果」能力分层（建议分阶段）

| 阶段 | 能力 | 说明 |
|------|------|------|
| **P3a** | 模式切换 + advance gate + 补注 + 设置默认 | 最小闭环，解决「能停、能写说明再推」 |
| **P3b** | 打开交付物路径列表、刷新 Check 证据 | 服务「我先改了 HTML 再验收」 |
| **P3c** | 可选：把补注同步追加到会话可见系统泡（折叠） | 可审计 |
| 远期 | 侧栏内嵌单文件 diff / 补丁应用 | 超出本 Phase |

**不建议** v1 做「直接改助手气泡全文」——历史消息一致性与多窗同步成本高；补注 + 文件为准更稳。

---

## 7. 数据与偏好

```text
AppPreferences.AI.workflowDefaultAdvanceMode = "automatic" | "manual"

AIGuidedWorkflowRun
  advanceMode: AIWorkflowAdvanceMode
  // pauseAutoContinue：可废弃或派生为 advanceMode == manual || userPaused
```

会话持久化：`guidedWorkflowRun` 已随 session 保存，自然带上 `advanceMode` 与 Trace 补注。

新建 Run：`advanceMode = settings.default`；用户在侧栏切换只改当前 Run。

---

## 8. 风险与对策

| 风险 | 对策 |
|------|------|
| 手动模式用户忘记点推进 | 侧栏醒目主按钮 + 节点芯片「等待推进」态；可选系统通知（不做也可） |
| 补注过长撑爆上下文 | 截断（如 2k）+ 提示已截断 |
| 自动/手动与「规划自动开始」混淆 | 设置文案分区、不同标题 |
| 切自动时误连跑未改完内容 | 从手动→自动时：若正处 awaiting_advance，**不自动推进**，仅影响后续；或弹确认「立即继续？」 |
| 与 repair 自动续跑冲突 | **推荐**：失败→repair 仍可自动续跑（少卡死）；**仅节点通过后**进 advance gate。实现时写入注释并用单测锁死 |

---

## 9. 科学补充（相对用户原稿）

1. **显式 advanceMode + awaiting_advance 相位** — 比布尔 pause 更可测试、可持久化。  
2. **补注优先于改历史气泡** — 降低一致性风险。  
3. **设置默认 ⊥ Run 覆盖** — 符合「默认手动、偶发自动」与相反需求。  
4. **手动→自动不偷跑当前 gate** — 避免误覆盖用户未完成的修改。  
5. **与 human_gate 正交** — 全局策略 vs 节点强制人工。  
6. **输入框 KeyEquivalent** — 补注框必须用现有可粘贴文本组件。  
7. **分阶段交付** — 先模式与补注，再交付物快捷入口。

---

## 10. 文档索引

| 文档 | 用途 |
|------|------|
| 本文 | Phase 3 设计权威 |
| [ai-guided-workflow-manual-advance-plan.md](./ai-guided-workflow-manual-advance-plan.md) | GWP-20+ Issue |
| [ai-guided-workflow-design.md](./ai-guided-workflow-design.md) | v1 流程总设计 |
| [ai-guided-workflow-observability-design.md](./ai-guided-workflow-observability-design.md) | 侧栏 / Trace |
| `.cursor/rules/ai-guided-workflow-plan.mdc` | Agent 实现约束 |
