# reconcile-coverage.ps1 — code inventory ↔ knowledge base coverage check (L1 audit)
# Checks (each prints a section; the gate fails with exit 1 if any gap is found):
#   1. TABLE COVERAGE — every data-object class matching TableNameRegex under
#      TablePathFilter must be routed in BUSINESS_FLOWS.md: a row in MatrixSection or an
#      entry in ExclusionSection. Anything else is "floating". Zero candidates fail
#      unless 'tables' is in AllowEmptyChecks.
#   2. EVENT-CODE COVERAGE — every constant matching EventCodeRegex must appear as a
#      whole token in EVENTS.md. Zero candidates fail unless 'events' is allowed.
#   3. JOB COVERAGE — every class matching JobFilePattern under JobDir must appear in
#      the panorama's JobSectionRegex section. Zero candidates fail unless 'jobs' is allowed.
#      When the optional JobHandlerRegex is set, every handler name it captures under the
#      source roots must appear there too (class-level checks miss handler-level additions).
#   4. INBOUND RPC COVERAGE — every inbound interface (per ApiRoot / ApiFilePattern) must
#      be mentioned in the panorama's ApiSectionRegex section. Zero candidates fail
#      unless 'apis' is allowed.
#   5. COMMIT BACKLOG — inspect `git log <scanCursor>..HEAD` against CHANGES.md; only
#      the commit column counts. Merge-only residual changes (text, binary, empty, mode,
#      multi-parent) are included. Legacy/schema-2 state is refused until kb migrate.
#      scanCursor advances on a commit-gap-free pass; verifiedThrough advances only when
#      every check is green (it is the knowledge baseline, not the scan position).
#      NoLedgerNeedRegex whitelists paths that never need a row.
#   6. LEDGER BACKLOG — every PendingStatus row in CHANGES.md is an unclosed backfill
#      (rules.md §6 timeliness): the gate fails until the owning docs are updated and the
#      row flips to FedBackStatus.
#   7. BRANCH GATE (rules.md §3) — KB tooling runs on MainBranch **only**. Off it this
#      script refuses to run at all (loud banner, exit 2): the knowledge base is read-only
#      there. Deliberate consequence: **unmerged branches are never scanned** — extraction
#      is driven purely by `<cursor>..HEAD` on MainBranch, i.e. content already merged.
#   8. MATRIX STRUCTURAL-FACT LINT (constraints.md hard limit 7) — a matrix row whose
#      key-semantics column carries more than MatrixFieldCap backticked field groups is
#      copying schema facts into the KB instead of citing the code.
#   9. LEDGER ROW CAP (rules.md §6 / protocol.md §3) — the ledger keeps the latest
#      LedgerRowCap rows; more means the retention rule is being ignored.
#  10. LEDGER ANCHOR RESOLVABILITY — every FedBackStatus row's `commit` column must be a
#      resolvable MainBranch-lineage SHA that actually touches what the row claims (cited
#      backticked identifiers found in that commit's changed paths or their content), or
#      '-' for doc-only work. Branch-name placeholders are retired and always rejected.
#  11. LEDGER EFFECT (protocol.md §4) — every CHANGES.md row must declare `kb-effect`
#      from the project's closed vocabulary (LedgerEffectVocab). It is the JUDGMENT
#      axis; `status` stays the GATE axis. The author declares it; it is never inferred.
#  12. KNOWLEDGE BASELINE — regenerated from verifiedThrough on every run.
# Preflight (-Preflight) checks the tool package, every required config key,
# regex compilability, positive integers, configured paths and MainBranch; it reads no
# KB documents and writes nothing. Exit 0 = ready to backfeed.
# Run: powershell -File "<skill>\references\tools\reconcile-coverage.ps1" -RepoRoot .
#      `-OnBranch <name>` overrides branch detection (for a detached HEAD).
# Preflight: powershell -File "<skill>\references\tools\reconcile-coverage.ps1" -Preflight -RepoRoot .
#      Checks the branch gate, the tool package and every required config key.
#      Exit 0 = ready to backfeed · 1 = tool/config gap · 2 = off the main branch.
#      It reads no KB documents and writes nothing.
# Exit codes: 0 = no gaps · 1 = gaps found (incl. a missing/incomplete config) ·
#             2 = refused (not on the repo's configured main branch)
# `-RepoRoot <path>` — which repo to reconcile (the tools live outside any single repo, so
# this is how they are aimed at one). `-Config <path>` — the project-facts file; defaults to
# the KB root (<RepoRoot>/docs/conf/kb-tools.config.psd1), falling back to the repo root.
# Every git call is `git -C $root`, so the current working
# directory is irrelevant.
# Default root: derived from this script's own location — kept only so a copied-in copy works.

