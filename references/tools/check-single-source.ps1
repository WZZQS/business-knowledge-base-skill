# check-single-source.ps1 — detect duplicated substantive content across knowledge-base files
# Checks:
#   1. EXACT — the same normalized paragraph / table data row appears in >=2 different files.
#   2. NEAR  — character 3-gram Jaccard >= SingleSourceSimilarity between different files.
# Ignored: fenced code, headings, table headers/separators, short units, pointer lines
# (`>` blockquotes, pure links), ledger/baseline files, and units matching
# SingleSourceIgnoreRegex. SingleSourceAllowPairs entries "fileA|fileB" (case-insensitive,
# `*` wildcards allowed) suppress intentional mirrors.
# Exit codes: 0 = clean · 1 = duplicates found (incl. a config gap) · 2 = refused (branch gate).
# Run: powershell -File "<skill>\references\tools\check-single-source.ps1" -RepoRoot .
#      `-OnBranch <name>` overrides branch detection (for a detached HEAD).
# `-RepoRoot <path>` / `-Config <path>` — same contract as the other tools.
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
# ---------- policy (optional keys; defaults are tool policy, not project facts) ----------
$minLen = 40
if ($Cfg.ContainsKey('SingleSourceMinLength')) { $minLen = [int]$Cfg['SingleSourceMinLength'] }
if ($minLen -lt 1) { Write-Output "CONFIG INVALID: SingleSourceMinLength must be a positive integer."; exit 1 }

$sim = 0.6
if ($Cfg.ContainsKey('SingleSourceSimilarity')) { $sim = [double]$Cfg['SingleSourceSimilarity'] }
if ($sim -lt 0 -or $sim -gt 1) { Write-Output "CONFIG INVALID: SingleSourceSimilarity must be between 0 and 1."; exit 1 }

$ignoreRe = ''
if ($Cfg.ContainsKey('SingleSourceIgnoreRegex')) { $ignoreRe = [string]$Cfg['SingleSourceIgnoreRegex'] }
if ($ignoreRe.Trim().Length -gt 0) {
    try { $null = [regex]::new($ignoreRe) } catch {
        Write-Output ("CONFIG INVALID: SingleSourceIgnoreRegex is not a valid regex: " + $_.Exception.Message)
        exit 1
    }
}

$scope = @()
if ($Cfg.ContainsKey('SingleSourceScope')) { $scope = @($Cfg['SingleSourceScope']) }
else { $scope = @([string](Cfg 'KbRoot')) }
if ($scope.Count -eq 0) { Write-Output "CONFIG INVALID: SingleSourceScope must not be empty."; exit 1 }

$allowPairs = @()
if ($Cfg.ContainsKey('SingleSourceAllowPairs')) { $allowPairs = @($Cfg['SingleSourceAllowPairs']) }

$ignoreFiles = @('*CHANGES.md', '*KB_CHANGES.md', '*KB_BASELINE.md')
if ($Cfg.ContainsKey('SingleSourceIgnoreFiles')) { $ignoreFiles = @($Cfg['SingleSourceIgnoreFiles']) }

