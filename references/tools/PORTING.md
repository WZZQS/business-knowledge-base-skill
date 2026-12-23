# TOOLS — 检查规格与配置(把自检工具接到你的项目)

> 本目录是**工具包**(唯一真源):`kb-common.ps1` / `kb-preflight.ps1` / `kb-ledger.ps1` 共享机制 + `check-md-style.ps1` / `verify-knowledge-base.ps1` / `reconcile-coverage.ps1` / `check-single-source.ps1` 四个检查 + `kb.ps1` 启动器 + `check-tool-contract.ps1` 契约自测 + `kb-tools.version.psd1` 版本文件 + 本文件与配置模板。所有脚本只含**机制**:怎么扫、怎么对账、退出码三态、分支门禁自锁。**项目事实一条都不在里面** —— 源码根、路径、识别正则、节数、词表、主干分支名,全部来自**你仓内的** `kb-tools.config.psd1`(放在 KB 根,如 `docs/conf/`;模板:`kb-tools.config.template.psd1`)。
>
> 所以「移植」= **写一份配置**,不是改脚本。脚本本身可直接复用。
>
> **只有一种用法:指回本 skill** —— `kb init|migrate|preflight|verify|style|reconcile|single-source|contract|all -RepoRoot <repo>`(或直接 `powershell -File "<skill>\references\tools\<x>.ps1"`)。**项目内不保留 `tools/` 副本**:项目侧只有 KB 根下的 `kb-tools.config.psd1`;CI 通过挂载/安装 skill 的 `references/tools/` 来运行。本目录是**唯一真源**。
>
> **方向(2026-10-13 起)**:项目事实**不再回流本 skill**。skill 只随**方法论**演进(新增检查、规格修订);域清单、路径、词表这类项目事实留在项目里。

## 0. 版本与兼容性

| 版本 | 日期 | 变更 |
| --- | --- | --- |
| 2.10.0 | 2026-12-21 | 状态 schema 3 严格化:取消 legacy 自动晋升,新增 `kb migrate -All` / `-From`(清空 verified 重扫);preflight 与写工具共用只读状态校验(JSON/schema/字段/纯十六进制完整 SHA/祖先/顺序),无效状态不写;`commit` 列是唯一登记依据;锚点改为 diff 增删行字面量匹配(含短标识与删除),拒绝通配符;merge 检测支持多父前缀、二进制/空文件/模式;回归扩至 29 项;修正 GPT/Codex 规则文件命名说明为 AGENTS.md |
| 2.9.0 | 2026-12-21 | 堵住实测假绿:缺状态/坏状态/非祖先游标即红;新增 `kb init`;`scanCursor` 与 `verifiedThrough` 分家,只有完整闸门通过才推进知识基线;merge commit 的合并专属净改动也纳入提交缺口;SHA 锚点行没有反引号标识符即红;preflight 覆盖状态与完整门禁,`style`/`reconcile` 写前自执行;detached 覆盖校验主干祖先;-Config 相对路径基于 RepoRoot;新增回归测试套件 |
| 2.8.0 | 2026-11-25 | kb-effect 判定粒度澄清:按**本笔净效果**判,净零回退回合(同一未对账窗口引入又整体回退、净 diff 验证为空)登记一行 `无行为变化`、域文档零改动(templates §5.1 + 教训 31);reconcile **点名**豁免的库自身提交(提示记 KB_CHANGES,豁免不再隐形)、缺口路径超 3 个显示 `…+N`;消费端补"台账提到≠已生效"坑;suite 2.8.0 |
| 2.7.0 | 2026-11-25 | 配置文件默认位置改为 KB 根(`<RepoRoot>/docs/conf/kb-tools.config.psd1`),与它描述的文档放在一起;仓根位置保留向后兼容,两处同时存在时 `CONFIG AMBIGUOUS` 拒跑(exit 1);suite 2.7.0 |
| 2.6.0 | 2026-11-24 | 锚点检查拒绝一切分支名占位(已废弃,不再容忍未合入占位);KbRoot 树与配置文件本身免业务台账归因(库自身变更走 KB_CHANGES,机制内置,不靠项目白名单);澄清"补 pending 行由 producer 做"、检查者"合并前"时机、消费端命令边界;工具输出不再引用项目治理文件的节号;suite 2.6.0 |
| 2.5.0 | 2026-11-05 | 门禁检查子 agent:Standard/Strict 建库/反哺/合并前由独立只读 checker 执行并回报;契约含只读边界、命令/退出码、语义复核、fallback;suite 2.5.0 |
| 2.4.0 | 2026-11-03 | 领域提取分级:阶段 0 增加 `core` / `non-core` / `待确认` 判据与领域清单模板;core 全部建库,non-core 询问用户;`protocol` §2 只列已建档域;suite 2.4.0 |
| 2.3.0 | 2026-11-03 | 消费端读取规则更新:工具版本 ≠ 知识版本、基线闸门处置、多源冲突、两本台账、只读工具边界、固定作答模板;suite version 同步 2.3.0 |
| 2.2.0 | 2026-11-03 | **suite version**:`business-knowledge-base` + `using-business-knowledge-base` + tools 统一为 2.2.0;建库模式 Lite/Standard/Strict:Standard/Strict 建库时生成治理四件套、`kb-tools.config.psd1`、基线/游标与初始自检;强制门禁按触发启用 |
| 2.1.0 | 2026-11-03 | 工具包重构(`kb-common` / `kb-preflight` / `kb-ledger` / `kb.ps1` / `check-tool-contract`);新增 `ConfigSchemaVersion`(schema 2)、`kb version`、单源检查;`reconcile` 降至 276 行 |
| 2.0.0 | 2026-11-02 | 反哺前置门禁、UTF-8 修复、配置键通用化、单源检查 |
| 1.0.0 | 2026-09-23 | 初始工具包(三脚本/旧 schema) |

