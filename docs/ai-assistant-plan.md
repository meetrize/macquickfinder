# AI 助手能力 — 分阶段实施计划

> 设计文档：[ai-assistant-design.md](./ai-assistant-design.md)  
> 布局权威：[dock-panel-layout-v0.md](./dock-panel-layout-v0.md)（`PanelKind.ai`、§9 P5）  
> 状态：未开始（2026-07）；**2026-03 修订**：P3 改为 Dock AI 面板，取消 Output 内 Shell⇄AI 模式

---

## P0 — 数据模型与存储

- [x] 新建 `Sources/Explorer/AI/` 目录骨架
- [x] 定义 `AIProviderConfig`、`AIModelConfig`、`AIProviderKind`、`AIModelCapability`
- [x] 实现 `AIProviderStore`（JSON 持久化 + Application Support 文件存 API Key）
- [x] 实现 `AISessionStore`（首版 JSON；API 保持可迁 SQLite）
- [x] `AppPreferences` 注册 AI 相关键
- [x] 单元测试：`AIProviderStore`、`AISessionStore`

---

## P1 — 设置页「AI」Tab

- [x] `SettingsView` 增加 AI Tab
- [x] 供应商 CRUD、模型列表、启用/禁用
- [x] 多默认模型：全局 / 视觉 / 代码 / 长上下文
- [x] 连接测试按钮
- [x] 保存 API Key 后自动拉取远端模型列表；多选添加；已添加项勾选且不可取消；「解析模型」手动刷新
- [x] 「安装命令行工具」入口（UI 先占位，P5 接逻辑）
- [x] i18n：`settings.ai.*` + `L10nTests` + `compile_localizations.sh`

---

## P2 — AIChatService 统一调用层

- [x] OpenAI 兼容 Chat Completions（含流式 SSE）
- [x] Anthropic Messages API 适配
- [x] Ollama 原生 `/api/chat` 流式
- [x] 按全局默认模型发送（视觉/代码路由后续）
- [ ] Token 用量回写 `messages.token_usage_json`
- [x] 流式解析单测（OpenAI / Anthropic delta）

---

## P3 — Dock 接入 `PanelKind.ai` + AI 面板 UI

> 与 [dock-panel-layout-v0.md](./dock-panel-layout-v0.md) §9 P5 对齐。  
> **不做**：Output 命令框 Shell⇄AI 切换、`JobSource.aiChat`。

- [x] `PanelKind.ai` 单例 + `DockStableInstanceID.ai` + Validator
- [x] `focusOrCreate(.ai, defaultRegion: .bottom)` / `moveKind` / 进 trailing 时 tabs 策略
- [x] `DockEmbeddedPanel` → `AIPanelView`（对话 UI）
- [x] 工具栏 ✨、菜单「显示 AI」、快捷键 `⌘⇧I`
- [x] 多行输入、`⌘↩` 发送、流式 Markdown 回复
- [x] 面板内会话/历史入口（非 Output Job 标签）
- [x] i18n：`dock.panel.ai`、`menu.show_ai` / `ai.chat.*` + `compile_localizations.sh`

---

## P4 — 文件引用系统

- [x] `AIAttachmentResolver`（文本 / 图片 / PDF / 目录 / 降级）
- [x] 右键「加入对话」→ `focusOrCreate(.ai)` + 写入 chip（`FileListRowContextMenuBuilder`）
- [x] 引用 chip UI（AI 面板输入框上方）
- [x] 拖拽文件到 **AI 面板**
- [ ] `@` 文件提及浮层（可拆为 P4b）
- [x] i18n：`action.add_to_ai_chat`、`ai.attachment.*`

---

## P5 — 内置 CLI

- [x] SPM executable `meofind`（`MeoFindCLI`）+ `build_and_run.sh` 嵌入 `Resources/bin/meofind`
- [x] 子命令 `ai`：`--file`、`--session`、`--model`、`--json`、`--new`、`--source`
- [x] Unix Domain Socket 协议（JSON line，`~/Library/Application Support/Explorer/ai.sock`）
- [x] App 内 `MeoFindAISocketServer` 监听
- [x] 「安装命令行工具」symlink 到 `~/.local/bin/meofind`
- [x] App 未运行：静默拉起 + 兜底直连 API + 写 `ai-sessions.json`（首版 JSON，非 SQLite）

---

## P6 — 历史贯通验收

- [x] Snippet 调用 `meofind ai` → **AI 面板**历史可见，`source_tag=snippet:*`（示例已迁 `docs/snippets-claude-ai.json`）
- [x] CLI 兜底写入 → 重启 / 打开 AI 面板时 `reloadFromDisk`
- [x] 历史列表：搜索、重命名、置顶、删除 + 来源徽标
- [x] 端到端手工测试清单（见设计文档 §十一 / 下方验收备注）

### P6 手工验收备注

1. 设置 → AI → 安装 CLI；终端 `meofind ai "ping"`，AI 面板历史出现且来源为 CLI。  
2. App 完全退出后 `meofind ai --no-launch "fallback"`（或直接兜底），再开 App，历史可见「CLI 兜底直连」。  
3. 导入/运行 `docs/snippets-claude-ai.json` 中「AI · 总结选中文件」，历史徽标为「来自 Snippet：…」。  
4. 历史 sheet：搜索、重命名、置顶、删除均在 AI 面板内完成。

