# 维护段细则(反哺机制 · 入口集成 · 自检与质量门)

> SKILL.md 只写判据与路由;**本文件是维护段([维])的实施细节** —— 工具怎么自锁、对账怎么算、机械检查有哪些、质量门逐项是什么。
> 每条规则**为什么**这样定,见 [worked-example.md](worked-example.md)(时间线 + 可迁移教训) —— 理由单源在那里,此处不复述。
> 阶段 2 治理四件套的**结构与写法**单源在 [templates.md](templates.md) §6,此处不复制。
>
> **建库段**:所有模式都先生成配置与内容,再用 `kb init` 初始化 schema 3 状态并通过 `kb reconcile` 的完整闸门生成 `verifiedThrough` 基线;Standard/Strict 还已生成 `governance/` 四件套并跑过初始 `verify` / `single-source`。本文件描述维护段如何运行与补齐强制级别。

## 反哺前置门禁(工具可用性)

**没有 tools 的环境不得反哺。** 反哺(登记 / 改域文档 / 对账)前,先运行:

```powershell
kb preflight -RepoRoot <repo>
```

- `exit 0` = 工具、配置、合法的 schema 3 状态、主干分支都就绪,允许写库;
- `exit 1` = 工具/配置缺口,或缺状态、旧 schema、坏 JSON、缺字段、非纯十六进制完整 SHA、非主干祖先、非法顺序 → **停止,只读/报告**;
- `exit 2` = 非主干分支 → **停止,只读**。

preflight 不读 KB 文档、不写任何文件。**跑不了 preflight 的环境(未安装 skill、没有 PowerShell、脚本被删)一律视为未通过**,不得以"先写再补"绕过。`kb style` 和 `kb reconcile` 会在任何副作用之前自行执行同一套校验(解析状态、schema 3、完整十六进制 SHA、祖先链与顺序)。`kb init` 只在“状态文件不存在”时允许创建,存在但无效时报错且不覆盖;旧单 `cursor` 或 schema 2 用 `kb migrate -All` 或 `-From <已审边界>` 显式迁移并清空 `verifiedThrough`,之后必须重跑 `kb reconcile`。

**为什么是硬门禁**:反哺的价值在于"过闸门",没有工具的写入等于没有门禁的写入;它会把库带到一个"看起来有人维护、实际没人能验"的状态。

## 分支门禁的实施契约(阶段 4 第 0 条)

规则本身在 SKILL.md;落到工具上是四条硬契约:

- **必须有第三态退出码**:`0=通过 / 1=有缺口 / 2=不适用`。**跳过与"通过"在输出上不可区分**(违反 fail-loud),而返回普通失败码又会被当成门禁报警 —— 所以要第三态。
- **不要留豁免**:"纯文档/结构优化豁免"是一处现成绕过口;工具拒跑不涉及写入,本来也不需要豁免来避免自锁(改治理就上主干改)。
- **detached HEAD 覆盖必须同时满足两个条件**(`-OnBranch <name>`):仅在 detached 时可传;且 HEAD 必须是配置主干本地 ref 或远端跟踪 ref 的祖先(`merge-base --is-ancestor`)。已检出具体分支时覆盖与之矛盾即拒跑(exit 2);detached 在未合入 feature commit、或主干 ref 无法解析时同样拒跑。无条件覆盖本身就是绕过门禁的后门 —— 实测过:在功能分支上 `-OnBranch dev` 照跑,并改写了基线文件、写出"主干 HEAD = 功能分支提交"的假状态(教训 16);2.9.0 又堵住 detached 变体。
- **加在"副作用"上更精确,加在"工具"上更简单**:纯检查脚本本可任意分支运行;实测取"一律拒跑"(不可能被绕过)。若选精确版,必须单独给副作用设卡。

**规律**:凡是"为了方便加的显式覆盖参数",都要先当成攻击面自测一遍。
工具契约的其余部分(`-RepoRoot`、`git -C $root`、退出码、移植替换项)唯一真源在 [tools/PORTING.md](tools/PORTING.md)。

## 对账任务(阶段 4 第 2 条,兜底)

