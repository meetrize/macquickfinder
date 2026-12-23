# 外部打开 + Word 预览卡顿 — 分析与升级改造设计

> 背景：从微信等第三方应用打开目录（如  
> `…/Library/Containers/com.tencent.xinWeChat/…/msg/file/2026-12/`），  
> 再点击 `.docx`（例如「信创改造与功能扩展建设方案.docx」）预览后，**整个 MeoFind 响应变得非常慢**。  
> 关联文档：`performance-optimization.md`、`performance-multitab.md`、`performance-responsiveness-mermaid-paste.md`、`preview-format-tech-evaluation.md`。  
> 实施拆分：[`performance-external-word-preview-plan.md`](./performance-external-word-preview-plan.md)。

---

## 1. 结论摘要

| 假设 | 结论 | 证据强度 | 体感贡献 |
|------|------|----------|----------|
| **H1 多窗口/多标签导致变慢** | **次要放大因子**，不是本次主因 | 中（架构 + 既有多标签文档） | 中 |
| **H2 Word（尤其结构复杂）预览导致变慢** | **主因已确认** | 高（`sample` + 微基准） | **极高** |
| **H3 微信 Containers 路径特殊** | **部分确认**：TCC/权限敏感；列举本身通常不重 | 中 | 低～中 |
| **H4 独立预览开窗同步列举同级目录** | **代码路径确认**，典型月份目录成本低 | 高（代码） / 低（实测小目录） | 低（大目录时升） |
| **H5 Word 纯文本模式仍走全文排版** | **主因机制** | 高（`sample` 堆栈） | **极高** |

**一句话**：多开窗口会加重共享单例与多棵 `ContentView` 的成本，但真正把 UI 打成「几乎无法操作」的，是 **Word → 无上限纯文本进入 `TextFilePreview` → 主线程对全文 `ensureLayout`**；结构越复杂、表格/段落越多，展开后的字符数与排版成本越高。

---

## 2. 用户复现路径（映射到代码）

```
微信「用其他应用打开 / 在访达中显示」或拖入 MeoFind
  → Apple Event / DocumentOpener
  → ExternalOpenRouter.handleOpen（async，避免与微信 AE 死锁）
       ├─ reveal → ExternalFolderOpenCenter → 新 folder 窗/标签（暖启动默认）
       └─ document → ExternalPreviewOpenCenter.tryOpen → 独立预览窗
  → 用户在目录窗点击 .docx
       → PreviewSession.loadDOCXPreview
            → OfficeDocumentPreviewLoader（整篇 OOXML → RTF Data）
            → 主线程侧 RTF 重建 NSAttributedString
            → applyLoadPayload(.wordDocument(text: richText.string, richText: …))
            → 默认 wordDocumentMode = .text
       → FileContentView → TextFilePreview(text: 全文)
            → TextSyntaxHighlighter（后台）
            → 主线程 setAttributedString + PreviewTextWrapLayout.invalidateLayout
                 → layoutManager.ensureLayout(for: textContainer)  ← 全文排版，卡死 UI
```

关键文件：

| 文件 | 角色 |
|------|------|
| `ExternalOpenRouter.swift` | 微信/外部打开路由 |
| `ExternalPreviewOpenCenter.swift` | 独立预览；**@MainActor 同步** `DirectoryListingLoader.loadFileItems` |
| `OfficeDocumentPreviewLoader.swift` | OOXML / `textutil` 整篇导入 |
| `PreviewContentLoader.swift` | 后台导出 RTF；调用方重建 attributed |
| `PreviewSession+LoadingPipeline.swift` | `loadDOCXPreview`：默认 text 模式仍携带全文 richText |
| `TextFilePreview.swift` | 高亮后主线程 `invalidateLayout` |
| `PreviewTextWrapLayout.swift` | `ensureLayout(for:)` **强制排到文档末尾** |
| `TextFilePreviewReader.swift` | 普通文本 **60_000** 字上限（Word 路径**未复用**） |

---