配置 schema 2 必填 `ConfigSchemaVersion`、`SourceFilePattern`、`PendingStatus`/`FedBackStatus`、章节名;schema 1 不再受支持。状态文件为 `schemaVersion: 3`(`scanCursor` / `verifiedThrough` / `auditFrom` / `includeScanCursor` + 日期),**不自动兼容旧单 `cursor` 或 schema 2**:先显式 `kb migrate -All` 或 `kb migrate -From <已审边界提交>`,都会清空 `verifiedThrough`。`kb version` 打印工具版本 + config schema;`kb contract` 校验模板 / PORTING / preflight 与**两个 skill** frontmatter 一致(同一 suite version)。

## 1. 配置 —— 唯一需要你做的事

| 项 | 值 |
| --- | --- |
| 路径 | 默认 KB 根:`<RepoRoot>/docs/conf/kb-tools.config.psd1`;也认仓根 `<RepoRoot>/kb-tools.config.psd1`(旧布局,向后兼容)。**只留一份**——两处同时存在即 `CONFIG AMBIGUOUS`(exit 1)。`-Config <path>` 可覆盖 |
| 形态 | **单个 `@{ ... }` 字面量**;值只能是字面量、数组、嵌套哈希 |
| 编码 | **UTF-8 with BOM** —— Windows PowerShell 5.1 对无 BOM 的脚本/数据文件按 ANSI 解码,任何非 ASCII 值(中文词表等)会**直接破坏解析** |

失败一律**响亮且不猜默认**(猜了就等于把"没检查"伪装成"通过"):

| 情形 | 输出 | 退出码 |
| --- | --- | --- |
| 文件不存在 | `CONFIG MISSING: <path>` | 1 |
| KB 根与仓根各有一份 | `CONFIG AMBIGUOUS: <paths>` | 1 |
| 不可解析(非单哈希字面量 / 编码坏) | `CONFIG INVALID: <path>` | 1 |
| 缺某个键 | `CONFIG INCOMPLETE: key '<键>' is missing` | 1 |

### 键清单(键 → 用途)

