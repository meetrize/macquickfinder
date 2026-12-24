# AI 任务验收闭环（TAP）— 实施计划

> 背景：模型常在 `write`/`open` 动作成功后口头宣布完成，但页内业务失败（如「行情加载失败」）未被应用端拦截。  
> 方案见对话结论与 Cursor plan「AI任务验收闭环」。  
> 关联：[ai-local-action-synthesize-plan.md](./ai-local-action-synthesize-plan.md)、[ai-assistant-design.md](./ai-assistant-design.md)、[ai-assistant-plan.md](./ai-assistant-plan.md)。  
> 后续升级：[引导式流程 GWP](./ai-guided-workflow-design.md)（流程模式 + 节点图 + 规则库；验收引擎仍复用本 TAP）。  
> Phase 2：[可观测性与验收对齐](./ai-guided-workflow-observability-design.md) — Judge/Check 须感知节点 `rubric` 与任务族（静态多页 vs 数据可视化）；**不另造判定协议**。

---

## 目标

把「动作成功」与「用户目标达成」拆开：先定可测验收项 → 采证 → 失败/缺证强制续跑 → 有证据才允许收工。

## 非目标（前期）

- 完整多 Agent / 原生 function calling  
- 截图 Vision 验收（阶段 D）  
- 改 `meofind-actions` JSON 协议本身（阶段 A/B 用页文 + prompt + 续跑）

---

## Issue 索引

```
P1  TAP-A01 失败语义扩容 → TAP-A02 本地 HTML 页文探针 → TAP-A03 advance/synthesize/workspace 提示
P2  TAP-A04 单测 → TAP-A05 本文档与 design/plan 索引 → TAP-A06 build_install
P3  TAP-B… 进度 UI / 设置（阶段 B，已完成）
P4  TAP-C… Judge（阶段 C，已完成）
P5  TAP-D… Vision（阶段 D，已完成）
```

---

## 阶段 A — 堵住假完成（已完成）

### TAP-A01 失败语义

- [x] `AILocalActionResultParser.attentionPatterns` 增加行情/加载失败、CORS、`page_text: unavailable` 等  
- [x] open 页文命中 → `needsAttention` → 自动 `repair`（已有回流）

### TAP-A02 本地 HTML 页文探针

- [x] `AILocalHTMLPageProbe`：离屏 `WKWebView` 加载 file URL，settle 后抓 `innerText`  
- [x] `open` → `opened_in_preview` 且为 html/htm 时写入 `--- page ---` 或 `page_text: unavailable`

### TAP-A03 Prompt

- [x] `ask_ai_advance_prompt`：HTML/图表必须再 `open` 采证，禁止仅凭 write 收工  
- [x] `ask_ai_synthesize_prompt`：页文错误时禁止宣称完成  
- [x] `workspace_context`：补充 open 页文验收约定  
- [x]（续）硬性规则：用户要单文件 HTML/查看器时必须 `write`+`open`，禁止只在聊天贴源码交付  

### TAP-A04 测试

- [x] 行情加载失败 → intervention  
- [x] page_text unavailable → intervention  
- [x] 健康页文 opened_in_preview → synthesis  

### TAP-A05 文档

- [x] 本文件  
- [x] design / assistant-plan 索引

### TAP-A06 安装

- [x] `compile_localizations` + `./build_install.sh`

---

## 阶段 B — TAP 可见（已完成）

### TAP-B01 模型与模板

- [x] `AITaskAcceptancePlan` / Kind / Step  
- [x] 内置模板（html_data_viz / local_query / web_preview / file_mutate / script_tool / generic）

### TAP-B02 评估与挂载

- [x] `AITaskAcceptanceEvaluator`：从本机结果推断 kind 并更新步骤  
- [x] `AIChatController`：偏好开关、activeAcceptancePlan、失败时强制 repair / 未完成 html 强制 advance

### TAP-B03 UI / 设置

- [x] 对话面板进度卡 `AITaskAcceptanceProgressView`  
- [x] 设置 → AI →「任务验收」开关、轮次、模板说明  

### TAP-B04 测试与安装

- [x] Evaluator 单测（含 open 成功即 mark produce）  
- [x] compile + build_install  


## 阶段 C — Judge（已完成）

### TAP-C01 check 注册表

- [x] `AITaskAcceptanceCheckID` + `AITaskAcceptanceChecks`（确定性评估 / inconclusive）  
- [x] `AITaskAcceptanceEvaluator` 按步骤 `check` 走注册表  
- [x] 设置页列出已注册 check；kind 模板库沿用阶段 B  

### TAP-C02 短 Judge

- [x] `AITaskAcceptanceJudge`：`completeOnce` → JSON `complete|missing`  
- [x] 硬失败（页内错误 / needsAIIntervention）跳过 Judge 直接 repair  
- [x] 弱数据 / 证据模糊时 Judge；结论写回 TAP 后再 synthesize 或 repair  

### TAP-C03 续跑与轮次

- [x] `AIChatController`：Judge 路径 + `effectivePreviewVerifyMaxRounds`（对齐 `taskAcceptanceMaxRounds`）  
- [x] 文案 footer 说明 Judge；L10n + 单测  

### TAP-C04 安装

- [x] `compile_localizations` + `./build_install.sh`

## 阶段 D — Vision（已完成，可选）

### TAP-D01 离屏截图

- [x] `AILocalHTMLPageProbe.capture(includeSnapshot:)`：settle 后 `WKWebView.takeSnapshot`  
- [x] `AITaskAcceptanceVision.encodeSnapshot`：JPEG 优先、缩边、压到附件上限  

### TAP-D02 Vision Judge

- [x] 设置开关 `taskAcceptanceVisionEnabled`（默认关）  
- [x] Judge 路径：有本地 HTML + Vision 槽可用时附图，优先 `resolvedModel(for: .vision)`  
- [x] 硬失败仍跳过；无图/无视觉模型时回退文本 Judge  

### TAP-D03 测试与安装

- [x] Vision URL / 编码 / JSON 单测；L10n  
- [x] `compile_localizations` + `./build_install.sh`

---

## 验收（K 线场景）

1. 生成 HTML 并 open 后，若页文含「行情加载失败」，对话应进入 repair 续跑，而非「已完成」。  
2. 健康页文可 synthesize / 友好收尾。  
3. 非 HTML 本窗预览不因缺页文误伤。  
4. （可选）开启 Vision 辅助后，弱页文 + 截图有 K 线时可 Judge complete；截图为错误页则 missing → repair。  

