# 内容与治理模板

> 全部模板按"整份文件"为单位维护,填入项目实际内容。结构字段保持固定(表头即 schema),便于解析与校验。

## 0. 领域清单(阶段 0 产出)

| Domain | Core? | Evidence | Documented? | Decision |
| --- | --- | --- | --- | --- |
| `<domain>` | `core` / `non-core` / `待确认` | 聚合根 / 主链路 / 状态机 / 费用 / 合规 / 高频问题 | `yes` / `no` | 建库提取 / 询问用户 / 暂不 |

- **core**:建库阶段全部提取;3–5 是典型下限,不是上限。
- **non-core**:建库阶段询问用户"全部提取 / 选择提取 / 暂不";暂不的只留在全景域景观,不进 `protocol.md` §2,也不建 `business/<域>/`。
- **待确认**:阶段 0 结束时问用户,不静默归类。

## 1. 域规则文档 `business/<domain>/README.md`

```markdown
# <域中文名> <package 名>

> Capability area: <A-E>

## Responsibility

One-sentence essence.

## Business rules

- Constraint / validation / fee-formula items, one per line; cite enum or constant names.

## State machine

Form follows the domain's reality — exactly one of:
有迁移 → 3 列迁移表 | 只有状态枚举 → 2 列状态清单 | 无 → 一行 `无独立状态机。`(可跟「复用 X 域状态机」指针,**别把它抹平**)

| Current state | Event | Next state (source enum) |
| --- | --- | --- |
| ... | ... | ... |

## Business entities

| Entity | Role |
| --- | --- |
| `XxxDO` | one sentence — 至多 2–5 个有业务语义的字段并引用来源,绝不罗列字段清单 |

> 表 · 业务线影响 → ../../registry/BUSINESS_FLOWS.md   (模板内用纯文本,不写成活动链接)

## Approximate call flow

Business steps → delegated service; entry points only by package path (may drift), never by code line:
`controller/admin/<domain>/ · service/<domain>/ · dal/oracle/<entity mapper>`

## Related scenarios

- [scenarios/xxx.md](../../scenarios/xxx.md) — one sentence
```

**六节 + 一条锚点指针行;无「变更记录」节,无「更新时间 / 校验人」字段** —— 历史归登记簿,元数据字段没人维护就是假信号。可让自检脚本按节数校验(域文档 6 / 场景 5),防止漂回。

## 2. 场景流程文档 `scenarios/<slug>.md`

```markdown
# Scenario: <one-line business story>

> Involves domains: <domain A · domain B …>

## Trigger

What input/event starts this flow.

## Flow steps

1. `<Domain A>.action` → entity state change (anchor the event code / enum) → `<Domain B>.action`
   - Detail: link-only → `business/<domain A>/README.md#business-rules`, **do not copy the body**
2. ...

## Key rules & validation

What happens on violation (error code / idempotency / precondition).

## Detours & exceptions

Failure points / manual fallback / idempotency.

## Troubleshooting anchors

Stuck in state X → what data/field/table to check.
```

**跨域步骤约定**:每一步标属主域 + 共享实体状态/事件码,让属主域改动自动传导、场景不失效。

## 3. 事件字典 `registry/EVENTS.md`(关键结构)

```markdown
# EVENT DICTIONARY EVENTS

> Sources of truth: <enums that hold the codes>. Codes are authoritative from the enums;
> this doc is the semantic view (when fired / which channel / dual-channel mapping).

## 1. Overview (channels)

| Channel | Carrier | Platform / code families | Consumer |

## 2. Family N: <name> <codePrefix>