| 键 | 被谁用 | 用途 |
| --- | --- | --- |
| `ConfigSchemaVersion` | 全套工具 | 配置 schema 版本;必须等于 `kb-tools.version.psd1` 的 `ConfigSchemaVersion` |
| `MainBranch` | 全套工具 | 知识库可写/可检的主干分支;非它一律 **exit 2** |
| `KbRoot` | verify · reconcile | KB 根 |
| `DomainDir` `ScenarioDir` | verify | 域 / 场景目录 |
| `GovernanceDir` `RegistryDir` | 模板说明 | 布局说明;工具不读,preflight 不要求 |
| `FlowsDoc` `EventsDoc` `ChangesDoc` `StateDoc` `BaselineDoc` `PanoramaDoc` | reconcile | 各文档相对 `KbRoot` 的路径。`StateDoc` 由 `kb init` 首次创建或 `kb migrate` 转换,schema 3 存 `scanCursor`/`verifiedThrough`/`auditFrom`/`includeScanCursor` |
| `DomainListDoc` `DomainListSection` | verify | 域清单所在文档与节号(verify **解析**它,不硬编码) |
| `StyleTargets` `StyleFiles` | style · verify | 扫描哪些目录/文件(`.md`) |
| `DomainSections` `ScenarioSections` | verify | 域文档 / 场景文档要求的 `##` 节数 |
| `RetiredSectionRegex` `RetiredFreshnessRegex` `RetiredReviewerRegex` | verify | 退役节与退役字段(变更记录 / 最后更新 / 校验人) |
| `SourceRoots` `SourceFilePattern` `TableScanRoot` `TablePathFilter` `TableNameRegex` | reconcile | 怎么认出你的**表**;`SourceRoots` 会**全部**扫描,用于事件码/作业 |
| `EventCodeRegex` | reconcile | 怎么认出**事件码** |
| `EventCodeSamples` | verify | 抽哪几个码核对字典 |
| `JobDir` `JobFilePattern` `JobNameSuffixRegex` `JobNameSuffixReplacement` | reconcile | 怎么认出**定时作业**、类名如何归一到总纲里的写法;`JobDir` 可为数组,每个路径相对各源码根 |
| `JobHandlerRegex`(可选) | reconcile | 从源码捕获 **handler 名**(第 1 组),要求它们也出现在总纲作业节;留空则只查作业类。类名检查看不到「在已列出的类里新增 handler」这类遗漏 |
| `ApiRoot` `ApiFilePattern` | reconcile | 怎么认出**入站 RPC 接口** |
| `NoLedgerNeedRegex` | reconcile | 命中即视为"无需登记"的路径(纯文档/配置)。**KbRoot 树与配置文件本身由工具内置豁免**(库自身变更走 KB_CHANGES,不进业务台账),不必写进本正则;本正则覆盖其余非业务路径(sql/、yaml、入口文件等) |
| `LedgerRowCap` `MatrixFieldCap` `LedgerEffectVocab` `PendingStatus` `FedBackStatus` | reconcile | 台账保留行数、矩阵语义字段反引号上限、`kb-effect` 词表、`status` 两个取值 |
| `MatrixSection` `ExclusionSection` `ProgressSection` | reconcile | 矩阵 / 排除清单 / 覆盖进度的 `##` 节名 |
| `JobSectionRegex` `ApiSectionRegex` | reconcile | 总纲「定时作业」/「服务契约」的节名正则片段 |
| `AllowEmptyChecks` | reconcile | 可选:允许为空的检查(`tables` / `events` / `jobs` / `apis`);空 = 零候选即红 |
| `SensitivePatternRegex` | verify | 可选的敏感信息模式;非空才扫描,命中只报**位置**,不回报匹配值 |
| `SingleSourceMinLength` `SingleSourceSimilarity` | single-source | 最小内容长度 / 近重复阈值(0..1);可选,默认 40 / 0.6 |
| `SingleSourceScope` `SingleSourceIgnoreRegex` `SingleSourceIgnoreFiles` `SingleSourceAllowPairs` | single-source | 扫描范围 / 忽略正则 / 忽略文件 / 有意镜像的允许文件对;`SingleSourceScope` 省略时默认 `KbRoot`(模板中默认注释掉) |

> **识别规则为什么必须由项目给**:哪个注解是表名、哪个常量是事件码、哪个目录是源码根 —— 这是**框架形状**,通用工具推断不出来。skill 说"要解析哪些东西",项目说"我的是 `@TableName`"。
>
> 升级提示:`SourceFilePattern` 是新增**必填**键(旧配置补一行 `SourceFilePattern = '*.java'`);缺失会以 `CONFIG INCOMPLETE` 响亮失败,不会静默回退。
>
> **反哺前置门禁**:先跑 `kb preflight -RepoRoot <repo>`(兼容别名 `reconcile-coverage.ps1 -Preflight`)。exit 0 才允许写库;1 = 工具/配置缺口;2 = 非主干。**没有 tools 的环境不得反哺**,只能只读/报告。

## 2. 检查规格(每条检查查什么)

