# kb-init.ps1 - initialize the schema-3 reconciliation state for a KB that has none.
# This never marks the KB verified: kb reconcile must pass before verifiedThrough is set.
# Exit codes: 0 = initialized or already present; 1 = config/git/write gap; 2 = branch gate.
# Run: powershell -File "<skill>\references\tools\kb-init.ps1" -RepoRoot .

param([string]$OnBranch = '', [string]$RepoRoot = '', [string]$Config = '')

. (Join-Path $PSScriptRoot 'kb-common.ps1')
$ctx = Initialize-KbContext -RepoRoot $RepoRoot -Config $Config -OnBranch $OnBranch
Assert-KbPreflight $ctx $PSScriptRoot -AllowUninitialized

$kbRoot = Join-Path $ctx.Root ([string]$ctx.Cfg['KbRoot'])
$stateRel = [string]$ctx.Cfg['StateDoc']
$statePath = Join-Path $kbRoot $stateRel
$head = & git -C $ctx.Root rev-parse --verify HEAD 2>$null | Select-Object -First 1
if ([string]::IsNullOrWhiteSpace([string]$head)) {
    Write-Output ("KB INIT FAILED: cannot resolve HEAD in " + $ctx.Root)
    exit 1
}
$head = ([string]$head).Trim()
$stateStatus = Get-KbStateStatus $statePath $head $ctx.Root
if ($stateStatus.Exists) {
    if ($stateStatus.Valid) {
        Write-Output ("STATE EXISTS: " + $statePath + " - current schema 3 state left unchanged.")
        exit 0
    }
    Write-Output ("STATE NOT CURRENT: " + $statePath + " - not overwritten.")
    foreach ($e in $stateStatus.Errors) { Write-Output ("  - " + $e) }
    exit 1
}

$stateDir = Split-Path -Parent $statePath
if (-not (Test-Path -LiteralPath $stateDir)) {
    Write-Output ("STATE DIRECTORY MISSING: " + $stateDir)
    exit 1
}

$today = Get-Date -Format 'yyyy-MM-dd'
$state = @{
    schemaVersion   = 3
    scanCursor      = $head
    verifiedThrough = ''
    auditFrom       = $head
    includeScanCursor = $false
    scanUpdatedAt   = $today
    verifiedAt      = ''
    note            = 'scanCursor/auditFrom = initial boundary; verifiedThrough is established by a full reconcile'
}
$json = ($state | ConvertTo-Json) + "`r`n"
[System.IO.File]::WriteAllText($statePath, $json, (New-Object System.Text.UTF8Encoding($false)))
Write-Output ("KB STATE INITIALIZED: scanCursor=" + $head.Substring(0, 7) + " verifiedThrough=(none) -> " + $stateRel)
Write-Output "NEXT: kb reconcile -RepoRoot <repo> (it must pass before the KB has a verified baseline)."
exit 0
