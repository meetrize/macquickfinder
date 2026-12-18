# 多标签界面响应速度：分析与优化

> 目标：多标签打开后，点击、切标签、滚动列表仍应迅速可操作。

## 技术背景

- **壳**：AppKit `NSWindow` 原生标签（每个标签是独立 window，同属一个 `tabGroup`）
- **内容**：每标签一棵完整 `ContentView`（SwiftUI）+ `FileList`（`NSTableView` / 缩略图）+ 可选预览 / 双栏 / Git / 输出面板
- **共享单例**：`DirectoryMetadataOverlay`、`DirectoryFSEventsMonitor`、`ThumbnailGenerator`、`PreviewDetachCoordinator`、`FileListFocusRegistry` 等

因此标签数 N 上升时，若不加约束，主线程成本近似 **O(N × 列表刷新)**，体感会从「偶发卡顿」变成「几乎无法操作」。

## 应优先思考的维度

| 维度 | 问题 | 方向 |
|------|------|------|
| 非活动标签是否仍干活 | 后台标签仍 `updateNSView` / 元数据列刷新 / 通知处理 | **选中标签才刷新**；后台只积压 snapshot |
| 共享 Observable 刷新面 | `@ObservedObject` 挂在 `ContentView` 上 → 一处 revision 重绘所有标签整树 | 下沉到叶子 / 改用 `onReceive` 单字段 |
| 元数据广播 | `DirectoryMetadataAppKitBridge` 曾 `forEachTable` 打到全部控制器 | 改为 `forEachSelectedTabTable` |
| 进程级会话 | FSEvents / Git 监视 | 已有 key-window claim；保持「仅前台接管」 |
| 预览常驻 | 每标签内联大图/PDF | 切走释放解码内容，切回再加载 |
| 主线程 I/O | listing 增量刷新、目录大小 | 后台标签跳过；前台已 `Task.detached` |
| 测量 | 多标签 + 切标签 + 点击 | Release 安装后 sample / 体感；Instruments Time Profiler |

## 本轮已落地

1. **`FileListFocusRegistry`**：`isSelectedTabWindow` / `forEachSelectedTabTable(Thumbnail)`  
2. **`DirectoryMetadataAppKitBridge`**：元数据列只刷新选中标签（双栏同窗仍都会更新）  
3. **`FileListTable/ThumbnailController.update`**：非选中标签延后 listing 应用，`didBecomeKey` 时 `flushSuspendedListingIfNeeded`  
4. **`ContentView`**：去掉对 `PreviewDetachCoordinator` 的整树观察；listing/Git/归档等通知加 `isActiveExplorerTab` 门闩  
5. **预览**：失焦**不再** `suspendInlineLoadedContent`（否则可见窗会显示「无法预览」）；仅内存压力等显式路径可卸内容，切回仍走 `reloadSuspendedInlineSessions`  
6. **`FilePreviewView` / `FilePreviewSessionHost`**：仅跟踪 `placement`，避免其它 revision 重绘预览  
7. **收藏侧栏**：后台标签跳过 `syncFromParent` / `refreshRowHighlighting`；高亮只刷可见行（不再 `makeIfNecessary: true` 全建 cell）  
8. **右侧重面板**：失焦且无未保存预览编辑时 `deferHeavyRightPanels = true`，切回 key 后再挂载，避免 N 套预览树常驻  
9. **标签栏样式死循环（2026-11）**：`ExplorerTabBarActiveAppearance` 曾订阅 `NSWindow.didUpdateNotification`；写 tint/`attributedTitle` 会再触发 update → 主线程空闲也在 DFS 整棵标题栏树。多标签 + 选中/预览体感「半秒～一秒」且越用越慢。已改为仅 key/resize/occlusion + revision 合并调度，样式未变则跳过写入；`findTabBar` 缓存 + `NSClassFromString`  
10. **预览观察面**：`FilePreviewView` / `FilePreviewSessionHost` 不再 `@ObservedObject` 全局 `DirectoryMetadataOverlay`；文件夹预览只在本路径 size/count 变化时刷新  
11. **选中弹出右栏**：auto 模式首次因选中显栏时先占位一帧，让列表高亮先上屏再挂预览树  
12. **粘贴板**：`PasteboardPasteAvailability.refreshNow` 无变化时不再 `objectWillChange`（避免 N 份 `FileListView` 同步重绘）  

## 实测（Release → `/Applications/MeoFind.app`）