**双状态、主干-commit 驱动**:`StateDoc`(默认 `registry/.reconcile-state.json`,schema 3)存 `scanCursor`(检查进度)、`verifiedThrough`(完整闸门通过的知识基线)、`auditFrom`/`includeScanCursor`(迁移审计边界与根提交包含标志)。`git log <scanCursor>..<HEAD>` 按路径归因到域(如 `controller/<域>`、`service/<域>`、`dal/**`;白名单:`NoLedgerNeedRegex`)→ **仅与 `CHANGES.commit` 列比对**(正文/其他单元格里的 hex 不算登记;一行只挂一个提交 SHA)→ 缺 → 工具报缺口,**由 producer 补 `PendingStatus` 行**(工具只读台账、不代写)→ 补齐后反哺属主文档。

**库自身路径免业务归因(机制内置)**:KbRoot 树与 `kb-tools.config.psd1` 本身的提交属库自身变更(走 `KB_CHANGES.md`),工具自动豁免——不要求业务台账行,也不能锚定业务行;不必依赖项目把它们写进 `NoLedgerNeedRegex`。

- **日期不是锚点,commit SHA 才是。**
- **状态严格校验**:预检与写工具共用只读状态校验。缺状态、坏 JSON、缺任何字段、未知 `schemaVersion`、`scanCursor`/`auditFrom`/`verifiedThrough` 不是完整纯十六进制 SHA、不是 HEAD 祖先、顺序错,全部 exit 1 且不写状态/基线/文档。新库 `kb init`: `scanCursor=auditFrom=HEAD`、`includeScanCursor=false`、`verifiedThrough=''`。
- **显式迁移**:旧状态缺 `schemaVersion` 或为 schema 2 时绝不自动晋升;`kb migrate -All` 只在完整历史(非浅克隆)且唯一根提交时可用,从根提交开始(根提交包含在扫描内);否则用 `kb migrate -From <commit>` 显式信任一个已审排他边界;两者都把 `verifiedThrough` 清空,必须再经完整 `kb reconcile`。迁移期间任何缺口都不阻止下一次审计重报。
- **幂等**:提交台账零缺口且 `scanCursor` 合法时,只推进 `scanCursor`(其他类型的缺口仍让整体闸门红);重跑不重复处理。`pending-backfill` 未清或其他任何检查失败时**不得推进 `verifiedThrough`**,基线中的 “Knowledge reflects” 保留上一个已验证提交。
- **祖先校验**:`scanCursor`、`auditFrom` 与已有的 `verifiedThrough` 都必须 `rev-parse --verify` 可解析,且是当前主干 HEAD 的祖先；提交对象存在但位于 feature 分支的一律 exit 1,状态不被改写。`verifiedThrough` 与 `auditFrom` 还必须是 `scanCursor` 的祖先。
- **merge-only 净改动**:文本 combined diff 按父提交数取前缀,只有 N 列全 `+`/全 `-` 才算相对所有父提交都不同(两父、octopus 都适用),干净合并只算各自分支提交。二进制/空文件/仅模式等没有文本 hunk 的候选,再以 merge 树条目对比所有父条目;与所有父都不同即缺口。
- `scanCursor` **之前**的存量缺口手工补档一次(source=`branch-reconcile`),与常规对账行(`reconcile`)区分。

## 分支扫描:默认不做(阶段 4 第 3 条)

实测结论:扫未合并分支**覆盖不全**(只有切过去跑才看得到)、**无持久化**(不跑等于没发生)、**时机不可控**,还会诱导出"分支名占位"这种**永不回填的假锚点**。

**正确做法**:提炼只针对**已合入主干**的内容;而"这段代码为什么这么改"这类**从 diff 反推不出来的 why**(顺序错位、口径取舍、删掉的兜底),要求写进 **commit message body / MR 描述** —— 并把它写进入口契约的**硬要求**(分支扫描退役后这是唯一通道)。

若确实要扫,必须配套:遍历**所有**远程未合并分支 + 落报告文件。

## 基线自述(阶段 4 第 4 条)

对账工具**每次运行生成**基线文件:已验证的完整主干 SHA(`verifiedThrough`)+ 最近扫描进度(`scanCursor`)+ 生成时 HEAD + 距已验证基线的提交数 + 未闭合行数 + 闸门结果 + 生成时间。入口契约要求消费方**先读基线、自行与自己的检出比对**,`verifiedThrough` 之后的一律视为未知;`scanCursor` 只表示检查过,不是知识已同步的承诺。

**基线是机器生成的事实,不是手写的 `last updated`** —— 后者没人维护就是假信号,不要因为"要告诉用户新旧"就退回那种做法。生成物须在约束里标"禁手改、会被覆盖"并**给自己开一条豁免条款**(否则会被"禁止更新时间字段"的规则判违规)。字段结构与豁免写法见 [templates.md](templates.md) §5.3。

