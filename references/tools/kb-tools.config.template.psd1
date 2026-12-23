# kb-tools.config.template.psd1 — TEMPLATE, not a live config.
#
# Copy this into YOUR repo as <RepoRoot>/docs/conf/kb-tools.config.psd1 (the KB root; the
# tools also still find a repo-root copy, but keep exactly one) and replace every value with
# your project's facts. The tool package reads it and holds no project facts of its own, so
# this file is the only place your project is described — the tools stay reusable.
#
# IMPORTANT: copy ONLY this config file. Do NOT copy the tools/ directory into the repo;
# the tool package stays in the skill and is invoked with `kb ... -RepoRoot <repo>`.
#
# Convention: `alpha/beta` = a repo-relative path · `(?m)^...` = a .NET regex · arrays are
# literal @('a','b'). A missing file or a missing key is reported as a GAP (exit 1): the
# tools never guess a default for something only your project can know.
#
# Per-check semantics (what each key is used FOR): PORTING.md in this directory.
@{
    # ---------- shared ----------
    ConfigSchemaVersion = 2
    MainBranch = 'main'          # the branch where the KB may be written/checked; off it every tool exits 2

    # ---------- knowledge-base layout (relative to the repo root) ----------
    KbRoot        = 'docs/conf'  # KB root; the rest are relative to it unless they contain '/'
    DomainDir     = 'business'
    ScenarioDir   = 'scenarios'
    GovernanceDir = 'governance'
    RegistryDir   = 'registry'
    FlowsDoc      = 'registry/BUSINESS_FLOWS.md'
    EventsDoc     = 'registry/EVENTS.md'
    ChangesDoc    = 'registry/CHANGES.md'
    StateDoc      = 'registry/.reconcile-state.json'
    BaselineDoc   = 'registry/KB_BASELINE.md'
    PanoramaDoc   = '<the index-type overview at the KB root>.md'
    DomainListDoc = 'governance/protocol.md'
    DomainListSection = 2        # the `## N.` heading whose body holds the domain list

    # ---------- markdown style (check-md-style) ----------
    StyleTargets = @('docs/conf')            # dirs scanned recursively for *.md
    StyleFiles   = @('AGENTS.md', 'CLAUDE.md')

    # ---------- document schema (verify-knowledge-base) ----------
    DomainSections   = 6                     # `##` headings required per domain README
    ScenarioSections = 5                     # `##` headings required per scenario doc
    RetiredSectionRegex   = '(?m)^##\s*(<your retired section names>|Change log)'
    RetiredFreshnessRegex = '(?m)^>.*\|\s*(<your freshness field>|Last updated):'
    RetiredReviewerRegex  = '<your reviewer field>:|Reviewer:'

    # ---------- code inventory (reconcile-coverage) ----------
    # HOW to recognise your own tables / event codes / jobs / inbound RPC interfaces.
    # A generic tool cannot infer these — state them.
    SourceRoots        = @('path/to/your/main/source/root')   # ALL roots are scanned for event codes + scheduled jobs
    SourceFilePattern  = '*.java'                             # source-file glob for table / event-code scans
    TableScanRoot      = 'path/to/your/source/java'
    TablePathFilter    = '<path fragment that marks a data-object package>'
    TableNameRegex     = '<regex with one capture group = the table name>'
    EventCodeRegex     = '<regex with one capture group = the event code>'
    EventCodeSamples   = @('<a few real codes to spot-check against your event dictionary>')
    JobDir             = @('job')   # one or more paths under each source root holding scheduled jobs
    JobFilePattern     = '*Job.java'
    JobNameSuffixRegex = '<regex normalising the job class name, e.g. ^(.+)_Job$>'
    JobNameSuffixReplacement = '<what that regex is replaced with, e.g. $1Job>'
    # Optional: regex capturing handler names from source (group 1), e.g. '@XxlJob\("([^"]+)"\)'.
    # Empty disables the handler-level coverage check.
    JobHandlerRegex    = ''
    ApiRoot            = 'path/to/your/api-module/java'
    ApiFilePattern     = '*Api.java'

    # ---------- ledger / matrix rules ----------
    NoLedgerNeedRegex  = '^(<paths that never need a ledger row>|.*\.md$)'
    LedgerRowCap       = 30
    MatrixFieldCap     = 5
    LedgerEffectVocab  = @('<your closed kb-effect vocabulary>')
    PendingStatus      = 'pending-backfill'
    FedBackStatus      = 'fed-back'

    # ---------- document section names (project facts) ----------
    MatrixSection    = '矩阵'
    ExclusionSection = '排除清单'
    ProgressSection  = '覆盖进度'
    JobSectionRegex  = '定时作业'       # regex fragment after "## N. "
    ApiSectionRegex  = '服务契约'       # regex fragment after "## N. "

    # ---------- zero-candidate policy (optional) ----------
    # Checks that are legitimately empty in this repo; values: tables / events / jobs / apis.
    AllowEmptyChecks = @()

    # ---------- single-source duplication check (optional) ----------
    # Defaults: 40 chars, 0.6 Jaccard, scope = KbRoot, ledgers/baseline ignored.
    SingleSourceMinLength   = 40
    SingleSourceSimilarity  = 0.6
    # Optional; defaults to KbRoot when omitted. Keep it aligned if you change KbRoot.
    # SingleSourceScope     = @('docs/conf')
    SingleSourceIgnoreRegex = ''   # e.g. '^>|^表 · 业务线影响'
    SingleSourceIgnoreFiles = @('*CHANGES.md', '*KB_CHANGES.md', '*KB_BASELINE.md')
    SingleSourceAllowPairs  = @()  # e.g. 'governance/rules.md|README.md'

    # ---------- sensitive data (verify-knowledge-base; optional) ----------
    # Non-empty enables the scan. The tool reports location only, never the matched value.
    SensitivePatternRegex = ''   # e.g. '(?i)(password|secret|token)\s*[:=]\s*\S+'
}