| 脚本 | 检查 |
| --- | --- |
| `kb.ps1 <cmd>` | 统一入口:`version` / `init` / `migrate` / `preflight` / `verify` / `style` / `reconcile` / `single-source` / `contract` / `all`;透传 `-RepoRoot` / `-Config` / `-OnBranch`(`migrate` 另传 `-All` 或 `-From`);`all` 按 contract → preflight → style → verify → reconcile → single-source 执行,遇错即停 |
| `kb-init.ps1` | schema 3 初始化:完整 preflight(允许尚无状态)+ `scanCursor=auditFrom=HEAD`、`includeScanCursor=false`、`verifiedThrough=''`;已有合法状态保持并 exit 0,已有坏/旧状态 exit 1 不覆盖 |
| `kb-migrate.ps1` | 显式迁移旧单 `cursor` 或 schema 2:要求 `-All`(唯一根提交起含根提交全扫)或 `-From <排他边界提交>`;写 schema 3 且清空 `verifiedThrough`;坏 JSON/未知 schema 不覆盖 |
| `kb-preflight.ps1` | 工具包文件存在 + 所有必填配置键可解析 + 主干分支 + **共享只读状态校验**(JSON、schema 3、字段、完整纯十六进制 SHA、祖先与顺序);**不读 KB 文档、不写文件**;exit 0 才允许反哺 |
| `kb-common.ps1` / `kb-ledger.ps1` | 内部共享模块(配置/分支门禁/preflight;台账/锚点/基线);不单独调用 |
| `check-tool-contract.ps1` | 模板键 = PORTING 键表 = preflight 契约;技能维护者自测,不需要 repo |
| `reconcile-coverage.ps1 -Preflight` | `kb preflight` 的兼容别名;同样只读 |
| `check-single-source.ps1` | **精确重复**(规范化后同一段落 / 表数据行出现在 ≥2 文件)+ **近重复**(3-gram Jaccard ≥ `SingleSourceSimilarity`);忽略围栏、标题、表头/分隔、短行、`>` 指针、台账/基线;`SingleSourceAllowPairs` 放行有意镜像 |
| `check-md-style.ps1` | 部分 MD022(仅标题后空行)+ 文件末尾单个换行(MD047);**重写前先自执行包含共享只读状态校验的完整 preflight**,因此缺键/缺状态/坏状态时不会改文件;**就地重写**;列表/表格间距(MD032/MD058)不处理;缺失 StyleTargets / 0 文件即红 |
| `verify-knowledge-base.ps1` | ①相对链接可解析 ②域文件夹 == 从 `DomainListDoc` §N **解析**出的域清单 ③`EventCodeSamples` 出现在事件字典 ④文档 schema:域文档 / 场景文档节数达标,且无退役节/字段 ⑤可选:`SensitivePatternRegex` 非空时扫描敏感信息 |
| `reconcile-coverage.ps1` | 先自执行同一套严格 preflight。①每张表在 `MatrixSection` 路由或在 `ExclusionSection`(不游离;零候选除非 `AllowEmptyChecks` 含 `tables`) ②每个事件码在字典里(零候选除非含 `events`) ③每个作业在 `JobSectionRegex` 节(零候选除非含 `jobs`) ④每个入站接口在 `ApiSectionRegex` 节(零候选除非含 `apis`) ⑤**提交缺口**:只从 `CHANGES.commit` 列认领,`git log <scanCursor>..HEAD` 的每个业务提交都要有行;merge 文本 combined diff 按父数判断全列 `+`/`-`,无文本 hunk 时对比所有父的树条目(即覆盖二进制/空文件/模式,干净合并不误报);KbRoot 树与配置本身免业务归因但会被 `kb-self:` 点名;缺口路径超 3 个显示前 3 个 + `…+N` ⑥未闭合的 `PendingStatus` ⑦矩阵语义字段反引号超限 ⑧台账行数上限 ⑨锚点可解析且真命中所述反引号标识符或路径:标识符与 diff 增删行字面匹配(含短标识和删除),拒绝通配符/占位/无 token ⑩`kb-effect` ∈ 词表 ⑪合法 schema 3 状态才允许继续;提交台账零缺口只推进 `scanCursor`,完整闸门通过才推进 `verifiedThrough`,任何状态错误不写 ⑫重写知识基线(只把 `verifiedThrough` 写成知识同步点) |

**退出码(所有工具一致,不得改)**:`0` = 通过 · `1` = 有缺口(含配置问题) · `2` = **拒跑**(非主干分支)。"跳过"不得伪装成"通过"。