## 最小运营契约(闸门要有人跑)

机制正确 ≠ 机制在运转。没有运营归属时,最常见的失败不是"检查报错",而是"没人跑,库静默停摆"。

| 问题 | 默认答案 |
| --- | --- |
| 谁跑 | 每次合入主干的作者本人;多人时由值班或 CI 兜底 |
| 何时跑 | 每次合入主干后;至少每周一次(取更严者) |
| 在哪跑 | 装了 skill 的本地环境;CI 挂载/安装 skill 的 `references/tools/`,**项目内不保留副本** |
| 跑什么 | 新库首次 `kb init`,旧状态显式 `kb migrate -All`/`-From`;之后先跑 `kb preflight`;通过后跑 `kb all`(或分别跑 `kb style` / `kb verify` / `kb reconcile` / `kb single-source`) |
| 证据 | 基线的 `verifiedThrough` / `Generated at` + 闸门结果 + `kb version`(工具版本 + config schema);消费方只把 `verifiedThrough` 当知识版本 |

**停摆判据**:连续两个周期没人跑 = 库已停摆。停摆比没有库更危险——它看起来还在。先恢复对账,再谈补内容。

## 单源属主与允许镜像

单源不是"一个字都不能重复",而是:**每条规则有唯一属主;允许的镜像必须显式、可评审**。

| 规则 | 属主 | 允许镜像 |
| --- | --- | --- |
| 分支门禁 | 本文档 §分支门禁的实施契约 | SKILL.md 判据 · templates governance · PORTING 工具契约 |
| 基线自述 | 本文档 §基线自述 | templates §5.3 · structure registry 表 · SKILL.md 判据 |
| 反哺前置门禁 | 本文档 §反哺前置门禁 | SKILL.md 原则/阶段 4 · templates governance · PORTING |
| 台账状态轴 | templates.md §5.1 | config 模板 · PORTING 键表 |
| 矩阵 schema | templates.md §7 | structure 表 · PORTING §6 |
| 语言政策 | structure.md | SKILL.md / maintenance.md 只留指针 |

**判定**:同一段规则正文出现第三处 = 多源。要么删成指针,要么把文件对列入 `SingleSourceAllowPairs` 并写明理由。**镜像不是第二属主**:改规则先改属主,再同步镜像;镜像不一致时以属主为准。

## 入口集成(阶段 5)

- **AGENTS.md（OpenAI Codex / GPT 系编码代理） + CLAUDE.md（Claude Code）**:一行 blockquote 指向知识库入口("Business knowledge lives in `<docs父>`, start at `README.md`, not duplicated here")+ 简明反哺契约(= SKILL.md 阶段 4 第 1 条那三项)。**GPT/Codex 的默认规则文件是 AGENTS.md,不创建 GPT.md**。**不要把文件清单/目录地图展开** —— README 才是指路者。
- 契约里必须有四句硬话:① **分支门禁** —— 非主干分支知识库只读,不写 KB 文件、不跑 KB 工具,业务意图写进 commit message / MR 描述;② **消费前先读基线** —— 基线之后合入的内容对库来说是未知的,自行比对;③ **反哺前置门禁** —— 反哺前先跑 `kb preflight`;没有 tools 的环境禁止反哺,只能只读/报告;④ **版本** —— 结论附 `kb version` 输出(工具版本 + config schema)。
- **语言政策**:见 [structure.md](structure.md)。

## 自检脚本与机械检查(阶段 5)

**工具包**:`kb` 启动器 + `kb-init` / `kb-migrate` / `kb-common` / `kb-preflight` / `kb-ledger` 共享机制 + 四个检查:格式规范(`check-md-style`)+ 链接/域清单/事件码/文档 schema/可选敏感扫描(`verify-knowledge-base`)+ 覆盖对账/台账/基线生成(`reconcile-coverage`)+ 跨文件单源重复(`check-single-source`)。

**工具只此一份,就在本 skill 的 `references/tools/`**(2026-09-23 起活库不再存副本);**项目侧只有 KB 根下的 `kb-tools.config.psd1`,不保留 tools 副本**,用 `kb <cmd> -RepoRoot <repo>` 调用;调用契约见 [tools/PORTING.md](tools/PORTING.md)。分支门禁与配置加载由 `kb-common.ps1` 统一,且**所有 git 调用一律 `git -C $root`**(不得依赖当前工作目录,否则从仓外调用会判错分支)。代码资产增减后务必跑覆盖对账。

