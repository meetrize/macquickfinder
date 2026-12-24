# 引导式流程（Guided Workflow）— 设计方案

> 状态：v1 已实施（GWP-01~14，2026-12-23）；**Phase 2 已实施**（GWP-15~19，2026-12-24）— 见 [ai-guided-workflow-observability-design.md](./ai-guided-workflow-observability-design.md)；**Phase 3 已实施**（GWP-20~24，2026-12-24）— 见 [ai-guided-workflow-manual-advance-design.md](./ai-guided-workflow-manual-advance-design.md)  
> 日期：2026-12-23（v1）；2026-12-24（Phase 2 / Phase 3 文档）  
> **检索说明（v1）**：规则库用 `TaskFingerprint`（taskFamily + 关键词 Jaccard），**不做**嵌入向量；v2 可接语义索引而不改 Schema。  
> 关联：现有 [任务验收 TAP](./ai-task-acceptance-plan.md)、[助手设计 §7](./ai-assistant-design.md)、[本机执行结果](./ai-local-action-results-plan.md)、[合成续跑](./ai-local-action-synthesize-plan.md)  
> 实施计划：[ai-guided-workflow-plan.md](./ai-guided-workflow-plan.md)（GWP-01~14）· [ai-guided-workflow-observability-plan.md](./ai-guided-workflow-observability-plan.md)（GWP-15~19）· [ai-guided-workflow-manual-advance-plan.md](./ai-guided-workflow-manual-advance-plan.md)（GWP-20+）

---

## 1. 结论：想法是否合理

**合理，且应作为 TAP 的「计划层 + 展示层 + 规则层」升级，而不是另起炉灶。**

当前痛点不是「没有验收」，而是：

| 现状（TAP A–D 已完成） | 缺口 |
|------------------------|------|
| 动作结果后**被动推断** kind，挂上固定模板清单 | 用户无法在发送前声明「这是要交付的长任务」 |
| 步骤是线性 checklist，观感像日志 | 缺少可读的节点图与阶段语义 |
| 模板写死在代码里 | 同类任务每次重新摸索，步骤不一致 |
| 全局开关「任务验收」 | 普通闲聊也会挂验收卡；交付任务却无法**强制**走流程 |

用户提案的核心——**显式流程模式 → 先规划再执行 → 逐步验证改状态 → 成功流程固化为规则库 → 相似任务复用**——正好补齐上述缺口，并与现有 Judge / Vision / repair·advance·synthesize 闭环兼容。

### 1.1 需要纠偏的点（避免过度设计）

1. **不要把「流程」做成左侧独立会话树类型**  
   现有产品语义是 `AIChatMode` 芯片（对话 / 分析 / 视觉 / 代码 / 长文），不是 Cursor 那种 Agent 类型侧栏。新能力应增加一种 **任务模式**，与现有模式并列；会话实例仍走顶部会话历史。

2. **不要每次都让模型自由发明完全不同的步骤名**  
   必须有**规范 Schema + 内置阶段词汇表 + 规则库命中优先**，否则「写网页」今天 9 步、明天 5 步，UI 与规则库都会崩溃。

3. **不要把 OS 进程管理（`AIProcessManager`）与流程节点混为一谈**  
   进程管理管的是 shell 生命周期；引导式流程管的是**任务阶段与验收门禁**。二者可互相跳转，但模型分离。

4. **规则库相似度检索 v1 用结构化指纹 + 轻量匹配即可**  
   全盘向量 RAG 已在助手设计中列为后期方向；流程规则库可先做「任务族 + 关键词 + kind + 嵌入式指纹」，后续再接向量。

---

## 2. 命名

