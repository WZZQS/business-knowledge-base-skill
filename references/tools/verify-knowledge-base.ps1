# verify-knowledge-base.ps1 — automated self-check for a project's knowledge base
# Checks:
#   1. Every relative markdown link resolves to an existing file
#   2. business/ folders == the domain list in governance/protocol.md §2, PARSED from the
#      repo — the list is a project fact and lives in the repo only; this script carries the
#      parsing rule, not the list. Unparsable => loud gap (never a silent pass)
#   3. Spot samples of event codes exist in registry/EVENTS.md
#   4. DOC SCHEMA (protocol.md §3) — domain docs carry exactly six `##` sections,
#      scenarios exactly five; no retired `## 变更记录` / `## Change log` / `## Change
#      record` section and no `last updated` / `reviewer` header field anywhere
# Run:  powershell -File "$HOME\.claude\skills\business-knowledge-base\references\tools\verify-knowledge-base.ps1" -RepoRoot .
# A non-empty BROKEN LINKS list means manually fix the links (or mark an intended placeholder).
# Exit codes: 0 = clean · 1 = gap found (broken links / domain mismatch / missing event
#             codes / doc-schema violations) · 2 = refused (branch gate).
# BRANCH GATE (rules.md §3): runs on the repo's configured main branch only — off it the
# tool refuses (exit 2), because KB tooling is part of maintaining the KB, which is written
# there only.
# `-OnBranch <name>` overrides detection (for a detached HEAD).
# `-RepoRoot <path>` — which repo to check (the tools live outside any single repo, so this
# is how they are aimed at one). `-Config <path>` — the project-facts file; defaults to the
# KB root (<RepoRoot>/docs/conf/kb-tools.config.psd1), falling back to the repo root. Every
# git call is `git -C $root`, so the current working
# directory is irrelevant.
# Default root: derived from this script's own location — kept only so a copied-in copy works.

param([string]$OnBranch = '', [string]$RepoRoot = '', [string]$Config = '')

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
$Kb       = Join-Path $root ([string](Cfg 'KbRoot'))
$domDir   = Join-Path $Kb ([string](Cfg 'DomainDir'))
$scenDir  = Join-Path $Kb ([string](Cfg 'ScenarioDir'))
$protoDoc = Join-Path $Kb ([string](Cfg 'DomainListDoc'))
$eventsDoc = Join-Path $Kb ([string](Cfg 'EventsDoc'))
$broken = New-Object System.Collections.Generic.List[string]
$checked = 0
$issues = New-Object System.Collections.Generic.List[string]