## 3. 禁改项(改了就是门禁失效)

- **退出码三态**(见上)。
- **`-OnBranch` 只在 HEAD detached 时才被采纳**,且必须用 `merge-base --is-ancestor HEAD <MainBranch ref>` 验证提交属于主干本地或远端跟踪 ref;已检出具体分支且与之矛盾、未合入 feature commit、或主干 ref 不存在 → 拒跑。只检查"当前是 detached"仍可被冒充,不是合格门禁。
- **所有 git 调用保持 `git -C "$root"`** —— 裸 `git` 读的是**当前工作目录**的仓库,从仓外调用会判错分支、把门禁放行或误拒。
- **分支门禁必须自锁** —— 工具自己校验分支并拒跑,不把判断留给调用方。
- **所有路径必须 rebase 到 `$root`**(包括 `-Config` 的相对覆盖) —— 裸相对路径会解析到调用方的当前目录,静默读到**另一个**仓库(实测:曾把另一个仓的游标与基线文件写脏)。
- **分支检测为空必须拒跑** —— 空检测不能当成 detached HEAD,否则 `-OnBranch <主干>` 会在检测失败时被采纳。
- **`kb preflight` 必须保持只读**(兼容 `reconcile-coverage.ps1 -Preflight`)—— 它读配置、工具存在性并校验分支;state 必须经过共享 `Get-KbStateStatus`:存在、合法 JSON、schema 3、字段齐全、SHA 为完整纯十六进制且解析成提交、均为 HEAD 祖先且 `verifiedThrough`/`auditFrom` 是 `scanCursor` 的祖先、`includeScanCursor` 只允许 `scanCursor==auditFrom` 的布尔值。不得读 KB 文档、不得写基线/状态。`kb style` / `kb reconcile` 在任何副作用前自执行同一校验;它的键清单还必须与 §1 及 `check-tool-contract.ps1` 同步。
- **状态不宽容,迁移须显式** —— 缺状态、坏 JSON、缺字段、未知 `schemaVersion`、可变引用/短 SHA、非祖先、顺序错均 exit 1 且不得写状态/基线/文档;`kb init` 只在文件不存在时创建,已存在无效状态 exit 1 不覆盖。旧单 `cursor` / schema 2 不自动当扫描进度;`kb migrate -All` 要求非浅克隆且唯一根提交,从根提交含根提交全扫;浅克隆必须补全历史或改 `-From <commit>` 显式信任排他边界;两者均把 `verifiedThrough` 清空,必须重跑完整闸门。
- **`scanCursor` 不是知识基线** —— 提交台账域清零只推进前者;只有全部检查通过且 pending 清零才把 `verifiedThrough` 推到 HEAD,基线 "Knowledge reflects" 只引用后者。任何状态校验错误(含顺序错误)都必须阻止状态写回。
- **提交登记只认 `commit` 列** —— 只从 CHANGES 日期数据行第六列提取 7–40 位 SHA;描述、域名、来源等其它位置的十六进制串不得算登记;一行只挂一个提交。
- **merge commit 不能整类跳过** —— 文本 combined diff 的前缀列数=父提交数,只有 N 列全 `+` 或全 `-` 才算合并专属行;多父干净合并不误报。二进制/空文件/仅模式等无文本 hunk 的候选再比较 merge 树条目与所有父条目,与所有父都不同必须有台账;干净合并不额外要求行。
- **SHA 锚点行不得静默跳过且必须字面匹配** —— `fed-back` 且 commit 为真实 SHA 的行,`change` 必须含反引号标识符或路径并命中该提交的非文档改动;标识符按字面与提交 diff 增删行匹配(短标识、删除型支持),路径精确匹配或目录 `/` 前缀;拒绝 `* ? [ ]`、`/`、`..` 等通配/占位,无 token 是 `ledger-anchor` 缺口。`-` 仅表示纯文档/自建行。
- **项目内不保留 `tools/` 副本** —— 共享模块与检查脚本只在 skill 中;CI 必须挂载/安装 skill 的 `references/tools/`,不能把脚本复制进仓。没有 skill 的环境先解决安装/挂载,不要用副本绕过。
- **单源检查必须忽略围栏 / 指针 / 表头** —— 否则示例代码和锚点会被当成重复;`SingleSourceAllowPairs` 只允许**显式、少量、可评审**的镜像,不能拿它掩盖普通复制。