**可机械判定的治理规则配机械检查**(核心原则 7);审批、域归属、语义取舍等判断类规则明确标为人工/评审约束,不冒充机械强制:

1. **分支门禁与严格状态校验**(detached 覆盖还须 HEAD 是主干 ref 的祖先;坏 JSON、schema 版本、字段、纯十六进制完整 SHA、祖先链与顺序都校验,不通过就不写)
2. **矩阵结构事实 lint**(单行字段 > N 即红)
3. **文档模板 schema**(节数 + 退役字段扫描)
4. **章节按关键字匹配**(别绑字面标题,标题一改就全红)
5. **台账行数上限**(写了上限就必须有脚本查)
6. **台账锚点可解析性**(每行已反哺的 commit 必须能在主干历史解析、其变更须含**非文档**路径、且字面命中行内反引号标识符或精确路径;标识符在提交 diff 的增删行匹配,短标识符也接受;通配符/占位/无 token 即红)
7. **双状态与基线生成**(`scanCursor` 可随提交台账清零而前进;`verifiedThrough` 只在完整闸门通过后推进,基线只引用它;旧 schema 只能显式 `kb migrate`)
8. **kb-effect 词表校验**(空值/越界/缺列即红)
9. **敏感数据扫描**(配置 `SensitivePatternRegex` 时;未配置则明确报告"仅纸面约束")
10. **配置键被消费 + 零候选**:preflight 编译正则 / 校验类型;缺失路径或零候选即红,除非 `AllowEmptyChecks` 显式声明
11. **作业 handler 覆盖**(配置 `JobHandlerRegex` 时):类名检查看不到"在已列出的作业类里新增 handler",handler 名也必须出现在总纲作业节
12. **单源重复**:`check-single-source` 检测精确/近重复;允许镜像必须显式登记 `SingleSourceAllowPairs`,不能靠人记得同步

**新增/改动检查后必须自测**:注入一个坏样本(如指向只改文档的提交、分支名占位(合入与否都拒)、越界词表值),确认它真的报警 —— **从不报警的检查等于没有检查**。**检查项与坏样本必须一一对应**;完整矩阵见 [tools/PORTING.md](tools/PORTING.md) §5,新增检查没配坏样本就不算完成。

## 门禁检查子 agent(可选,推荐 Standard/Strict)

**为什么**:门禁输出可能很长;检查者与被检查者分离,主 agent 不被自己的改动带偏;子 agent 只回报,主 agent 修。

**何时开**:

- **Standard / Strict**:建库完成、反哺后、主干→发布分支合并前(仍在主干上)、治理 / schema 变更;非主干分支工具拒跑(exit 2),KB 闸门在合入主干后跑,不在功能分支上跑;
- **Lite / 小改动**:直接跑 `kb`,不开子 agent;
- **子 agent 不可用**:主 agent 跑同一组命令,按同一格式输出,**不能静默跳过**。

**只读契约**:

- 允许:`kb version` / `kb preflight` / `kb verify` / `kb single-source` / `kb contract`;只读 git 检查。
- 禁止:`kb init` / `kb migrate` / `kb style` / `kb reconcile` / `kb all`(会写状态 / 文件 / 基线);禁止编辑任何 KB 文件。
- 检查针对确定提交或快照;工作区 dirty 时必须在报告里写明 `git status`。

**输入**:repo、branch/commit、baseline 提交、allowed commands、语义复核范围。

**输出**:

```text
STATUS: PASS / FAIL / BLOCKED
COMMANDS: cmd → exit code
FINDINGS: [severity] file:line — evidence — suggested owner
NOT CHECKED: ...
```

**语义复核清单**(子 agent 真正增值的地方):

- 同一规则两份文档值不同;
- 规则无明确属主 / 镜像;
- 文档引用不存在或已漂移的代码路径;
- 全景复述域文档正文;
- 基线之后明显未反映的变更。

**Brief 模板**:

```text
You are the KB gate checker. READ-ONLY.
Repo: <repo>; branch/commit: <...>; dirty: <git status>; baseline: <...>

Allowed:
  kb version
  kb preflight -RepoRoot <repo>
  kb verify -RepoRoot <repo>
  kb single-source -RepoRoot <repo>
  kb contract

Forbidden: editing files; kb init; kb migrate; kb style; kb reconcile; kb all.

Run each allowed command; capture exit codes and raw findings.
Semantic review: duplicate rules, missing owner/mirror, stale code paths,
panorama repeating domain bodies, commits after baseline not reflected.

Return STATUS / COMMANDS / FINDINGS / NOT CHECKED. Do not fix.
```

