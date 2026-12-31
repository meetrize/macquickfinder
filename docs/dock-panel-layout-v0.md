# 可停靠面板布局 — v0.2 规范

> **状态**：v0.2（2026-03-16）— 在 v0.1 基础上纳入 `PanelKind.ai`（AI 助手为独立可停靠面板）  
> **范围**：数据模型 + 区域规则 + 分阶段落地；本文件不包含实现代码。  
> **原则**：外壳统一，内容特化（Output / Preview / Git / Snippets / **AI** 业务 UI 各自保留；**AI 不嵌入 Output**）。  
> **关联**：[ai-assistant-design.md](./ai-assistant-design.md)（AI 面板内容与入口）；布局「放哪」一律走本 Dock 规范。

---

## 0. 已拍板决策（不可随意改）

| # | 议题 | 决定 |
|---|------|------|
| 1 | 双栏 × 右侧 | **窗口级一份** trailing（方案 A）；不再每栏一套 |
| 2 | 底部列数 | **默认上限 2**；设置可开到 **4** |
| 3 | Preview 位置 | **默认右侧**；允许显式移到底部 |
| 4 | Output 多开 | Dock 层最多 **1 个** Output 实例；默认**不**挂到底部宿主（「显示终端」或显式移入才挂载）；底部一律宿主标签（含仅终端时），关闭在标签上；JobStore 仍可多 Job，dock 内 **隐藏 Job 标签栏** |
| 5 | Stack 全折叠 | **保留区域 chrome 细条**；不等于隐藏/关闭 |
| 6 | 右 / 底能力不对称 | 右：`tabs` \| `stack`，**禁止 columns**；底：`tabs` \| `columns`，**禁止 stack** |

变更以上任一条须显式修订本文件版本号（v0.3+）。

> **v0.2 说明**：新增 `PanelKind.ai` **不修改**上表六条决策；AI 为单例可停靠面板，默认 bottom，与 Output 并列而非嵌入（见 §4.5）。

---

## 1. 目标与非目标

### 目标

- Preview / Snippets / Git / Output / **AI** 可置于 **右侧** 或 **底部**
- 右侧：Stack（上下）或 Tabs；不可左右分栏
- 底部：Tabs 或 Columns（每列内 Tabs）；默认可 2 列，最高 4 列
- 跨区域移动实例；区域内排序 / 并入标签
- 持久化为统一「布局文档」，替代散落显隐 Bool 作为权威源
- **AI 只负责面板内容**；显示区域、标签/分栏/搬家复用本 Dock，不另做一套布局状态机

### 非目标

- 左侧边栏并入 dock
- 浏览器区变成可停靠面板
- 浮动窗通用化（现有 Preview 分离继续特化）
- P0 即做完整拖放落点 UI（菜单搬家可先于拖放）
- 在 Output 内做 Shell⇄AI 模式切换，或把 AI 会话做成 Output Job 标签（见 [ai-assistant-design.md](./ai-assistant-design.md)）

---

## 2. 概念一览

```text
WindowDockLayout
├─ instances: [PanelInstanceID: PanelInstance]   // 权威实例表
├─ trailing: DockRegion                          // 窗口级右侧
├─ bottom: DockRegion                            // 窗口级底部
└─ rightPanelAutoHide: Bool                      // 映射原 auto/pinned

DockRegion
└─ Host（互斥）
    ├─ tabs      → PanelTabGroup
    ├─ stack     → PanelStack          // 仅 trailing
    └─ columns   → [PanelColumn]       // 仅 bottom；每列内 Tabs
```

**Dock 标签** ≠ **Output 内 Job 标签**：后者仍由 `JobStore` / Output 面板内部管理。

---

## 3. 数据模型

### 3.1 标识与枚举

| 类型 | 取值 |
|------|------|
| `DockRegionID` | `trailing` \| `bottom` |
| `PanelHostMode` | `tabs` \| `stack` \| `columns` |
| `PanelKind` | `preview` \| `snippets` \| `git` \| `output` \| **`ai`**（v0.2） |
| `PanelInstanceID` | UUID |
| `ColumnID` | UUID |

