---
name: business-knowledge-base
version: 2.10.0
description: 为没有业务知识库的代码库建库(换到新代码库、从零提炼业务知识、给仓库补知识库),或维护已有知识库的治理机制(反哺登记、对账、两本台账、分支门禁、知识基线、自检脚本、治理修订)时使用。方法论语言/框架无关;随附自检脚本是 Java + Windows PowerShell 参考实现(其他语言栈见 PORTING.md §7)。不用于在已有知识库里查业务问题或排障——那属于 using-business-knowledge-base。
---

# 业务知识库构建方法论(Business Knowledge Base)

把代码库变成"让 LLM 与人能快速理解业务规则、定位业务问题"的知识层。基于 unified-module-dcs 的实战沉淀泛化而来。

> 工具契约版本:`kb version` 输出;版本历史与配置 schema 见 [tools/PORTING.md](references/tools/PORTING.md) §0。

**本文件只写判据与路由,细则按需查阅;不要用摘要代替属主段落** —— 每条规则只有一个属主:

| 要什么 | 去哪(单源) |
| --- | --- |
| 目录树 · 身份判定表 · registry 文档表 · 语言政策 | [references/structure.md](references/structure.md) |
| 各类文档与治理文件的模板 / schema | [references/templates.md](references/templates.md) |
| 维护段实施细节:分支门禁契约 · 对账 · 入口集成 · 机械检查 · 质量门 | [references/maintenance.md](references/maintenance.md) |
| 自检工具的**检查规格 · 配置键清单 · 退出码 · 自测要求** | [references/tools/PORTING.md](references/tools/PORTING.md) |
| 每条规则的决策过程与实测教训(时间线 + 33 条可迁移教训) | [references/worked-example.md](references/worked-example.md) |

## 何时使用

- 用户想"让大模型快速理解并定位具体业务/问题",要建立**人工 + LLM 共同维护、不僵死**的业务文档体系。
- 维护已有知识库的治理:反哺登记、对账、台账、分支门禁、知识基线、自检脚本、治理修订。
- 模板、结构、原理均可迁移;领域数量、目录名、语言政策按项目调整(见「定制化清单」)。

## 先判断该不该建(不是每个仓库都值得)

建库与治理是一笔持续投入。多数条件满足再建:

- 业务规则多、跨域链路长,"为什么卡住"不能只靠读代码回答;
- 同一批问题会被反复问,或多人/多会话长期用 LLM 改同一块业务;
- 仓库预期寿命 > 3 个月,且会持续有业务变更;
- 有明确的人愿意承担"每轮合入后跑闸门"的运营责任(见 [maintenance.md](references/maintenance.md))。

不满足时:**只建最小集**(入口 + 3–5 个核心域 + 台账),不启治理四件套;或干脆不建,用代码图 + 代码注释。建一个没人维护的库,比没有库更危险。

## 阅读路线(按任务读,不必通读)

阶段标注:**[建]** = 建库段做 · **[维]** = 维护段触发后做 · **[通]** = 两段都相关。

- **建库**(仓库还没有知识库):核心原则 → 建库快速路径(先选 Lite/Standard/Strict)→ [references/structure.md](references/structure.md) → [references/templates.md](references/templates.md) §1-5 + §6(Standard/Strict 的 governance)+ §7 → 阶段 0 / 2 / 3 / 5(按模式)。
- **维护**(库已存在):建库快速路径 ·「按触发启用强制级别」→ 阶段 2 / 4 / 5 的判据 → [references/maintenance.md](references/maintenance.md) → 质量门。
- **移植工具包到新项目**:[references/tools/PORTING.md](references/tools/PORTING.md)(工具包只含机制,项目事实全在 KB 根下的 `kb-tools.config.psd1`,如 `docs/conf/`;**工具只在 skill 中,项目内不复制**;用 `kb <cmd> -RepoRoot <repo>` 调用)。

## 核心原则(不因项目改变)