**Fallback**:没有子 agent 时,主 agent 跑同一组命令并输出同一格式;不得把“没跑”写成“通过”。

## 质量门(每次文档批量改动后)

- [ ] `kb style` 零修复(exit 0;若重写过文件,审阅提交后重跑)
- [ ] `kb verify` exit 0:无断链;`business/` 目录 == 域清单;事件码样例命中;**文档 schema 零违规**(域文档 6 节 / 场景 5 节,无退役章节与字段)
- [ ] `kb single-source` exit 0:`SINGLE SOURCE: CLEAN`;允许的镜像已在 `SingleSourceAllowPairs` 逐条登记
- [ ] `kb reconcile` 输出 `COVERAGE COMPLETE: NO GAPS` 且 exit 0(表矩阵+排除清单零游离、事件码零缺失、job/RPC 契约零漏登、配置了 `JobHandlerRegex` 时 handler 零漏登、主干 commit 台账仅从 commit 列认领零未登记、merge-only 文本/二进制/空文件/模式改动均覆盖、**矩阵字段超限=0**、待反哺积压=0、**台账行数≤上限**、**锚点全部可解析且字面命中 diff/路径、通配符无 token 红**、**kb-effect 词表零违规**、schema 3 状态及所有指针合法且有序)
- [ ] **分支门禁态已确认**:本次改动在主干分支完成;若不在主干,则只读(未写 KB、未跑工具),且能指出业务意图写进了哪条 commit message / MR 描述
- [ ] **基线已重生成且已验证**:`registry/KB_BASELINE.md` 的 `Knowledge reflects ... through` 等于 `verifiedThrough` 且等于当前 HEAD(未手改);`Last scanned ... through` 单独显示,不得把扫描进度当知识版本
- [ ] 域文档 6 节齐全;场景链式引用(无复制正文);跨域表/字段事实已入矩阵单源,域文档仅为锚点(关键语义字段 ≤5 个且引用代码),**无任何文档自带历史记录**
- [ ] 治理文件未被动;业务反哺已登记在 `CHANGES.md`(**7 列齐全**:单值 commit、kb-effect 由作者声明)并声明已反哺;**库自身变更记入 `KB_CHANGES.md`**(别混进业务台账)
- [ ] **反哺前置门禁已过**:preflight exit 0(含状态已初始化);若未安装 tools,本轮只读/报告,未写任何 KB 文件。`kb style` / `kb reconcile` 的副作用发生前已自执行 preflight
- [ ] **门禁检查已由独立只读子 agent 执行**(或明确 fallback);报告含 `STATUS / COMMANDS / FINDINGS / NOT CHECKED`
- [ ] **版本已记录**:`kb version` 的工具版本与 config schema 已写入交接结论
- [ ] **状态词表一致**:`PendingStatus` / `FedBackStatus` 与 `CHANGES.md` 实际取值一致
- [ ] **零候选已审查**:tables / events / jobs / apis 均非零,或已在 `AllowEmptyChecks` 显式声明
- [ ] **事件码覆盖自测已做**(检查新增/变更时,非每轮):从 `EVENTS.md` 删一个源码中存在的码,`reconcile` 必须 exit 1(不能静默通过),随后恢复
- [ ] **作业 handler 覆盖自测已做**(配置了 `JobHandlerRegex` 且检查新增/变更时):从总纲作业节去掉一个源码中存在的 handler 名,`reconcile` 必须 exit 1,随后恢复
- [ ] **敏感数据**:配置了 `SensitivePatternRegex` 时 `verify` 零命中;未配置时已在 `constraints.md` 写明"仅纸面约束"

## 如何判断库有没有用(新鲜度之外)

| 指标 | 怎么记 | 看什么 |
| --- | --- | --- |
| 高频问题覆盖 | 每周记被问最多的 3 个业务问题 | 能否一次路由到属主文档 |
| 定位时间 | 从提问到找到属主文档 / 代码锚点 | 是否短于直接 grep |
| 回代码核验比例 | 答案中需回代码确认的承重结论占比 | 零才可疑(可能没核验) |
| 发现写错 | 消费方报告的文档错误数 / 类型 | 集中在同一域 → 该域需重写而非修补 |