## 4. Windows PowerShell 5.1 实测坑

1. **非 ASCII 的 `.psd1` / `.ps1` 必须存成 UTF-8 with BOM**(见 §1)。
2. **`Import-PowerShellDataFile` 的失败在脚本文件里 `catch` 不到** —— 它写一条 error 记录后返回空,`try/catch` 不触发、执行继续、变量留 `$null`,直到后面用 `$Cfg.ContainsKey` 才炸。正确写法:`-ErrorAction SilentlyContinue` + **判空**。
3. 另:PS 5.1 下 `2>$null` 会把原生命令 stderr 变成终止错误(响亮崩溃),7+ 则静默通过 —— 凡可能失败的 git 调用**先验证前提**(如游标 `rev-parse --verify`),别依赖版本行为。
4. **git 的 UTF-8 输出必须显式按 UTF-8 解码**:PS 5.1 用 OEM 码页解码原生命令输出;中文作者名 / 提交主题会乱码,悬空的多字节字节还可能吞掉下一个分隔符或换行,导致 `git log <游标>..HEAD` 少解析一条提交,闸门却报"无缺口"(实测漏掉 `e13130244`)。`kb-common.ps1` 在加载时统一设置 `[Console]::OutputEncoding = [System.Text.Encoding]::UTF8`;所有工具都 dot-source 它。
5. **执行策略**:机器策略为 Restricted/AllSigned 时 `powershell -File ...` 拒绝加载脚本(UnauthorizedAccess),退出码同样是 1——与门禁红灯不可区分。这是**环境问题,不是 KB 缺口**:先确认输出文案是策略拒绝而非 `CONFIG MISSING`/`PREFLIGHT FAILED`,脚本加载权限由环境所有者按其安全策略解决。

## 5. 移植后自测(必须,原则 7)

**检查项与坏样本一一对应**;每项至少注入一个坏样本,确认**真的报警** —— 从不报警的检查等于没有检查。