1. **锚业务不锚代码**:文档写业务概念/流程/规则;代码路径只作"近似指针"(允许漂移),以源码为准。
2. **单一事实源(SRP)**:一条规则只存在于一个属主文档;场景/总纲只编排,链式引用不复制正文;**历史也只有一处**(业务台账 `CHANGES.md`)——文档不各自记变更记录。**本 skill 对自己用同一条标准**:每条规则在 SKILL.md 或 references 中只有一个属主,其余位置只留指针;skill 内允许镜像的属主表在 maintenance.md(靠评审,工具不扫 skill 文件)。**项目库的单源靠机械检查兜底**:`check-single-source.ps1` 检测跨文件重复;允许的镜像必须显式列入 `SingleSourceAllowPairs`,不能靠人记得同步。
3. **结构第一天定死**:新文档先回答"身份问题"(入口/全景/治理/字典/内容?)再落位,扩展槽位预留。
4. **反哺闭环**:契约(必须做什么)+ 登记(低摩擦入口)+ 对账(兜底)+ **基线自述**(库必须能说出自己同步到哪个提交),缺一不可,防文档僵死。
5. **入口精简**:`AGENTS.md`（OpenAI Codex / GPT 系编码代理）与 `CLAUDE.md`（Claude Code）只给"门"(一行指针)+ 行为指令(反哺契约),绝不展开目录清单。GPT/Codex 的规则文件默认叫 `AGENTS.md`，不叫 `GPT.md`。
6. **语言分层**:结构/规则/索引/说明用英语(执行层),业务详情用项目母语(内容层,便于人+模型共同维护)。
7. **可机械判定的规则必须配机械检查**:写进治理文件、且能被程序判定的规则,要有一个脚本能把它查出来(lint / schema 校验 / 门禁 / 断言);确实只能靠判断的(域归属、语义取舍、审批授权)必须显式标为**人工/评审约束**,不能算作机械强制。**规则与工具实现同一处定义、一起验证**——纸面自洽 ≠ 可执行(实证:worked-example 教训 11/13)。
8. **可推导事实留代码(与代码图索引分工)**:凡"结构一变就变"的事实(schema / 字段清单 / 调用链 / 枚举取值),由代码 + 代码图索引(codegraph / ripgrep)单源,**不进 KB**;KB 只收代码图给不了的业务语义、业务线影响、排障锚点。判据:一条信息是"表结构一变就变"(→归代码),还是"只有业务含义变才变"(→归文档)?**禁止**复制字段清单 / DO 全文 / javadoc 全文进文档;需要时以引用出现,最多收 2–5 个有业务语义的字段。
9. **反哺前置门禁(工具不可用则禁止反哺)**:反哺不是"写文档",是"过门禁后的写文档"。任何登记 / 改域文档 / 对账前,必须能运行 `kb preflight -RepoRoot <repo>`(兼容别名 `reconcile-coverage.ps1 -Preflight`)并得到 exit 0。`kb style` 与 `kb reconcile` 会在产生副作用前自执行同一套 preflight。脚本缺失、配置缺失或缺键、状态文件缺失/不可解析/不是 schema 3/指针不是完整 SHA 或不在主干祖先链、非主干分支 → **只读/报告,禁止写库**。**没有安装对应 tools 的环境不允许反哺**;这不是建议,是硬门禁。

## 建库快速路径 [建]

> 触发:代码库**没有知识库**,要从零建。先选模式,Standard 是默认。治理骨架不是"等有变更再补":域清单、入口契约、主干分支、配置、质量门在建库时已经知道。

**建库模式**:

| 模式 | 适用 | 建库产出 |
| --- | --- | --- |
| **Lite** | 个人 / 单会话 / 试验性 | 五步最小集 + `kb-tools.config.psd1` + `kb init` / `reconcile` 建立已验证基线 + 初始 `kb verify` / `kb single-source`;治理四件套可后补 |
| **Standard(默认)** | 多人 / 多会话 / 持续维护 | 五步 + `governance/` 四件套 + `kb-tools.config.psd1` + `kb init` / `reconcile` 建立已验证基线 + 初始 `preflight` / `verify` / `single-source`;分支门禁 / CI 按触发启用 |
| **Strict** | CI / 合规 / 审计 | Standard + 分支门禁 + reconcile 节奏 + CI + 版本契约强制 |

**建库五步**(各模式都做;括号内是本步的阅读范围):

1. **入口一句话**:在 `AGENTS.md`（OpenAI Codex / GPT 系编码代理）或 `CLAUDE.md`（Claude Code）加一行指针("业务知识在 `<docs父>`,入口 `README.md`,此处不重复")+ 简易契约。**本步与第 5 步的台账同批落下**——契约指向的台账若还不存在,契约就是空话。
2. **根 README + 索引型全景**:维护手册(结构/模板/质量门)与总纲(域地图/状态机索引/作业/契约);总纲**只指路、不复述**。(读:阶段 1 + structure.md)
3. **域文档,提取全部核心域**:按阶段 0 的核心判据,核心域**全部建档**;3–5 是典型下限,不是上限。非核心域先列清单,询问用户"全部提取 / 选择提取 / 暂不";暂不的只留在全景域景观,按"被问到才补"增量加。(读:阶段 0 + 阶段 3)
4. **词条路由 + 事件字典**:业务词→域→锚点;事件字典从枚举全量提取、记双通道。(读:阶段 3 对应两条)
5. **一本业务台账**:`registry/CHANGES.md`,初始可为空,但**入口契约里必须同时写下"改业务规则先登记"**。

**建库段生成治理骨架(Standard/Strict;Lite 可后补)**:

