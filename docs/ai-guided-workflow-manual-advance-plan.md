# 引导式流程 — 手动流转与节点成果干预 — 实施计划

> 设计权威：[ai-guided-workflow-manual-advance-design.md](./ai-guided-workflow-manual-advance-design.md)  
> 前序：GWP-01~14 · Phase 2 GWP-15~19  
> Issue 前缀：`GWP-`（自 **GWP-20**）  
> 状态：已完成 GWP-20~24（2026-12-24）

---

## 目标

1. 设置默认 **自动流转 / 手动流转**；侧栏可覆盖本 Run。  
2. 节点验证通过后：自动则连跑；手动则进入 **等待推进**，可写补注后点「推进下一步」。  
3. 随时可中断自动连跑 / 停流并切入手动。  
4. 补注入续跑 prompt + Trace；随会话持久化。

## 非目标

- 侧栏完整多文件编辑器  
- 重做 Schema / 第二套验收引擎  

## Issue 索引（按序）

```
P7a 模型与默认偏好     GWP-20
P7b 推进门禁与续跑     GWP-21
P7c 侧栏模式 UI        GWP-22
P7d 设置页 + 交付物入口 GWP-23
P7e 收尾               GWP-24
```

---

## P7a — 模型与偏好

### GWP-20 `advanceMode` + 设置默认

- [x] 枚举 `AIWorkflowAdvanceMode`（`automatic` / `manual`）  
- [x] `AIGuidedWorkflowRun.advanceMode`；新建 Run 读 `workflowDefaultAdvanceMode`  
- [x] 相位 `awaiting_advance`；`keepsForcedAcceptance` 含该相位  
- [x] Trace：`userAmendment` / `awaitingAdvance` / 截断策略  
- [x] 偏好键 + `AppPreferences` + ChatController 读写；旧 `pauseAutoContinue` 反推 manual  
- [x] 单测：默认继承、Codable 进 session（`AIGuidedWorkflowGWP20Tests`）  

---

## P7b — 推进门禁

### GWP-21 通过后停 / 推

- [x] 节点 `passed` 后：automatic → `continueGuidedWorkflow`；manual → `awaiting_advance`  
- [x] 失败→repair 仍可自动；通过后的 advance/synthesize 尊重 advanceMode  
- [x] 「推进下一步」：补注入 Trace → continue prompt → `running`  
- [x] 手动→自动：不偷跑当前 gate（仅 `resume` / 「推进」显式推进）  
- [x] 自动→手动：`workflowContinueGeneration` 取消待发 continue  
- [x] 单测：门禁相位、补注注入 prompt、会话往返  

**实现策略：**  
- 失败 → repair 自动续跑：**允许**  
- 成功 → 下一节点：严格遵守 `advanceMode`  

---

## P7c — 侧栏 UI

### GWP-22 自动/手动切换与补注

- [x] 侧栏顶：分段控件「自动流转 | 手动流转」  
- [x] 等待推进卡：成果摘要 + 补注 `TextEditor` + `FieldEditorTextEditingKeyMonitor`  
- [x] 主按钮「推进下一步」  
- [x] 节点芯片：`awaiting_advance` 琥珀描边  
- [x] i18n（xcstrings → compile → L10n → L10nTests）  

---

## P7d — 设置与交付物

### GWP-23 设置页 + 打开交付物（P3b 最小）

- [x] 设置 → AI → 流程偏好：默认推进方式 Picker + 脚注  
- [x] 「打开交付物」（证据摘要路径 reveal）  
- [x] 「刷新证据」（有本机结果时重算 check；否则 toast 提示）  
- [x] i18n + 单测  

---

## P7e — 收尾

### GWP-24 文档、回归、安装

- [x] 勾选本文；交叉引用已齐  
- [x] `.cursor/rules/ai-guided-workflow-plan.mdc` 已指向 Phase 3  
- [x] 手测清单见下（安装后人工点验）  
- [x] `./build_install.sh`  

---

## 手测清单（GWP-24）

1. 设置默认「手动」→ 新流程：分析通过后停在等待推进，点推进才编码。  
2. 侧栏切「自动」→ 后续节点连跑；再切「手动」→ 下一通过处停下。  
3. 补注「请用中文标题」→ 推进后，下一节点 wire / 行为体现补注。  
4. 自动连跑中点暂停/切手动 → 不再自动发下一节点。  
5. 失败 repair 在手动模式下仍能自动修（若按推荐策略）；修好通过后停下。  
6. 切换历史会话：advanceMode 与补注仍在。  
7. 普通对话 + 被动 TAP 不回归。  

---

## 依赖关系

```text
GWP-20 ─► GWP-21 ─► GWP-22 ─► GWP-23 ─► GWP-24
```

GWP-22 依赖 GWP-21 的 gate；GWP-23 设置可与 GWP-22 部分并行，但合入顺序建议 22→23。