### 3.2 PanelInstance

| 字段 | 说明 |
|------|------|
| `id` | `PanelInstanceID` |
| `kind` | `PanelKind` |
| `title` | 可选；默认由 kind 推导；Output 可用会话/摘要 |
| `isContentCollapsed` | 主要用于 `stack`；全折时仍占 chrome |
| `preferredSize` | 见 SizeHint |
| `kindPayload` | 特化状态（如 Output ↔ job/session、AI ↔ active session id）；布局引擎不解释 |

### 3.3 SizeHint

| 字段 | 用途 |
|------|------|
| `heightPoints` | stack 内绝对高度（如原 git 高） |
| `heightRatio` | stack 内比例（如原 preview/snippets） |
| `columnWidthRatio` | 仅 bottom columns 列宽 |

区域级尺寸在 `DockRegion.regionSize`：`trailingWidth` / `bottomHeight` / `isBottomContentCollapsed`。

### 3.4 宿主载荷

```text
PanelTabGroup
  orderedIDs: [PanelInstanceID]
  selectedID: PanelInstanceID?    // 非空宿主时必须 ∈ orderedIDs

PanelStack
  orderedIDs: [PanelInstanceID]   // 自上而下

PanelColumn
  id: ColumnID
  tabs: PanelTabGroup
  widthRatio: Double              // 列宽比，使用前归一化

DockRegion
  id, isVisible, hostMode
  tabs | stack | columns          // 按 hostMode 互斥
  regionSize
```

### 3.5 不变量（读写均须校验）

1. 每个实例 ID 至多出现在一个宿主槽位。  
2. `trailing.hostMode ∈ {tabs, stack}`。  
3. `bottom.hostMode ∈ {tabs, columns}`。  
4. `columns.count ∈ [1, maxBottomColumns]`；`maxBottomColumns` 默认 2，设置 ∈ [2,4]。  
5. Tab 组非空时 `selectedID` 合法。  
6. `preview` / `snippets` / `git` / **`ai`**：**全局至多 1 实例**（单例）。  
7. `output`：**全局至多 1 实例**（v0.1 起；Job 仍可多开，见决策 #4）。  
8. 空宿主 ⇒ 区域 `isVisible = false` 且不占布局空间。  
9. **旧 layout JSON**（无 `ai`）：合法；首次 `focusOrCreate(.ai)` 才写入 AI 实例（schema 仍可读 v1 文档；新增 kind 向后兼容）。

---

## 4. 区域规则

### 4.1 trailing（右侧）

- 单列定宽；模式 `stack`（默认，兼容现状）或 `tabs`。  
- **禁止** columns / 左右拆分；非法落点吸附为「插入 stack」或「并入 tabs」。  
- Stack：可排序、竖向分割、单卡折叠；允许全部折叠（留细条）。  
- Tabs：一次显示一个实例；建议懒挂载重面板。  
- `rightPanelAutoHide == true` 且无有效选中：不绘制区域，**不改** instances / 宿主结构。

**模式切换**

- Stack → Tabs：保留顺序；`selectedID` = 首个未折叠，否则第一个。  
- Tabs → Stack：按 `orderedIDs` 展开；高度用 `preferredSize` 或均分。

### 4.2 bottom（底部）

- 主区下方全宽（仍在左侧栏右侧，与现 Output 几何一致）。  
- 默认 `tabs`；可拆为 `columns`（默认最多 2）。  
- **禁止** stack。  
- 列内各自 Tabs；列间水平分割。  
- 区域级高度与整区折叠（兼容现 Output 折到标题栏）。

**模式切换**

- Tabs → Columns(2)：当前选中进新列；其余留在原列。  
- Columns → Tabs：左→右列、列内顺序展平；`selectedID` = 原焦点列选中。

### 4.3 跨区域移动