- `governance/rules.md` · `constraints.md` · `protocol.md` · `change-control.md`:用 [templates.md](references/templates.md) §6 实例化,写入域清单、入口契约、主干分支、权限矩阵、质量门;
- KB 根下的 `kb-tools.config.psd1`(默认 `docs/conf/kb-tools.config.psd1`,与它描述的文档放在一起):把建库时已扫描到的源码根、表/事件/作业/API 识别规则、主干分支、域清单落成配置;工具仍在 skill,项目内不复制 `tools/`;
- `registry/KB_BASELINE.md` + `.reconcile-state.json`:新库由 `kb init` 初始化 schema 3 状态;`kb reconcile` 完整闸门通过后才把 `verifiedThrough` 设到当前提交,基线只引用它;
- 初始自检:所有模式都在文档就位后跑 `kb preflight`(未初始化时应红)→ `kb init`(设扫描起点,`verifiedThrough` 仍为空)→ `kb reconcile`(完整闸门通过才生成已验证基线)→ `kb verify` / `kb single-source`;升级旧单游标/2.9 schema 2 时必须显式 `kb migrate -All`(完整非浅克隆历史、单根提交)或 `kb migrate -From <已审边界>`(清空 `verifiedThrough` 重扫),不得自动晋升;
- 入口契约四句硬话:分支门禁、消费前先读基线、反哺前置门禁、`kb version` 版本。

**建库完成判据**:

- [ ] `kb preflight` exit 0;`kb init` 已执行且 `kb reconcile` exit 0(否则没有已验证基线)
- [ ] `kb verify` clean;`kb single-source` clean
- [ ] 状态为 schema 3(含 `scanCursor` / `verifiedThrough` / `auditFrom` / `includeScanCursor`),且 `verifiedThrough` 与基线的 "Knowledge reflects" 指向当前提交
- [ ] Standard/Strict:`governance/` 四件套存在
- [ ] 项目内没有 `tools/` 副本;只有 KB 根下的 `kb-tools.config.psd1`

**按触发启用强制级别**(不是"补文件"):

- **第一次反哺**:启用定期 reconcile 节奏;台账行数 / 锚点强校验随台账增长启用;
- **第一次多人 / 多会话协作**:启用分支门禁 / CI;
- **建库后第一次对账**:确认 `verifiedThrough` 仍是当前已通过完整闸门的提交;若引入了新提交,先补齐缺口再让基线前进;
- **非核心域 / 场景扩张**:未提取的非核心域按用户决定/被问到才补;场景按需求证据准入。

**为什么这么排**:结构规则(域清单、入口契约、主干分支、配置、质量门)在建库时已知,不是空规则;治理骨架 + 基线可以当天生成。全推迟会留下"建库后、治理前"的漂移窗口。真正该按触发启用的是**强制级别**(CI、分支门禁、reconcile 节奏),不是文件本身。

## 阶段 0 · 领域分析 [建]

1. **扫描结构**:优先用 codegraph(有 `.codegraph/` 时),否则 grep/glob 枚举控制器分组 / module / 包。
2. **识别领域 + 分类核心/非核心**:以"控制器分组/业务模块"为领域单元,服务+实体归入对应领域;逐域打 `core` / `non-core` / `待确认`,并记录证据(聚合根、主链路、状态机、费用/合规、高频问题)。
3. **核心实体骨架**:找聚合根(如订单/任务/明细),画"实体 ↔ 实体"关系与字段要点。
4. **状态机与事件**:从枚举类提取状态机(`*Enum`)与事件体系(`*TrackEnum` 等);记录状态流转与事件码族。
5. **横切关注点**:定时作业、入站/出站 RPC 契约(如 Feign)、集成模式(outbox/任务表/事件监听)。
6. **产出**:领域清单(域 / 职责 / **core?** / 证据 / 实体 / 状态机 / 是否已建档)+ 端到端核心链路 → 之后所有文档的数据源。

**核心域判据(任一即 core)**:

- 拥有聚合根 / 主业务对象;
- 位于端到端主链路(下单 → 调度 → 在途 → 签收 → 回单 → 结算等);
- 有独立状态机或事件码族;
- 影响费用 / 结算 / 合规 / 风控(高影响);
- 被高频询问,或属于主要排障入口。

**非核心域**:支撑 / 集成 / 同步 / 报表 / 开放接口 / 渠道适配等,不拥有主业务对象、不在主链路、无独立状态机,且以上判据都不满足。

**边界不清**:标 `待确认`,在阶段 0 结束时问用户,不要静默归类。

**建库提取规则**:

- **core**:在阶段 3 **全部**提取;3–5 是典型下限,不是上限;
- **non-core**:先列清单,建库阶段询问用户"全部提取 / 选择提取 / 暂不";暂不的只保留在全景域景观,**不进 `protocol.md` §2,也不建 `business/<域>/`**;
- 只有已建档域才写入 `protocol.md` §2;`verify` 的域清单 == `business/` 文件夹约束不变。

