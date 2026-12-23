# 自定义右键菜单（Context Menu Actions）— 设计方案

> 状态：方案已拍板，Phase A 已完成  
> 目标：在文件行 / 文件夹 / 空白处提供**用户可配置**的右键菜单项，动作覆盖打开、复制移动、Shell、以及后续可扩展的全能操作。  
> 关联现状：`FileListRowContextMenuBuilder`、`FileListBlankMenuController`、Snippets（`%p` 等变量）、工具栏 `CustomOpenAppAction` / `OpenAppExecutor`、Services 子菜单。  
> 实施计划：[custom-context-menu-plan.md](./custom-context-menu-plan.md)  
> **已锁定**：默认 `beforeSnippets`；Shell + 引用 Snippet 并存；首版不隐藏内置项；多选 open 与工具栏一致。

---

## 一、动机与边界

### 1.1 动机

内置右键已覆盖打开、剪切复制、压缩、AI、Snippets、Services 等，但：

- 菜单结构**写死在代码里**，用户无法增删、改名、调序；
- Snippets 能力强，但始终挂在「代码片段」子菜单下，不能升成一级入口；
- 工具栏已有「用某 App 打开」，**未注入**到右键。

用户需要一个与「工具栏自定义 / Snippets」同级的**右键动作工作室**。

### 1.2 非目标（首版不做）

- 完全重排 / 隐藏**系统内置**每一项（Open / 删除 / AI…）——可作二期「布局模式」；
- 替换 macOS Services 体系；
- 侧边栏收藏夹 / 设备 / 路径栏面包屑的自定义（可复用同一数据模型，渲染后接）；
- 在 Finder 里注入 MeoFind 菜单（需 Finder Sync / 扩展，另立项目）。

首版聚焦：**文件列表「行右键」+「空白右键」上的用户自定义项**。

---

## 二、产品原则

1. **配置驱动**：菜单项 = 数据（JSON），非硬编码。
2. **可见性与动作分离**：先决定「何时出现」，再决定「点了做什么」。
3. **复用执行器**：打开 App → `OpenAppExecutor`；Shell → Snippet 变量展开 + JobStore；复制/移动 → 现有 `FileOperations`。
4. **安全默认**：破坏性动作需确认；Shell 默认非静默；路径越界有提示。
5. **与 Snippets 共生**：自定义菜单可「引用已有 Snippet」或「内联一条命令」；不强迫用户二选一。

---

## 三、你提的四点 + 建议补强

| # | 你的需求 | 方案落点 |
|---|----------|----------|
| 1 | 文件 / 文件夹 / 空白 / 全部 | `ContextTarget` 多选（见 §4.2） |
| 2 | 菜单名称 | `title` + 可选本地化 / 动态标题模板 |
| 3 | 多种动作 | `ActionKind` 枚举可扩展（见 §5） |
| 4 | 顺序 | `order` + 配置窗拖拽排序 |

**建议补充的能力（强烈建议首版就规划进模型）：**

| 能力 | 为什么需要 |
|------|------------|
| **启用开关** | 临时关掉某项，不必删除 |
| **分组 / 分隔线** | 多项时可读性；`kind: separator` 或 `groupId` |
| **子菜单** | 「用…打开」「发送到…」类折叠 |
| **匹配条件（过滤器）** | 仅 `.jpg` / 仅多选 / 仅网络卷 / 名称正则——否则「全能」会刷屏 |
| **多选策略** | 单文件 / 多文件 / 仅单选可用 |
| **图标** | SF Symbol 或 App 图标，贴近原生观感 |
| **快捷键（可选）** | 与 Shortcuts 设置冲突时要声明优先级 |
| **确认策略** | never / always / destructiveOnly |
| **工作目录** | Shell 在 cwd / 选中父目录 / 固定路径 |
| **失败反馈** | 输出面板 / Toast / 系统通知 |
| **导入导出** | JSON 分享配置；备份恢复 |
| **内置模板** | 「用 VS Code 打开」「复制到桌面」「上传到…」一键添加 |
| **与内置菜单相对位置** | 插在顶部 / 底部 /「Snippets 前」等锚点（避免只能堆在末尾） |
| **禁用时灰显 vs 隐藏** | 条件不满足时的 UX |