| 层 | 英文 / 代码 | 中文 UI | 说明 |
|----|-------------|---------|------|
| 任务模式 | `AIChatMode.workflow` | **流程** | 与「对话 / 代码」同级，短词 |
| 功能总称 | Guided Workflow（GWP） | **引导式流程** | 文档与 Issue 前缀 `GWP-` |
| 运行时实例 | `AIGuidedWorkflowRun` | （面板内）当前流程 | 一次用户任务对应一次 Run |
| 流程图定义 | `AIWorkflowDefinition` | 流程定义 | 节点 + 边 + 门禁 |
| 规则库条目 | `AIWorkflowRule` | 流程规则 | 可复用的定义 + 元数据 |
| 规则库 | Workflow Rule Library | **流程规则库** | 设置页管理 |
| 与 TAP 关系 | TAP = 验收引擎 | 任务验收 | GWP 的「验证一步」复用 TAP Check / Judge |

**备选名（不采用，仅记录）：**

- 「交付」——偏结果，弱化过程监控  
- 「督导」——偏运维语感，与现有模式风格不一致  
- 「工程」——过宽，易与代码模式混淆  

**推荐对外一句话：**  
「流程」模式 = 先拆解可验证步骤，边做边验收，成功经验可存进规则库下次复用。

---

## 3. 目标与非目标

### 3.1 目标

1. 用户选择（或被建议）**流程**模式后，发送提示词即进入强制引导：规划 → 执行 → 逐步验证 → 收工。  
2. 规划结果以**规范 Schema** 返回，面板以**节点 + 连接**展示，节点状态随验证变色。  
3. 成功（或用户确认）的流程可**固化**进本地流程规则库；相似任务可检索建议，也可强制在线重分析。  
4. 设置中提供规则库 CRUD、启用/停用、预览、从历史 Run 导入。  
5. 与现有 TAP / meofind-actions / Judge / Vision **共用验收能力**，避免两套判定逻辑。

### 3.2 非目标（v1）

- 完整多 Agent / 原生 function-calling 编排器  
- 任意 DAG 可视化编辑器（v1 以只读图 + 少量人工门禁为主）  
- 云端同步规则库 / 团队共享  
- 用向量库做全库语义检索（可列为 v2）  
- 替换普通「对话 / 代码」模式下的轻量 TAP（被动挂载仍保留）

---

## 4. 用户体验总览

```mermaid
flowchart LR
  subgraph composer [输入区]
    M[模式: 流程]
    P[用户提示词]
  end
  subgraph plan [规划]
    R[规则库检索]
    A{命中?}
    L[采用规则 / 微调]
    O[在线拆解流程]
  end
  subgraph run [执行与验收]
    G[节点图 UI]
    E[执行当前节点]
    V[验证 / Judge]
    N[下一节点]
  end
  subgraph lib [固化]
    S[成功 Run]
    W[写入规则库]
  end
  M --> P --> R --> A
  A -->|是| L --> G
  A -->|否或用户选在线| O --> G
  G --> E --> V --> N
  N -->|未完成| E
  N -->|全部通过| S --> W
```

### 4.1 模式行为（强制）

当 `AIChatMode == .workflow`：

| 行为 | 约定 |
|------|------|
| 发送后第一动作 | **必须**进入规划阶段（规则库建议或在线拆解），禁止直接只回一段散文后收工 |
| 验收 | **强制开启**（忽略全局 `taskAcceptanceEnabled == false` 对本次 Run 的关闭；设置里可另设「流程模式始终验收」说明） |
| 收工条件 | 所有 **required** 节点 `passed`（或显式 `skipped` 且允许跳过），且终态节点产出物检查通过 |
| 与 Advisor | `AIModeAdvisor` 可对「做个网页 / 部署 / 端到端交付」类 prompt **建议切换到流程**；默认仍弹确认横幅 |

普通模式下的被动 TAP **不变**：写 HTML 仍可自动挂清单；但不会走「先规划整图」的 GWP 路径。

### 4.2 规划阶段 UI

发送后、执行前，面板展示：