param([switch]$Preflight, [string]$OnBranch = '', [string]$RepoRoot = '', [string]$Config = '')

. (Join-Path $PSScriptRoot 'kb-common.ps1')
$ctx = Initialize-KbContext -RepoRoot $RepoRoot -Config $Config -OnBranch $OnBranch
$root = $ctx.Root
$cfgPath = $ctx.ConfigPath
$Cfg = $ctx.Cfg
$kbBranch = $ctx.KbBranch
$curBranch = $ctx.CurrentBranch
function Cfg([string]$key) {
    if ($Cfg.ContainsKey($key)) { return $Cfg[$key] }
    Write-Output ("CONFIG INCOMPLETE: key '" + $key + "' is missing from " + $cfgPath + ".")
    exit 1
}
if ($Preflight) { Invoke-KbPreflight -Context $ctx -ToolsDir $PSScriptRoot }
Assert-KbPreflight $ctx $PSScriptRoot
# accepts a repo-relative path OR an already-rooted one (`Join-Path` would otherwise produce
# an invalid 'root\C:\...' path — "The given path's format is not supported")
function Read-Text([string]$rel) {
    $p = if ([System.IO.Path]::IsPathRooted($rel)) { $rel } else { Join-Path $root $rel }
    [System.IO.File]::ReadAllText($p)
}

# every KB/source path is rebased on $root — a bare relative path would resolve against the
# CALLER's working directory, silently reading a different repo than -RepoRoot names.
$Kb       = Join-Path $root ([string](Cfg 'KbRoot'))
# @(...) is load-bearing: a function returning a one-element array unrolls it to a string,
# and indexing that string yields its first CHARACTER instead of the path.
$srcRoots = @((Cfg 'SourceRoots'))
$bizRoots = @($srcRoots | ForEach-Object { Join-Path $root ([string]$_) })
$apiRoot  = Join-Path $root ([string](Cfg 'ApiRoot'))
$matrix   = Read-Text (Join-Path $Kb ([string](Cfg 'FlowsDoc')))
$events   = Read-Text (Join-Path $Kb ([string](Cfg 'EventsDoc')))
$arch     = Read-Text (Join-Path $Kb ([string](Cfg 'PanoramaDoc')))