---

## 四、配置模型（核心）

### 4.1 存储

- 路径建议：`~/Library/Application Support/MeoFind/ContextMenuActions.json`（或与现有 prefs 旁路的 App Support 目录一致）。
- 版本字段 `schemaVersion`，便于迁移。
- `ContextMenuActionStore`：`@MainActor`，`Codable` 读写，变更后刷新菜单构建缓存。

### 4.2 目标表面（你的第 1 点）

```text
ContextTarget（可多选）:
  - file        // 选中至少一项，且含文件（非目录）
  - folder      // 选中至少一项目录
  - blank       // 列表空白处（无选中或点空白）
  - anySelection // 任意选中（文件或文件夹）——便捷别名
```

配置 UI 用勾选：**文件 / 文件夹 / 空白**；「全部」= 三项全勾。

补充规则：

- 仅勾「文件」且当前选中是文件夹 → **不显示**（或灰显，由 `unavailablePolicy` 决定）。
- 勾「空白」的项**不出现在行右键**；勾「文件/文件夹」的项**不出现在空白菜单**（除非也勾了空白）。

### 4.3 菜单项结构（示意）

```json
{
  "schemaVersion": 1,
  "items": [
    {
      "id": "uuid",
      "enabled": true,
      "title": "用 VS Code 打开",
      "titleTemplate": null,
      "icon": { "sfSymbol": "chevron.left.forwardslash.chevron.right" },
      "order": 10,
      "groupId": "editors",
      "placement": "afterBuiltinOpen",
      "targets": ["file", "folder"],
      "match": {
        "extensions": [],
        "nameRegex": null,
        "selectionCount": "oneOrMore",
        "volumeKinds": ["local", "network"]
      },
      "unavailablePolicy": "hide",
      "confirm": "never",
      "action": {
        "kind": "openWithApp",
        "bundleIdentifier": "com.microsoft.VSCode",
        "appPath": null,
        "selectionPolicy": "allSelected"
      }
    }
  ],
  "groups": [
    { "id": "editors", "title": "编辑器", "order": 0 }
  ]
}
```

### 4.4 显示位置锚点 `placement`

| 值 | 含义 |
|----|------|
| `top` | 自定义区最前（内置 Open 之前或紧随其后，产品定一条默认） |
| `afterBuiltinOpen` | 「打开」一段之后 |
| `beforeSnippets` | Snippets 子菜单之前 |
| `beforeServices` | Services 之前 |
| `bottom` | 菜单最末 |
| `submenu:groupId` | 收入命名子菜单 |

顺序：同 `placement` 内按 `order` 升序；配置窗拖拽改 `order`。

---

## 五、动作类型（你的第 3 点 + 扩充）

### 5.1 首版建议支持（P0）

| kind | 说明 | 复用 |
|------|------|------|
| `openWithApp` | 用指定 App 打开选中项（或仅启动 App） | `OpenAppExecutor` / 工具栏同款 |
| `openFolder` | 在 MeoFind 新窗口 / 当前窗打开目录；或在 Finder 显示 | 现有 navigation / reveal |
| `revealInFinder` | 在访达中显示 | 已有 |
| `copyToPath` | 复制到固定目录或弹面板选目录 | `FileOperations` |
| `moveToPath` | 移动到固定目录或弹面板 | 同上 + 破坏确认 |
| `runShell` | 任意 shell；路径用变量展开 | SnippetExpander + JobStore |
| `runSnippet` | 引用已有 Snippet id | `SnippetExecutor` |
| `separator` | 分隔线 | — |

