# 自定义右键菜单 — 实施计划

> 设计见 [custom-context-menu-design.md](./custom-context-menu-design.md)。  
> 产品拍板（2026-03）：全部按设计建议。

## 已锁定决策

| 项 | 决定 |
|----|------|
| 默认插入位置 | `beforeSnippets` |
| 脚本类 | 同时支持内联 `runShell` + 引用 `runSnippet`；不强迫二选一 |
| 隐藏/重排内置项 | 首版不做 |
| 多选 + openWithApp | 与工具栏一致：一次传入全部选中 URL |

## Issue 索引

```
P1  CCM-A01 模型/Store/匹配 → CCM-A02 Builder 注入 → CCM-A03 Executor
P2  CCM-A04 设置 Tab → CCM-A05 i18n/单测/build_install
P3  CCM-B… 复制移动/过滤打磨/导入导出（下一阶段）
```

## 阶段 A — 骨架可用

### CCM-A01 模型与 Store

- [x] `ContextMenuAction*` 模型（targets / placement / kind）
- [x] `ContextMenuActionStore`（Application Support JSON）
- [x] `ContextMenuActionMatcher` + 单测

### CCM-A02 / A03 注入与执行

- [x] `CustomContextMenuBuilder`：行菜单 + 空白菜单，默认 `beforeSnippets`
- [x] `CustomContextMenuExecutor`：`openWithApp` / `runShell` / `runSnippet` / `separator`（另含 reveal / copy / move）
- [x] 启用开关、确认策略（never / always / destructiveOnly）

### CCM-A04 设置

- [x] 设置 →「右键菜单」Tab：列表拖拽排序、编辑器、添加/删除/模板

### CCM-A05 收尾

- [x] i18n + L10nTests
- [x] `./build_install.sh`

## 阶段 B / C

见设计文档 §十（复制移动、扩展名过滤 UI、导入导出、模板、图标等）。
