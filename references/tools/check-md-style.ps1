# check-md-style.ps1 — markdownlint-style normalization for the knowledge base
# Fixes (idempotent):
#   1. Heading spacing: blank line after a heading directly followed by content
#      (partial MD022 — the "blank line before" half is not implemented)
#   2. MD047  single trailing newline at end of file
# Scope note: list/table spacing (MD032/MD058) is NOT normalized by this script;
# fenced code blocks are left untouched.
# Run:  powershell -File "<skill>\references\tools\check-md-style.ps1" -RepoRoot .
# Scope: whatever the repo's kb-tools.config.psd1 lists (StyleTargets / StyleFiles) —
#        this tool holds no project facts of its own.
# Exit codes: 0 = already clean · 1 = files were rewritten (entry state was NOT clean —
#             review/commit the fixes and re-run), or the config is missing/incomplete ·
#             2 = refused (branch gate).
# BRANCH GATE (rules.md §3): runs on the repo's configured main branch only — off it the
# tool refuses (exit 2), because this tool REWRITES files and the KB is written there only.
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
Assert-KbPreflight $ctx $PSScriptRoot
function Cfg([string]$key) {
    if ($Cfg.ContainsKey($key)) { return $Cfg[$key] }
    Write-Output ("CONFIG INCOMPLETE: key '" + $key + "' is missing from " + $cfgPath + ".")
    exit 1
}
$files = @()
foreach ($t in (Cfg 'StyleTargets')) {
    $p = Join-Path $root $t
    if (-not (Test-Path $p)) {
        Write-Output ("STYLE TARGET MISSING: " + $p)
        exit 1
    }
    $files += Get-ChildItem -Path $p -Recurse -Filter *.md | ForEach-Object { $_.FullName }
}
foreach ($extra in (Cfg 'StyleFiles')) {
    $p = Join-Path $root $extra
    if (Test-Path $p) { $files += $p }
    else { Write-Output ("STYLE FILE MISSING (ignored): " + $p) }
}
if ($files.Count -eq 0) {
    Write-Output "STYLE SCANNED 0 FILES: check StyleTargets / StyleFiles"
    exit 1
}

$changed = 0
foreach ($f in $files) {
    $text = [System.IO.File]::ReadAllText($f)
    $origBytes = [System.IO.File]::ReadAllBytes($f)
    $hadBom = ($origBytes.Length -ge 3 -and $origBytes[0] -eq 239 -and $origBytes[1] -eq 187 -and $origBytes[2] -eq 191)
    if ([string]::IsNullOrEmpty($text)) { continue }
    $crlf = $text.Contains("`r`n")
    $sep = if ($crlf) { "`r`n" } else { "`n" }
    $lines = $text -split "`r?`n"

    $out = New-Object System.Collections.Generic.List[string]
    $inFence = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $out.Add($lines[$i])
        if ($lines[$i] -match '^\s*(```|~~~)') { $inFence = -not $inFence; continue }
        if ($inFence) { continue }
        $isHeading = $lines[$i] -match '^#{1,6}\s\S'
        if ($isHeading) {
            $next = if ($i + 1 -lt $lines.Count) { $lines[$i + 1] } else { '' }
            $nextIsBlank = ($next -match '^[ \t]*$')
            $nextIsHeading = ($next -match '^#{1,6}\s')
            if (-not $nextIsBlank -and -not $nextIsHeading) { $out.Add('') }
        }
    }
    $newText = ($out -join $sep).TrimEnd("`r", "`n") + $sep
    if ($newText -ne $text) {
        [System.IO.File]::WriteAllText($f, $newText, (New-Object System.Text.UTF8Encoding($hadBom)))
        $changed++
        Write-Output ("fixed: " + $f.Replace($root, '.'))
    }
}
Write-Output ("scanned: " + $files.Count + " | fixed: " + $changed)
if ($changed -gt 0) {
    # Fail loud: "I rewrote your files" is NOT a clean pass — CI must see non-zero, then
    # the fixes get reviewed/committed and the re-run comes back clean (exit 0).
    Write-Output "STYLE NOT CLEAN: files rewritten - review, commit, re-run (expect fixed: 0)."
    exit 1
}
exit 0