**Shell 变量**：直接复用 Snippets 目录（`%p` `%P` `%f` `%F` `%d` `%n` `%b` `%e` `%q` `%Q` `%h` `%u` `%w` `%date` `%uuid` `%ask{}` 等），配置窗提供「插入变量」按钮。

### 5.2 强烈建议紧随其后（P1）

| kind | 说明 |
|------|------|
| `openURL` | 打开 URL 模板，如 `https://…?q=%n` |
| `copyTextToPasteboard` | 把展开后的文本拷到剪贴板（路径、URI、自定义格式） |
| `createAliasOrSymlink` | 在目标路径创建别名/符号链接 |
| `setFinderTags` | 打/撤 Finder 标签 |
| `compressTo` | 压缩到指定路径或旁路 zip |
| `notify` | 仅系统通知（可与其它动作组成「动作序列」） |

### 5.3 进阶（P2，模型预留）

| kind | 说明 |
|------|------|
| `actionSequence` | 有序执行多步（先 copy 再 shell） |
| `appleScript` / `automator` | 跑脚本或工作流 |
| `aiPrompt` | 带选中路径打开 AI 面板并预填 prompt |
| `toggleFlag` | 扩展属性 / 自定义标记 |
| `uploadHTTP` | POST 文件（需明确安全与确认） |

### 5.4 「打开应用」三种语义（避免混淆）

配置里拆开或用枚举字段：

1. **用 App 打开选中文件/夹**（传路径）；
2. **仅启动 App**（不传路径）；
3. **用 App 打开当前 cwd**（例如终端类）。

对应工具栏 `CustomOpenAppAction` 的 selection policy，保持一致。

---

## 六、配置窗口 UI

### 6.1 入口

- **设置 → 新 Tab「右键菜单」**（与 Snippets / 快捷键并列）；
- 可选：空白/文件菜单底部「自定义此菜单…」深链打开该 Tab（`SettingsWindowPresenter.stageSelectedTab`）。

### 6.2 布局建议

```text
┌─ 左：列表（可拖拽排序）──────────────────┐  ┌─ 右：编辑器 ─────────────────┐
│ ☑ 用 VS Code 打开          file+folder   │  │ 名称 [____________]  图标 … │
│ ☑ 复制到「归档」            file         │  │ 显示于 ☑文件 ☑文件夹 ☐空白 │
│ ─ ─ 分隔 ─ ─                             │  │ 匹配 扩展名 [.png,.jpg]     │
│ ☑ 在此打开终端              blank+folder │  │ 多选  ○仅单选 ●可多选       │
│ [+] 添加  [模板▾]  [导入] [导出]         │  │ 动作类型 [Shell 命令    ▾] │
└──────────────────────────────────────────┘  │ 命令  [ffmpeg -i %p …    ] │
                                              │ 插入变量…  工作目录…       │
                                              │ 确认 ○无 ●破坏性时 ●总是   │
                                              │ 位置 [Snippets 之前    ▾] │
                                              └────────────────────────────┘
```

### 6.3 交互细节

- 左侧拖拽 = 改 `order`；支持多选批量启用/删除。
- 「测试运行」：对当前文件列表选中项干跑（或打开确认），便于调 Shell。
- 模板库：VS Code / Sublime / Terminal /「复制路径」「移到废纸篓旁目录」等。
- 破坏性 kind（`moveToPath`、含 `rm` 的 shell 启发式）默认 `confirm: destructiveOnly`。

### 6.4 i18n

所有设置文案走 `Localization/Explorer` + `compile_localizations.sh`；**用户自定义的 `title` 原文保存**（不强制进 String Catalog）。

---

## 七、运行时注入

### 7.1 行右键

在 `FileListRowContextMenuBuilder.makeMenu` 末段（或按 `placement`）调用：

`CustomContextMenuBuilder.append(to:menu, context: RowContext)`  

`RowContext` 含：选中 URL 列表、是否含目录、cwd、是否网络卷等。

### 7.2 空白右键

在 `FileListBlankMenuController` / `ContentView.appendToMenu` 中同样 append，只渲染 `targets` 含 `blank` 的项。

