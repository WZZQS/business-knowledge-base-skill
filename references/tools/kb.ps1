# kb.ps1 — one stable entry point for the KB tools
# Subcommands: init · migrate · preflight · verify · style · reconcile · single-source · contract · all
# Examples:
#   kb preflight -RepoRoot C:\work\repo
#   kb verify    -RepoRoot C:\work\repo
#   kb all       -RepoRoot C:\work\repo
# The launcher only dispatches; each subcommand keeps its own exit code (0/1/2).

param(
    [string]$Command = '',
    [string]$RepoRoot = '.',
    [string]$Config = '',
    [string]$OnBranch = '',
    [switch]$All,
    [string]$From = ''
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

if ($Command -eq 'version' -or $Command -eq '--version') {
    . (Join-Path $PSScriptRoot 'kb-common.ps1')
    $v = Get-KbToolsVersionInfo
    Write-Output ("business-knowledge-base tools " + $v.ToolsVersion + " · config schema " + $v.ConfigSchemaVersion + " · released " + $v.Released)
    exit 0
}

$map = @{
    'init'         = 'kb-init.ps1'
    'migrate'      = 'kb-migrate.ps1'
    'preflight'    = 'kb-preflight.ps1'
    'verify'       = 'verify-knowledge-base.ps1'
    'style'        = 'check-md-style.ps1'
    'reconcile'    = 'reconcile-coverage.ps1'
    'single-source' = 'check-single-source.ps1'
    'contract'     = 'check-tool-contract.ps1'
}
$valid = @($map.Keys + 'all' + 'version')
if (-not $Command -or $valid -notcontains $Command) {
    Write-Output ("Usage: kb <" + (($valid | Sort-Object) -join '|') + "> [-RepoRoot <path>] [-Config <path>] [-OnBranch <name>] (migrate: -All | -From <commit>)")
    exit 1
}

$exe = if ($env:OS -eq 'Windows_NT') { 'powershell' } else { 'pwsh' }

function Invoke-KbTool([string]$Name) {
    $script = Join-Path $PSScriptRoot $map[$Name]
    $argv = @('-NoProfile', '-File', $script)
    if ($Name -ne 'contract') {
        $argv += @('-RepoRoot', $RepoRoot)
        if ($Config) { $argv += @('-Config', $Config) }
        if ($OnBranch) { $argv += @('-OnBranch', $OnBranch) }
        if ($Name -eq 'migrate') {
            if ($All) { $argv += '-All' }
            if ($From) { $argv += @('-From', $From) }
        }
    }
    $childOutput = & $exe @argv
    $code = $LASTEXITCODE
    $childOutput | Out-Host
    return $code
}

if ($Command -eq 'all') {
    $order = @('contract', 'preflight', 'style', 'verify', 'reconcile', 'single-source')
    foreach ($c in $order) {
        Write-Output ("=== kb " + $c + " ===")
        $code = Invoke-KbTool $c
        if ($code -ne 0) {
            Write-Output ("STOPPED at 'kb " + $c + "' (exit " + $code + ")")
            exit $code
        }
    }
    Write-Output "ALL KB CHECKS PASSED"
    exit 0
}

$code = Invoke-KbTool $Command
exit $code