---

## P7 — 增强（按优先级排期）

| 优先级 | 项 | 设计文档 | 状态 |
|--------|-----|----------|------|
| 高 | 任务模式 Ask/Analyze/Vision/Code/Long + 建议切换 + 自动切换设置；xlsx 抽取接入 AI 附件 | §5.4 / §7.7 | ✅ |
| 高 | 「应用建议」结构化 Action + 二次确认 | §7.3 | ✅ `meofind-actions` 解析 / 勾选应用 / 确认 |
| 高 | 通用文件管理 Actions 扩展 | §7.3 | ✅ [ai-meofind-actions-expand-plan.md](./ai-meofind-actions-expand-plan.md) MFA-01~12（copy/trash/tag/archive/navigate 等） |
| 高 | 本机执行结果挂 AI 气泡（非「你」泡） | §7.3 续 | ✅ [ai-local-action-results-plan.md](./ai-local-action-results-plan.md) LAR-01~09 |
| 高 | 本机成功结果自动解读（Observation→Synthesis） | §7.3 续 | ✅ [ai-local-action-synthesize-plan.md](./ai-local-action-synthesize-plan.md) LAS-01~08 |
| 高 | 任务验收闭环（假完成门禁 / TAP） | §7.3 续 | ✅ 阶段 A/B/C/D：[ai-task-acceptance-plan.md](./ai-task-acceptance-plan.md)（D=Vision 辅助，设置默认关） |
| 高 | 引导式流程（流程模式 / 节点图 / 规则库） | §7.3 / §7.7 | ✅ [ai-guided-workflow-design.md](./ai-guided-workflow-design.md) · [ai-guided-workflow-plan.md](./ai-guided-workflow-plan.md) GWP-01~14 |
| 高 | 引导式流程 Phase 2（验收对齐 / 节点 Trace / 详情面板） | §7.3 / §7.7 | ✅ [ai-guided-workflow-observability-design.md](./ai-guided-workflow-observability-design.md) · [ai-guided-workflow-observability-plan.md](./ai-guided-workflow-observability-plan.md) GWP-15~19 |
| 高 | 引导式流程 Phase 3（自动/手动流转 / 节点补注推进） | §7.3 / §7.7 | ✅ [ai-guided-workflow-manual-advance-design.md](./ai-guided-workflow-manual-advance-design.md) · [ai-guided-workflow-manual-advance-plan.md](./ai-guided-workflow-manual-advance-plan.md) GWP-20~24 |
| 高 | Slash Commands（`/summarize` 等） | §7.5 | ✅ `/summarize` `/rename` `/translate` `/find-duplicates` `/readme` |
| 中 | Output 失败 →「让 AI 解释」→ `focusOrCreate(.ai)` | §7.13 | ✅ 失败横幅按钮 |
| 中 | 预览区划词发送到 AI | §7.2 | ✅ 文本预览右键「发送选区到 AI」 |
| 中 | 聊出来的脚本 → 存为 Snippet | §7.6 | ✅ 助手气泡下「存为 Snippet」 |
| 中 | 用量与成本可视化 | §7.9 | ✅ 设置 → AI → 用量（本机估算） |
| 低 | 隐私目录 → 本地模型提示 | §7.8 | ✅ 发送前敏感路径警告 |
| 低 | 双文件对比、智能整理向导 | §7.14、§7.15 | ✅ 右键对比 / 整理；空白区「在此向 AI 提问」 |
| 低 | 操作录制 → AI 优化脚本 | §7.16 | ✅ 录制回顾「让 AI 优化」 |
| 高 | 多窗口 AI 对话隔离（共享历史 / 每窗工作区） | §7.18 | ⏳ 阶段 A 完成（MW-01~04）；B/C 见 [ai-multi-window-chat-plan.md](./ai-multi-window-chat-plan.md) |
| — | ~~预览旁专用 AI 分栏~~ | 改用 Dock 把 AI 移到右侧（§7.19） | — |
| 远期 | 语义索引 | §7.10 | ⏳ 路线图后期 |

---

## P8 — Snippet 示例迁移

- [x] 用 `meofind ai` 重写 `docs/snippets-claude-ai.json` 前 5 条 shell 示例（火山引擎 Python 示例仍独立）
- [ ] 内置 Snippet 包更新说明（Release Notes）

---

## 风险与依赖

| 风险 | 缓解 |
|------|------|
| AI 与 Output 职责混淆 | AI 独立 `PanelKind`；Output 只保留「让 AI 解释」跳转 |
| 右侧 stack 高度公式不含 AI | 已支持：AI 可进 stack，按标签顺序堆叠并预留 `preferredSize.heightPoints` |
| 多进程写 SQLite | WAL 模式 + 短事务；CLI 只做 INSERT |
| GUI App PATH 与终端不一致 | CLI 自包含，不依赖用户 shell 里的 `claude` |
| 批量 AI 成本 | §7.22 队列限速 + §7.9 用量提示 |
| API Key 泄露 | Key 存 Application Support 私有文件（0600）；导出配置排除 Key 文件 |