1. **流程草案卡**（节点缩略图或列表）  
2. 来源标签：`规则库 · xxx` / `在线分析` / `规则库 + 微调`  
3. 操作：  
   - **按此执行**  
   - **换一条相似规则**（若有多候选）  
   - **重新在线分析**  
   - **编辑节点**（v1 可仅支持删可选节点 / 标记跳过；完整拖拽编辑放 v2）

用户点「按此执行」后，Run 进入 `running`，节点图常驻于消息列表与输入框之间（升级现有 `AITaskAcceptanceProgressView` 区域）。

---

## 5. 流程 Schema（规范返回）

模型与规则库统一使用同一 JSON Schema（示意）：

```json
{
  "schemaVersion": 1,
  "title": "本地 HTML 数据页交付",
  "goal": "生成可在预览打开的单文件 HTML，页内无错误文案，并给出 file URL",
  "taskFamily": "web_local_html",
  "tags": ["html", "chart", "preview"],
  "nodes": [
    {
      "id": "analyze",
      "title": "分析需求",
      "kind": "analyze",
      "required": true,
      "verify": { "type": "judge", "rubric": "已明确数据源、图表类型与交付物形态" }
    },
    {
      "id": "implement",
      "title": "编码实现",
      "kind": "implement",
      "required": true,
      "dependsOn": ["analyze"],
      "actionsHint": ["write"],
      "verify": { "type": "check", "checkIds": ["file_exists"] }
    },
    {
      "id": "preview",
      "title": "预览打开",
      "kind": "verify_runtime",
      "required": true,
      "dependsOn": ["implement"],
      "actionsHint": ["open"],
      "verify": { "type": "check", "checkIds": ["open_status_ok", "page_text_not_match"] }
    },
    {
      "id": "accept",
      "title": "验收收工",
      "kind": "accept",
      "required": true,
      "dependsOn": ["preview"],
      "verify": { "type": "judge_vision_optional", "rubric": "页面满足用户目标且无错误态" },
      "outputs": ["preview_url"]
    }
  ],
  "edges": [
    { "from": "analyze", "to": "implement" },
    { "from": "implement", "to": "preview" },
    { "from": "preview", "to": "accept" }
  ]
}
```

### 5.1 节点 `kind` 词汇表（约束模型胡写）

| kind | 含义 | 典型验证 |
|------|------|----------|
| `analyze` | 澄清目标 / 约束 | Judge 短评或用户确认 |
| `design` | 方案 / 结构 | Judge 或人工门禁 |
| `plan` | 步骤细化（可选） | 结构合法即可 |
| `implement` | 写文件 / 改文件 | `file_exists` / `mutate_ok` |
| `test` | 脚本或探测 | `shell_exit_0` / 自定义 check |
| `verify_runtime` | 打开预览 / 跑起来 | open + page_text / Vision |
| `ocr_or_vision` | 视觉/OCR 验收 | Vision Judge |
| `deploy` | 部署（若适用） | URL 可达 / 用户确认 |
| `deliver` | 交付物汇总 | 产出字段齐全 |
| `accept` | 总验收门禁 | `all_prior_passed` + Judge |
| `human_gate` | 必须用户点确认 | UI 确认 |

v1 **允许**线性为主；`dependsOn` 支持简单扇入。并行节点仅当无写冲突时调度（v1 可串行化执行，图上仍画并行边）。

### 5.2 节点运行时状态（驱动颜色）

| 状态 | 颜色语义 | 说明 |
|------|----------|------|
| `pending` | 中性灰 | 依赖未满足 |
| `ready` | 浅强调 | 可执行 |
| `running` | 进行中蓝/动画 | 模型或本机动作进行中 |
| `verifying` | 琥珀 | 采证 / Judge / Vision |
| `passed` | 绿 | 本步验证通过 |
| `failed` | 红 | 验证失败 → 触发 repair 或停留 |
| `skipped` | 虚线灰 | 可选且用户/规则跳过 |
| `blocked` | 红灰 | 上游失败且不可继续 |