| 场景 | 结果 |
|------|------|
| 开约 8–9 标签后连切 25 次 | 总耗时约 1.3s（含 50ms sleep），额外开销约 4ms/次 |
| 切标签期间 `sample` | `FavoritesSidebar` / `refreshRowHighlighting` / `DirectoryMetadata` / `makeListRows` 命中为 0 |
| 多标签常驻 RSS | 约 130MB 量级，切标签不再明显暴涨 |
| 列表方向键导航 | 单次开销约数毫秒级 |
| 多标签空闲 `sample`（修前） | 主线程大量 `ExplorerTabBarActiveAppearance.apply` + `findSubview`（didUpdate 死循环） |
| 多标签空闲 `sample`（修后期望） | 不应再出现连续 `applyToVisibleExplorerWindows` / 深层 `findSubview` 尖峰 |

## 验收建议

1. Release 安装 `/Applications/MeoFind.app`  
2. 开 6–10 个标签（不同目录更好）  
3. 连续切标签、点击侧栏、滚动列表、开预览  
4. 期望：切标签后首帧可点；滚动无明显掉帧；后台标签不拖垮前台  
5. 可选：`sample <pid> 3 1` 中不应再出现「每个元数据 revision × 全部标签 table reload」或「全标签侧栏 refreshRowHighlighting」尖峰  

## 标签栏选中样式（macOS 26+）

Tahoe liquid glass 下系统 `NSTabBar` 选中/未选中常几乎无差别。`ExplorerTabBarActiveAppearance` 会：

- 给当前标签加强调色玻璃 tint + 半粗标题  
- 未选中标签保持淡底与次要标题色  
- **仅**在 key / resignKey / resize / occlusion 与 `bumpTabBarRevision` 时合并重绘  
- **禁止**订阅 `didUpdate`（写样式会触发 update，形成主线程死循环）  

## 双标签点选高亮延迟（2026-12）

症状：只要打开 **两个标签**，点击文件要等很久才出现选中高亮（关预览也慢）。

根因：`selectRowIndexes` 同步触发 `selectionDidChange` → `selectionSet` → `ContentView.@State selection`，在 **同一 mouseDown 栈**里重建整棵 Explorer（侧栏/列表行/工具栏/输出栏/右栏）。自定义 `FileListRowView.drawSelection` 要等主线程空出来才画，体感就是「点了半天才高亮」。

修复：

1. `scheduleSelectionSet`：AppKit 先改选中并 `displayIfNeeded`，SwiftUI binding **下一拍**再写  
2. `pendingSwiftUISelectionIDs`：防止 `updateNSView` 用旧 binding 把高亮冲掉  
3. 去掉 mouseDown 里重复的同步 `syncSelectionFromTable`（delegate 已处理）  
4. `refreshVisibleNameLabels` / ContentView `onChange(selection)` 侧栏 Git 再延后  

验收：两标签连点，高亮应跟手；预览/Git 可略滞后。

## Phase A：选中迁出 ContentView 根（2026-12）

目标：多标签下点选不再触发整棵 `ContentView` 重建。

| 机制 | 说明 |
|------|------|
| `ExplorerWindowSessionStore` | 每窗口选中真相；`commitSelection` / `primaryPreviewID` |
| `ExplorerWindowSessionHolder` | ContentView 用 `@State` 持有引用，**不**订阅 `@Published` |
| Selection Lanes | 右栏显隐 / FileList Binding / Output / 副作用叶子订 store |
| FileList 粘贴板 | 去掉 `@ObservedObject`，只 `onReceive($cutItemPaths)` |

### Phase B / C（续）：Browser 热路径 + PreviewLane（2026-12）

| 机制 | 说明 |
|------|------|
| `FileListView` 闭包选中 | `selectionGet` / `selectionSet`，点选**不再**重建 `makeListRows` |
| Host 无 `@Binding` selection | `updateNSView` 不因写回 store 触发；listing 指纹未变走 selection-only |
| `ExplorerFileListExternalSelectionSyncLane` | Reveal / 外部清空时对账 AppKit 选中 |
| 副栏 `selectionStore` | `ExplorerPaneState` 选中独立 store，点选不刷整列 |
| `ExplorerRightPanelVisibilityLane` | 不用 `@ObservedObject`；仅 `hasReal` 翻转才挂/卸右栏 |
| `ExplorerPreviewSelectionLane` | 防抖主文件；多选扩展不拆预览树 |
| Output / SideEffects | 叶子 `onReceive(epoch)`，不订整棵 ContentView |

### 预览上屏与点选解耦（2026-12）

症状：开着预览点文件 A 后，再点 B 高亮极慢——预览解码/挂树占满主线程。

