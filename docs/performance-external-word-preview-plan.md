# 外部打开 + Word 预览响应速度 — 开发计划

> 依据：[performance-external-word-preview-design.md](./performance-external-word-preview-design.md)  
> 目标：消除「从微信等打开目录 → 预览复杂 docx → 整应用极慢」；Issue **EWP-01 ~ EWP-12**。  
> 原则：先截断与主线程 layout 安全（P0），再懒加载/异步开窗（P1），最后多窗与观测打磨（P2）。

---

## 总览

| Phase | 主题 | Issue | 预估 | 用户可见 |
|-------|------|-------|------|----------|
| **P0** | Word 文本预算 + 禁止全文 ensureLayout | EWP-01 ~ EWP-04 | 1–2 天 | 大 docx 不再卡死 UI |
| **P1** | 懒加载富文本 / QL 降级 / 外部列举异步 | EWP-05 ~ EWP-08 | 1–2 天 | 默认更快；格式化按需 |
| **P2** | 多窗内存、超时、基准与回归 | EWP-09 ~ EWP-12 | 1 天 | 稳、可测 |

完成一 Issue 勾选后再进下一 Issue；P0 未完成前不引入新的 Office SDK。

---

## P0：止血（主线程可交互）

### EWP-01：Word 纯文本字符上限（对齐 TextFilePreviewReader）

**类型**：fix / perf  
**依赖**：无  
**文件**：

- `PreviewSession+LoadingPipeline.swift`（`loadDOCXPreview` / `loadDOCPreview` / `loadRTFPreview`）
- `PreviewLoadPayload.swift` / `PreviewSession+LoadPayload.swift`
- 可选：`OfficeDocumentPreviewLoader.swift` 或新建 `OfficePlainTextExtractor.swift`
- `Tests/ExplorerTests/` 新增截断测试

**任务**：

- [x] Word/RTF 写入 `textContent` 前截断至 `TextFilePreviewReader.maxCharacters`（60_000），附加 truncation marker
- [x] 单元测试：超长 `NSAttributedString.string` 截断后长度符合预期
- [x] 默认 text 模式可不附带完整 `officeRichText`（若本 Issue 只做截断、富文本仍暂存，须在 EWP-05 去掉）— 本轮仍暂存 richText

**验收**：

- 打开 `gov-style-complex.docx` 预览区有截断文本；主线程不再连续数秒 100%（可与 EWP-02 一起验收）

---

### EWP-02：`PreviewTextWrapLayout.invalidateLayout` 禁止全文 ensureLayout

**类型**：perf  
**依赖**：建议与 EWP-01 同 PR 或紧随其后  
**文件**：

- `PreviewTextWrapLayout.swift`
- `TextFilePreview.swift`（调用点）
- 可选：`OfficeRichTextPreview.swift`

**任务**：

- [x] `invalidateLayout` 不再无条件 `ensureLayout(for: textContainer)` 排到 EOF
- [x] 大文档：仅 ensure 首段 `eagerEnsureLayoutCharacterLimit`（20_000），并启用非连续 layout
- [x] 对 Word 抽出的纯文本：可跳过语法高亮或限制高亮字符数，避免无意义着色成本 — `TextSyntaxHighlighter` 对无语言扩展名已走 plain，且有 12k 高亮上限

**验收**：

- `sample` 打开 gov-style：主线程不应再被 `ensureLayoutForTextContainer` 占满 5s 采样
- 小文本 / 代码预览换行行为无明显回归

---

### EWP-03：Word 加载占位与可取消（避免「假死」体感）

**类型**：ux / perf  
**依赖**：EWP-01  
**文件**：

- `PreviewSession+LoadingPipeline.swift`
- `FileContentView.swift` / 既有 loading phase UI

**任务**：

- [ ] OOXML/解析期间保持 `.loading` placeholder，不阻塞列表点选（复用既有 `waitUntilFileListPointerIdle` / cancel 语义）
- [ ] 切换选中立即 `cancelLoad`，丢弃过期 richText/text

**验收**：

- 解析未完成时点击其他文件，预览切换到新目标，无旧文档排版冲入

---

### EWP-04：i18n — 截断 / 超限提示文案

**类型**：docs / i18n  
**依赖**：EWP-01  
**文件**：

- `Localization/Explorer/Localizable.xcstrings`
- `L10n.swift`
- `bash Scripts/compile_localizations.sh`
- `L10nTests`

**任务**：

- [ ] 文案：内容已截断、可切换格式化预览 / Quick Look（en + zh-Hans）
- [ ] 全流程 compile + 测试断言非键名

**验收**：界面不显示语言键

---

## P1：按需加载与外部打开路径

### EWP-05：默认 text 不持有 `officeRichText`；formatted 懒加载

**类型**：perf / refactor  
**依赖**：EWP-01  
**文件**：

- `PreviewContentLoader.swift`
- `PreviewSession+LoadingPipeline.swift`
- `PreviewSession+ToolbarOffice.swift`
- `FileContentView.swift`

**任务**：

- [x] text 路径：只产出截断 `String`（OOXML 取 `.string` 后弃掉 attributed；不做 RTF 导出）
- [x] 用户切到 formatted：docx/doc **直接 Quick Look**（同步挂 `officeURL`，不置全屏 loading；避免 OOXML→RTF 等待）
- [x] 内存：切回 text 时释放 `officeRichText`；保留 `officeURL` 缓存以便再次切换零等待