## 3. 假设逐条测试

测试环境：macOS 27.2 / Release 安装 `/Applications/MeoFind.app` / 2026-12-23。  
微基准：`Scripts/perf_docx_preview_bench/`（复现 AppKit OOXML 管线）。

### 3.1 H1：是不是打开多窗口导致变慢？

**做法**

- 查阅多标签治理：`TabHibernator`、`TabResourceGovernor`、`performance-multitab.md`
- 对照外部打开：暖启动默认 `openWindow(id: folder)` 新建浏览窗；独立预览另开 `preview` 场景
- 观察进程：打开复杂 docx 前后 RSS / CPU

**结果**

| 观察 | 说明 |
|------|------|
| 架构 | 每窗一棵完整 Explorer；共享 `ThumbnailGenerator` / FSEvents / `PreviewSessionStore` 等 |
| 休眠 | `TabHibernator` **故意不**在失焦时卸掉内联预览（避免「无法预览」闪烁） |
| RSS | 空闲约 80MB → 打开复杂 docx 预览后 **~505MB**，且 CPU 持续高 |
| 既有优化 | 多标签点选/元数据/标签栏死循环已治理，但仍是 **O(窗口数)** 放大因子 |

**判定**：多窗口会让卡顿「更明显、更持久」，但**单独不足以解释**「一点 Word 就整应用极慢」。应作为 P2 治理，不作为 P0 主修点。

### 3.2 H2 / H5：是不是预览 Word（结构复杂）导致变慢？

**做法**

1. 合成「信创风格」复杂 docx（多级标题 + 大量表格）：`gov-style-complex.docx`（~97KB，document.xml ≈ 3.1MB，展开约 **62 万字符**）
2. 微基准测量 OOXML / RTF 往返
3. `open -a MeoFind.app` 打开该文件，`sample <pid> 5 1` 抓主线程

**微基准（OOXML 管线，冷逻辑热身一次后）**

| 夹具 | OOXML 解析 | 导出 RTF | RTF 重建 | **整条管线** | textutil 回退 |
|------|------------|----------|----------|--------------|---------------|
| simple-50p | 1.4 ms | 44 ms* | 0.4 ms | 1.7 ms | 65 ms |
| medium-500p | 7.9 ms | 4.1 ms | 6.0 ms | 23 ms | 72 ms |
| complex-structure | 16 ms | 8.9 ms | 13 ms | 51 ms | 80 ms |
| complex-2000p | 55 ms | 26 ms | 38 ms | 155 ms | 169 ms |
| **gov-style-complex** | **130 ms** | **131 ms** | **133 ms** | **353 ms** | **445 ms** |

\*simple 首次导出偶发偏高，可忽略；趋势看 gov-style。

**`sample` 主线程（打开 gov-style 后，约 5s）**

- 约 **87%** 样本落在：  
  `TextFilePreview.Coordinator.applyHighlight` → `PreviewTextWrapLayout.invalidateLayout` →  
  `-[NSLayoutManager ensureLayoutForTextContainer:]` → 全文 `NSATSTypesetter` / CoreText
- 进程：`%CPU` 持续 70–115，RSS ≈ **505MB**
- **几乎看不到** `DirectoryListingLoader` / `ExternalPreviewOpenCenter` 占主导

**与用户文件的关系**

- 用户路径下文件 metadata 约 **50KB**（与 complex-2000p 同量级）；agent 进程受 TCC 无法读微信 Containers 内容，但 MeoFind（FDA）可预览。
- 「信创方案」类文档常见：**多级标题、宽表、中文字体、编号** → OOXML 展开后字符数与 attributed run 数远大于文件体积，排版成本非线性上升。

**判定**：**确认**。慢的不只是「解析 Word」，更是 **默认纯文本模式仍把全文塞进 `NSTextView` 并强制全文 layout**。

### 3.3 H3：微信 Containers 路径？

**做法**