| 检查 | 坏样本 | 期望 |
| --- | --- | --- |
| 反哺前置门禁 | 删除 `verify-knowledge-base.ps1` / 删除一个必填键 / 未初始化状态 / 在非主干运行 | preflight exit 1 / 1 / 1 / 2,且**不写任何文件** |
| 状态初始化 | 无状态文件先 `preflight`/`reconcile`,再 `kb init`,再 `reconcile` | 前两者 exit 1 且不清零基线;`init` 后 schema 3、`scanCursor=auditFrom=HEAD`、`includeScanCursor=false`、`verifiedThrough` 为空;`reconcile` 通过后才置为 HEAD |
| 旧状态迁移 | 旧 `{"cursor": HEAD}` 且游标前有未登记业务提交 | preflight/reconcile/init 均 exit 1 且不改状态;`kb migrate -All` 只把根提交设为起点、verified 仍空;reconcile 仍报根提交和历史提交缺口 |
| 显式迁移边界 | 旧状态 + `kb migrate -From <commit>` | 只从显式排他边界后重扫,verified 为空;边界后未登记提交仍被报缺口 |
| 链接可解析 | 改坏一个相对链接 | verify exit 1 |
| 域清单 | 域清单多/少一个域 | verify exit 1 |
| 事件码样例 | 从 `EVENTS.md` 删一个 `EventCodeSamples` | verify exit 1 |
| 文档 schema | 域文档改成 5 节 / 加回「变更记录」 | verify exit 1 |
| 退役字段 | 加回「Last updated」 | verify exit 1 |
| 敏感数据(可选) | 写入命中 `SensitivePatternRegex` 的内容 | verify exit 1;输出只报位置 |
| 表覆盖 | 新增一个未路由、未排除的表 | reconcile exit 1 |
| 事件码覆盖 | 从 `EVENTS.md` 删一个源码里存在的码 | reconcile exit 1 |
| 作业覆盖 | 新增一个未写进总纲的 `*Job` | reconcile exit 1 |
| RPC 覆盖 | 新增一个未写进总纲的 `*Api` | reconcile exit 1 |
| 台账缺口 | 新增一个未登记的代码提交 | reconcile exit 1 |
| `pending-backfill` 积压 | 留一行不翻 | reconcile exit 1 |
| 待反哺时不推进知识基线 | 新业务提交的台账行保持 `pending-backfill`,再跑 reconcile | exit 1;`scanCursor=HEAD`,`verifiedThrough` 保持旧值,基线 "Knowledge reflects" 仍是旧值 |
| merge-only 净改动 | 两分支只改 KB 自身文件,在 merge commit 里加入文本/`NUL` 二进制/空文件/仅模式变更 | reconcile exit 1,缺口点名 merge SHA |
| 干净 merge 不误报 | 两分支分别改同一源文件的不同行并已各自登记,再 clean merge | reconcile 不要求给 merge commit 额外登记 |
| 多父干净合并 | 三个分支各改同一源文件不同行并各自登记,构造四父干净合并 | reconcile exit 0,不把合并专属前缀列误判为全父相同 |
| 矩阵字段上限 | 单行塞 `MatrixFieldCap + 1` 个反引号字段 | reconcile exit 1 |
| 台账行数上限 | 超过 `LedgerRowCap` | reconcile exit 1 |
| 锚点可解析 | 已反哺行填不存在的 SHA | reconcile exit 1 |
| 锚点占位 | 已反哺行 commit 列填分支名(无论该分支合入与否) | reconcile exit 1(占位已废弃,不容忍未合入分支) |
| 锚点命中 | 已反哺行指向只改文档的提交 / 不含所述标识符 / 完全没有反引号 token | reconcile exit 1;无 token 报 `ledger-anchor` |
| 锚点字面量 | SHA 行的 change 只写 `*/*`;短标识 `Seed`;提交删除 `obsoleteField` 但行内写该标识符 | 通配符 exit 1;短标识与删除型 diff 命中均 exit 0 |
| 库自身提交 | 一笔只改 KbRoot 树或 `kb-tools.config.psd1` 的提交(未登业务台账) | reconcile **不报**台账缺口、退出码不变,但 `kb-self:` 行**点名**该提交(提示记 KB_CHANGES);已反哺行锚定这种提交则 exit 1 |
| 缺口路径截断 | 一笔改 >3 个业务路径的未登记提交 | reconcile 缺口行显示前 3 个路径 + `…+N`(N=剩余数),不静默截断 |
| `kb-effect` | 空值 / 越界值 / 缺列 | reconcile exit 1(三类都要试) |
| 状态严格校验 | 缺 `scanCursor` / 写 `main` 或 `HEAD~1` / schema 999 / 非法 JSON / 顺序错 / 非祖先 / 自己改坏 SHA | preflight 与 reconcile 全 exit 1;状态、基线、Markdown 均不改;旧 schema 明确提示 migrate |
| 提交列唯一 | 未登记业务提交只在 `commit=-` 行的描述里出现它的 SHA | reconcile exit 1,业务提交仍报缺口;描述中的 hex 不能登记 |
| git UTF-8 输出 | 在 `scanCursor` 后提交一笔带中文主题的代码变更 | `reconcile` 能解析该提交并报台账缺口;不得漏账 |
| 分支门禁 | 非主干运行所有工具 / 功能分支传 `-OnBranch <主干名>` / detached 在未合入 feature 上同样传 `-OnBranch <主干名>` | 全部 exit 2;最后一种必须报 "not an ancestor" |
| 工具入口 | `kb verify -RepoRoot <repo>` | 与直接 `-File` 调用同结果 |
| 版本输出 | `kb version` | 打印 tools / config schema / released |
| 版本契约 | 改 skill frontmatter 或 `kb-tools.version.psd1` | `kb contract` exit 1 |
| 配置 schema | `ConfigSchemaVersion` 与工具不一致 | preflight exit 1 |
| 契约自测 | 模板多/少一个键 | `kb contract` exit 1 |
| all 序列 | 任一子命令 exit 1 | `kb all` 在该步停止并返回该码 |
| 分支检测失败 | 在非 git 目录传 `-RepoRoot` | exit 2,不得把空检测当 detached HEAD |
| 配置 | 文件缺失 / 缺键 / 非哈希字面量 | exit 1,文案分别可辨 |
| 相对配置 | 从另一个工作目录传 `-Config docs/conf/kb-tools.config.psd1` | 按 `-RepoRoot` 解析并 preflight exit 0 |
| 格式 | 标题后无空行(状态与配置齐全) | check-md-style 重写后 exit 1,重跑 exit 0 |
| 写前完整 preflight | 先 `init`,再删除必填 `SourceRoots` + 候选标题后缺空行文档;坏 JSON 状态同样再试 | preflight exit 1 且点名真实配置错误;`kb style` 不改任何 md/状态/基线;坏状态被拒绝 |
| 状态词表 | `PendingStatus`/`FedBackStatus` 改成 `open`/`closed`,留一行 `open` | reconcile exit 1,输出 `ledger: open=1` |
| 缺失 SourceRoots | `SourceRoots` 指向不存在目录 | preflight exit 1,不得零候选变绿 |
| 空 NoLedgerNeedRegex | 设为 `''` | preflight exit 1 |
| 非法正则 | `TableNameRegex = '([unclosed'` | preflight exit 1 |
| 零候选 | `EventCodeRegex` 匹配不到任何码 | reconcile exit 1(除非 `AllowEmptyChecks` 含 `events`) |
| 缺失 StyleTargets | `StyleTargets` 指向不存在目录 | check-md-style exit 1 |
| 围栏代码 | 域文档围栏里放假链接 / 假 `##` 标题 | verify exit 0(不计入) |
| 事件码子串 | EVENTS 只有 `1234567`,样例 `123456` | verify exit 1 |
| 大小写排除 | 排除清单小写、源码表名大写 | reconcile 不报游离 |
| 章节名配置 | 用 `Matrix`/`Exclusions`/`Progress`/`Scheduled jobs`/`Service contracts` | reconcile 正常解析 |
| 链接变体 | 根绝对链接 + `[x](path "title")` | verify 可解析 |
| BOM 保留 | 带 BOM 的 Markdown 被重写 | BOM 仍在 |
| 锚点连字符/点 | 行内只引用 `order-service` / `Foo.Bar` | 锚点检查执行,不静默跳过 |
| 单源精确重复 | 把同一段业务规则复制到两个域文档 | check-single-source exit 1 |
| 单源允许镜像 | 把该文件对加入 `SingleSourceAllowPairs` | check-single-source exit 0 |
| 单源近重复 | 两段改写但 3-gram Jaccard ≥ 阈值 | check-single-source exit 1 |
| 单源忽略 | 重复内容放进围栏 / 表头 / `>` 指针 | check-single-source exit 0 |
| 单源配置 | 相似度 >1 / 非法忽略正则 / scope 缺失 | exit 1 |

