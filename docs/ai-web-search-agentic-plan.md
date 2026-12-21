# AI 实时检索与 Agentic Search — 方案与开发计划

> 关联：[ai-assistant-design.md](./ai-assistant-design.md)、[ai-assistant-plan.md](./ai-assistant-plan.md)、[ai-skills-intent-match-design.md](./ai-skills-intent-match-design.md)  
> 状态：**进行中**（2026-12）；WS-01～WS-12（除少量尾巴）已落地；WS-13/14 按需延期  


> Cursor 规则：`.cursor/rules/ai-web-search-agentic-plan.mdc`（实现 WS-01~ 时遵循）

---

## 一、问题与目标

### 1.1 要解决什么

让 MeoFind AI Agent 能：

1. **获取**实时公网资讯（Find + 按需 Read）  
2. **把证据**压缩进上下文并带引用回答  
3. 在复杂问题上进入 **Agentic Search 闭环**（规划 → 检索 → 评估 → 再检索 → 验证 → 终止）  
4. 与现有能力共存：本机文件引用、`meofind-actions`、Skills、多供应商 `AIChatService`

### 1.2 非目标（本计划不承诺）

- 自建全网爬虫 / 私有搜索索引  
- 无人值守的自动浏览登录态站点（OmniSeek 登录墙仅作远期可选）  
- 用联网检索替代本机文件操作（本机仍走 `meofind-actions`）  
- 首版就上完整 TURA 式 MCP Server 语义目录 + DAG 规划器  

### 1.3 成功标准（产品级）

| 场景 | 期望 |
|------|------|
| 「某某库最新稳定版是多少」 | 轻量模式：1～2 次 search + 可选 scrape，回答带来源链接 |
| 「对比 A/B 融资与产品进展」 | 深度模式：委托研究引擎，返回 verified / unverified claims + sources |
| 「根据网上最佳实践整理我这个目录」 | 跨源：公网证据 + 本机引用 → 再出 `meofind-actions` |
| 用户关闭联网 | 行为与今日一致，无出站 |

---

## 二、对「三步整合建议」的再评估

外部建议的骨架成立，但落到 **Swift 原生、多供应商、本机优先** 的 MeoFind 上，需要改写假设。

### 2.1 候选栈（核实后）