这与现有 `AITaskAcceptanceStepStatus` 对齐并可扩展（`ready` / `verifying` / `blocked` 为新增）。

### 5.3 规划 Prompt 约束

在线拆解时系统提示必须要求：

- 只输出 Schema JSON（或 fenced JSON）  
- `kind` 必须落在词汇表  
- `verify` 优先引用已注册 `AITaskAcceptanceCheckID`  
- 节点数建议 4–10；禁止空话节点  
- 必须包含至少一个 `verify_runtime` 或 `accept`（交付类）  
- `goal` 用用户可验证的一句话

解析失败 → 重试一次 → 仍失败则降级为内置 `taskFamily` 模板（复用现有 `AITaskAcceptanceTemplates`）。

---

## 6. 工作机制（运行时）

### 6.1 状态机

```
idle → planning → awaiting_user_confirm → running ⇄ verifying → …
                                                 ↓
                                            repair_loop
                                                 ↓
                                            completed | exhausted | cancelled
```

- `planning`：规则库检索 +（可选）在线拆解  
- `awaiting_user_confirm`：展示草案，等用户确认（设置可「流程模式自动开始」跳过）  
- `running`：推进 `ready` 节点  
- `verifying`：跑 check / Judge / Vision  
- `repair_loop`：复用现有 `LocalActionContinueKind.repair`，**失败节点保持 failed，修复后再 verifying**  
- `completed`：可提示「保存到流程规则库」  
- `exhausted`：达 `taskAcceptanceMaxRounds` 或流程专用轮次上限  

### 6.2 与 TAP / 本机动作的衔接

| 事件 | GWP 行为 |
|------|----------|
| 本机 `write`/`open`/`shell` 结果 | 映射到当前 `running` 节点的证据；调用现有 Evaluator / Checks |
| 硬失败（页内错误文案等） | 节点 → `failed`，续跑 repair，**不**整图重置 |
| Judge `complete` | 当前节点 → `passed`，解锁下游 |
| Judge `missing` | 节点 → `failed`，repair |
| 全部 required 通过 | Run `completed`，走 synthesize 友好收尾（可带交付 URL） |
| 用户点关闭流程 | `cancelled`，清除 active run（可保留历史快照） |

**关键：一个 TAP Plan 可视为 Workflow Run 的「展平验收视图」；GWP v1 内部仍可维护 `AITaskAcceptancePlan` 投影，便于复用 Judge 路径。**

### 6.3 调度策略（v1）

1. 取所有 `dependsOn` 已 `passed|skipped` 的节点 → 标 `ready`  
2. 若多个 `ready`：按定义顺序串行取一个（避免并行写同一文件）  
3. 向模型注入「当前节点目标 + verify 要求 + 禁止跳步收工」  
4. 节点完成后才允许推进，禁止模型口头跨过多步

---

## 7. 流程规则库

### 7.1 存储

路径建议：

`~/Library/Application Support/MeoFind/AI/workflow-rules.json`

（或与 `AISessionStore` 同目录约定；首版 JSON，API 保持可迁 SQLite。）

### 7.2 规则条目模型

```text
AIWorkflowRule
  id, schemaVersion
  title, goal, taskFamily, tags[]
  definition: AIWorkflowDefinition
  source: builtin | learned | user
  status: active | disabled | draft
  fingerprint: TaskFingerprint
  stats: useCount, successCount, lastUsedAt, lastSuccessAt
  createdAt, updatedAt, notes
```

**TaskFingerprint（v1 相似检索）：**

- `taskFamily`（枚举/字符串）  
- `normalizedKeywords`（分词去停用：网页/html/图表/部署…）  
- `localeHint`（zh/en）  
- `hash`：对「family + sorted keywords」做稳定哈希  

检索排序：`family 精确匹配` > `关键词 Jaccard` > `历史成功率` > `最近使用`。

### 7.3 固化策略（避免脏规则）

