# AI 本机执行结果解读（Observation → Synthesis）— 实施计划

> 背景：成功执行 `shell`/`open` 等查询类动作后，对话停在原始输出，缺少 Cursor 式「再提炼一轮友好答案」。  
> 关联：[ai-local-action-results-plan.md](./ai-local-action-results-plan.md)、[ai-assistant-design.md](./ai-assistant-design.md) §7.3、[ai-assistant-plan.md](./ai-assistant-plan.md) P7。  
> 状态：已完成（阶段 A）

---

## 目标

在**不改** `meofind-actions` JSON 协议的前提下，补上成功路径的回流：

1. **Policy**：成功且为观察类（`shell` 有 stdout / `open` 有 pageText）→ 自动再打一轮「解读」。  
2. **Prompt**：解读与失败修复分用不同文案；禁止成功路径套用「请用 meofind-actions 修复」。  
3. **UI**：自动解读不冒充用户长气泡；本机卡可手动「让 AI 解读结果」。  
4. **上限**：与现有 `maxPreviewVerifyAutoRounds` 共用预算，防死循环。

## 非目标（本阶段不做）

- Catalog 标 observe/mutate、设置开关（阶段 B）  
- 完整多步 Agent 编排（阶段 C 深化）；**write/mkdir 成功后的自动 advance** 已作为最小闭环落地（与 synthesize 共用自动轮次上限）  
- 原生 function calling  

---

## Issue 索引

```
P1  LAS-01 Parser 策略 → LAS-02 Controller 合成轮 → LAS-03 隐藏自动用户泡
P2  LAS-04 本机卡「解读」按钮 → LAS-05 workspace 提示 → LAS-06 i18n
P3  LAS-07 测试 → LAS-08 文档勾选
```

---

## P1 — 策略与编排

### LAS-01 Parser

- [x] `Parsed` 增加 `needsObservationSynthesis`  
- [x] 条件：`!needsAIIntervention` 且存在 ok 的 shell（有实质 stdout）或 open（有 pageText）  
- [x] write / mutate 类成功 → false  

### LAS-02 Controller

- [x] `continueFromLocalActionResult` 增加 `kind: repair | synthesize`  
- [x] `appendActionResultSummary`：成功且 `needsObservationSynthesis` + `allowAutoVerifyContinue` → 自动 synthesize  
- [x] 共用 `previewVerifyAutoRound` 上限；同 message 防重入  

### LAS-03 隐藏自动用户泡

- [x] `AIChatMessage.hiddenFromUI`（可选，旧会话 nil）  
- [x] 自动 synthesize 消息 `hiddenFromUI = true`；列表跳过；标题忽略  

---

## P2 — UI / Prompt

### LAS-04 本机卡按钮

- [x] `needsObservationSynthesis` 时显示「让 AI 解读结果」  
- [x] 触顶仍可手动点  

### LAS-05 workspace 提示

- [x] `ai.chat.workspace_context` 补一句：查询类先出 actions，拿到本机结果后再给最终自然语言答案  

### LAS-06 i18n

- [x] 新键：`ask_ai_synthesize` / `ask_ai_synthesize_prompt` / `ask_ai_synthesize_display`  
- [x] `compile_localizations.sh` + L10n + L10nTests  

---

## P3 — 测试与收尾

### LAS-07 测试

- [x] Parser：df 式 shell → synthesis；write ok → 否；attention → intervention 非 synthesis  
- [x] Controller：shell 成功自动计数；write 成功仍重置  

### LAS-08 文档

- [x] 本 plan 勾选；assistant-plan / design §7.3 更新  

---

## 验收（磁盘空间场景）

1. 问「本机剩多少空间」→ AI 出 `shell` df  
2. 应用后出现「本机执行」原始输出  
3. **自动**再出一条助手回复：表格/要点 + 自然语言（非仅重复 stdout）  
4. 对话列表不出现大段「请根据本机结果…」用户泡  
