# 知识库四层结构(模板)

> 目录名按项目调整;示例用 `docs/conf/`。

## 目录树

```text
<repo-root>/
├── AGENTS.md                    # 入口(OpenAI Codex / GPT 系编码代理):1 行知识库指针 + 反哺契约
├── CLAUDE.md                    # 入口(Claude Code):同上,工程指南 + 1 行指针
└── docs/conf/                   # 知识库
    ├── README.md                # 根·入口:维护手册(结构约定/写作模板/质量门)
    ├── <panorama>.md             # 根·全景:总纲(域地图/实体/状态机/契约/观察)
    ├── kb-tools.config.psd1      # 项目事实配置(工具在 skill;项目内只有这一份)
    ├── governance/              # 治理层(LLM 只读,变更走 change-control)
    │   ├── rules.md             #   规则:必须做什么(变更判定/登记先行/自检清单/时效)
    │   ├── constraints.md       #   限制:权限矩阵/硬限制(不改治理/不删行/不新建槽位/不臆测)
    │   ├── protocol.md          #   协议:输入变更卡 / 输出 schema / 解析规则 / 增改删
    │   └── change-control.md    #   变更控制:治理文件何时可改(触发/禁区/修订历史)
    ├── registry/                # 字典与索引(多写者一读面)
    │   ├── BUSINESS_INDEX.md    #   词条路由:业务词 → 域 → 锚点
    │   ├── EVENTS.md            #   事件字典:按码族分表 + 双通道映射
    │   ├── BUSINESS_FLOWS.md    #   表×业务线影响矩阵(单源;行=表,归属域列可筛)
    │   ├── CHANGES.md           #   业务反哺台账 = 业务历史唯一所在(commit 锚定,保留最新 30 条)
    │   ├── KB_CHANGES.md        #   知识库自身变更台账(结构/治理/协议/工具/入口;只增、无上限、无工具读取)
    │   ├── KB_BASELINE.md       #   生成式知识基线:库同步到哪个提交(对账工具每次运行重写,禁手改)
    │   ├── .reconcile-state.json #  schema 3: scanCursor + verifiedThrough + auditFrom/includeScanCursor
    │   └── README.md            #   注册表导航 + 预留槽位表
    ├── business/                # 内容层:每域一份规则文档
    │   └── <domain>/README.md
    └── scenarios/               # 内容层:跨域故事线
        └── <slug>.md
```

> **工具包不在项目树中**:唯一副本在 `business-knowledge-base` skill 的 `references/tools/`;项目侧只有 KB 根下的 `kb-tools.config.psd1`(默认 `docs/conf/`;仓根位置仅向后兼容),用 `kb <cmd> -RepoRoot <repo>` 调用。**不要在项目内创建 `tools/` 副本**;CI 通过挂载/安装 skill 解决。
>
> **建库产出**:Lite = 五步最小集 + KB 根下的 `kb-tools.config.psd1` + `kb init` 状态 + `kb reconcile` 完整闸门通过后的已验证基线;Standard/Strict 额外生成 `governance/` 四件套;tools 始终在 skill,不在项目树。
>
> **域景观 vs 域清单**:全景 §3 的域景观列出**全部候选域**并标 `core` / `non-core` / `已建档`;`governance/protocol.md` §2 只列**已建档域**。非核心域未提取前不进 §2,避免 `verify` 的“域清单 == `business/` 文件夹”检查被空目录撑破。

## 身份判定表(新文档落位规则)

| 身份 | 落位 | 判断标准 |
| --- | --- | --- |
| 治理(规则/限制/协议/变更控制) | `governance/` | 规定"必须做什么/不能做什么/格式协议/自身变更条件";LLM 只读 |
| 入口 / 全景 | 根层(`README.md` / 总纲) | 全仓导航、全局视图;**根层只允许这两种**;全景是**索引型**——只索引与指路,不复述属主域正文 |
| 字典 / 索引 / 登记 | `registry/` | 横切、跨域、多写者一读面;登记簿同时是**历史唯一所在** |
| 内容 | `business/<域>/` 或 `scenarios/` | 有属主域(规则)或是一次故事线(流程);**均不带自己的变更记录**(域文档 6 节 / 场景 5 节) |
| 工具调用 | skill 的 `references/tools/`(项目内不保留副本) | 对知识库本身的格式 / 链接 / schema / 覆盖 / 台账 / 单源重复校验 |

> **单源边界**:跨文件只允许**指针**(一行链接、锚点、术语路由)和**显式登记的镜像**;同一段规则正文出现在第三个文件 = 多源。`check-single-source.ps1` 检测精确/近重复;允许镜像写进 `SingleSourceAllowPairs`。

## registry 文档与预留槽位

| 文档 | 内容 | 何时更新 |
| --- | --- | --- |
| `BUSINESS_FLOWS.md`(已启用) | **表×业务线影响矩阵**:首列 `` `TABLE` (归属域) ``;列=关键操作/触发 · 关键语义字段(2–5 个,引用 DO javadoc 不复制)· 影响的业务线/下游 · 关联场景;域文档在业务实体段只挂一行锚点。**完整表头与工具契约见 templates.md §7** | 业务含义/业务线变化(走 CHANGES);**schema 变更 → 查代码图,不动此表** |
| `CHANGES.md`(已启用) | **业务反哺台账 = 业务历史唯一所在**,commit 锚定:行=日期 / 变更 / 影响域 / 来源 / **commit(=主干 SHA,代码驱动必填;`-` 纯文档;**单值,多提交取最新**)/ 状态(闸门轴)/ **kb-effect(判定轴,4 值词表,必填)**;保留最新 30 条,更旧删除(须可恢复) | 每次业务变更登记先行 |
| `KB_CHANGES.md`(已启用) | **知识库自身变更台账**:行=日期 / 变更 / **scope** / 来源(**无 commit、无 status**);**只增:无上限、无删除、无任何工具读取**。判据=改的是**知识库怎么建怎么维护**(结构/治理/协议/工具/入口) | 库自身改动时 |
| `KB_BASELINE.md`(已启用,生成物) | **知识基线**:`verifiedThrough` 完整 SHA + 生成时 HEAD + 距基线已合入笔数 + 未闭合反哺行数 + 闸门结果 + 生成时间;另列只表检查进度的 `scanCursor`。只有完整闸门通过才推进 `verifiedThrough`;对账工具每次运行重写,**禁手改** | 从不手改(自动生成) |
| `.reconcile-state.json`(已启用,schema 3) | **双状态**:`scanCursor`=已检查到的提交(提交台账零缺口可推进);`verifiedThrough`=最近一次完整闸门通过且 pending 清零的提交(知识基线只引用它)。另存 `auditFrom`(迁移审计边界)和 `includeScanCursor`(仅 `-All` 重扫根提交时为真)。所有 SHA 必须是完整纯十六进制且为当前 HEAD 祖先;缺/坏状态即红 | `kb init` 首次建;旧 schema/单游标用 `kb migrate -All` 或 `-From` 显式迁移;每轮 `reconcile` 更新 |

预留槽位(启用走 SKILL.md「启用已预留槽位」流程,含根 README 目录映射的人类授权步):

| 槽位 | 内容 | 触发 |
| --- | --- | --- |
| `error-codes.md` | 错误码字典 | 需要统一错误码语义时 |
| `glossary.md` | 术语表(同一概念多叫法) | 术语歧义出现时 |

## 语言政策

- 结构 / 规则 / 索引 / 总纲的说明骨架:英语。
- 业务详情(域职责、规则正文、状态名、事件描述):项目母语(保持业务术语精确)。
- 政策本身写入维护手册一份,作为后续裁决依据。