| 触发 | 默认行为 |
|------|----------|
| Run `completed` 且用户未改节点 | 提示「保存为规则」；设置可「成功后自动保存」 |
| 用户在草案阶段大改 | 保存为 `source: user`，新 id，不覆盖原规则 |
| 在线分析与已有规则高度相似 | 建议「更新已有规则」或「另存」 |
| 连续失败 / exhausted | **不**自动写入 |
| 内置规则 | `source: builtin`，只读，可「复制为用户规则」后改 |

### 7.4 设置页「流程规则库」

位置：设置 → AI → 新侧栏分区 **workflowRules**（或挂在「对话」下二级）。

能力：

- 列表：标题、family、来源、启用态、使用/成功次数  
- 详情：只读节点图预览 + JSON / 结构化字段  
- 启用 / 停用、删除、重命名、编辑 tags  
- 「从最近成功流程导入」  
- 检索测试：输入一句提示词，预览将命中哪条规则  
- 说明：流程模式优先规则库，可一键「始终在线分析」偏好

偏好键（示意）：

- `workflowModeForceAcceptance`（默认 true）  
- `workflowPreferRuleLibrary`（默认 true）  
- `workflowAutoStartAfterPlan`（默认 false）  
- `workflowAutoSaveOnSuccess`（默认 false）  
- `workflowRuleMatchThreshold`（0…1）

---

## 8. UI：节点与连接

### 8.1 布局原则

- **主区域**：水平或自动换行的节点轨道（macOS 风格，非网页炫光）  
- **连接**：节点间细线 + 箭头；失败边可短暂高亮  
- **节点**：圆角矩形；左侧色条表状态；标题 + 可选 kind 图标  
- **当前节点**：描边强调；`verifying` 用轻量 Progress  
- **底部**：goal 一行 + round `n/max` + 来源（规则库/在线）  
- **窄宽面板**：自动改为垂直时间线（仍保留状态色），避免不可用

升级现有 `AITaskAcceptanceProgressView` → `AIGuidedWorkflowProgressView`（流程模式）；普通 TAP 仍可用精简清单或同一组件的 `compact` 样式。

### 8.2 交互

- 点击节点：展开证据摘要（页文片段、check 结果、Judge 结论）  
- 失败节点：显示「已请求修复」与最近错误要点  
- `human_gate`：主按钮「确认本步完成」  
- 工具条：暂停自动续跑 / 取消流程 / 保存到规则库（完成时）

> **实现缺口（v1）**：节点轨道仅有 `.help(kind · status)`，未落实证据展开 / 暂停续跑。  
> **Phase 2 补齐**：节点 Trace + 详情面板（说明 / 状态 / 结果）+ 失败原因条 / 强制通过 / 暂停 / 重跑 — 见 [ai-guided-workflow-observability-design.md](./ai-guided-workflow-observability-design.md) §6–8。

### 8.3 无障碍与性能

- 状态不只靠颜色：附 SF Symbol / 文案  
- 节点数 > 12 时折叠已通过段为「已完成 N 步」  
- 图布局在主线程轻量计算，避免每次 token 刷新重排

---

## 9. 与现有模式 / Advisor 的关系

| 模式 | 与 GWP |
|------|--------|
| 对话 | 默认不进 GWP；Advisor 可建议切流程 |
| 分析 / 长文 | 文档理解为主；一般不强制流程 |
| 视觉 | 看图；若用户要「按截图还原页面」可建议流程 |
| 代码 | 短脚本/重命名；长交付建议流程 |
| **流程** | 强制规划 + 强制验收 + 规则库 |

`AIModeAdvisor` 增补启发式（示例）：

- 含「做一个网站/页面/仪表盘/部署/上线/端到端」  
- 含「验收/交付/上线 URL」  
- 多步骤动词链（分析+实现+测试）  

---

## 10. 风险与对策

