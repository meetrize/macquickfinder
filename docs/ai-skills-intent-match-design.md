# Skills 智能意图匹配与推荐 — 设计与实施

> 机制结论：本地召回 +（必要时）SkillHub 关键词在线检索补池 + AI 判定 + 门控。  
> **不全量同步** SkillHub（约 27 万）；在线走 `/api/v1/search`（失败回退 `/api/skills?keyword=`），结果写入本机目录并做内存短缓存。  
> 关联：[ai-assistant-design.md](./ai-assistant-design.md)、发送链 `AIChatController.sendDraft`。

---

## 目标

1. AI Agent 支持挂载本机 Skill 包（`SKILL.md`）。  
2. 用户发送提示词后，按设置智能判断是否推荐/自动挂载相关 Skill。  
3. 模式：`off` / `suggest`（默认）/ `auto`。

## 非目标

- 本机镜像 SkillHub 全库 / 向量索引  
- 每轮让模型自由翻 SkillHub（由 App 抽关键词 → HTTP 检索）  
- 依赖 MCP（社区 MCP 可选；MeoFind 直连 HTTP）  
- Skill 内脚本无人值守自动执行（仍走现有确认链路）

---

## 机制（Retrieve → AI 判定轮 → Gate）

发送前固定多一轮 **Skills 推荐判定**（不进入正式回答）：

1. 从用户提示抽关键词，调用 SkillHub 在线检索，**upsert 本机 catalog**（短缓存；TTL 内存约 15min）  
2. 本地组装候选池：已安装/内置关键词卡 + 目录检索 top（含刚补入的 catalog）  
3. 把 **用户意图 + 目录关键词** 交给当前模型判定  
4. 模型只返回 JSON：`need_skill` / `skill_ids` / `confidence` / `reason`  
5. 再按 `suggest` / `auto` 门控；超时则回退启发式（可能为空）

```mermaid
flowchart LR
  prompt[UserPrompt] --> kw[ExtractKeywords]
  kw --> hub["SkillHub /api/v1/search"]
  hub --> catalog[LocalCatalog_shortCache]
  catalog --> pool[CandidatePool]
  pool --> aiRound[AI_Judge_Round]
  aiRound --> gate{Mode}
  gate -->|suggest| ui[RecommendBanner]
  gate -->|auto_highConf| attach[AttachThenAnswer]
  gate -->|none| plain[AnswerWithoutSkill]
```

| 阶段 | 职责 |
|------|------|
| S0 | 包格式、`SkillStore`、内置种子、设置「已安装」 |
| S1 | 本地索引召回、三模式、suggest UI |
| S2 | 启发式/短调用重排、置信度、auto 芯片、注入 `sendDraft` |
| S3 | SkillHub 在线检索短缓存、商店搜索与安装（无批量同步） |
| S4 | （可选）向量重排、多 skill、会话学习 |

---

## 数据

- 安装根：`~/Library/Application Support/Explorer/AI/Skills/{id}/`  
  - `SKILL.md`、`manifest.json`  
- 目录短缓存：同目录上级 `skill-catalog.json`（由在线检索 / 设置搜索 upsert；**不做热门批量同步**）  
- `install_state`：`builtin` / `installed` / `catalog_only`

## 设置

| 键 | 含义 | 默认 |
|----|------|------|
| `ai.skillMatchMode` | `off` / `suggest` / `auto` | `suggest` |
| `ai.skillIntentMatchEnabled` | 对话框「匹配技能」开关 | `false`（默认普通对话） |
| `ai.skillAutoConfidence` | auto 阈值 0…1 | `0.75` |
| `ai.skillBlacklist` | 永不自动推荐的 id 列表 | `[]` |

对话框模型选择右侧「匹配技能」：仅开启时才跑意图匹配；关闭则普通对话。

## 边界

- Slash（`/…` 已展开）→ 跳过意图匹配  
- `meofind-actions` ≠ Skill  
- 匹配超时 / 失败 → 无 Skill 直接发送  

## 代码落点

- `Sources/Explorer/AI/Skills/`  
- `AIChatController` / `AIPanelView` / `AISettingsTab`  
- i18n：`Localization/Explorer/Localizable.xcstrings` + `compile_localizations.sh`

## 验收清单

- [x] 设计文档落地  
- [x] S0 SkillStore + 内置技能  
- [x] S1 索引 + suggest + 设置三模式  
- [x] S2 重排/auto/注入  
- [x] S3 SkillHub 在线检索 / 商店安装（无批量同步）  
- [x] 单测 + i18n  

状态：已完成（2026-12）

---

## Issue 索引

```
S0  SK-01 模型/路径 → SK-02 Store → SK-03 内置种子 → SK-04 设置已安装
S1  SK-05 Index → SK-06 Matcher 召回 → SK-07 suggest UI → SK-08 模式偏好
S2  SK-09 重排/置信度 → SK-10 auto 芯片 → SK-11 sendDraft 注入
S3  SK-12 SkillHub 客户端 → SK-14 商店搜索安装（已取消 SK-13 热门批量同步）
S3+ SK-15 意图在线检索 `/api/v1/search` + 内存短缓存 → catalog upsert → AI 判定
```

全部勾选完成（含 SK-15；SK-13 批量同步已移除，2026-12）。