- 右侧 ↔ 底部 = **搬家**（非复制）。  
- 源区空则隐藏；目标区自动显示。  
- 单例 kind 已存在于目标：聚焦已有实例，不新建。  
- Output 已达 1 实例：拒绝再新建，改为聚焦已有「终端」（菜单「显示终端」）。
- AI 已存在：拒绝再新建，改为聚焦已有「AI」面板（菜单「显示 AI」/ 工具栏 ✨）。

### 4.4 默认落点

| Kind | 工具栏/菜单「显示」默认区 |
|------|---------------------------|
| preview / snippets / git | trailing |
| output | bottom |
| **ai** | **bottom**（对话需要高度；常与终端并列；可显式移到右侧） |

Preview / AI 进非默认区仅通过「移到右侧/底部」或拖放等显式操作。

### 4.5 AI 与 Output 的边界（v0.2）

| | Output（终端） | AI |
|--|----------------|-----|
| `PanelKind` | `output` | `ai` |
| 实例数 | 至多 1 | 至多 1（单例） |
| 默认区 | bottom | bottom |
| 进 trailing | 强制 `hostMode = tabs`（避免 stack 高度公式） | **同样建议强制 tabs**（或给 `preferredSize.heightPoints` 后再允许 stack；P5 实现时二选一写死） |
| 内容 | Shell / Job / 命令框 | 对话、引用 chip、会话历史、变更计划（业务在 `AI/`） |
| 禁止 | 在 Output 内切换「AI 模式」 | 另起一套右/底显隐 Bool |

入口统一：`focusOrCreate(.ai, defaultRegion: .bottom)`；搬家：`moveKind(.ai, to:)` / 拖放。

---

## 5. 与双栏浏览器

- **仅窗口级 trailing**；取消「每 `ExplorerPaneID` 一套右侧 chrome」作为权威模型。  
- 迁移：以 **primary** 的显隐/宽高/折叠为准；secondary 的右侧几何不迁入（路径等浏览器状态保留）。  
- 双栏时右侧画在窗口主内容最右侧（实现细节 P0/P1 再定，语义先冻结为窗口级）。

---

## 6. 现有状态 → v0 映射

| 现有 | v0 |
|------|-----|
| `showPreview/Snippets/Git`（desired） | trailing.stack 中对应实例是否存在；期望组合可存「上次 desired」或关闭时软删除策略（P0：存在即 desired） |
| `previewPanelWidth` | `trailing.regionSize.trailingWidth` |
| `previewSnippetsSplitRatio` / `gitPanelHeight` | 实例 `preferredSize` |
| `is*ContentCollapsed` | 实例 `isContentCollapsed` |
| `RightPanelMode` | `rightPanelAutoHide`（auto=true, pinned=false） |
| Output visible/height/collapsed | bottom 含 output 实例 + regionSize |
| Output Job tabs | **不映射**；仍在 Output 面板内 |
| secondary 右侧 prefs | 丢弃几何；不阻塞迁移 |

工具栏语义：`existsInLayout(kind)` / `focusOrCreate(kind, defaultRegion)`，不再写三套独立 Bool 为权威。

---

## 7. 分阶段落地

### P0 — 模型置换（行为外观不变）

**目标**：引入 `WindowDockLayout` 为权威；UI 仍表现为「右侧固定三栈 + 底部单 Output」。

清单：

- [x] 定义序列化 schema（`schemaVersion = 1`）与校验器（不变量 §3.5）
- [x] `ExplorerWindowLayoutState` / `WindowDockLayoutStore` 读写 `WindowDockLayout`；旧 UserDefaults **一次性迁移**
- [x] 适配层：`ExplorerPaneChromeState` + Output 属性经 Store 读写；`RightPanelStackView` / `OutputPanelView` API 不变
- [x] 双栏：`primaryChrome === secondaryChrome`（窗口级 trailing）
- [x] 回归测试：`DockLayoutP0Tests`、`RightPanelModeTests`、chrome 共享用例
- [x] **不做**：tabs/columns UI、跨区移动、拖放