# ---------- helpers ----------
function Rel([string]$p) {
    $r = $p.Replace($root, '').TrimStart('\', '/').Replace('\', '/')
    return $r
}
function Is-IgnoredFile([string]$rel) {
    foreach ($pat in $ignoreFiles) {
        $p = ([string]$pat).Replace('\', '/')
        if ($rel -like $p) { return $true }
    }
    return $false
}
function Test-AllowedPair([string]$a, [string]$b) {
    foreach ($pat in $allowPairs) {
        $p = ([string]$pat).Replace('\', '/')
        if (($a + '|' + $b) -like $p -or ($b + '|' + $a) -like $p) { return $true }
    }
    return $false
}
function Normalize([string]$s) {
    $s = $s -replace '[*_`\[\]()>#]', '' -replace '\s+', ' '
    return $s.Trim().ToLowerInvariant()
}
function Shingles([string]$s) {
    $set = New-Object 'System.Collections.Generic.HashSet[string]'
    for ($i = 0; $i -le $s.Length - 3; $i++) { [void]$set.Add($s.Substring($i, 3)) }
    return ,$set
}

$script:units = New-Object System.Collections.Generic.List[object]
function Add-Unit([string]$file, [int]$start, [string[]]$lines) {
    if ($null -eq $lines -or $lines.Count -eq 0) { return }
    $text = ($lines -join ' ').Trim()
    if ($text.Length -eq 0) { return }
    if ($text -match '^#') { return }
    if ($text -match '^\|[\s:\-|]+\|$') { return }
    if ($text -match '^>') { return }
    if ($text -match '^\[[^\]]+\]\([^\)]+\)$') { return }
    if ($ignoreRe -and ($text -match $ignoreRe)) { return }
    $n = Normalize $text
    if ($n.Length -lt $minLen) { return }
    $script:units.Add([pscustomobject]@{
        File = $file; Line = $start; Text = $text; Norm = $n; Sh = (Shingles $n)
    })
}

# ---------- collect units ----------
$files = @()
foreach ($s in $scope) {
    $p = Join-Path $root ([string]$s)
    if (-not (Test-Path -LiteralPath $p)) {
        Write-Output ("SCOPE MISSING: " + $p)
        exit 1
    }
    $files += Get-ChildItem -LiteralPath $p -Recurse -Filter *.md -File | ForEach-Object { $_.FullName }
}
$files = @($files | Sort-Object -Unique)
if ($files.Count -eq 0) {
    Write-Output "SINGLE SOURCE: 0 FILES (check SingleSourceScope)"
    exit 1
}

$scannedFiles = 0
foreach ($f in $files) {
    $rel = Rel $f
    if (Is-IgnoredFile $rel) { continue }
    $scannedFiles++
    $lines = @(Get-Content -LiteralPath $f -Encoding UTF8)
    $inFence = $false
    $block = @()
    $blockStart = 0
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*(```|~~~)') {
            if ($block.Count -gt 0) { Add-Unit $rel $blockStart $block; $block = @() }
            $inFence = -not $inFence
            continue
        }
        if ($inFence) { continue }
        if ($line.Trim().Length -eq 0) {
            if ($block.Count -gt 0) { Add-Unit $rel $blockStart $block; $block = @() }
            continue
        }
        if ($line -match '^#{1,6}\s') {
            if ($block.Count -gt 0) { Add-Unit $rel $blockStart $block; $block = @() }
            continue
        }
        if ($line -match '^\|') {
            if ($block.Count -gt 0) { Add-Unit $rel $blockStart $block; $block = @() }
            $next = if ($i + 1 -lt $lines.Count) { $lines[$i + 1] } else { '' }
            if ($next -match '^\|[\s:\-|]+\|$') { continue }  # table header
            Add-Unit $rel ($i + 1) @($line.Trim())
            continue
        }
        if ($block.Count -eq 0) { $blockStart = $i + 1 }
        $block += $line.Trim()
    }
    if ($block.Count -gt 0) { Add-Unit $rel $blockStart $block }
}

if ($script:units.Count -eq 0) {
    Write-Output ("SINGLE SOURCE: CLEAN (files=" + $scannedFiles + " units=0)")
    exit 0
}

# ---------- inverted index + pair scan ----------
$index = @{}
for ($i = 0; $i -lt $script:units.Count; $i++) {
    foreach ($sh in $script:units[$i].Sh) {
        if (-not $index.ContainsKey($sh)) { $index[$sh] = New-Object System.Collections.Generic.List[int] }
        $index[$sh].Add($i)
    }
}

$findings = New-Object System.Collections.Generic.List[object]
$allowedCount = 0
for ($i = 0; $i -lt $script:units.Count; $i++) {
    $ui = $script:units[$i]
    $counts = @{}
    foreach ($sh in $ui.Sh) {
        foreach ($j in $index[$sh]) {
            if ($j -le $i) { continue }
            $uj = $script:units[$j]
            if ($uj.File -eq $ui.File) { continue }
            $minSize = [Math]::Min($ui.Sh.Count, $uj.Sh.Count)
            if ($minSize -eq 0) { continue }
            if ($counts.ContainsKey($j)) { $counts[$j]++ } else { $counts[$j] = 1 }
        }
    }
    foreach ($j in $counts.Keys) {
        $uj = $script:units[$j]
        $minSize = [Math]::Min($ui.Sh.Count, $uj.Sh.Count)
        if ($counts[$j] -lt ($sim * $minSize)) { continue }
        $union = $ui.Sh.Count + $uj.Sh.Count - $counts[$j]
        if ($union -eq 0) { continue }
        $jaccard = [double]$counts[$j] / $union
        if ($jaccard -lt $sim) { continue }
        if (Test-AllowedPair $ui.File $uj.File) { $allowedCount++; continue }
        $kind = if ($ui.Norm -ceq $uj.Norm) { 'EXACT' } else { 'NEAR' }
        $findings.Add([pscustomobject]@{
            Kind = $kind; Similarity = $jaccard; A = $ui; B = $uj
        })
    }
}

$findings = @($findings | Sort-Object Similarity -Descending)
Write-Output ("files scanned: " + $scannedFiles + " · units: " + $script:units.Count + " · findings: " + $findings.Count + " · allowed: " + $allowedCount)
if ($findings.Count -eq 0) {
    Write-Output "SINGLE SOURCE: CLEAN"
    exit 0
}

Write-Output "DUPLICATED CONTENT (same substance in more than one file):"
$shown = 0
foreach ($f in $findings) {
    if ($shown -ge 50) { break }
    $shown++
    $preview = $f.A.Text
    if ($preview.Length -gt 120) { $preview = $preview.Substring(0, 120) + '...' }
    if ($f.Kind -eq 'EXACT') {
        Write-Output ("  EXACT  " + $f.A.File + ":" + $f.A.Line + " == " + $f.B.File + ":" + $f.B.Line)
    } else {
        Write-Output ("  NEAR   " + ("{0:N2}" -f $f.Similarity) + " " + $f.A.File + ":" + $f.A.Line + " ~ " + $f.B.File + ":" + $f.B.Line)
    }
    Write-Output ("         " + $preview)
}
if ($findings.Count -gt $shown) { Write-Output ("  ... (" + ($findings.Count - $shown) + " more)") }
Write-Output "SINGLE SOURCE: DUPLICATES FOUND"
exit 1