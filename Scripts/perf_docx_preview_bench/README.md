# DOCX 预览微基准

复现 MeoFind Word 预览热路径成本（OOXML → RTF → 重建），用于  
[`docs/performance-external-word-preview-design.md`](../../docs/performance-external-word-preview-design.md) 回归。

## 编译运行

```bash
cd Scripts/perf_docx_preview_bench
swiftc -O -o bench_office bench_office.swift
./bench_office                          # 跑 fixtures 下全部夹具
./bench_office fixtures/gov-style-complex.docx
```

可选：对正在运行的 MeoFind 采样：

```bash
open -a /Applications/MeoFind.app fixtures/gov-style-complex.docx
sample $(pgrep -x Explorer | head -1) 5 1
```

## 夹具

| 文件 | 用途 |
|------|------|
| `simple-50p.docx` | 基线 |
| `medium-500p.docx` | 中等 |
| `complex-structure-like-xinchuang.docx` | 表格+多 run |
| `complex-2000p.docx` | 大字符量 |
| `gov-style-complex.docx` | 多级标题+宽表（最接近「信创方案」类卡顿） |

微信 Containers 内真实文件需在已授予全盘访问的 MeoFind 内测试；本 CLI 常因 TCC 无法读取。