| code | desc | trigger |
```

- **从代码枚举全量提取**,按码族分表(如 2001xx 接货 / 2008xx 送货…)。
- **双通道**:同一动作往往有两个事实(实时轨迹 + 异步上报),记录码段差异(`200xxx`=运营平台 / `500xxx`=扫码平台 等)→ 排查"轨迹有但上报没"。
- **枚举没有的码标「待补全 / to confirm」,绝不编造**。

## 4. 词条路由 `registry/BUSINESS_INDEX.md`

```markdown
| Business term | Domain | Anchor |
| 保底值、charterFee            | transportPlan | [business/transportPlan/README.md#业务规则](...) |
```

- 每次新增规则/实体/事件码/错误码 → 追加一行;锚点为相对路径 + 可选 `#段`。

## 5. 两本台账 + 基线

### 5.1 业务反哺台账 `registry/CHANGES.md`

```markdown
| date | change | affected domain(s) | source | commit | status | kb-effect |
| YYYY-MM-DD | 一句话业务变更 | all-domains / <域> | self / reconcile / branch-reconcile | <主干 SHA> / - | pending-backfill / fed-back | 知识增量 / 无知识增量 / 无行为变化 / 转缺陷单 |
```

- **commit 列 = 唯一对账锚点**:代码驱动变更必填主干合入 SHA;纯文档/自建变更填 `-`。**一行只挂一个真实 SHA**,多提交工作项拆行;描述/其他单元格里的十六进制串不再认领提交。对账用 `git log <scanCursor>..<HEAD>`(schema 3 状态在 `.reconcile-state.json`)与 commit 列比对,缺=待反哺。**已反哺且 commit 为真实 SHA 的行,`change` 文本必须含至少一个反引号标识符或精确文件路径/目录前缀并命中该提交;无 token、通配符、占位路径会直接红。**
- **两条正交轴,别合并**:`status` = **闸门轴**(生命周期 `PendingStatus → FedBackStatus`,是工具字面正则**唯一键控**的列;默认 `pending-backfill → fed-back`,项目可在 config 改);`kb-effect` = **判定轴**(本笔对库的净结果,每行必填,词表封闭:`知识增量`=库内容改了 / `无知识增量`=行为变了但库无需改(纯透出/日志/无消费分支/结构事实归代码) / `无行为变化`=本笔净行为无变化(单笔无行为:注释/缩进/编译修复;或净零回退回合,见下条) / `转缺陷单`=核验发现代码才是错的一方,库不改,出缺陷单)。**判定并进 status 的代价**:非字面量取值会静默躲过锚点检查的正则(假绿)。**kb-effect 由作者声明,禁止从变更文本关键词推断**(实测关键词法 6 次命中误判 3 次——正文常只是提及同提交的某个无语义子改动)。该列必须配词表机械检查(空值/越界/缺列三类坏样本都要能报警)。
- **判定粒度 = 本笔(行)净效果,不是单笔提交**;多提交行按窗口净结果判,`知识增量`/`无知识增量` 的"行为变了"指**净行为在主干存活**。**净零回退回合**:同一未对账窗口内"引入→整体回退"、`git diff <窗口起点>..HEAD -- <源码根>` 验证为空的多提交回合,登记**一行**(最新 SHA 入 commit 列、兄弟入描述),声明 `无行为变化`,域文档零改动。**前提**:整段在同一未对账窗口且库始终沉默;早窗口已为该特性建档的,回退窗口欠一条 `知识增量`(撤文档),不套净零。凭净 diff 验证、**不凭 "revert" 关键词推断**;行内写明回退事实与净零证据(免 `无行为变化` 被误读为单笔 cosmetic)。`库内容` 指业务知识(域文档/事件字典/词条索引),**不含台账登记本身**(否则每行平凡地 `知识增量`,判定轴失效)。净零须覆盖全部残余(含调度作业/已发布构件/迁移等代码外残留);有残留存活则重判,必要时 `转缺陷单`。
- **source 取值枚举**:`self`(库作者自发)/ `reconcile`(scanCursor 后的常规对账轮次)/ `branch-reconcile`(scanCursor 前存量缺口的一次性补档)——多值列要在协议里枚举,否则统计与追溯口径漂移。
- **分支名占位已废弃**:一旦禁止非主干写入,占位就永远不会被回填 → 直接取消这种填法,等合入主干后用真实 SHA 登记。
- **保留最新 30 条,更旧删除**。**前提:可恢复** —— 确认知识库已入版本控制(或有归档文件)才允许删除;否则改用归档。**该上限必须配机械检查**(实测出现过"上限 30、实际 31"长期无人发现)。
- **锚点必须是真的**:每行已反哺的 commit 要能被脚本解析到主干历史,且该提交须含**非文档**变更、并**字面命中行内反引号标识符或精确路径**。标识符在提交 diff 的**增删行**匹配(短名/删除型变更新增也支持),不再把 `* ? [ ]` 当通配符,也不再只查提交快照;无 token/通配符/占位路径直接是 `ledger-anchor` 缺口。纯文档行用 `-`。

### 5.2 知识库自身台账 `registry/KB_CHANGES.md`

```markdown
| date | change | scope | source |
| YYYY-MM-DD | 一句话库自身变更 | root / governance / registry / templates / tools / entry | self |
```

- **只增**:无行数上限、无删除、**无任何工具读取**(闸门只读业务台账)→ 写这里永远不会引起红灯。
- **无 commit、无 status**:库自身的改动没有代码提交可锚定,也没有"待反哺"状态。
- 判据一条:**改的是系统行为 → CHANGES;改的是知识库怎么建怎么维护 → KB_CHANGES**。
- 与"不豁免"的关系:它不受**闸门**约束,但仍受**分支门禁**约束(所有 KB 写入都在主干)。

### 5.3 知识基线 `registry/KB_BASELINE.md`(生成物,禁手改)

```markdown
| field | value |
| Knowledge reflects `<branch>` through | `<完整 verifiedThrough SHA>` (verified <date>) |
| Last scanned `<branch>` through | `<完整 scanCursor SHA>` (scanned <date>) |
| `<branch>` HEAD when generated | `<完整 SHA>` |
| Merged commits beyond the verified baseline | <n> |
| Commits beyond the scan cursor | <n> |
| Open `<PendingStatus>` rows | <n> |
| Gate result | `COVERAGE COMPLETE: NO GAPS` / `COVERAGE GAPS: ...` |
| Generated at | YYYY-MM-DD HH:mm |
```

- **由对账工具每次运行重写**(不要人写、不要人更新);用**完整 SHA**,别用缩写。`Knowledge reflects ... through` 只写 `verifiedThrough`:只有所有检查通过、pending 清零时才推进;`Last scanned ... through` 是 `scanCursor`,只是检查进度,不是知识基线。缺状态、坏游标、不在主干祖先链或不通过完整闸门时,前者保持上一个已验证提交或 `n/a`,后者可前进。
- 作用:库**准确告诉使用者自己同步到哪个提交**,之后合入的一律视为未知,由使用方 AI 自行比对。**这是"知识滞后可接受、但必须说清滞后到哪"的落地方式。**
- 与既有规则冲突的处理:它看起来像被退役的 `last updated` 字段,但它**由机器生成、可被校验**,所以要在约束里明确给它开例外(否则会被自己的"禁止更新时间字段"规则判违规),并标"禁手改、会被覆盖"。

## 6. 治理层四文件(浓缩结构)

> 这些文件在 Standard/Strict 建库时生成;Lite 可先不建,维护段触发时补齐。

### governance/rules.md — 必须做什么

- 变更类型判定:新规则/改规则/状态机/事件码/流程/删除/其他 → 判定落点。
- **反哺前置门禁**:反哺前跑 `kb preflight`;exit 0 才允许登记 / 改文档。**没有 tools 的环境禁止反哺**,只能只读/报告。缺状态先 `kb init`;旧单游标/schema 2 只能 `kb migrate -All` 或 `-From <已审边界>`(清空 `verifiedThrough` 重扫);schema 3 必须字段齐全、SHA 为完整纯十六进制且祖先顺序合法,坏状态不写任何文件。之后必须 `kb reconcile` exit 0,**`kb style` / `kb reconcile` 产生副作用前也会自执行同一套严格 preflight**。
- **单源**:同一段规则正文只允许一个属主;允许的镜像显式登记。提交前跑 `check-single-source.ps1`,未登记的重复即红。
- 强制顺序:登记先行 → 按 schema 更新 → 声明"fed back"。
- 反哺闭环:**分支门禁**(知识库只在主干可写/可管/可检;非主干只读且工具自锁拒跑,退出码 2;detached 还须 HEAD 在主干 ref 祖先链;无豁免)/ 契约 / 登记 / 对账(git log 归因,只针对已合入内容,覆盖 merge-only 净改动)/ **双状态: scanCursor 只记检查进度,verifiedThrough 只在完整闸门通过后推进** / **基线生成**。**分支扫描默认不做**(实测为过度设计)。
- 自检清单(提交前逐项勾)+ 时效(登记即达,正式反哺 ≤1 个对账周期)。
- **运营**:谁在何时跑闸门、证据看哪里。不写清楚,"闸门只在有人跑时才有用"就会变成没人跑;最小契约见 [maintenance.md](maintenance.md)。

### governance/constraints.md — 不能做什么

- 权限矩阵:人(可改)/ LLM(按条件)/ 解析器(只读)三大列 × 文件类。
- 硬限制:① 不改 governance/* 与 README 结构段;② 不物理删行(归档代删)——**例外:保留裁剪**(登记簿超出上限、退役的每文档历史节,可直接删,前提可恢复;**库自身台账只增不删**);③ 不自创建目录/槽位/文档类型;④ 不臆测代码事实(以代码为真源,吃不准标 TBD);⑤ 不以"为补齐文档"绕过前四条;⑥ 迁移/改名先登记+查链;**⑦ 结构事实(schema/字段清单/枚举取值/调用链)不进文档**,每实体/表至多 2–5 个有业务语义的字段并引用来源;**⑧ 分支门禁:非主干分支知识库只读**(不写任何 KB 文件、不跑任何 KB 工具);**⑨ 敏感信息不进 KB**:密钥 / token / 密码 / 客户 PII / 内部定价 / 风控阈值不得写入任何 KB 文件,需要引用时只写"见配置 / 密钥管理",不写值。配置了 `SensitivePatternRegex` 时 `verify` 会扫描;未配置时这条只有纸面约束,必须在本文档里如实写明;**⑩ 未通过 preflight 不得写库**:工具缺失、配置缺键或非主干分支时,反哺一律禁止,不得以"先写后补"绕过;**⑪ 不复制规则正文**:同一段规则不得在第三个文件重复;需要摘要时只写指针,或把文件对列入 `SingleSourceAllowPairs` 并写明理由;**⑫ 项目内不复制工具包**:工具只在 skill 的 `references/tools/`,项目侧只保留 KB 根下的 `kb-tools.config.psd1`,调用 `kb <cmd> -RepoRoot <repo>`;不要在项目内创建 `tools/`。
- **诚实声明(别夸大)**:成文宪法 + 评审门,不是完整技术强制。**要分清哪半是真强制**:工具能自锁副作用(文件改写、状态推进、基线写入),"非主干拒跑"可验;但**管不住会话/人直接编辑文件**,语义判断/审批也不能自动化 —— 那半靠约束+评审。可选加固:单工具 hooks(只挡该工具会话)/ CI 规则(连人一起挡),破坏多工具中立,需人工决策。**生成物例外**:基线文件由机器生成、可校验,不受"禁止更新时间字段"约束,但须标"禁手改"。

### governance/protocol.md — 输入输出归一

- 输入「变更描述卡」:affectedDomains / changeType / scope / summary / date / evidence / links。
- 输出 schema:见本文档 §1-5 + §7(表头即协议;矩阵是工具契约)。
- 解析规则:按表头列解析;列数不符→标"需人工修正"不改内容;日期 YYYY-MM-DD;域∈清单;锚点解析;事件码与枚举交叉校验。
- **入哪本台账**:带**业务语义** → `CHANGES.md`(锚定、过闸门、30 行上限);改的是**库自身** → `KB_CHANGES.md`(只增、不过闸门、无上限)。判据:描述的是**系统怎么运行**还是**知识库怎么建与维护**。
- **新鲜度**:**禁止手写**"更新时间"字段(退役);库的新旧由**生成的基线**表达,消费方拿自己的检出与基线提交比对。
- 文档 schema:域文档 6 节 + 一条表锚点指针、场景 5 节,**均无变更记录、无「更新时间/校验人」**;状态机形式按域实际(迁移表/状态清单/无)。
- 增/改/删:增=插符合表头的行;改=按行主键定位更新;删=行内标"已废弃 日期:原因"或移归档——**保留裁剪例外**(超上限的登记行、退役的每文档历史节可直接删)。

### governance/change-control.md — 何时可改治理文件

- 触发:① 人工明确指示;② 提案+评审;③ 一致性修正(提案)。
- 执行要求:一事一次 / 先登记(**治理与库自身变更登记进 `KB_CHANGES.md`**,勿登业务台账——台账已分家)/ 更新修订历史 / 依赖联动(改引用它的文件+查链)。
- 禁区:会话凭自身判断静默改;无人评审会话当普通文档改。

## 7. 表×业务线影响矩阵 `registry/BUSINESS_FLOWS.md`(工具契约)

`reconcile-coverage.ps1` 按**固定列位**解析这张表,不是按表头文字。表头可以改措辞,但**列顺序不能动**;动列 = 改工具契约。

```markdown
# BUSINESS FLOWS — table × business-line impact

## 矩阵

| Table (owning domain) | Key operations / triggers | Key semantic fields (cite code; ≤5) | Affected business lines / downstream | Related scenarios |
| --- | --- | --- | --- | --- |
| `ORDER_TABLE` (order) | create / cancel / split | `orderStatus`, `cancelReason` | 直送、外协 | scenarios/order-cancel.md |
| `WAYBILL_TABLE` (transport) | dispatch / track / sign | `waybillStatus`, `carrierCode` | 直送、外协、配送 | scenarios/waybill-stuck.md |

## 排除清单

- `SYS_CONFIG` — 平台配置表,无业务语义
- `AUDIT_LOG` — 审计日志,由框架维护

## 覆盖进度

- A/B 线:已覆盖
- C/D 线:已覆盖
```

**工具契约(改表前先读)**:

- **首列必须是 `` `TABLE` (domain) ``** —— `reconcile-coverage.ps1` 从首列的 `(` 之前抽表名;没有 `(domain)` 的行会被当成**游离表**。
- **第 3 个单元格(从 1 数)是"关键语义字段"** —— 矩阵字段 lint 按 `$cells[3]` 数反引号;字段挪到别的列,检查就失效。
- **三节名默认是 `## 矩阵` / `## 排除清单` / `## 覆盖进度`**;项目可在 `MatrixSection` / `ExclusionSection` / `ProgressSection` 改。缺节工具会响亮失败,不会静默跳过。
- **单元格内不要用 `|`**;需要分隔时用 `/` 或 `·`。
- **schema 变更不改这张表** —— 表结构 / 字段清单归代码图;这里只记业务含义与业务线影响。
- 总纲的作业 / 服务契约节名由 `JobSectionRegex` / `ApiSectionRegex` 配置;模板默认「定时作业」/「服务契约」。

> 完整键与检查规格见 [tools/PORTING.md](tools/PORTING.md);矩阵规则的判据见 [structure.md](structure.md)。