**验收**：

- 默认预览 gov-style 时 Instruments/Allocations 不再长期保留数 MB～数十 MB RTF 级 attributed
- 切换格式化仍可用

---

### EWP-06：解析超时 + 超预算自动 QL 降级

**类型**：perf  
**依赖**：EWP-05  
**文件**：

- `OfficeDocumentPreviewLoader.swift`
- `PreviewSession+LoadingPipeline.swift`
- 指标常量（新建 `OfficePreviewMetrics.swift` 或并入既有 Metrics）

**任务**：

- [ ] 解析超时（建议 2–3s）→ Quick Look / 友好失败
- [ ] 文件体积 / RTF 字节 / 字符数超预算 → 跳过富文本
- [ ] `textutil` 回退加超时，避免无限 `waitUntilExit`

**验收**：

- 损坏或超大 docx 不会拖死加载任务；UI 有明确降级

---

### EWP-07：`ExternalPreviewOpenCenter` 同级列举移出 MainActor

**类型**：perf  
**依赖**：无（可与 P0 并行）  
**文件**：

- `ExternalPreviewOpenCenter.swift`
- 相关测试（若有）

**任务**：

- [ ] `directoryItemsForPreview` 改为后台列举；先以单文件 item 开窗，再补胶片条
- [ ] 列举失败不阻塞预览正文

**验收**：

- 极大同级目录下独立预览开窗首帧仍快

---

### EWP-08：轻量 `document.xml` 纯文本提取（可选快路径）

**类型**：perf  
**依赖**：EWP-05  
**文件**：

- 新建 `OfficePlainTextExtractor.swift`（ZIP + 抽 `<w:t>`，有上限）
- 测试夹具用 `Scripts/perf_docx_preview_bench/fixtures/`

**任务**：

- [ ] docx 默认优先轻量抽文本；失败再 OOXML
- [ ] 基准：gov-style 抽文本应明显快于整条 RTF 管线（亚秒且主线程无重活）

**验收**：微基准 + 手工预览

---

## P2：多窗、观测、收尾

### EWP-09：超大 Word 预览的多窗内存策略

**类型**：perf  
**依赖**：P0  
**文件**：

- `TabHibernator.swift` / `PreviewSessionStore.swift` / `AppMemoryPressure.swift`

**任务**：

- [ ] 在不破坏「普通预览失焦保持」的前提下：对超阈值 Word（字符/RSS）在非 key 窗允许卸内容并标记可 reload
- [ ] critical 内存压力下优先丢 `officeRichText` / 超长 `textContent`

**验收**：多开 3+ 窗预览大 docx 后 RSS 可控；切回可再载

---

### EWP-10：微信 Containers 路径失败快速失败

**类型**：fix  
**依赖**：无  
**文件**：

- `ExternalFolderOpenRequestResolver.swift` / 列举与预览错误展示

**任务**：

- [ ] 对 `NSCocoaErrorDomain` 257 / POSIX 1 明确提示权限，避免忙等
- [ ] 与 FDA 引导衔接（已有 FullDiskAccess UI）

**验收**：无权限时 UI 明确，不卡死

---

### EWP-11：基准脚本与文档索引

**类型**：chore / docs  
**依赖**：无  
**文件**：

- `Scripts/perf_docx_preview_bench/`（已有 `bench_office.swift` + fixtures）
- `docs/performance-optimization.md` 增加指向本 design/plan 的链接
- 本 plan 勾选与实测表更新

**任务**：

- [x] 落地微基准脚本与 gov-style 夹具
- [ ] README 说明如何编译运行
- [ ] 在 `performance-optimization.md` 文末增加「外部 Word 预览」条目

**验收**：新人按文档可复现基准

---

### EWP-12：回归清单与 Release 安装验收

**类型**：test  
**依赖**：P0+P1 主要项  
**任务**：

- [ ] `./build_install.sh`
- [ ] 场景 A：仅浏览窗打开小 txt / 小 docx — 行为与现网一致
- [ ] 场景 B：`gov-style-complex.docx` — UI 可交互，sample 无全文 ensureLayout 长占用
- [ ] 场景 C：微信 Containers 路径下用户真实 docx — 预览后切目录/标签流畅
- [ ] 场景 D：多标签 5+ 再预览 Word — 不明显二次恶化

**验收**：设计文档 §8 标准全部满足

---

## 建议实施顺序

```
EWP-01 + EWP-02  →  EWP-03 + EWP-04
        ↓
EWP-05 → EWP-06 → EWP-08
EWP-07（可并行）
        ↓
EWP-09 → EWP-10 → EWP-11 → EWP-12
```

---

## 进度

| Issue | 状态 |
|-------|------|
| EWP-01 | ✅ 已完成 |
| EWP-02 | ✅ 已完成 |
| EWP-03 | 未开始 |
| EWP-04 | 未开始 |
| EWP-05 | ✅ 已完成 |
| EWP-06 | 未开始 |
| EWP-07 | 未开始 |
| EWP-08 | 未开始 |
| EWP-09 | 未开始 |
| EWP-10 | 未开始 |
| EWP-11 | 部分（脚本已入库） |
| EWP-12 | 未开始 |