# Markdown fences are examples, not document structure: blank them out before link,
# heading and retired-field scans. Line count is preserved so other checks stay aligned.
function Get-ProseText([string]$text) {
    $lines = $text -split "`r?`n"
    $inFence = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*(```|~~~)') { $inFence = -not $inFence; $lines[$i] = ''; continue }
        if ($inFence) { $lines[$i] = '' }
    }
    return ($lines -join "`n")
}

function Test-Link($baseDir, $target, $fromFile) {
    $target = $target.Trim()
    if ($target -match '^(http|https|mailto|tel):') { return }
    if ($target -match '^#') { return }
    if ($target -eq '') { return }
    # Markdown allows [x](path "title"); the title is not part of the path.
    $target = $target -replace '\s+["''].*$', ''
    if ($target -match '(^|/)xxx(\.md)?$') { return }  # template placeholder (e.g. scenarios/xxx.md)
    $pathPart = ($target -split '#')[0]
    if ($pathPart -match '[<>{}]') { return }  # placeholder with <> / {} markers
    if ($pathPart -eq '') { return }
    if ($pathPart.StartsWith('/')) { $full = Join-Path $root $pathPart.TrimStart('/') }
    else { $full = Join-Path $baseDir $pathPart }
    if (-not (Test-Path -LiteralPath $full)) {
        $broken.Add("$fromFile -> $target  (resolved: $full)")
    }
}

$files = @()
foreach ($t in (Cfg 'StyleTargets')) {
    $p = Join-Path $root $t
    if (Test-Path $p) { $files += Get-ChildItem -Path $p -Recurse -Filter *.md | ForEach-Object { $_.FullName } }
}
foreach ($extra in (Cfg 'StyleFiles')) {
    $p = Join-Path $root $extra
    if (Test-Path $p) { $files += $p }
}

foreach ($f in $files) {
    if (-not (Test-Path $f)) { continue }
    $text = Get-ProseText ([System.IO.File]::ReadAllText($f))
    $dir = Split-Path -Parent $f
    $rel = $f.Replace($root, '.')
    $mres = [regex]::Matches($text, '\]\(([^)]+)\)')
    foreach ($m in $mres) {
        $checked++
        Test-Link $dir $m.Groups[1].Value $rel
    }
}

Write-Output ("links checked: " + $checked)
if ($broken.Count -eq 0) { Write-Output "BROKEN LINKS: NONE" }
else { Write-Output "BROKEN LINKS:"; $broken | Sort-Object -Unique | ForEach-Object { Write-Output ("  " + $_) }; $issues.Add('broken-links') }

$ds = Get-ChildItem -LiteralPath $domDir -Directory | ForEach-Object { $_.Name } | Sort-Object
Write-Output ((Split-Path $domDir -Leaf) + "/ folders (" + $ds.Count + "): " + ($ds -join ', '))
# the domain list is read from the repo's own governance doc, never hardcoded here: a project
# fact must not be duplicated into a tool that another project reuses. An unparsable section
# is a GAP, not a pass — a silently skipped check would look exactly like a clean run.
$protoDocShort = [string](Cfg 'DomainListDoc')
$protoSec      = [string](Cfg 'DomainListSection')
$proto = Get-ProseText ([System.IO.File]::ReadAllText($protoDoc))
$s2    = ($proto -split ('(?m)^##\s*' + [regex]::Escape($protoSec) + '[.\s]'))[1]
if ($s2) { $s2 = ($s2 -split '(?m)^##\s')[0] }
# The domain list must be one backticked span (comma-separated) or the only backticked
# span in the section. Multiple single-token spans are ambiguous, never a guess.
$domainSpans = @()
if ($s2) { $domainSpans = @([regex]::Matches($s2, '`([^`]+)`') | ForEach-Object { $_.Groups[1].Value.Trim() } | Where-Object { $_.Length -gt 0 }) }
$listSpan = $domainSpans | Where-Object { $_ -match ',' } | Select-Object -First 1
$domainError = ''
if (-not $listSpan) {
    if ($domainSpans.Count -eq 1) { $listSpan = $domainSpans[0] }
    elseif ($domainSpans.Count -gt 1) { $domainError = 'DOMAIN LIST AMBIGUOUS: multiple backticked spans; use one comma-separated span (e.g. `alpha, beta`) or the only span in the section.' }
    else { $domainError = 'DOMAIN LIST UNPARSABLE: section carries no backticked domain list.' }
}
if ($domainError) {
    Write-Output ($domainError + ' (' + $protoDocShort + ' section ' + $protoSec + ')')
    $issues.Add('domains')
} else {
    $known = @($listSpan -split ',\s*' | ForEach-Object { $_.Trim() } | Where-Object { $_.Length -gt 0 })
    $missF = Compare-Object $known $ds
    if ($missF) { Write-Output ("DOMAIN MISMATCH (" + $protoDocShort + " lists " + $known.Count + ", the domain folder has " + $ds.Count + "): " + (($missF | ForEach-Object { $_.InputObject }) -join ', ')); $issues.Add('domains') } else { Write-Output ("domain list == domain folders: OK (" + $known.Count + ", parsed from " + $protoDocShort + ")") }
}

$ev = Get-ProseText ([System.IO.File]::ReadAllText($eventsDoc))
$missing = @()
foreach ($code in (Cfg 'EventCodeSamples')) {
    if ($ev -notmatch ('\b' + [regex]::Escape([string]$code) + '\b')) { $missing += $code }
}
if ($missing.Count -eq 0) { Write-Output "event-code spot samples: OK" } else { Write-Output ("EVENTS missing: " + ($missing -join ', ')); $issues.Add('events') }

# ---- 4. doc schema (protocol.md §3: domain 6 `##` sections, scenario 5; no retired sections/fields) ----
$schemaBad = @()
$needDom  = [int](Cfg 'DomainSections')
$needScen = [int](Cfg 'ScenarioSections')
foreach ($d in $ds) {
    $df = Join-Path $domDir (Join-Path $d 'README.md')
    if (-not (Test-Path -LiteralPath $df)) { $schemaBad += ("{0}/{1}: README.md MISSING" -f (Split-Path $domDir -Leaf), $d); continue }
    $dt = Get-ProseText ([System.IO.File]::ReadAllText($df))
    $heads = ([regex]::Matches($dt, '(?m)^##\s+\S')).Count
    if ($heads -ne $needDom) { $schemaBad += ("{0}/{1}: {2} '##' sections (expected {3})" -f (Split-Path $domDir -Leaf), $d, $heads, $needDom) }
}
$scen = @(Get-ChildItem -LiteralPath $scenDir -Filter *.md)
foreach ($s in $scen) {
    $st = Get-ProseText ([System.IO.File]::ReadAllText($s.FullName))
    $heads = ([regex]::Matches($st, '(?m)^##\s+\S')).Count
    if ($heads -ne $needScen) { $schemaBad += ("{0}/{1}: {2} '##' sections (expected {3})" -f (Split-Path $scenDir -Leaf), $s.Name, $heads, $needScen) }
}
# retired per-document history sections and freshness/reviewer fields, anywhere in the KB
$retSec = [string](Cfg 'RetiredSectionRegex')
$retFre = [string](Cfg 'RetiredFreshnessRegex')
$retRev = [string](Cfg 'RetiredReviewerRegex')
foreach ($f in @(Get-ChildItem -LiteralPath $Kb -Recurse -Filter *.md)) {
    $ft  = Get-ProseText ([System.IO.File]::ReadAllText($f.FullName))
    $rel = $f.FullName.Replace($root, '.')
    if ($retSec -and ($ft -match $retSec)) { $schemaBad += ("{0}: retired change-record section" -f $rel) }
    if ($retFre -and ($ft -match $retFre)) { $schemaBad += ("{0}: retired freshness field" -f $rel) }
    if ($retRev -and ($ft -match $retRev)) { $schemaBad += ("{0}: retired reviewer field" -f $rel) }
}
Write-Output ("doc schema:   violations=" + $schemaBad.Count + " / domain " + $ds.Count + " + scenarios " + $scen.Count)
if ($schemaBad.Count -gt 0) {
    Write-Output "DOC SCHEMA VIOLATIONS (governance protocol: document schema):"
    $schemaBad | ForEach-Object { Write-Output ("  " + $_) }
    $issues.Add('doc-schema')
}

# ---- 5. optional sensitive-data scan (hard limit 9: secrets/PII never enter the KB) ----
# Empty/absent = not configured; the tool says so instead of pretending the rule is enforced.
$sensPat = if ($Cfg.ContainsKey('SensitivePatternRegex')) { [string]$Cfg['SensitivePatternRegex'] } else { '' }
if ($sensPat.Trim().Length -gt 0) {
    $sensBad = @()
    foreach ($sf in @(Get-ChildItem -LiteralPath $Kb -Recurse -Filter *.md)) {
        $st = [System.IO.File]::ReadAllText($sf.FullName)
        $sm = [regex]::Match($st, $sensPat)
        if ($sm.Success) {
            $lineNo = ($st.Substring(0, $sm.Index) -split "`n").Count
            $rel    = $sf.FullName.Replace($root, '.')
            # Report location only — never echo the matched value into logs.
            $sensBad += ("{0}:{1}: matched SensitivePatternRegex" -f $rel, $lineNo)
        }
    }
    Write-Output ("sensitive:    matches=" + $sensBad.Count)
    if ($sensBad.Count -gt 0) {
        Write-Output "SENSITIVE DATA FOUND (hard limit 9: secrets/PII never enter the KB):"
        $sensBad | Select-Object -First 20 | ForEach-Object { Write-Output ("  " + $_) }
        $issues.Add('sensitive')
    }
} else {
    Write-Output "sensitive:    not configured (SensitivePatternRegex empty) — hard limit 9 is paper-only here"
}

# ---- gate: any gap fails the check (a printed-but-unflagged gap is a false green in CI) ----
if ($issues.Count -gt 0) {
    Write-Output ("VERIFY FAILED: " + ($issues -join ', '))
    exit 1
}
Write-Output "VERIFY CLEAN"
exit 0