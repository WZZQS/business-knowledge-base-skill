# check-tool-contract.ps1 — keep the config template, PORTING key table and preflight list aligned
# This is a skill-maintainer test. It does not need a repo, a config, or a branch.
# Exit codes: 0 = contract aligned · 1 = mismatch.
# Run: powershell -File "<skill>\references\tools\check-tool-contract.ps1"

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'kb-common.ps1')

$templatePath = Join-Path $PSScriptRoot 'kb-tools.config.template.psd1'
$portingPath  = Join-Path $PSScriptRoot 'PORTING.md'
$template = Import-PowerShellDataFile -Path $templatePath -ErrorAction SilentlyContinue
if ($null -eq $template) {
    Write-Output ("CONTRACT FAILED: cannot parse " + $templatePath)
    exit 1
}

$templateKeys = @($template.Keys)
# Keys deliberately shown commented in the template (e.g. SingleSourceScope) still count.
foreach ($line in (Get-Content -LiteralPath $templatePath -Encoding UTF8)) {
    if ($line -match '^\s*#\s*([A-Z][A-Za-z0-9]+)\s*=') { $templateKeys += $Matches[1] }
}
$templateKeys = @($templateKeys | Sort-Object -Unique)

$portingKeys = @()
$inTable = $false
foreach ($line in (Get-Content -LiteralPath $portingPath -Encoding UTF8)) {
    if ($line -match '^###\s*键清单') { $inTable = $true; continue }
    if ($inTable -and $line -match '^##\s') { break }
    if ($inTable) {
        foreach ($m in [regex]::Matches($line, '`([A-Z][A-Za-z0-9]+)`')) { $portingKeys += $m.Groups[1].Value }
    }
}
$portingKeys = @($portingKeys | Sort-Object -Unique)

$contract = Get-KbKeyContract
$contractKeys = @(($contract.Required + $contract.Optional + $contract.LayoutOnly) | Sort-Object -Unique)

$missingInPorting = @($templateKeys | Where-Object { $_ -notin $portingKeys })
$extraInPorting   = @($portingKeys | Where-Object { $_ -notin $templateKeys })
$missingInContract = @($templateKeys | Where-Object { $_ -notin $contractKeys })
$missingInTemplate = @($contractKeys | Where-Object { $_ -notin $templateKeys })

$failed = @()
$versionInfo = Get-KbToolsVersionInfo
foreach ($t in Get-KbRequiredTools) {
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $t))) { $failed += ('required tool missing: ' + $t) }
}
if ([string]$versionInfo.ToolsVersion -notmatch '^\d+\.\d+\.\d+$') {
    $failed += ('ToolsVersion is not semver: ' + $versionInfo.ToolsVersion)
}
if ([int]$versionInfo.ConfigSchemaVersion -lt 1) {
    $failed += 'ConfigSchemaVersion must be a positive integer'
}
function Get-SkillVersion([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $t = Get-Content -Raw -LiteralPath $path
    if ($t -match '(?m)^version:\s*(\S+)') { return $Matches[1] }
    return $null
}
$producerSkill = Join-Path $PSScriptRoot '..\..\SKILL.md'
$consumerSkill = Join-Path $PSScriptRoot '..\..\..\using-business-knowledge-base\SKILL.md'
$producerVersion = Get-SkillVersion $producerSkill
$consumerVersion = Get-SkillVersion $consumerSkill
if ($producerVersion -ne [string]$versionInfo.ToolsVersion) {
    $failed += ('producer skill version ' + $producerVersion + ' != tools ' + $versionInfo.ToolsVersion)
}
if ($consumerVersion -ne [string]$versionInfo.ToolsVersion) {
    $failed += ('consumer skill version ' + $consumerVersion + ' != tools ' + $versionInfo.ToolsVersion)
}
if ($missingInPorting.Count -gt 0) { $failed += ('template keys missing from PORTING: ' + ($missingInPorting -join ', ')) }
if ($extraInPorting.Count -gt 0)   { $failed += ('PORTING keys missing from template: ' + ($extraInPorting -join ', ')) }
if ($missingInContract.Count -gt 0){ $failed += ('template keys missing from preflight contract: ' + ($missingInContract -join ', ')) }
if ($missingInTemplate.Count -gt 0){ $failed += ('preflight keys missing from template: ' + ($missingInTemplate -join ', ')) }

if ($failed.Count -gt 0) {
    Write-Output "CONTRACT FAILED:"
    foreach ($f in $failed) { Write-Output ("  - " + $f) }
    exit 1
}
Write-Output ("CONTRACT OK: template=" + $templateKeys.Count + " · PORTING=" + $portingKeys.Count + " · preflight=" + $contractKeys.Count + " · tools=" + $versionInfo.ToolsVersion + " · schema=" + $versionInfo.ConfigSchemaVersion + " · consumer=" + $consumerVersion)
exit 0
