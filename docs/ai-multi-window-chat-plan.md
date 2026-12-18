# AI 多窗口对话隔离 — 实施计划

> 设计补充见 [ai-assistant-design.md](./ai-assistant-design.md) §7.18（多窗口规则）。  
> 总表入口：[ai-assistant-plan.md](./ai-assistant-plan.md) P7。  
> 状态：阶段 A 已完成（2026-03）；阶段 B/C 待做

---

## 目标

多 Explorer 窗口下，AI 对话面板 **不再镜像同步** 前一窗口的活跃会话 / 草稿 / 流式状态。

原则（文件管理器视角）：

| 层 | 作用域 | 说明 |
|----|--------|------|
| 会话历史、CLI↔GUI 贯通 | **进程共享** | 仍用 `AISessionStore`；满足「Snippet/CLI 历史可见」 |
| 供应商 / 模型 / 用量 / 模式偏好 | **App 共享** | `AIProviderStore`、UserDefaults 偏好 |
| 当前会话、草稿、附件、流式 UI | **按窗口隔离** | 对标该窗的 path / selection / Dock |

类比：两个 Finder 窗口可打开同一路径，但选中与滚动互不影响；新窗口不克隆另一窗的选中。AI 同理：**历史可共用，当前工作区不可镜像。**

---

## 非目标

- 为每个窗口启动独立 MeoFind 进程  
- 每窗口私有、互不可见的会话库（会破坏 CLI 历史贯通）  
- 本阶段做「按目录自动粘会话」的完整智能（见阶段 C）  
- 本阶段强制同 session 双窗并发双写（阶段 B 再加互斥提示）

---

## 架构结论（最佳方案）

```
AISessionStore.shared          ← 进程单例，持久化
AIChatService / ProviderStore  ← 进程单例，调用与配置
AIChatController（每窗一份）   ← activeSessionID / draft / attachments / streaming
ActiveWindowAICenter           ← 注册各窗 controller；外部入口路由到 key window
```

- **新窗口默认**：新工作会话（或空态「开始新对话」），**不**继承他窗的 `activeSessionID` / draft / 流式。  
- **右键 / 拖拽 / 本窗 Output「让 AI 解释」**：写入 **该窗** controller，并 `focusOrCreate(.ai)` 于该窗 Dock。  
- **CLI / Snippet**：仍写共享 Store；可选通知 key window 切换到该 session（设置项可后续加；首版默认：写历史 + 若需展示则切 key window）。

---

## Issue 索引

```
阶段 A（体感修复）
  MW-01 每窗 AIChatController + 面板解绑 shared
  MW-02 新窗默认新会话 / 空态
  MW-03 入口路由（右键 / Bridge / Output / Applier）→ 本窗或 key window
  MW-04 文档勾选 + 手工验收 + build_install

阶段 B（稳健并发）
  MW-05 流式按 session 键控；同 session 单写者
  MW-06 他窗打开同 session 的占用 / 只读提示
  MW-07 CLI 结果：「仅写历史」vs「在前台窗打开」（设置）

阶段 C（目录智能，可选）
  MW-08 session 元数据 boundDirectory / last cwd
  MW-09 进入目录时建议「继续该目录对话」
```

---

## 阶段 A — 体感修复

### MW-01 每窗控制器 + 解绑 shared

- [x] `AIChatController` **不再**作为面板 UI 的唯一 `static shared` 来源；每个 `ContentView` / Explorer 窗口持有自己的 `@StateObject` 实例（仍注入 `AISessionStore.shared` 等）。  
- [x] 新增 `ActiveWindowAICenter`（对标 `ActiveWindowLayoutCenter`）：弱引用注册各窗 controller，暴露 `keyWindowChat` / `resolve(for layout:)`。  
- [x] `AIPanelView`、气泡子视图改为观察 **注入的** controller（`EnvironmentObject`），禁止面板内写死 `.shared`。  
- [x] 设置页中「跟控制器绑定的偏好」（如 auto-switch mode）：继续经 UserDefaults 同步；`aiChatPreferencesDidChange` 广播到各窗实例。