**完成标准**：用户无感；旧 prefs 升级后布局一致；新写入走 `dock.layout.v1`（旧散落键不再写入）。

#### P0 实现备注（2026-03-16）

| 项 | 说明 |
|----|------|
| 权威键 | `AppPreferences.Layout.dockLayoutV1`（`dock.layout.v1`） |
| 迁移 | 首次无 JSON 时从 primary 旧键 + Output 旧键构建；secondary 几何丢弃 |
| 多窗口 | 运行期各窗独立内存态（拖预览宽度等互不影响）；持久化 last-writer-wins；`rightPanel.mode` 仍单独键 + 通知跨窗同步 |
| 代码 | `Sources/Explorer/DockLayout/*` |

### P1 — 右侧 Tabs ↔ Stack

- [x] trailing `hostMode` 切换 UI（设置分段控件 + 面板菜单）
- [x] Tabs 宿主 chrome（满高矩形标签）
- [x] 实例排序（tabs 拖放 / 左移右移；stack 菜单上移下移，顺序供切到 tabs 使用）
- [x] 懒挂载：tabs 模式仅构建当前选中面板

#### P1 实现备注（2026-03-16）

| 项 | 说明 |
|----|------|
| 切换入口 | 设置 → 通用 →「右侧面板布局」；右侧面板菜单按钮 |
| Stack 视觉顺序 | 仍固定 Preview→Snippets→Git（高度算法依赖角色）；`orderedIDs` 自定义序主要服务 Tabs |
| 多窗口 | 运行期不广播 dock JSON；各窗 Store 独立，避免拖预览宽度等联动 |

### P2 — 面板身份统一 + 跨区移动（菜单）

- [x] Output 注册为 `PanelInstance`；最多 1 实例（v0.1）
- [x] 菜单：「移到右侧」「移到底部」「显示终端」（聚焦/创建，不新建第二实例）
- [x] 默认落点：`focusOrCreate`（Preview→trailing，Output→bottom）
- [x] 工具栏 Output 开关改走 `focusOrCreate` / `hasVisibleOutput`

#### P2 实现备注（2026-03-16；v0.1 修订）

| 项 | 说明 |
|----|------|
| API | `WindowDockLayoutStore+Docking`：`moveKind` / `focusOrCreate` / `addOutputInstance`（满则聚焦） |
| 右侧 Output | Tabs 嵌入 `OutputPanelView(embedStyle: .fillContainer)`；Stack 底部固定条 |
| 底部多面板 | `BottomDockHostView` 标签栏；`chromeDensity: .hostEmbedded` 隐藏 kind 标题与折叠/关闭 |
| Output 单实例 | `PanelKind.maxOutputInstances = 1`；`ensureSingleOutputInstance`；历史 `outputSecondary` 仅迁移裁剪 |

### P3 — 底部分栏

- [x] `columns`，默认 max=2
- [x] 设置项 `maxBottomColumns` ∈ {2,3,4}
- [x] Tabs ↔ Columns 转换规则 §4.2
- [x] 最小列宽与窗口过窄时拒绝拆分

#### P3 实现备注（2026-03-16）

| 项 | 说明 |
|----|------|
| API | `WindowDockLayoutStore+BottomColumns`：`splitBottomColumn` / `mergeBottomColumnsToTabs` / `setMaxBottomColumns` / `canSplitBottom` |
| UI | `BottomDockHostView` 多列 + `DualPaneSplitDivider`；菜单「拆分为多列 / 合并为标签」 |
| 下限 | 单列 ≥160pt；过窄返回 `rejectedTooNarrow` |
| 设置 | 通用 →「底部分栏列数上限」2/3/4 |

### P4 — 拖放落点

- [x] 区域高亮、插入指示、非法落点吸附
- [x] 与 AppKit FileList / Output 文本层命中、z-order 回归
- [ ] （可选）三/四列手势与设置上限拉齐

#### P4 实现备注（2026-03-16）