| 风险 | 对策 |
|------|------|
| 规划多一轮延迟 | 规则库命中可跳过 LLM 规划；提供「自动开始」 |
| 模型步骤不稳定 | Schema + 词汇表 + 规则库优先 + 解析失败降级模板 |
| 与被动 TAP 双重 UI | 流程模式只用 GWP 图；普通模式保留清单 |
| 规则库膨胀 / 脏数据 | 仅成功可存、禁用态、统计、去重合并 |
| 用户觉得「管太宽」 | 流程是显式模式；全局仍可关被动验收 |
| 并行写冲突 | v1 串行调度 |
| 范围蔓延成通用工作流引擎 | 硬限制：绑定 meofind-actions + 已有 check，不做通用 BPM |

---

## 11. 科学补充（相对用户原始想法）

用户原稿已覆盖「模式、规划、节点展示、逐步验证、规则库」。建议固定补充：

1. **Schema 与词汇表** — 保证可解析、可着色、可入库  
2. **规则命中优先于在线分析** — 解决一致性与成本  
3. **固化门槛** — 只在成功/用户确认时入库  
4. **指纹检索而非一上来向量** — 贴合现有产品阶段  
5. **状态机 + 与 TAP 投影** — 少造轮子，Judge/Vision 继续用  
6. **人工门禁节点** — 部署/付费/对外发布不能纯自动绿勾  
7. **窄面板垂直降级** — Dock AI 面板宽度多变  
8. **Advisor 建议而非静默劫持** — 尊重「对话」闲聊  
9. **Run 历史快照** — 便于「从最近成功导入规则」  
10. **分阶段交付** — 先模式+强制验收+图 UI，再规则库，再相似检索与设置管理（见 plan）

---

## 12. 文档与实现索引

| 文档 | 用途 |
|------|------|
| 本文 | v1 设计权威（模式 / Schema / 规则库） |
| [ai-guided-workflow-plan.md](./ai-guided-workflow-plan.md) | GWP-01~14（已完成） |
| [ai-guided-workflow-observability-design.md](./ai-guided-workflow-observability-design.md) | Phase 2 设计（验收对齐 / Trace / 详情面板） |
| [ai-guided-workflow-observability-plan.md](./ai-guided-workflow-observability-plan.md) | GWP-15~19（已完成） |
| [ai-guided-workflow-manual-advance-design.md](./ai-guided-workflow-manual-advance-design.md) | Phase 3 设计（自动/手动流转 / 补注 / 推进门禁） |
| [ai-guided-workflow-manual-advance-plan.md](./ai-guided-workflow-manual-advance-plan.md) | GWP-20+ Issue |
| [ai-task-acceptance-plan.md](./ai-task-acceptance-plan.md) | TAP 验收引擎（复用） |
| `.cursor/rules/ai-guided-workflow-plan.mdc` | 实现 GWP 时 Agent 约束 |

## 13. Phase 2 摘要（可观测性与验收对齐）

详见独立文档；此处仅作索引：

1. **验收语义**：rubric 注入续跑与 Judge；静态多页用可验证 check，避免图表型 Judge 假失败。  
2. **`AIWorkflowNodeTrace`**：门禁快照、wire 提示、证据、Judge 结论。  
3. **节点详情面板**：说明 / 状态 / 结果；悬停摘要 + 点击钉住。  
4. **控件**：失败原因条、强制通过、暂停自动续跑、重跑失败节点。

## 14. Phase 3 摘要（手动流转与节点成果干预）

详见 [ai-guided-workflow-manual-advance-design.md](./ai-guided-workflow-manual-advance-design.md)：

1. **`advanceMode`**：automatic | manual；设置默认 + 侧栏 Run 覆盖。  
2. **advance gate**：节点通过后手动模式进入 `awaiting_advance`，可写 `userAmendment` 再「推进下一步」。  
3. **随时中断**：自动→手动取消待发 continue；流式中可请求停流。  
4. **失败 repair 仍可自动**；仅「通过 → 下一节点」遵守推进模式。