## 阶段 1 · 结构设计 [通]

默认落 `docs/conf/`。**完整目录树、身份判定表、registry 文档表见 [references/structure.md](references/structure.md)**(结构事实单源,此处不复述),只保留落位判断:

- **根层只允许两种**:入口(维护手册 README)+ 全景(总纲)。全景是**索引型**——只放定位/主链路/域地图指针/跨域事实(状态机索引·作业·契约·集成),**不放领域详解**。判据:某节是否在复述属主域文档的正文?是 → 第二真源,改成一行指针。
- **governance/** = 治理层四件套,LLM 只读 → 阶段 2。
- **registry/** = 字典与索引。**历史分两本,别混**:业务反哺 `CHANGES.md`(commit 锚定、有行数上限、受闸门检查)与库自身 `KB_CHANGES.md`(只增、无上限、无删除、无任何工具读取)。判据一条:**改的是系统行为 → CHANGES;改的是知识库怎么建怎么维护 → KB_CHANGES**。
- **跨域事实单源化**:跨域/表级事实(如"表×业务线影响")放 registry **一个文件一张扁平表**——行=事实单元(如表),列含"归属域"供按域筛选;域文档只挂**最小锚点**(一行链接,不列枚举、不复制正文)。共享表绝不按域重复;矩阵拆分触发 = 体量/事实类型分异(≈400-500 行),**不是按域**。矩阵单行语义字段**至多 2–5 个**,超出即"把 schema 抄了进来",须改为引用 + 机械 lint 兜底。
- **启用已预留槽位**(新增字典类型):① 登记(**库自身变更 → KB_CHANGES;业务变更 → CHANGES**)→ ② registry/README.md 从"预留"移入正式表 → ③ 成果文件 + BUSINESS_INDEX 路由 → ④ 域文档锚点 → ⑤ 根 README 目录映射(**该区对 LLM 只读,须获人类授权或由人补**,勿静默改)。
- **business/<域>/README.md** = 内容层,每域一份规则文档;**scenarios/** = 跨域故事线(排查主入口);**工具不在项目树中**,在 skill 的 `references/tools/`,用 `kb` 调用。

## 阶段 2 · 治理层 [建/维]

> **何时做**:Standard/Strict 建库时生成;Lite 在维护段触发时补齐。治理文件不是空规则:域清单、入口契约、主干分支、权限矩阵、质量门在建库时已经知道;先把这些事实固化,再随维护段补齐运行细则。

四个文件,**结构与写法(该写什么、硬限制清单、诚实声明)单源在 [references/templates.md](references/templates.md) §6**,此处只记它们各自的回答:

| 文件 | 回答 |
| --- | --- |
| `rules.md` | 补充/反哺必须做什么(变更类型判定、登记先行、自检清单、时效) |
| `constraints.md` | 不能做什么 + 谁裁决(权限矩阵、硬限制、**要诚实写明哪半是技术强制、哪半只是纸面规则**) |
| `protocol.md` | 输入输出怎么归一 + 怎么解析(变更描述卡、表头即 schema、增/改/删) |
| `change-control.md` | 治理文件自身何时可改(触发 / 禁区) |

## 阶段 3 · 内容播种 [通]

**各文档模板见 [references/templates.md](references/templates.md) §1-5**(表头即 schema,此处不复述字段);矩阵的完整表头与工具契约见 §7。每类内容的要点与判据:

- **每域文档**(6 节):职责 / 业务规则 / 状态机(当前态·事件·次态)/ 业务实体(实体·角色)/ 近似调用流程(只标包路径)/ 相关场景。**无变更记录**(历史归 CHANGES)、**无「更新时间 / 校验人」字段**(无人维护 = 假信号)。状态机形式按域实际:有迁移→3 列表;只有状态枚举→2 列清单;无→一行「无独立状态机」(可带「复用 X 域状态机」指针,别抹平)。
- **数据表 × 业务线影响矩阵**(registry/BUSINESS_FLOWS.md):脚本一次抽取全部 DO(表名/主键/字段 javadoc)→ 每表一行;**列定义与"每表至多 2–5 个语义字段"见 [structure.md](references/structure.md)**。**schema 变更不改矩阵**(查代码图);业务语义/业务线变化才改行(走 CHANGES)。
- **场景文档**(5 节):触发 / 流转步骤(每步标属主域+共享实体状态/事件码,链式引用不复制)/ 关键规则与校验 / 旁路与异常 / **排查锚点**。建库期圈选:跨域多、涉费用、状态机复杂、被问最频。**新增准入判据(维护期比域文档更严——场景是唯一无机械检查兜底的文档类型)**:须**同一跨域问题被反复问到**、且排障确需拼装 ≥3 篇属主文档,凭**需求证据而非复杂度/改动密度**(密度只说明易改错,不说明有人问)。缺入口优先在 BUSINESS_INDEX 加一行路由(1 行台账 / 0 新文件 / 0 新增腐烂面)。
- **事件字典 EVENTS.md**:从代码枚举全量提取(如 `WaybillTrackEnum`),按码族分表;记录双通道映射(平台码段区分,排查"轨迹有但上报没");**枚举没有的码标"待补全",不编造**。
- **词条路由 BUSINESS_INDEX.md**:业务词(中文术语/实体/事件码/错误码)→ 域 → 锚点。
- **业务台账 CHANGES.md**(7 列 schema、`kb-effect` 词表与语义、`source` 枚举、30 条保留:见 [templates.md](references/templates.md) §5.1):
  - **日期只管行主键与读序;对账锚点只有 `commit` 列 + 双状态**(日期做不到唯一归因与幂等)。只有 `commit` 列里的 SHA 才算登记,变更描述里的 hex 不再认领提交;一行只挂一个真实主干 SHA(多提交拆行)。分支名占位已废弃,等合入主干后用真实 SHA 登记;已反哺的 SHA 行必须带可命中的反引号标识符/文件路径(或目录前缀),标识符匹配该提交 diff 的增删行而不只是现存快照。
  - **两条正交轴,别合并**:`status` = **闸门轴**(工具字面正则**唯一键控**的列) · `kb-effect` = **判定轴**(本笔对库的净结果,词表封闭、每行必填,**由作者声明,禁止从变更文本关键词推断**)。
  - **一条登记 = 一项可独立验收的工作**——治理规则与内容整改不打包进同一行,否则闸门失去意义。
- **库自身台账 KB_CHANGES.md**:只增、无上限、无删除、无工具读取;不受闸门约束,但仍受**分支门禁**约束。schema 见 [templates.md](references/templates.md) §5.2。
- **基线 KB_BASELINE.md(生成物,禁手改)**:由对账工具每次运行重写,消费方先读它再决定信不信文档。字段与豁免条款见 [templates.md](references/templates.md) §5.3,生成机制见 [maintenance.md](references/maintenance.md)。

## 阶段 4 · 反哺机制 [维·防僵死的核心]

**机制的实施细节(工具契约 · 对账算法 · 游标 · 基线生成)见 [references/maintenance.md](references/maintenance.md);规则为什么这样定见 [worked-example.md](references/worked-example.md)。**判据五条:

**反哺前置门禁(在分支门禁之前)**:先跑 `kb preflight -RepoRoot <repo>`;exit 0 才允许登记 / 改文档 / 对账。工具缺失、配置缺失或缺键 → 停止,只读/报告;**没有安装对应 tools 的环境不得反哺**。细节见 [maintenance.md](references/maintenance.md)。

0. **分支门禁**(硬门禁,**管的是整库访问而不仅是写入**):知识库**只在主干分支(如 `dev`)可写、可管、可检**;非主干时**只读**——不得改写任何 KB 文件、不得调用任何 KB 工具,且**工具自身必须校验分支、不合规即拒跑**。**不留豁免**;detached HEAD 的覆盖参数必须是有条件的(退出码与实现契约见 [maintenance.md](references/maintenance.md))。
1. **契约**:写进 `AGENTS.md`（OpenAI Codex / GPT 系编码代理）或 `CLAUDE.md`（Claude Code）——改动业务规则/状态机/流程/事件码必须:① CHANGES 登记,② 更新属主文档(事件码同步 EVENTS/索引),③ 结论声明"已反哺:是/否"。写法见 [maintenance.md](references/maintenance.md)。
2. **对账任务**(兜底,**双状态、主干-commit 驱动**):`git log <scanCursor>..<HEAD>` 与 `CHANGES.commit` 列比对,缺=工具报缺口、producer 补 `pending-backfill` 行(工具不代写台账)→ 补齐后反哺属主文档。**merge commit 的合并专属净改动(包括二进制/空文件/模式等无文本 hunk 的差异,以及多父合并)也属于提交范围**;`--cc` 前缀按父提交数判断,干净合并不重复计。`scanCursor` 只表示检查进度;`verifiedThrough` 只有在全部检查通过且 `pending` 清零后才推进,它才是知识基线。库自身路径(KbRoot 树与配置文件)免业务归因,走 `KB_CHANGES.md`。状态必须是 schema 3 的完整纯十六进制 SHA,缺字段/未知 schema/非祖先/非法顺序一律在 preflight 前红,不用可变分支名或 `HEAD~n`。**日期不是锚点,commit SHA 才是**(推进 / 拒跑判据见 [maintenance.md](references/maintenance.md))。
3. **分支扫描——默认不要做**(实测结论:覆盖不全、无持久化、时机不可控,还催生**永不回填的假锚点**)。**正确做法**:提炼只针对**已合入主干**的内容;从 diff 反推不出来的 why 写进 **commit message body / MR 描述**,并写进入口契约的**硬要求**(分支扫描退役后这是唯一通道)。
4. **基线自述**(必需,与对账工具同源):库必须能**准确说出自己同步到哪个提交**。基线由对账工具**生成**的 `verifiedThrough` 决定,不是扫描游标、更不是手写的 `last updated`;入口契约要求消费方**先读基线、自行与自己的检出比对**,基线之后的一律视为未知。
5. **时间门槛**(可选,防陈年代码全量反哺):只反哺"提交在文档生成之后"的变更;早于文档的缺口以"补档"名义单列。

## 阶段 5 · 入口集成 + 自检 [建/维]

> 所有模式建库时完成入口契约、配置和状态初始化,以 `kb reconcile` 的完整闸门通过建立 `verifiedThrough` 基线;Standard/Strict 另外在本地保留治理四件套并执行完整质量门。

- **入口集成**:`AGENTS.md`（OpenAI Codex / GPT 系编码代理及采用该约定的工具）+ `CLAUDE.md`（Claude Code）各一行 blockquote 指向知识库入口 + 简明反哺契约(阶段 4 第 1 条那三项);**不展开文件清单/目录地图**。GPT/Codex 的默认规则文件是 `AGENTS.md`，不要新增 `GPT.md`。契约里必须有四句硬话:① **分支门禁**(非主干只读,业务意图写进 commit message / MR 描述);② **消费前先读基线**;③ **反哺前置门禁**(`kb preflight`);④ **版本**(`kb version`)。写法见 [maintenance.md](references/maintenance.md)。
- **语言政策**:见 [structure.md](references/structure.md)。
- **工具包**:`kb` 启动器 + `kb-init` / `kb-migrate` / `kb-common` / `kb-preflight` / `kb-ledger` 共享机制 + 四个检查(`check-md-style` · `verify-knowledge-base` · `reconcile-coverage` · `check-single-source`);用 `kb version|init|migrate|preflight|verify|style|reconcile|single-source|contract|all` 调用。**建议内置的机械检查**(清单见 maintenance.md,按项目增减)+ **新增检查必须注入坏样本自测**:清单与调用契约见 [maintenance.md](references/maintenance.md) 与 [tools/PORTING.md](references/tools/PORTING.md)。
- **检查者分离**:Standard/Strict 的建库完成、反哺后、主干→发布分支合并前(仍在主干;非主干工具拒跑,KB 闸门在合入主干后跑),优先由独立**只读**子 agent 跑 `kb preflight` / `verify` / `single-source` / `contract` 并回报 `STATUS / COMMANDS / FINDINGS / NOT CHECKED`;子 agent 不得编辑文件或跑 `init` / `migrate` / `style` / `reconcile` / `all`;不可用时主 agent 跑同一组命令,格式不变。契约见 [maintenance.md](references/maintenance.md)。

## 反模式与红灯(见即停)

> 每行的完整规格在其属主段落;此表按"诱惑"检索,只保留判据与指针。

| 想这么做 | 实际后果 | 正确姿势 |
| --- | --- | --- |
| "有 codegraph,再写全字段字典更完整" | 结构事实复制进 KB = 第二真源,必漂移 | 字段清单只指代码图/代码;KB 只收业务语义 |
| "按域分文件写数据表说明,阅读就近" | 共享表在 N 个域重复,改一次动 N 文件 | 单文件矩阵 + 域文档一行锚点,靠归属域列筛选 |
| "把 javadoc/枚举全文抄进文档" | 复制源,注解一改文档就旧 | 只收 2–5 个有业务语义的字段,引用不复制 |
| "把密钥/客户信息写进文档方便排查" | 泄露面扩大,且会被 LLM 反复读进上下文 | 敏感信息不进 KB;只写"见配置/密钥管理"(硬限制 ⑨) |
| "新字典直接建文件,不登记" | 破坏"结构第一天定死",导航/对账失效 | 走「启用已预留槽位」五步流程(含根映射人类授权) |
| "表结构/字段一改就同步所有文档" | 文档跟着 schema 空转 | schema 变更 → 查代码图,KB 零改动 |
| "只读区改一下没事" | 违反治理边界(根 README 目录映射 / governance/) | 交人类授权 / 提案;静默改 = 违规 |
| "CHANGES 按日期对账 / 行主键就是日期" | 日期无法唯一定位一笔变更,归因与幂等全糊 | 行主键留日期(管读序),**对账锚点 = commit 列 + scanCursor/verifiedThrough**(管对账),各司其职 |
| "每个文档都加变更记录,阅读就近" | N 份历史 + 改一次动 N 文件,真正的规则被淹没 | 历史单源(登记簿);需要时按 commit 回溯 |
| "加「更新时间 / 校验人」显得规范" | 没人维护就是**假信号**(实测 20/20 停在播种日) | 要么配机械检查逼着更新,要么删掉该字段 |
| "要告诉用户文档新旧,加个更新时间字段吧" | 又回到假信号老路;且旧规则的前提可能早已失效 | **基线自述**(见阶段 4 第 4 条);并定期复核既有规则的前提 |
| "规则写进治理文件就够了" | 纸面宪法没有执行,腐烂到真跑一次才发现 | **可机械判定的**规则配机械检查;判断类规则显式标人工约束;纸面与工具**同一处定义、一起验证** |
| "同一段规则复制到两个文档,靠人记得同步" | 改一处漏一处,多源必然漂移 | 单源属主 + `check-single-source`;允许镜像显式登记 `SingleSourceAllowPairs` |
| "没装 tools,先把台账和文档写了再补" | 没有门禁的写入 = 假反哺;库看起来有人维护,实际没人能验 | **反哺前置门禁**:preflight exit 0 才允许写;跑不了就只读/报告 |
| "脚本里按字面标题切章节" | 标题一改检查全部误报,还逼着文档不许改名 | 按关键字/正则匹配章节,不绑字面编号 |
| "一行登记把治理规则 + 内容整改打包" | 闸门失去意义:一半做完也能翻绿 | **一条登记 = 一项可独立验收的工作** |
| "台账写了行数上限,写上去就行了" | 纸面规则没人查(实测"上限 30、实际 31"长期没人发现) | 上限配机械检查,**超一行就红**;裁剪前先确认可恢复 |
| "台账写着'已反哺',那就是反哺过了" | 锚点可能指向**不含该改动的提交**,或没写标识符就被静默跳过,闸门照样全绿——**假绿比红灯危险** | 锚点必须**机器可验**(可解析 + 含非文档变更 + 命中反引号标识符/路径);无锚点标记者红;双向对账 |
| "顺手扫一下未合并分支,信息更全" | 覆盖不全、无持久化、时机不可控,催生永不回填的假占位 | 只提炼**已合入主干**的内容;why 写进 commit message / MR 描述 |
| "业务台账和库自身变更记在一起,省个文件" | 生命周期不同,混住互相挤占行数、互相误触发闸门 | **分两本台账**:系统行为 → CHANGES;库怎么建怎么维护 → KB_CHANGES(只增) |
| "非主干分支上工具跑不了,跳过就行" | "跳过"与"通过"输出不可区分(破坏 fail-loud) | 工具**自锁拒跑** + 独立退出码 + **无豁免**(阶段 4 第 0 条) |
| "这块一周改了三笔,建个场景吧" | **改动密度≠被问频率**;场景无机械检查兜底,多一个就腐一个 | 准入凭**需求证据**(见「阶段 3 · 场景文档」;缺入口优先加一行路由) |
| "判定结果并进 status 列,省一列" | 工具对 status 做字面正则匹配,非字面量取值**静默躲过锚点检查**(假绿) | 闸门轴(status)与判定轴(kb-effect)**分列**;词表封闭 + 配机械校验;作者声明不靠推断 |
| "游标跑不出新提交,那就是没有新变更" | 游标损坏/历史重写,或指向未合入分支时 `git log <坏游标>..HEAD` 可能返回空 → 永久漏账 | 先 `rev-parse --verify` **且**验证它是 HEAD 的祖先;不满足就拒跑且不推进任何状态 |
| "scanCursor 到了 HEAD,知识基线也就到 HEAD 了" | pending 未清或有任何红灯时,知识内容仍未完全反哺 | **`verifiedThrough` 只在完整闸门通过后推进**;基线只引用它,扫描进度单独显示 |
| "旧状态只有一个 cursor,升级后直接当已验证基线就行" | 旧游标可能停在未检查历史之后,自动晋升会封死缺口 | 显式 `kb migrate -All` 或 `-From <已审边界>` 重扫;完成前 `verifiedThrough` 必须为空 |
| "状态里写 `main`/`HEAD~1` 更直观" | 可变 ref 会随 HEAD 移动,全部新提交都被当成已扫描 | 状态只允许完整纯十六进制 SHA;分支/tag 表达式直接红 |

## 质量门

每次文档批量改动后逐项过 —— **清单单源在 [references/maintenance.md](references/maintenance.md)**,含 `kb` 工具包的 exit 码要求、分支门禁态确认、基线重生成确认与**检查子 agent 契约**;运营契约与有效性度量同见该文件。

## 定制化清单

| 维度 | 默认 | 按项目改 |
| --- | --- | --- |
| 知识库目录 | `docs/conf/` | 任意(如 `docs/`、`kb/`) |
| 领域单元 | 控制器分组/模块包 | 按项目结构(如服务列表、功能目录) |
| 域清单 | 写入 `governance/protocol.md` §2 的是**已建档域**;非核心候选只放全景域景观,未提取前不列入。由 verify 脚本**解析**(单源,不注入脚本) | 项目实际**已建档域**写进 protocol.md §2;须为**一个反引号包住的列表**(逗号分隔,允许单域;多个独立反引号项会被判 `DOMAIN LIST AMBIGUOUS`) |
| 语言政策 | 结构英文 + 内容项目母语 | 全英 / 全中 / 双语 |
| 入口文件 | AGENTS.md（OpenAI Codex / GPT 系编码代理）+ CLAUDE.md（Claude Code） | 按工具存在性增减；GPT/Codex 用 AGENTS.md，不创建 GPT.md |
| 自检工具 | 工具包在 skill 的 `references/tools/`(**无项目事实**),用 `kb version|init|migrate|preflight|verify|style|reconcile|single-source|contract|all -RepoRoot <repo>`;项目事实读 KB 根下的 `kb-tools.config.psd1`(默认 `docs/conf/`,模板同目录) | **项目内不保留 tools 副本**;CI 通过挂载/安装 skill 的 tools 目录运行;键清单与自测要求按 PORTING.md;其他语言栈见 §7 |
| 对账归因规则 | 路径前缀→域 + "无需登记"白名单正则 | 项目目录结构与豁免路径 |
| 台账判定轴 | `kb-effect` 4 值词表(知识增量/无知识增量/无行为变化/转缺陷单) | 词表可增减,但必须封闭且配机械校验 |
| 历史保留 | 业务台账保留最新 30 条,更旧删除;**库自身台账只增、无上限、不删** | 条数与去向;删除前须确保**可恢复**(版本控制或归档)。**审计敏感项目**(合规/金融/医疗等以台账为审计证据):把"更旧删除"改为**滚动归档**——移到 `CHANGES_ARCHIVE.md`(删除动作换成移动动作),归档件只增不删 |
| 分支门禁 | 非主干只读 + 工具自锁拒跑(阶段 4 第 0 条) | 主干名;是否留豁免(**建议不留**);"一律拒跑"还是"只锁副作用";detached HEAD 覆盖参数 |
| 知识基线 | `kb reconcile` 每次运行重写 `registry/KB_BASELINE.md`;仅完整闸门通过时才推进 `verifiedThrough` | 生成物路径;是否启用(库只要能说出"我同步到哪个提交"即可) |

## 技能演进方向(方法论进,项目事实不进)

**判据一条**:**改的是方法论(可迁移)→ 改 skill;改的只是某个项目的事实 → 不改**。

- **项目事实不进 skill**(2026-10-13):域清单、源码根、路径、识别正则、词表、主干分支名、例子的时间线 —— 这些都由**项目**持有:配置在项目仓 KB 根的 `kb-tools.config.psd1`(默认 `docs/conf/`),内容在项目仓的 `docs/conf/`。skill 里出现项目字面量,就说明该信息放错了地方。
- **工具只含机制**:工具包从项目仓读那份配置,自身不含项目事实;**新增一个域、换一条路径,只需改项目仓,不动 skill**。(反例与代价:曾经把域清单硬编码进 verify 脚本,于是"加一个域要改两个地方,其中一个在仓外、还不受版本控制" —— 2026-10-13 已改为从 `governance/protocol.md` §2 解析。)
- **方法论的演进来源**:①通用化的实施细节与坑 → [PORTING.md](references/tools/PORTING.md);②可迁移的教训与决策过程 → worked-example(时间线 + 教训);③模板 / schema / 阶段清单 → templates · structure · maintenance。**从项目里学到的东西,进 skill 前先问一句:换一个项目还成立吗?**
- **迁移风险由"配置 + 自测"兜**:早先的教训是**两份脚本副本反向漂移、活库那份缺 `exit 1` 于是门根本不会红**;现在脚本只有一份(本目录),项目侧只有配置,且 [PORTING.md](references/tools/PORTING.md) §5 要求每项检查**注入坏样本自测**。
- **要 CI 强制 / 多人共用**:CI 挂载/安装 skill 的 `references/tools/` 后调用 `kb ... -RepoRoot <repo>`;**项目内不保留副本**。没有 skill 的环境要先解决安装/挂载,不能靠复制进仓绕过。

## 相关

- 结构 / 模板 / 实例:[references/](references/)(structure · templates · maintenance · worked-example);自检工具的规格与配置键:[references/tools/PORTING.md](references/tools/PORTING.md)
- 实战完整案例(案例,非权威):unified-module-dcs 仓库的 `docs/conf/`(多域、多场景、事件字典、治理层、两本台账 + 分支门禁 + 生成式基线)与其仓内 `kb-tools.config.psd1` —— 看"长什么样"用,别把它的项目事实当模板。