**验收**：开两窗，改 A 窗草稿，B 窗草稿不变；A 切换历史会话，B 的当前会话 id 不变。

### MW-02 新窗默认新会话

- [x] 窗口级 `AIChatController` 初始化时：**不**自动选中 `sessions.first`；`bootstrap: .emptyWorkspace`，首次发送 / 加附件时 `ensureSession` 建新会话。  
- [x] 他窗正在流式时，新窗不受影响（各自 `streamTask`）。

**验收**：窗口 A 有长对话并流式中 → 开新窗口 B → B 的 AI 面板为空/新会话，且不显示 A 的流式气泡。

### MW-03 入口路由

- [x] `ContentView` 右键「加入对话」→ 本窗 controller + 本窗 `focusOrCreate(.ai)`。  
- [x] `AIBridge` / 空白区提问 / 预览选区：优先 key window 的 controller（与现有 `focusAIPanel` 一致）。  
- [x] `OutputPanelView`「让 AI 解释」→ 该 Output 所在 `layout` 对应的 controller。  
- [x] `AIActionApplier.appendActionResultSummary` → 触发应用建议的那个 controller（由视图传入，禁止写死 shared）。  
- [x] CLI `AICLIRequestHandler`：写入 Store 后，若需展示则 `selectSession` 到 **key window** controller（不广播到所有窗）。

**验收**：在 B 窗右键加入文件，仅 B 窗 AI chip 增加；A 窗 chip 不变。

### MW-04 验收与收尾

- [x] 更新本文件勾选；§7.18 与 plan 总表状态一致。  
- [x] 实现侧：双窗独立 controller / 草稿 / 活跃会话；请在 `/Applications/MeoFind.app` 手工点验。  
- [x] `./build_install.sh` 安装到 `/Applications`。

---

## 阶段 B — 稳健并发

### MW-05 流式键控

- [ ] `AIChatService` / controller 层：进行中的流按 `sessionID` 登记；**同一 sessionID 同时只允许一路流**。  
- [ ] 不同窗口、**不同** session 允许并行流式。

**验收**：A 窗 session X 流式中，B 窗 session Y 可同时发送；B 对 X 发送被拒绝或排队并有提示。

### MW-06 同 session 占用提示

- [ ] 若 B 切换到 A 正在流式写入的 session：只读展示或条幅「另一窗口正在回复」。  
- [ ] 删除会话：若他窗 `activeSessionID` 命中，该窗回退到新会话 / 列表首条，**不**强行改未打开该 session 的窗口。

### MW-07 CLI 展示策略

- [ ] 设置项（可选默认「写历史 + 前台窗打开」）：  
  - 仅写入历史  
  - 在前台（key）窗口打开该 session  

---

## 阶段 C — 目录智能（可选）

### MW-08 / MW-09

- [ ] 会话元数据增加 `boundDirectory` 或 last cwd。  
- [ ] 新窗 / 切目录时可建议「继续上次在此目录的对话」，**默认仍不静默克隆**。

---

## 风险

| 风险 | 缓解 |
|------|------|
| 遗漏某处仍写 `AIChatController.shared` | grep 清零 UI 路径；shared 仅作临时兼容或删除 |
| Applier / 自动追问串窗 | 结果摘要与 continue 必须带发起方 controller |
| 设置页与多 controller 偏好不同步 | 偏好走 UserDefaults；各实例 `didSet` 读写同一 key |
| CLI 与 GUI 抢同一 session | 阶段 B 互斥；阶段 A 至少不广播到所有面板 |

---

## 完成定义（阶段 A）

1. 新开 Explorer 窗口，AI 面板不显示他窗当前对话内容，草稿不同步。  
2. 本窗「加入对话」只影响本窗。  
3. 历史列表仍能看到全部会话（含 CLI）；切换历史只影响本窗。  
4. 已 `build_install`，可在 `/Applications` 验证。