| 项 | 说明 |
|----|------|
| 载荷 | `DockPanelDragPayload`：`dock-panel\|uuid\|kind`（plainText 前缀，避开 fileURL） |
| 决议 | `DockDropResolver` → accept / snap / reject；Store `applyDockDrop` |
| UI | 右侧标签+区域、底部标签+列/区 `onDrag`/`onDrop` + `dockDropHighlight` |
| 吸附 | Output → trailing 强制 tabs（`outputForcesTrailingTabs`） |
| 可选未做 | 拖放手势直接拆出第 3/4 列（仍用菜单 + `maxBottomColumns`） |

---

## 8. 性能与可复用性约束（全程有效）

- 保留 selection lane / 延迟挂载重面板；Host 切换不得无条件重建 FileList。  
- 拖拽中尺寸只写内存，松手再持久化（沿用现 Output/分割条策略）。  
- 统一复用：Host chrome、分割条、校验器；**禁止**为每个 kind 再复制一套布局状态机（含即将加入的 `ai`）。  
- Dock 不替代 Output 内 Job 模型，也不替代 AI 内会话历史；避免「Dock 标签 / Job 标签 / AI 会话」三层语义混乱。

---

## 9. P5 — 接入 `PanelKind.ai`（待实现）

> 布局外壳已在 P0–P4 完成；本阶段只把 AI **注册为第五种可停靠面板**。对话 UI 细节见 [ai-assistant-design.md](./ai-assistant-design.md) / [ai-assistant-plan.md](./ai-assistant-plan.md)。

- [x] `PanelKind.ai` + `isSingleton == true`；`DockStableInstanceID.ai` 稳定 UUID
- [x] `DockLayoutValidator`：单例校验覆盖 `ai`（`isSingleton` 含 ai）
- [x] `focusOrCreate` / `moveKind` / 默认落点 `.bottom`；AI 可进 trailing stack（仅 Output 仍 `forcesTrailingTabs`）
- [x] `DockEmbeddedPanel`：`case .ai` → `AIPanelView`（占位文案）
- [x] 工具栏 / 菜单「显示 AI」、快捷键 `⌘⇧I` → `toggleAIPanel` / `focusOrCreate(.ai)`
- [x] 标签文案 i18n（`dock.panel.ai` / `menu.show_ai` 等）+ `compile_localizations.sh`
- [x] 回归：无 ai 的旧 layout 可加载；`DockLayoutAITests`

**完成标准**：用户可把 AI 面板放到右或底、与终端/预览并列标签或分栏；**无需**理解「AI 模式」；搬家手势与 Preview/Git 一致。  
**对话 / 模型 / 引用**：见 [ai-assistant-plan.md](./ai-assistant-plan.md) P0–P2 / P4+（本 P5 仅空壳）。

---

## 10. 修订记录

| 版本 | 日期 | 说明 |
|------|------|------|
| v0 | 2026-03-16 | 初版冻结；拍板 §0；含 P0–P4 清单 |
| v0 + P0 | 2026-03-16 | P0 落地：DockLayout 模型/迁移/Store；窗口级共享 chrome |
| v0 + P1 | 2026-03-16 | P1：右侧 tabs↔stack、标签栏、排序、懒挂载 |
| v0 + P2 | 2026-03-16 | P2：跨区移动、Output 双实例、focusOrCreate、BottomDockHost |
| v0 + P3 | 2026-03-16 | P3：底部分栏 columns、列宽拖拽、maxBottomColumns 设置 |
| v0 + P4 | 2026-03-16 | P4：跨区拖放、落点高亮、Output→右侧吸附 tabs |
| v0.1 | 2026-03-16 | 决策 #4→Dock 最多 1 Output；hostEmbedded chrome；`isBottomDockVisible`；`DockTabChip`；空列塌缩 |
| **v0.2** | 2026-03-16 | 纳入 `PanelKind.ai`；§4.5 与 Output 边界；新增 §9 P5 接入清单；AI 不嵌入 Output |