- 无 FDA 的 CLI：`list` / `Data(contentsOf:)` → `Operation not permitted`（Code 257）
- MeoFind：依赖全盘访问；`ExternalFolderOpenRequestResolver` 对无法 `stat` 的路径仍按父目录 + 选中启发式打开

**判定**：容器路径会增加 **权限失败重试、AE 解析、特殊路径启发式** 的复杂度，但不是本次主线程排版热点。需保证 FDA + 失败路径不阻塞主线程。

### 3.4 H4：独立预览同步列举？

**代码**：`ExternalPreviewOpenCenter.directoryItemsForPreview` 在 `@MainActor` 上同步 `DirectoryListingLoader.loadFileItems`。

**实测**：201 个同级项列举 ≈ **1.7 ms**（普通目录）。微信「按月」目录通常不大；若目录极大或落在网络/慢卷上，会变成开窗尖峰。

**判定**：应改为后台列举（P1），但不是本次「预览后持续极慢」的主因。

---

## 4. 根因机制（按影响排序）

### R1 — Word 纯文本无截断 + 主线程全文 `ensureLayout`（P0）

普通文本：

```swift
// TextFilePreviewReader
static let maxCharacters = 60_000
```

Word：

```swift
// loadDOCXPreview → richText.string 全文写入 textContent
// TextFilePreview 无复用上述上限
```

随后：

```swift
// PreviewTextWrapLayout.invalidateLayout
textView.layoutManager?.ensureLayout(for: textContainer)  // 排到文档末尾
```

结果：62 万汉字量级可让主线程连续数秒无法处理点击/滚动；内存涨到数百 MB。

### R2 — 默认 text 模式仍做完整 OOXML→RTF→Attributed 往返（P0）

`PreviewContentLoader.loadOfficeRichText`：后台解析后，**调用方（PreviewSession / MainActor）** 再 `NSAttributedString(rtf:)`。  
即便 UI 只显示纯文本，也支付：**整篇导入 + RTF 膨胀（gov-style 约 9.7MB RTF）+ 重建 + 持有 `officeRichText`**。

### R3 — `textutil` 同步回退（P1）

OOXML 失败时 `Process.waitUntilExit()`；复杂/损坏文档可达数百 ms～数秒，且仍可能得到超大 RTF。

### R4 — 多窗放大（P2）

新 folder 窗 + 预览树常驻；失焦不卸预览；共享单例在窗口数上升时放大 R1 的体感。

### R5 — 外部独立预览 MainActor 同步列举（P1）

开窗路径尖峰；大目录时明显。

---

## 5. 改造目标

1. **预览 Word 时主线程可交互**：点击、滚动、切标签在加载与展示期间仍响应（允许预览区短暂 placeholder）。
2. **Word 纯文本与普通文本同一套预算**：字符上限、截断提示、可选「加载更多」。
3. **格式化模式按需加载**：默认 text 不持有巨型 `officeRichText`；切到 formatted 再解析，并可走 QL 降级。
4. **禁止主线程全文 ensureLayout**：可见区/增量 layout，或截断后再 layout。
5. **外部打开路径不堵主线程**：同级列举、容器权限失败均异步/有超时。
6. **可回归**：微基准脚本 + 单元测试（截断、懒加载、layout 策略）。

非目标（本轮不做）：自研完整 Word 分页引擎、嵌入 LibreOffice、改变微信 AE 兼容策略的产品语义。

---

## 6. 方案设计

### 6.1 Word 纯文本快路径（推荐默认）

```
.docx
  → 后台：优先「纯文本提取」
       A. 轻量：ZIP 读 word/document.xml → 抽 <w:t>（有上限）
       B. 或 OOXML 导入后只取 string.prefix(max) ，不导出 RTF
  → payload: text only（officeRichText == nil）
  → TextFilePreview（已截断）+ 截断横幅
  → 用户点「格式化」→ 再触发富文本或 Quick Look
```

预算建议（与现有文本预览对齐，可配置）：

