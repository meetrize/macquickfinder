# 扩展 meofind-actions（通用文件管理）— 实施计划

> 关联：[ai-assistant-plan.md](./ai-assistant-plan.md) P7、「应用建议」§7.3。  
> 状态：已完成（2026-03）

---

## 目标

补齐文件管理器高频原语：`copy` / `duplicate` / `trash` / `tag` / `untag` / `archive` / `extract` / `navigate` / `select` / `reveal`。  
设置页展示只读「本机操作」目录（非 MCP）。

## 非目标

- `symlink` / `chmod` / `apply_snippet` / 永久删除 / MCP / 逐 op 开关

## Issue 索引

```
P0  MFA-01 模型/Catalog → MFA-02 Parser → MFA-03 Applier 文件 op
P1  MFA-04 tag/untag → MFA-05 archive/extract → MFA-06 navigate/select/reveal
P2  MFA-07 prompt/i18n → MFA-08 设置本机操作区 → MFA-09 UI
P3  MFA-10 单测 → MFA-11 文档勾选 → MFA-12 验收清单
```

---

### MFA-01 协议与 Catalog

- [x] `AIFileActionSuggestion.Op` 新枚举 + `paths`/`tags` 字段
- [x] `AIActionCatalog` 单一真相

### MFA-02 Parser

- [x] 解析新字段与别名

### MFA-03 Applier：copy / duplicate / trash

- [x] `performFileOp` 实现；冲突失败不静默覆盖

### MFA-04 tag / untag

- [x] `FinderMetadataWriter.setTags`

### MFA-05 archive / extract

- [x] 复用 `ArchiveOperations`；async 封装

### MFA-06 navigate / select / reveal

- [x] 通知桥接 ContentView；reveal 走 Finder

### MFA-07 Prompt + i18n

- [x] workspace_context + op 文案 + compile_localizations

### MFA-08 设置「本机操作」区

- [x] AISettingsTab 只读列表

### MFA-09 建议卡片 UI

- [x] opLabel / isDestructive 覆盖

### MFA-10 测试

- [x] Parser / Catalog / Applier 单测

### MFA-11 文档

- [x] ai-assistant-plan / design §7.3

### MFA-12 手动验收清单

- [x] 清单如下（构建与单测已绿；UI 手测可在发布前复查）

---

## 验收对照

| 场景 | 期望 |
|------|------|
| 模型输出 copy/trash/tag 等 | 解析为建议卡片，确认后执行 |
| delete | 仍进废纸篓；trash 为推荐名 |
| 设置 → AI → 本机操作 | 列出内置 op，说明非 MCP |
| 无 Explorer 窗 | navigate/select 失败摘要；reveal 仍可 |
| copy 目标已存在 | 失败，不静默覆盖 |
| duplicate | 生成 `name copy.ext` |

## 手测清单（可选复查）

1. AI 建议 copy + mkdir + move → 确认后目录整理成功  
2. tag / untag → Finder 标签变化  
3. archive / extract 往返  
4. navigate + select → 主窗跳转并选中  
5. reveal → Finder 显示文件  