# Project-supplied names and policies — no project facts are hardcoded below.
$ledgerPending    = [string](Cfg 'PendingStatus')
$ledgerFedBack    = [string](Cfg 'FedBackStatus')
$pendingEsc       = [regex]::Escape($ledgerPending)
$fedEsc           = [regex]::Escape($ledgerFedBack)
$matrixSection    = [string](Cfg 'MatrixSection')
$exclusionSection = [string](Cfg 'ExclusionSection')
$progressSection  = [string](Cfg 'ProgressSection')
$jobSectionRe     = [string](Cfg 'JobSectionRegex')
$apiSectionRe     = [string](Cfg 'ApiSectionRegex')
$noLedgerNeed     = [string](Cfg 'NoLedgerNeedRegex')
# KB-self paths are exempt by definition (two-ledger split): changes to the KB tree or to
# the tool config are recorded in KB_CHANGES.md, never in the business ledger — so they
# neither demand a CHANGES row nor can anchor a business row. This is mechanism, not a
# project fact: the paths come from the config itself. NoLedgerNeedRegex covers the rest
# (sql/, yaml, entry files, ...).
$kbSelfParts = @([regex]::Escape(([string](Cfg 'KbRoot')).Replace('\', '/').TrimEnd('/')) + '/')
$cfgFull  = [System.IO.Path]::GetFullPath($cfgPath)
$rootFull = [System.IO.Path]::GetFullPath($root)
if ($cfgFull.StartsWith($rootFull, [System.StringComparison]::OrdinalIgnoreCase)) {
    $cfgRel = $cfgFull.Substring($rootFull.Length).TrimStart('\', '/').Replace('\', '/')
    $kbSelfParts += [regex]::Escape($cfgRel) + '$'
}
$kbSelfRe = '^(?:' + ($kbSelfParts -join '|') + ')'
$allowEmpty       = @()
if ($Cfg.ContainsKey('AllowEmptyChecks')) { $allowEmpty = @($Cfg['AllowEmptyChecks']) }

$issues = New-Object System.Collections.Generic.List[string]
foreach ($r in $bizRoots) {
    if (-not (Test-Path -LiteralPath $r)) { Write-Output ("SOURCE ROOT MISSING: " + $r); $issues.Add('source-root') }
}
if (-not (Test-Path -LiteralPath $apiRoot)) { Write-Output ("API ROOT MISSING: " + $apiRoot); $issues.Add('api-root') }

# ---------- 1. TABLE COVERAGE ----------
$tblScanRoot = Join-Path $root ([string](Cfg 'TableScanRoot'))
$tblPathRe   = [string](Cfg 'TablePathFilter')
$tblNameRe   = [string](Cfg 'TableNameRegex')
$allTables = @()
if (-not (Test-Path -LiteralPath $tblScanRoot)) {
    Write-Output ("TABLE SCAN ROOT MISSING: " + $tblScanRoot)
    $issues.Add('table-root')
} else {
    foreach ($f in (Get-ChildItem -Path $tblScanRoot -Recurse -Filter ([string](Cfg 'SourceFilePattern')) |
                     Where-Object { $_.FullName -match $tblPathRe })) {
        $src = [System.IO.File]::ReadAllText($f.FullName)
        $m = [regex]::Match($src, $tblNameRe)
        if ($m.Success) { $allTables += $m.Groups[1].Value.ToUpperInvariant() }
    }
    $allTables = $allTables | Sort-Object -Unique
}
if ($allTables.Count -eq 0 -and -not ($allowEmpty -contains 'tables')) {
    Write-Output "TABLE SCAN FOUND 0 CANDIDATES (check TableScanRoot / TablePathFilter / TableNameRegex, or add 'tables' to AllowEmptyChecks)"
    $issues.Add('tables-empty')
}

# matrix / exclusion / progress section bodies — names come from the config
$matrixHead = '## ' + $matrixSection
$exclHead   = '## ' + $exclusionSection
$progHead   = '## ' + $progressSection
$mStart = $matrix.IndexOf($matrixHead)
$matrixBody = ''
if ($mStart -lt 0) {
    Write-Output ("MATRIX SECTION MISSING: " + $matrixHead)
    $issues.Add('matrix-section')
} else {
    $mEnd = $matrix.IndexOf($exclHead); if ($mEnd -lt $mStart) { $mEnd = $matrix.Length }
    $matrixBody = $matrix.Substring($mStart, $mEnd - $mStart)
}

$xStart = $matrix.IndexOf($exclHead); $exclBody = ''
if ($xStart -lt 0) {
    Write-Output ("EXCLUSION SECTION MISSING: " + $exclHead)
    $issues.Add('exclusion-section')
} else {
    $xEnd = $matrix.IndexOf($progHead)
    if ($xEnd -lt $xStart) { Write-Output ("PROGRESS SECTION MISSING: " + $progHead); $issues.Add('progress-section'); $xEnd = $matrix.Length }
    $exclBody = $matrix.Substring($xStart, $xEnd - $xStart)
}

# covered = all backticked table tokens in matrix row first-column cells (up to the '(' of the owning domain), uppercased
$covered = @()
foreach ($line in [regex]::Matches($matrixBody, '(?m)^\|\s*(.*?)\(')) {
    foreach ($tk in [regex]::Matches($line.Groups[1].Value, '`([A-Za-z0-9_]+)`')) {
        $covered += $tk.Groups[1].Value.ToUpperInvariant()
    }
}
# excluded = backticked tokens inside exclusion section, case-insensitively, uppercased
$excluded = @()
foreach ($m in [regex]::Matches($exclBody, '(?i)`([A-Z0-9_]+)`')) { $excluded += $m.Groups[1].Value.ToUpperInvariant() }
$covered  = $covered  | Sort-Object -Unique
$excluded = $excluded | Sort-Object -Unique
$floating = @($allTables | Where-Object { $_ -notin $covered -and $_ -notin $excluded })

Write-Output ("tables:      covered=" + $covered.Count + " excluded=" + $excluded.Count + " floating=" + $floating.Count + " / total " + $allTables.Count)
if ($floating.Count -gt 0) {
    Write-Output "FLOATING TABLES (route or exclude in BUSINESS_FLOWS.md):"
    $floating | ForEach-Object { Write-Output ("  " + $_) }
    $issues.Add('tables')
} else { Write-Output "FLOATING TABLES: NONE" }

# ---------- 2. EVENT-CODE COVERAGE ----------
$codeHits = Get-ChildItem -Path (@($bizRoots) + $apiRoot) -Recurse -Filter ([string](Cfg 'SourceFilePattern')) -ErrorAction SilentlyContinue |
    Select-String -Pattern ([string](Cfg 'EventCodeRegex')) -AllMatches
$codes = @($codeHits | ForEach-Object { $_.Matches } | ForEach-Object { $_.Groups[1].Value }) | Sort-Object -Unique
if ($codes.Count -eq 0 -and -not ($allowEmpty -contains 'events')) {
    Write-Output "EVENT-CODE SCAN FOUND 0 CANDIDATES (check SourceRoots / EventCodeRegex, or add 'events' to AllowEmptyChecks)"
    $issues.Add('events-empty')
}
$evMissing = @($codes | Where-Object { $events -notmatch ('\b' + [regex]::Escape([string]$_) + '\b') })

Write-Output ("event codes: source=" + $codes.Count + " missing-in-EVENTS=" + $evMissing.Count)
if ($evMissing.Count -gt 0) {
    Write-Output "EVENTS MISSING:"
    $evMissing | ForEach-Object { Write-Output ("  " + $_) }
    $issues.Add('events')
} else { Write-Output "EVENTS MISSING: NONE" }

# ---------- 3. JOB COVERAGE ----------
$jobDirList = @((Cfg 'JobDir') | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
$jobDirs = @()
if ($jobDirList.Count -gt 0) {
    $jobDirs = @($bizRoots | ForEach-Object { $r = $_; $jobDirList | ForEach-Object { Join-Path $r ([string]$_) } })
}
$existingJobDirs = @($jobDirs | Where-Object { Test-Path -LiteralPath $_ })
if ($existingJobDirs.Count -eq 0 -and -not ($allowEmpty -contains 'jobs')) {
    Write-Output ("JOB DIRECTORY MISSING: none of " + ($jobDirs -join ', '))
    $issues.Add('job-dir')
}
$jobClasses = @()
if ($existingJobDirs.Count -gt 0) {
    $jobClasses = @(Get-ChildItem -Path $existingJobDirs -Recurse -Filter ([string](Cfg 'JobFilePattern')) -ErrorAction SilentlyContinue |
        ForEach-Object { $_.BaseName })
}
if ($jobClasses.Count -eq 0 -and -not ($allowEmpty -contains 'jobs')) {
    Write-Output "JOB SCAN FOUND 0 CANDIDATES (check JobDir / JobFilePattern, or add 'jobs' to AllowEmptyChecks)"
    $issues.Add('jobs-empty')
}
$s6Parts = $arch -split ('(?m)^##\s*\d*\.?\s*' + $jobSectionRe)
if ($s6Parts.Count -lt 2) {
    Write-Output ("JOB SECTION MISSING: regex '" + $jobSectionRe + "'")
    $issues.Add('job-section')
    $s6 = ''
} else {
    $s6 = ($s6Parts[1] -split '(?m)^##\s')[0]
}
$s6Jobs = @([regex]::Matches($s6, '`([A-Za-z0-9]+Job)`') | ForEach-Object { $_.Groups[1].Value })
# normalize the class name to the form the panorama lists (project-supplied: e.g. drop the
# "_Job" infix so `Xxx_Job` compares against the listed `XxxJob`)
$jobShort = @($jobClasses | ForEach-Object { $_ -replace ([string](Cfg 'JobNameSuffixRegex')), ([string](Cfg 'JobNameSuffixReplacement')) })
$jobGap = @($jobShort | Where-Object { $_ -notin $s6Jobs })

Write-Output ("jobs:         classes=" + $jobClasses.Count + " unlisted-in-architecture=" + $jobGap.Count)
if ($jobGap.Count -gt 0) {
    Write-Output "JOBS UNLISTED:"
    $jobGap | ForEach-Object { Write-Output ("  " + $_) }
    $issues.Add('jobs')
} else { Write-Output "JOBS UNLISTED: NONE" }

# Handler-level coverage (optional): a project that configures JobHandlerRegex declares how
# handler names are spelled in source (e.g. '@XxlJob\("([^"]+)"\)'). Class-level checks above
# cannot see a handler added to an already-listed class, so this closes that false green.
$jobHandlerReRaw = if ($Cfg.ContainsKey('JobHandlerRegex')) { [string]$Cfg['JobHandlerRegex'] } else { '' }
if (-not [string]::IsNullOrWhiteSpace($jobHandlerReRaw)) {
    $jobHandlerRe = [regex]::new($jobHandlerReRaw)
    $jobHandlers = @(Get-ChildItem -Path $bizRoots -Recurse -Filter ([string](Cfg 'SourceFilePattern')) -ErrorAction SilentlyContinue |
        ForEach-Object {
            $text = [System.IO.File]::ReadAllText($_.FullName)
            foreach ($m in $jobHandlerRe.Matches($text)) { $m.Groups[1].Value }
        } | Sort-Object -Unique)
    if ($jobHandlers.Count -eq 0 -and -not ($allowEmpty -contains 'jobs')) {
        Write-Output "JOB HANDLER SCAN FOUND 0 CANDIDATES (check JobHandlerRegex, or add 'jobs' to AllowEmptyChecks)"
        $issues.Add('job-handlers-empty')
    }
    $s6Tokens = @([regex]::Matches($s6, '`([A-Za-z][A-Za-z0-9_]*)`') | ForEach-Object { $_.Groups[1].Value })
    $jobHandlerGap = @($jobHandlers | Where-Object { $_ -notin $s6Tokens })
    Write-Output ("job-handlers: declared=" + $jobHandlers.Count + " unlisted-in-architecture=" + $jobHandlerGap.Count)
    if ($jobHandlerGap.Count -gt 0) {
        Write-Output "JOB HANDLERS UNLISTED:"
        $jobHandlerGap | ForEach-Object { Write-Output ("  " + $_) }
        $issues.Add('job-handlers')
    } else { Write-Output "JOB HANDLERS UNLISTED: NONE" }
}

# ---------- 4. INBOUND FEIGN COVERAGE ----------
$apiClasses = @(Get-ChildItem -Path $apiRoot -Recurse -Filter ([string](Cfg 'ApiFilePattern')) -ErrorAction SilentlyContinue |
    ForEach-Object { $_.BaseName })
if ($apiClasses.Count -eq 0 -and -not ($allowEmpty -contains 'apis')) {
    Write-Output "API SCAN FOUND 0 CANDIDATES (check ApiRoot / ApiFilePattern, or add 'apis' to AllowEmptyChecks)"
    $issues.Add('apis-empty')
}
$s7Parts = $arch -split ('(?m)^##\s*\d*\.?\s*' + $apiSectionRe)
if ($s7Parts.Count -lt 2) {
    Write-Output ("API SECTION MISSING: regex '" + $apiSectionRe + "'")
    $issues.Add('api-section')
    $s7 = ''
} else {
    $s7 = ($s7Parts[1] -split '(?m)^##\s')[0]
}
$s7Apis = @([regex]::Matches($s7, '`([A-Za-z0-9]+Api(?:Impl)?)`') | ForEach-Object { $_.Groups[1].Value })
$apiGap = @($apiClasses | Where-Object { $_ -notin $s7Apis -and ($_ + 'Impl') -notin $s7Apis })

Write-Output ("feign-api:    interfaces=" + $apiClasses.Count + " unlisted-in-architecture=" + $apiGap.Count)
if ($apiGap.Count -gt 0) {
    Write-Output "APIS UNLISTED:"
    $apiGap | ForEach-Object { Write-Output ("  " + $_) }
    $issues.Add('feign')
} else { Write-Output "APIS UNLISTED: NONE" }


# ---------- 5-12. LEDGER, ANCHORS, CAP AND BASELINE (dot-sourced mechanism) ----------
. (Join-Path $PSScriptRoot 'kb-ledger.ps1')
# ---------- gate ----------
if ($issues.Count -gt 0) {
    Write-Output ("COVERAGE GAPS: " + ($issues -join ', '))
    exit 1
}
Write-Output "COVERAGE COMPLETE: NO GAPS"