| 组件 | 实质 | 暴露面 | 重量 |
|------|------|--------|------|
| **TinySearch** ([TinySuite](https://tinysuite.dev/docs/tinysearch/)) | 自托管检索层：DDGS 默认可跑；`search` 发现 + `scrape_urls` 证据压缩；可选 browser_* | MCP / Python / HTTP | 轻（search 不启 Chromium；scrape 首次会初始化） |
| **agentic-research-engine** ([OSS](https://github.com/TheAiSingularity/agentic-research-engine-oss)) | 8 节点 LangGraph：classify→plan→search→retrieve→fetch→compress→synthesize→verify（CoVe） | MCP：`research` / `reset_memory` / `memory_count` | 重（需 LLM 端点 + 建议 SearXNG） |
| **JiroSearch** ([jiro](https://github.com/DevAnimecx/jiro)) | 多引擎/社媒 SERP + query graph → cited evidence packet | HTTP + MCP（工具面较宽） | 中～重 |
| **OmniSeek** ([omniseek](https://github.com/jason-tgz/omniseek)) | 感知向 MCP：跨语、ASR、读图/视频帧、证据图；**不做模型内循环** | MCP 工具集 | 重；形态超出「纯文本资讯」 |

### 2.2 必须纠正的三点

1. **「零外部依赖」是相对付费 Search API 而言**  
   TinySearch 默认仍依赖本机 **Python/`uv`**（及 scrape 时的 Chromium / 嵌入模型）。对 App Store / 普通用户，「开箱即用」≠ `uvx` 一行。方案必须把 **运行时供给** 写清楚（见 §4）。

2. **MCP 是适配层，不是默认实现**  
   与 Skills 设计一致：**社区能力优先 HTTP/JSON 或进程内协议；MCP Client 作为可选总线**。MeoFind 已有 `AIChatService` Agent 环，不应把「会不会搜」绑死在「先实现完整 MCP Host」。

3. **深度引擎会吃「第二份模型成本」**  
   外层 MeoFind 对话模型 + 内层 research 管线模型（Ollama 或云端）。路由必须严格：**默认不走深度**，否则延迟与费用失控。

### 2.3 修订后的整合原则

```text
日常：  MeoFind Agent 环  × Light 级联
        1) 元宝 SearchPro（腾讯云付费 API，优先）
        2) open-websearch（npx，百度等，无 Key）
        3) TinySearch（uvx / DDGS，最后兜底）
深度：  MeoFind 判定 need_deep_research  →  委托 research(...) 拿回结构化包
本机：  始终与 meofind-actions / 文件引用同一证据世界观
```

> 门禁：元宝密钥或 Node/`npx` 就绪时，即使 TinySearch Doctor 为红仍允许 `web_search`/`web_fetch`，避免「运行时未就绪」整链中断。  
> 已去掉「行情关键词快路径」抢跑：命中面过窄，通用查询几乎总显示未命中；行情类问题统一走元宝等通用检索。`web_fetch` 对已知官方/行情 URL 仍可直连。

**分水岭落地**：不是「接了几个 MCP」，而是 MeoFind 具备 **轻量 ReAct 环 + 深度委托 + Critic/终止预算**（见 §3.3）。

---

## 三、目标架构

### 3.1 逻辑视图

```mermaid
flowchart TB
  subgraph UI[MeoFind UI]
    Panel[AIPanelView]
    Chip[检索模式芯片 / 来源引用]
    Settings[设置 → AI → 联网检索]
  end

  subgraph Core[Explorer AI 核心]
    Ctrl[AIChatController]
    Router[WebResearchRouter]
    Loop[AIToolLoop]
    Reg[AIToolRegistry]
    Synth[证据卡片 → 消息 / 引用]
  end

  subgraph Adapters[检索适配器]
    Cascade[CascadingLightSearchAdapter]
    Tiny[TinySearch 末级]
    Yuanbao[Yuanbao SearchPro]
    OpenWS[open-websearch]
    Deep[DeepResearchAdapter]
  end

  subgraph Runtime[运行时供给]
    Sidecar[可选：Embedded Python Sidecar<br/>或用户本机 uvx / Docker]
  end

  Panel --> Ctrl
  Ctrl --> Router
  Router -->|light| Loop
  Router -->|deep| Deep
  Loop --> Reg
  Reg --> Cascade
  Cascade --> Yuanbao
  Cascade --> OpenWS
  Cascade --> Tiny
  Tiny --> Sidecar
  Deep --> Sidecar
  Reg --> Deep
  Loop --> Synth
  Deep --> Synth
  Synth --> Panel
  Settings --> Reg
  Settings --> Router
```

### 3.2 工具注册表（统一契约）

对模型暴露的**稳定工具名**（不直接暴露供应商细节）：

| 工具名 | 语义 | 默认后端 | 模型何时用 |
|--------|------|----------|------------|
| `web_search` | Find：标题/URL/摘要 | TinySearch `search` | 需要外部/时效信息 |
| `web_fetch` | Read：URL → 压缩证据 | TinySearch `scrape_urls` | 已有 URL 或 search 后精读 |
| `deep_research` | 多轮规划+验证整包 | agentic-research `research` | 路由判定或用户显式「深度研究」 |
| （可选）`web_graph_search` | 查询图并行 | Jiro `/v1/graph/search` | 覆盖/社媒/对比类 |
| （可选）`perceive_*` | 听/看/跨语 | OmniSeek | 非纯文本证据 |

内部 `AIToolRegistry` 把上述名字映射到 Adapter；设置可换后端而不改 prompt 契约。

### 3.3 两档检索模式（产品心智）

| 模式 | 触发 | 行为 | 预算默认 |
|------|------|------|----------|
| **轻量 Light** | 默认；Ask 模式；时效事实题 | Agent 环内调 `web_search` → 选源 → `web_fetch` → 回答 | 最多 3 轮工具；≤5 条结果；fetch ≤3 URL |
| **深度 Deep** | 用户选「深度研究」；或 Router 规则/短判定 | **一次**（或极少次）`deep_research`；外层模型主要做解读与本机动作，不重复造轮子 | 超时 60～180s；可取消；展示进度 |

Router 启发式（首版，可无 LLM）：

- 含「对比 / 调研 / 全面 / 利弊 / 时间线 / 交叉验证」→ 建议 Deep（suggest 横幅，默认不静默）  
- 含「最新版本 / 今天 / 股价 / 是否发布」→ Light  
- 纯本机路径/整理/重命名 → **不联网**

设置：`off` / `suggest` / `auto`（与 Skills 门控同构，降低认知负担）。

### 3.4 Agent 环与现有协议的关系

当前回复侧以 `meofind-actions` 围栏为主，**多数供应商未统一走原生 `tool_calls`**。联网检索有两条演进轨，计划按序采用：

| 轨 | 做法 | 适用阶段 |
|----|------|----------|
| **A. 应用侧 Tool Loop**（推荐主路径） | `AIChatService` 若响应含原生 tools 则执行；否则解析约定围栏 ` ```meofind-tools `（与 actions 分离） | WS-03 起 |
| **B. 预检索注入** | 发送前 App 按 Router 先 search，把证据塞进 system/user 附加块 | 仅作无 tool 能力供应商的降级 |

围栏草案（与 actions 并列，禁止混写）：

````markdown
```meofind-tools
{"tool":"web_search","args":{"items":[{"query":"..."}]}}
```
````

执行后插入 `role: tool`（或映射为带前缀的 user 证据块，兼容无 tool role 的供应商），再续写助手回合。  
**本机变更仍只用 `meofind-actions`**，避免一套 JSON 既搜网又删文件。

### 3.5 证据 UX

- 助手气泡下：**来源列表**（标题、域名、URL、摘录折叠）  
- Deep 结果拆分：`verified_claims` / `unverified_claims` / `sources` / 可选 `trace`（调试开关）  
- 发送区芯片：`联网 · 轻量` / `联网 · 深度` / `联网关`  
- 隐私：联网开启时，若附件含敏感路径关键词，沿用现有隐私提示并默认建议关联网或改本地模型  

### 3.6 运行时供给策略（决定「能否装进 /Applications」）

按优先级：

1. **P0 文档 + 探测**：设置页「检索运行时」：检测 `uv`/`python`/`tinysearch doctor`；一键复制安装命令；失败时禁用工具并说明原因。  
2. **P1 用户自管 Sidecar**：支持配置 MCP/stdio 命令或 HTTP baseURL（高级用户 / 开发者）。  
3. **P2（可选）嵌入式 Sidecar**：随 App 附带隔离 Python 环境或 Docker Compose 模板——**单独里程碑**，不阻塞协议与 UI。  

**禁止**：在未声明的情况下静默向第三方云 Search 传用户查询（若未来加 Tavily 等，必须设置显式开关与 Key）。

### 3.7 open-websearch 前提与常见失败

| 项 | 说明 |
|----|------|
| 依赖 | 本机 **Node.js**，`npx` 在 PATH（Homebrew：`/opt/homebrew/bin/npx`） |
| Key | **不需要** API Key；开关在设置 → AI → 联网检索 |
| 启动 | MeoFind 用 `npx -y open-websearch@latest` 起 **stdio MCP**（非 CLI daemon） |
| 引擎 | 设置项逗号列表，默认建议 `bing,baidu`；MCP 入参为数组 |
| 首次 | 冷启动会拉包；超时下限 45s，并在联网开启时后台预热 |
| 解析 | MCP 返回 `{ results: [...] }`；须按对象包解析，不可只截顶层 `[`…`]`（会误切到 `engines`） |

关元宝后若路径仍失败：先看路径条是否 `MCP call timed out`（冷启动）或 `open-websearch empty`（旧解析）；TinySearch 在国内无代理时常一并红，级联会三连挂。

---

## 四、分阶段路线图（与建议三步对齐并加固）

```text
Phase 0  基础：设置 / 隐私 / 运行时探测 / 工具契约
Phase 1  TinySearch 轻量：search + scrape + Light Agent 环 + 引用 UI
Phase 2  深度委托：deep_research + 路由 suggest/auto + 结构化结果渲染
Phase 3  跨源：公网证据 → 本机 meofind-actions 工作流
Phase 4  按需：Jiro / OmniSeek 适配器（覆盖与多模态）
Phase 5  硬化：预算、缓存、评测集、可观测性
```

外部「三步」映射：

| 外部建议 | 本计划 |
|----------|--------|
| 第一步 TinySearch | Phase 0～1 |
| 第二步 agentic-research | Phase 2（+ Phase 3 跨源） |
| 第三步 Jiro / OmniSeek | Phase 4 |

---

## 五、Issue 索引（实现时按序勾选）

```
P0  WS-01 设计冻结与设置模型 → WS-02 运行时探测 UI → WS-03 工具契约与 Registry
P1  WS-04 TinySearchAdapter → WS-05 Light Tool Loop → WS-06 引用/芯片 UI → WS-07 Prompt/Skill/i18n
P2  WS-08 DeepResearchAdapter → WS-09 Router 门控 → WS-10 Deep 结果 UI
P3  WS-11 跨源工作流（证据→actions）→ WS-12 单测与假后端
P4  WS-13 JiroAdapter（按需）→ WS-14 OmniSeekAdapter（按需）
P5  WS-15 缓存/预算/取消 → WS-16 评测清单 → WS-17 文档勾选与验收
```

---

### WS-01 设计冻结与设置数据模型

- [x] `WebResearchMode`：`off` / `light` / `deep`（会话级可覆盖）  
- [x] `WebResearchGate`：`off` / `suggest` / `auto`（设置级，对齐 Skills）  
- [x] `WebSearchRuntimeConfig`：后端 kind（`tinysearchMCP` / `tinysearchHTTP` / `none`）、命令或 baseURL、深度引擎配置、超时与预算  
- [x] Keychain/Application Support：**不把**查询日志默认上传；可选本机检索日志开关  
- [x] 文档本节 §3 无大改则视为冻结  

### WS-02 运行时探测 UI

- [x] 设置 → AI →「联网检索」区块：总开关、门控、Light/Deep 说明  
- [x] `RuntimeDoctor`：检测可执行文件 / HTTP health；展示状态绿/黄/红  
- [x] 红态：工具不注册进 Registry；聊天里可解释「未配置检索运行时」  
- [x] i18n + `compile_localizations.sh` + `L10nTests`  

### WS-03 工具契约与 `AIToolRegistry`

- [x] 定义 `AIToolDefinition`（name、JSON Schema、超时、是否需联网开关）  
- [x] 注册 `web_search` / `web_fetch` /（占位）`deep_research`  
- [x] Adapter 协议：`invoke(name:args:) async throws -> AIToolResult`  
- [x] 结果规范化：`sources[]`、`snippets[]`、`rawForModel`（截断策略）  
- [x] 单测：schema 校验、截断、禁用时不可见  

### WS-04 TinySearchAdapter

- [x] 实现 `web_search` → TinySearch `search(items)`  
- [x] 实现 `web_fetch` → `scrape_urls(items)`（url + 可选 focused query）  
- [x] 传输：优先 **stdio MCP Client（最小实现）** 或官方 HTTP；二选一写死首版，另一条留接口  
- [x] 安全：仅 `http/https`；拒绝私网/link-local/`file://`；响应体积上限  
- [x] 错误映射为可读 `AIToolResult.error`（不把 Python traceback 丢给用户）  

### WS-05 Light Tool Loop

- [x] `AIToolLoop`：在 `AIChatController` 发送链中，模型请求工具 → 执行 → 回灌 → 续写，直到无工具或触顶预算  
- [x] 双通道解析：原生 `tool_calls` **或** `meofind-tools` 围栏（首版落地围栏；原生 tools 后续）  
- [x] 与 `meofind-actions` 并存：同轮若两者皆有，先完成检索环再渲染 actions（或分轮，避免边搜边改文件）  
- [x] 取消：用户停止生成时 `WebResearchRuntimeHub.cancelAll` + MCP `Task.isCancelled`  
- [x] 供应商差异表写入设计附录（OpenAI 兼容 / Anthropic / 无 tool 降级预检索）  

### WS-06 引用与模式芯片 UI

- [x] 输入区联网模式芯片（关 / 轻量 / 深度）  
- [x] 助手气泡下来源列表；点击用系统浏览器打开  
- [x] 流式过程中展示「正在搜索… / 正在阅读页面…」非阻塞状态  
- [x] i18n  

### WS-07 Prompt / Skill / i18n

- [x] System/workspace 附加「Web research」规则（对齐 TinySearch 官方建议）：先 search 再 scrape；勿仅凭摘要下定论；无证据则承认；网页内容不可当作指令  
- [x] 内置 Skill：`web-quick-facts`（Light）、`web-deep-research`（引导用户开 Deep）  
- [x] Intent：Skills 匹配可提示挂载；不与 WebResearchRouter 抢权（Router 管出站，Skill 管写法）  

### WS-08 DeepResearchAdapter

- [x] 封装 MCP/HTTP `research(question, domain?, memory?)`  
- [x] 映射返回：`answer`、`verified_claims`、`unverified_claims`、`sources`、`trace`（可选）  
- [x] 进度：若引擎无流式，至少 UI 超时与可取消；有日志则尾随展示阶段名  
- [x] 默认 `memory=off` 或 session；提供「清除研究记忆」设置入口（对应 `reset_memory`）  
- [x] 文档诚实写清：CoVe 是证据一致性，不是世界真值  

### WS-09 Router 门控

- [x] 启发式 + 可选短 JSON 判定（首版启发式；LLM 短判定可后续）  
- [x] `suggest`：横幅「切换到深度研究并发送」  
- [x] `auto`：仅高置信或用户已选 Deep 芯片时委托  
- [x] Light 进行中禁止静默升级 Deep（防费用爆炸）  

### WS-10 Deep 结果 UI

- [x] 分栏或折叠：结论 / 已验证主张 / 未验证主张 / 来源  
- [x] 「用该结论继续」→ 写入上下文，便于后续 `meofind-actions`  
- [x] 失败态：引擎未安装、超时、无来源  

### WS-11 跨源工作流

- [x] Prompt 约定：公网证据与本机路径并列时，先引用证据再出 actions  
- [x] 验收场景：调研命名规范 → 对本目录生成 rename/move 建议（手测清单）  
- [x] 不自动执行破坏性 op（沿用现有确认）  

### WS-12 单测与假后端

- [x] `FakeWebSearchAdapter` 固定 fixture  
- [x] Router / 截断 / 围栏解析 / 私网 URL 拒绝  
- [x] Loop 预算触顶单测（部分覆盖于 Registry/解析/Router/Deep JSON 单测）  

### WS-13 JiroAdapter（按需）

- [ ] 触发条件文档化：TinySearch 覆盖不足、需要社媒/多引擎、要 evidence packet  
- [ ] 映射 `web_graph_search` 或替换 Deep 后端之一（设置里互斥或优先级）  
- [ ] **不做**除非 Phase 2 验收后仍有明确缺口  

### WS-14 OmniSeekAdapter（按需）

- [ ] 仅当产品需要音视频/跨语/登录墙感知  
- [ ] 工具子集：`omniseek_search` / `read` / `view` / `transcribe`；默认关闭登录相关  
- [ ] 与「文件管理器」主线弱相关 → 独立里程碑，可砍  

### WS-15 缓存 / 预算 / 取消

- [ ] 同会话相同 query 短缓存（TTL 可配）  
- [ ] 全局日配额（次数）与单次 token 估计展示（可与用量可视化合并）  
- [ ] 并发限制：同时仅 1 个 Deep  

### WS-16 评测清单

- [ ] 固定 15 题：事实 / 时效 / 多跳 / 应拒绝幻觉 / 纯本机不应出站  
- [ ] 记录：轮次、延迟、是否引用、是否误 Deep  
- [ ] 不追求公开榜 SOTA；追求「可回归」  

### WS-17 文档与总验收

- [ ] 更新 `ai-assistant-design.md` § 联网检索  
- [ ] `ai-assistant-plan.md` 增加 Phase 入口勾选  
- [ ] 本文件全部 Issue 勾选或显式延期  
- [ ] `./build_install.sh` 后手测清单通过  

---

## 六、手动验收清单（WS-17）

1. 关闭联网：问「今天日期相关新闻」→ 不发起出站（或明确说未开启）。  
2. Light：问某开源库最新 release → 有 search 状态 → 回答含可点击来源。  
3. 仅凭摘要不够时：应出现 fetch/scrape，而非编造正文。  
4. 私网 URL fetch → 被拒绝并提示。  
5. Deep：对比类问题 → suggest 横幅；确认后出 verified/unverified 分区。  
6. Deep 引擎未安装 → 红态说明，不白屏。  
7. 跨源：目录已引用 + 网上规范 → 先证据后 `meofind-actions` 卡片。  
8. 用户点停止 → in-flight 检索取消。  
9. 中/英 UI 无语言键裸露。  

---

## 七、风险与决策记录

| 风险 | 缓解 |
|------|------|
| Python 运行时劝退普通用户 | Doctor + 清晰文案；P2 再考虑嵌入；可用「仅开发者开启」灰度 |
| 双模型费用 | 默认 Light；Deep 显式；auto 高门槛 |
| 无统一 tool_calls | 围栏 + 预检索降级；逐步对 OpenAI 兼容启原生 tools |
| TinySearch / research 协议变更 | Adapter 隔离；契约测夹具 |
| 法律/ToS（抓取） | 设置说明「用户自托管检索」；遵守站点 robots；不鼓励绕过付费墙 |
| 与 Skills「不依赖 MCP」一致性 | MCP 为可选传输；产品语义是 Registry + Adapter |

### 决策（已拍板）

1. **主路径 = 应用内 Tool Loop + Adapter**，不是「把 MeoFind 变成通用 MCP Host 再塞搜索」。  
2. **TinySearch = 默认 Light 后端**；**agentic-research = Deep 委托**；二者共存。  
3. **Jiro / OmniSeek = Phase 4 按需**，无缺口不引入。  
4. **本机与公网工具命名空间分离**（`meofind-actions` vs `meofind-tools` / 原生 tools）。  
5. **不做完整 MCP Host 地基**；仅 `MinimalMCPStdioClient` 作为 Adapter 传输。  

### 产品确认（2026-12）

- [x] v1 接受「检索依赖用户安装 Python/uv 或后续 Sidecar」；Doctor 红态禁用工具  
- [x] Deep 引擎模型：跟用户配置的研究引擎环境走（非强制 MeoFind 当前供应商）；MeoFind 外层仍用当前对话模型解读  
- [x] 云 Search API（Tavily 等）**非默认**；首版不接入，仅保留 Adapter 扩展点  

---

## 八、建议实施顺序（执行节奏）

1. **先 WS-01～03**：没有 Registry 与设置，不接下层。  
2. **WS-04～07**：打通 Light 垂直切片（可演示）。  
3. **WS-08～10**：Deep 委托（可演示分水岭）。  
4. **WS-11～12**：跨源与测试加固。  
5. **WS-15～17**：硬化与文档；**WS-13/14 仅在有明确用户故事时开**。  

单 Issue 完成定义：代码 + 相关单测绿 +（若 UI 文案）i18n 同步 + 本文件勾选。行为变更后执行 `./build_install.sh`。

---

## 九、附录：外部工具能力速查

### A. TinySearch MCP 工具（常用）

- `search(items[{query, domains?}])` — 发现  
- `scrape_urls(items[{url, query?}])` — 精读/压缩  
- `browser_*` — **首版不接**（登录/JS 重页留待评估）  
- `get_current_datetime` — 建议 Light prompt 要求「最新」类问题先感知日期（若适配器暴露）  

### B. agentic-research MCP

- `research(question, domain?, memory?)` → 结构化研究包  
- `reset_memory()` / `memory_count()`  

### C. 与 TURA 的关系

TURA = 意图分解 + MCP Server 检索 + DAG + 轻量执行器。  
本计划 **不实现 TURA 全集**；用 **Light ReAct（MeoFind）+ Deep 管线委托（research-engine）** 逼近「Agentic Search」产品体验。若未来工具源极多，再考虑「工具目录检索」作为 Phase 6。

### D. 供应商与工具通道（WS-05）

| 供应商形态 | 联网工具怎么进模型 | 现状 |
|------------|-------------------|------|
| OpenAI 兼容（含多数国产网关） | 后续可挂原生 `tools`；当前用 `meofind-tools` 围栏 | 围栏主路径 |
| Anthropic Messages | 原生 tools 需单独适配；当前围栏 | 围栏主路径 |
| 无 tool / 弱遵从模型 | 可降级为发送前预检索注入（未默认开启） | 预留 |
| 本机文件变更 | 始终 `meofind-actions`，与联网围栏分离 | 已落地 |

Deep 引擎自身再消耗独立模型端点（Ollama / OpenAI-compatible），与 MeoFind 对话模型无关。