> 只做正向用例("写对了能过")不算自测;必须确认坏样本会红。

2.10.0 起 `references/tools/tests/test_regressions.py` 固化 29 项坏/正样本:旧游标不自动晋升、显式迁移含根提交与 schema 2 转换、浅克隆拒绝 `-All`、严格 schema/字段/纯十六进制 SHA/祖先顺序、坏状态阻断 style 全文件写、commit 列唯一、通配符/短/删除锚点、二进制/空 merge、干净两父与多父 merge、写前 preflight 真实隔离等。在 skill 根运行 `python references/tools/tests/test_regressions.py`。

## 6. 模板骨架(脚本按字面匹配,改名要同步改)

矩阵的 `MatrixSection` / `ExclusionSection` / `ProgressSection` 三节,总纲的 `JobSectionRegex` / `ApiSectionRegex` 两节 —— 都是**文档模板的骨架**(模板默认是中文,项目可在 config 改)。脚本按配置的节名切分,节缺失会 fail-loud(不是静默跳过)。**矩阵的完整列位契约见 [templates.md](../templates.md) §7** —— 列顺序是工具契约,不是审美。

## 7. 移植到其他语言栈

本目录的**工具包**是 **Java + Windows PowerShell 参考实现**,不是通用运行时:

- 文件扩展名:改 `SourceFilePattern`(表/事件扫描)、`JobFilePattern`、`ApiFilePattern`;
- 表名 / 事件码 / 作业 / 接口的识别:改对应正则;
- 路径语义:`SourceRoots` 现在会**全部**扫描;`JobDir` 是相对每个源码根的路径;`ApiRoot` 是相对仓根;
- git 操作、退出码三态、分支/祖先门禁、配置缺失/缺键/状态缺失即红、`kb preflight` 只读、schema 3 严格校验与显式迁移、双状态、commit 列唯一、锚点字面量/diff 匹配、merge-only 对账 —— 这些是**契约**,换语言实现时不得改;
- 换栈时在 skill 内增加等价实现;项目只保留配置,不复制工具。

方法论本身与语言无关;换栈时重写的是"怎么扫",不是"扫什么"。
