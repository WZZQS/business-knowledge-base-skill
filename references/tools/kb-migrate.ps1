# kb-migrate.ps1 - explicitly migrate a legacy/schema-2 state to schema 3.
# It always clears verifiedThrough. Use -All to audit all history from the root
# commit, or -From <commit> to trust an explicit exclusive boundary.
# Exit codes: 0 = migrated/already current; 1 = invalid state/arguments; 2 = branch gate.

param(
    [switch]$All,
    [string]$From = '',
    [string]$OnBranch = '',
    [string]$RepoRoot = '',
    [string]$Config = ''
)

. (Join-Path $PSScriptRoot 'kb-common.ps1')
$ctx = Initialize-KbContext -RepoRoot $RepoRoot -Config $Config -OnBranch $OnBranch
Assert-KbPreflight $ctx $PSScriptRoot -AllowUninitialized

if (($All -and $From) -or (-not $All -and -not $From)) {
    Write-Output "Usage: kb migrate -All | -From <exclusive-boundary-commit> -RepoRoot <repo>"
    exit 1
}

$headRaw = & git -C $ctx.Root rev-parse --verify HEAD 2>$null | Select-Object -First 1
$head = if ($headRaw) { ([string]$headRaw).Trim() } else { '' }
if (-not $head) {
    Write-Output ("MIGRATION FAILED: cannot resolve HEAD in " + $ctx.Root)
    exit 1
}
$statePath = Join-Path (Join-Path $ctx.Root ([string]$ctx.Cfg['KbRoot'])) ([string]$ctx.Cfg['StateDoc'])
$status = Get-KbStateStatus $statePath $head $ctx.Root
if (-not $status.Exists) {
    Write-Output ("STATE MISSING: " + $statePath + " - use kb init for a new state, or migrate an existing legacy/schema-2 state.")
    exit 1
}
if ($status.Valid) {
    Write-Output ("STATE ALREADY CURRENT: schema 3 at " + $statePath)
    exit 0
}
if ($status.NeedsMigration) {
    # Only a readable legacy/schema-2 state is eligible. Unknown/corrupt states
    # must not be overwritten by a migration.
} else {
    Write-Output ("STATE NOT MIGRATABLE: " + $statePath)
    foreach ($e in $status.Errors) { Write-Output ("  - " + $e) }
    exit 1
}

if ($All) {
    $shallowRaw = & git -C $ctx.Root rev-parse --is-shallow-repository 2>$null | Select-Object -First 1
    $isShallow = if ($shallowRaw) { ([string]$shallowRaw).Trim() } else { '' }
    if ($isShallow -ne 'false') {
        Write-Output "MIGRATION FAILED: -All requires complete history; this repository is shallow (fetch full history or use -From <exclusive-boundary-commit>)."
        exit 1
    }
    $roots = @(& git -C $ctx.Root rev-list --max-parents=0 HEAD 2>$null | Where-Object { ([string]$_).Trim().Length -gt 0 } | ForEach-Object { ([string]$_).Trim() } | Sort-Object -Unique)
    if ($roots.Count -ne 1) {
        Write-Output ("MIGRATION FAILED: -All needs exactly one root commit; found " + $roots.Count + ". Use -From <exclusive-boundary-commit>.")
        exit 1
    }
    $newScan = $roots[0]
    $newAudit = $newScan
    $include = $true
} else {
    $fromRaw = & git -C $ctx.Root rev-parse --verify --quiet ($From + '^{commit}') 2>$null | Select-Object -First 1
    $newScan = if ($fromRaw) { ([string]$fromRaw).Trim().ToLowerInvariant() } else { '' }
    if (-not $newScan -or $newScan -notmatch '^[0-9a-f]+$' -or -not (Test-KbCommitAncestor $ctx.Root $newScan $head)) {
        Write-Output ("MIGRATION FAILED: -From must resolve to a commit that is an ancestor of main HEAD: " + $From)
        exit 1
    }
    $newAudit = $newScan
    $include = $false
}

$today = Get-Date -Format 'yyyy-MM-dd'
$next = @{
    schemaVersion     = 3
    scanCursor        = $newScan
    verifiedThrough   = ''
    auditFrom         = $newAudit
    includeScanCursor = $include
    scanUpdatedAt     = $today
    verifiedAt        = ''
    note              = 'explicit migration; verifiedThrough cleared until reconcile passes'
}
$json = ($next | ConvertTo-Json) + "`r`n"
[System.IO.File]::WriteAllText($statePath, $json, (New-Object System.Text.UTF8Encoding($false)))
Write-Output ("STATE MIGRATED to schema 3: scanCursor=" + $newScan.Substring(0, 7) + " verifiedThrough=(none)")
Write-Output "NEXT: kb reconcile -RepoRoot <repo> (the full audit may report historical gaps)."
exit 0
