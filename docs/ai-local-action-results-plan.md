# AI 本机执行结果展示 — 实施计划

> 设计意图见对话结论；本文件负责拆分、验收与顺序。  
> 关联：[ai-assistant-plan.md](./ai-assistant-plan.md) P7、「应用建议」与 shell/open 链式执行。  
> 状态：已完成（2026-03）

---

## 目标

把「应用建议」的本机执行摘要从**伪装成用户消息**改为：

1. **UI**：挂在触发它的 AI 回复下，标识为「本机执行」，与 AI 正文/应用建议有机同组，但视觉可区分。  
2. **Wire**：下次发送仍把摘要带给模型（失败时可干预），不必依赖供应商原生 tool-calling。  
3. **行为**：成功不自动再打一轮；失败可一键「让 AI 根据结果继续」（可选后续：失败自动追问设置）。

---

## 非目标（本阶段不做）

- 完整 Agent / 多轮 tool-call 运行时  
- 把 Output 面板 Job 流式镜像进 AI 气泡  
- 修改 `meofind-actions` JSON 协议本身  

---

## 展示原则（验收时对照）

| 谁 | 标识 | 位置 |
|----|------|------|
| 用户主动输入 | 「你」 | 右侧用户气泡 |
| 模型正文 | 「AI」 | 左侧助手气泡 |
| 本机 write/shell/open 等 | 「本机」/「本地执行」 | 同一助手气泡组内、应用建议下方；**禁止**用「你」 |

成功：可折叠摘要；失败：强调 + 继续按钮。

---

## Issue 索引

```
P1  LAR-01 消息模型 → LAR-02 写入路径 → LAR-03 Wire 映射
P2  LAR-04 气泡内「本机执行」卡 → LAR-05 去掉用户泡伪装 → LAR-06 失败「让 AI 继续」
P3  LAR-07 i18n → LAR-08 测试与旧会话兼容 → LAR-09 文档勾选
```

---

## P1 — 数据与协议

### LAR-01 消息模型

- [x] `AIChatRole` 增加 `localAction`（或消息 `kind` 字段；二选一，优先独立 role 便于 Codable）  
- [x] `AIChatMessage` 增加：  
  - `relatedAssistantMessageID: UUID?`  
  - `localActionStatus: ok | failed | skipped | mixed`（可选枚举）  
- [x] 旧 JSON 无新字段时解码不崩（默认 nil）

**验收**：单元测试编解码往返；缺字段会话能加载。

### LAR-02 写入路径

- [x] `appendActionResultSummary` 改为追加 `role: .localAction`，并传入 `relatedAssistantMessageID`（应用时从当前建议所属助手消息带入）  
- [x] `AISuggestedActionsView` / Applier 调用链补上 messageID（已有则复用）  
- [x] 切换会话时不串消息

**验收**：应用建议后会话里不再新增 `role: .user` 的结果摘要。

### LAR-03 Wire 映射

- [x] 构建 `AIChatRequestMessage` 历史时：`localAction` → 以 **user**（或约定前缀的 user）文本发给模型，例如 `[MeoFind local action results]\n…`  
- [x] UI 层不把 `localAction` 渲染成「你」  
- [x] 标题生成 / 会话列表忽略 localAction 正文，避免污染 `displayTitle`

**验收**：失败摘要出现在下一轮请求 history 中；会话标题仍来自真实用户提示。

---

## P2 — UI

### LAR-04 本机执行卡

- [x] 在助手气泡内、`AISuggestedActionsView` 下方（或同组）渲染「本机执行」卡  
- [x] 展示关联的 `localAction` 消息（按 `relatedAssistantMessageID` 查找）  
- [x] 默认折叠长输出；状态色：成功绿 / 失败红 / 跳过灰  
- [x] 与应用建议卡片视觉同族（圆角、左边距），但有「本机」徽标

**验收**：切 Preview ↔ AI 后卡片仍在；不出现第二条「你」气泡。

### LAR-05 去掉用户泡伪装

- [x] `messageBubble`：`localAction` 不走用户气泡分支  
- [x] 若列表中存在「孤儿」localAction（无关联助手消息），降级为独立第三种气泡（灰底 +「本机」），仍非「你」

**验收**：手工：自动应用 write/shell/open 后对话角色正确。

### LAR-06 失败继续

- [x] 任一条失败 / 链中断时，本机卡显示「让 AI 根据结果继续」  
- [x] 点击：把该摘要作为**用户可见的新提示**发送（或填入 composer 并发送），触发新一轮 assistant  
- [x] 成功路径不自动发送

**验收**：取消覆盖 → skipped；点继续后模型能读到 skipped/失败上下文。

---

## P3 — i18n / 测试 / 收尾

### LAR-07 i18n

- [x] 键：`ai.chat.role_local`、`ai.actions.local_result_title`、`ai.actions.ask_ai_continue`、折叠相关等  
- [x] `L10n` + `compile_localizations.sh` + `L10nTests`

### LAR-08 测试与兼容

- [x] 编解码 / wire 映射单测  
- [x] 旧会话仅含 `[MeoFind 动作结果]` 用户消息：仍可读；新路径不再产生  
- [x] 可选：启动时不强制迁移旧 user 摘要（避免误伤真用户粘贴）

### LAR-09 文档

- [x] 本 plan 全部勾选  
- [x] [ai-assistant-plan.md](./ai-assistant-plan.md) P7 表该项标 ✅  
- [x] 设计文档 §7.3 补一句「本机结果挂助手气泡」

---

## 依赖与顺序

- 依赖已有：`messageID` 级应用状态、`executeSequentially`、结果摘要字符串格式  
- **严格按 LAR-01 → … → LAR-09**；P2 未完成前不要改发送自动循环  

---

## 风险

| 风险 | 缓解 |
|------|------|
| 部分 API 拒收非标准 role | Wire 层映射为 user 文本，不把 `localAction` 原样打到 HTTP |
| 气泡过长 | 默认折叠，上限字符与现摘要截断一致 |
| 与「应用建议」状态重复 | 建议行看 status；本机卡看完整 stdout/错误，二者互补 |

---

## 建议排期

约 **0.5～1 人日**（P1+P2 核心）；LAR-06 自动追问设置可另开 follow-up。