| 指标 | 建议初值 |
|------|----------|
| 纯文本最大字符 | **60_000**（同 `TextFilePreviewReader`） |
| OOXML 读入字节软上限 | 例如 8–16 MB mapped；超限改 QL / 提示 |
| RTF 导出 | 仅 formatted 路径；可设 4–8 MB 上限 |
| 解析超时 | 例如 2–3 s，超时 → QL 或「仅元数据」 |
| 主线程单次 layout | **禁止**对未截断全文 `ensureLayout(for:)` |

### 6.2 `PreviewTextWrapLayout` 安全化

- `invalidateLayout` 改为：标记 needsLayout，或仅 `ensureLayout(forCharacterRange:)` 覆盖 **可见区 ± 一屏**
- 大文档（如 `storage.length > 20_000`）禁止一次性 fill 到 EOF
- 语法高亮：对 Word 抽取出的纯文本可跳过 highlighter，或限制着色字符数

### 6.3 格式化 / QL 降级

| 模式 | 行为 |
|------|------|
| text（默认） | 截断纯文本；不持有 richText |
| formatted | 懒加载 attributed；超预算 → `QLPreviewView` |
| 失败 / 超时 | `.office(url:)` Quick Look（已有 fallback） |

复杂「信创」文档若 AppKit OOXML 失真，**QL 往往更合适**；可在超阈值自动建议切换。

### 6.4 外部打开 / 多窗

- `directoryItemsForPreview`：`Task.detached` + 超时；先开窗再补胶片条
- 微信 Containers：权限错误快速失败，不重试打爆主线程
- 多窗：预览成功后可选「仅保留预览窗、合并重复 folder 壳」（已有部分 suppress / closer）；P2 评估非 key 窗对超大预览的内存回收策略（在不破坏「失焦保持预览」产品预期的前提下，对 **超阈值 Word** 特例卸内容）

### 6.5 观测与回归

- 保留 `Scripts/perf_docx_preview_bench/`：OOXML / RTF / 列举
- 增加 XCTest：Word 文本截断、懒加载 formatted、invalidateLayout 不调用全文 ensure（可用测试替身）
- 手工：`sample` 打开 `gov-style-complex.docx` 时，主线程不应再被 `ensureLayoutForTextContainer` 占满数秒

---

## 7. 风险与产品取舍

| 取舍 | 说明 |
|------|------|
| 纯文本截断 | 与普通文本一致；需可见「已截断」与「格式化/用系统预览看全文」入口 |
| 默认不预加载 richText | 切 formatted 有一次等待；可接受 |
| 轻量 XML 抽文本 | 丢复杂字段，但对「扫一眼内容」足够；格式化仍走系统导入/QL |
| QL 降级 | 交互/缩放能力与内置富文本不同；设置里可保留偏好 |

---

## 8. 验收标准（设计级）

1. 打开 `Scripts/perf_docx_preview_bench/fixtures/gov-style-complex.docx`：1 秒内预览区有内容或明确 loading；**列表/侧栏可点击**。
2. 主线程 `sample` 5s：`ensureLayoutForTextContainer` 不再占主导（或仅短尖峰 &lt;100ms 级）。
3. RSS：预览该夹具后稳态显著低于改造前 ~500MB（目标量级 &lt;200MB，视实现定）。
4. 微信路径复现：打开用户 docx 后切标签、滚动目录仍流畅。
5. 回归：普通 `.txt` / 小 docx / 图片预览行为不变。

---

## 9. 附录：复现命令

```bash
# 微基准
cd Scripts/perf_docx_preview_bench
swiftc -O -o bench_office bench_office.swift
./bench_office fixtures/gov-style-complex.docx

# 打开 App 后采样（另开终端）
open -a /Applications/MeoFind.app Scripts/perf_docx_preview_bench/fixtures/gov-style-complex.docx
sample $(pgrep -x Explorer | head -1) 5 1
```

微信原文件需在 **已授予全盘访问的 MeoFind** 内复现；Cursor/CLI 常因 TCC 无法读取 Containers。