### 7.3 可见性算法（摘要）

```text
for item in store.enabledItems.sorted(by: placement, order):
  if not targetsMatch(surface): skip
  if not match.extensions / regex / selectionCount: apply unavailablePolicy
  else: add NSMenuItem → perform(item.id)
```

### 7.4 执行

`CustomContextMenuExecutor.perform(id:)`：

1. 解析 action；
2. 按需确认；
3. 展开变量；
4. 调对应执行器；
5. 失败写入 Output / 警告条。

---

## 八、与现有功能的关系

| 现有 | 关系 |
|------|------|
| **Snippets** | `runSnippet` 复用；自定义菜单是「提升入口 + 非脚本动作」；文档写明「脚本类继续用 Snippets 更合适」 |
| **工具栏 Open App** | 可「从工具栏动作导入」到右键，或共享同一 `openWithApp` 记录（二期合并存储） |
| **Services** | 保留系统 Services；自定义菜单不替代 |
| **AI 菜单** | P2 `aiPrompt`；首版不搬迁内置 AI 项 |
| **Open With** | 系统「打开方式」子菜单保留；自定义是「钉住常用 App」 |

---

## 九、安全与权限

1. Shell / 移动 / 删除类：确认框；可勾选「不再询问」按 item id 记忆。
2. 目标路径在沙盒 / TCC 不可达时：明确错误，引导完全磁盘访问（沿用现有文案）。
3. 不在菜单构建时同步执行重逻辑（扩展名匹配保持轻量）。
4. 导入 JSON：校验 schema，拒绝未知 `kind` 或降级为 disabled 并提示。

---

## 十、分期实施

### Phase A — 骨架可用

- 数据模型 + Store + 设置 Tab（增删改、排序、targets、title）。
- 动作：`openWithApp`、`runShell`、`separator`、`runSnippet`。
- 注入：行菜单 + 空白菜单的 `bottom` / `beforeSnippets`。
- 单测：匹配逻辑、变量展开、JSON 往返。

### Phase B — 文件操作完备

- `copyToPath` / `moveToPath`（固定路径 + 选目录）。
- `revealInFinder` / `openFolder`。
- `placement` 多锚点、分组子菜单、扩展名过滤。
- 导入导出 + 少量模板。

### Phase C — 打磨

- 图标、快捷键、测试运行、与工具栏 Open App 双向同步。
- 可选：内置菜单项显示/隐藏（布局模式）。
- 侧边栏等表面复用同一 Store。

---

## 十一、验收标准（摘要）

1. 仅勾「文件」的项在空白右键不出现；仅勾「空白」的项在文件行不出现。  
2. 自定义「用某 App 打开」对多选文件批量打开（或按策略仅第一项）。  
3. Shell `echo %p` 在输出面板看到正确路径；`%ask{}` 弹出输入。  
4. 拖拽排序后再次打开菜单顺序一致并持久化。  
5. 关掉「启用」后菜单中立即消失。  
6. 中英文设置界面无键名裸露（走 i18n 流程）。

---

## 十二、开放问题（实现前需拍板）

1. **自定义项默认插在哪**：`beforeSnippets` 还是 `bottom`？  
2. **与 Snippets 重复感**：是否允许「一键把 Snippet 提升为顶级菜单项」作为主路径？  
3. **多选 + openWithApp**：一次传全部 URL，还是循环单开？（建议与工具栏政策一致。）  
4. **是否首版就做「隐藏内置项」**：建议不做，以免和系统直觉冲突。  

---

## 十三、文档与规则索引（落地时）

- 本文件为权威设计；实施时另开 `docs/custom-context-menu-plan.md`（Issue 勾选）。  
- UI 文案：`.cursor/rules/i18n-ui-strings.mdc`。  
- 输入框：`KeyEquivalentTextFields`（配置窗路径/命令编辑）。  
- 完成后：`./build_install.sh`。