| 机制 | 说明 |
|------|------|
| `showPendingReloadPlaceholder` | 主文件将变时立刻卸旧图/PDF/文本，只留 loading |
| 列表指针空闲门闩 | `waitUntilFileListPointerIdle`：点选/拖拽中不把解码结果写回 UI |
| PreviewLane 自适应推迟 | 指针仍活跃则继续延后 commit；防抖 200ms |
| `clearLoadedContent` 批量刷新 | 抑制嵌套 `objectWillChange` 风暴 |

### Phase D：TabHibernator（2026-12）

非 key 浏览窗休眠入口：`TabHibernator.suspend/resume`（`ContentView` resignKey / becomeKey）。

| 休眠 | 恢复 |
|------|------|
| ~~内联预览 unload~~（已取消：失焦须保持预览） | `reloadSuspendedInlineSessions`（仅补载曾挂起项） |
| 副栏 FSEvents `stop` | 双栏开启时 `syncSecondaryFSEvents` |
| 全文搜索 `cancelInFlightSearch` | `resumeSearchIfNeeded` |
| 无未保存编辑时 `deferHeavyRightPanels` | 下一帧清除占位并挂回重面板 |

列表 listing 延后仍由 `FileList*Controller` 自行处理；关到单窗回收仍走 `TabResourceGovernor`。

## 右栏预览与列表操作解耦（2026-12）

症状：打开右侧预览后面板点选 / 多选 / 拖动明显变慢；关掉预览就恢复。

| 根因 | 修复 |
|------|------|
| `FilePreviewSessionHost.id(selectedItem.id)` 每次选中拆建整棵预览树 | 去掉宿主 `.id(file)`，按窗口复用 `PreviewSession` |
| `previewSelection` 与列表 `selection` 同步更新，堵在 mouseDown 同栈 | 主文件变化时防抖 120ms 再提交预览目标；多选主文件不变则立刻同步集合 |
| `Set.first` 作预览主文件，多选时主文件乱跳 | 按目录列表顺序取首个真实选中项 |
| 内容搜索 reveal 需要立即对齐 | 收到 reveal 通知时立刻 `commitPreviewSelection`，不走防抖 |

验收：开着预览连点、⌘/⇧ 多选、拖出文件，列表高亮与拖动应接近关预览时的手感；预览内容可略滞后一帧。

## 关标签后仍慢：根因与修复（2026-12）

症状：开多标签后点选/拖动变慢；**关回只剩 1 个标签仍回不到冷启动手感**。

| 根因 | 修复 |
|------|------|
| `isInSelectedTabWindow` 在 `window == nil` 时恒为 true，孤儿控制器继续吃元数据/外观刷新 | 仅「尚未挂过 window」的首帧为 true；`prepareForDismantle` 后恒 false |
| `FileListTableHost` / `ThumbnailHost` 无 `dismantleNSView`，`unregister` 为死代码；闭包可能挂住控制器 | Host 拆除时 `unregister` + `tearDownObservers` + `clearHostBindings` |
| 每标签一份 `NSEvent.addLocalMonitor` → 点击路径 O(N) | `FileListLocalEventMonitors` 进程级单例，按 window 路由 |
| 拖拽 `notifyDidBegin` 在 session 失败时不配对 | `beginFileDrag` 失败时 `notifyDidEnd` |
| 拖拽 ghost 直调 `NSWorkspace.icon`；图标 LRU touch O(n) | 走 `FileListWorkspaceIconCache`；双向链表 O(1) LRU |
| 进程级缩略图/悬停缓存关标签不回缩 | `TabResourceGovernor`：登记浏览窗 ≤ 1 时 warning 级清理 + 清空悬停缓存 |
| 关窗未停副栏 FSEvents / 全文搜索 | `ContentView.willClose` 显式 `secondaryFSEventsBridge.stop()` + `contentSearchSession.cancel()` |

### 验收（关标签恢复）

1. Release 安装后冷启动：单标签点选/拖动作基线  
2. 开 6–10 标签浏览不同目录，点选/拖动  
3. **关回 1 标签**后再点选/拖动，应接近步骤 1  
4. Debug：关窗后 `FileListFocusRegistry.allTables.count` 应为 1（双栏为 2），不随「曾打开过的标签」累积  

## 后续可选

- `DirectoryMetadataOverlay` 按窗口/会话隔离（彻底消除跨标签 size 串扰）  
- `FileListPreferencesStore` 的 `@ObservedObject` 进一步下沉，避免偏好变更时 N 次 SwiftUI body  
- 选中切换时复用 `PreviewSession`（减少 `.id(file)` 整树拆建）  
