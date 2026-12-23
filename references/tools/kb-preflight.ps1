# kb-preflight.ps1 — prove tools, config, strict schema-3 state and branch are ready before any KB write
# Exit codes: 0 = ready · 1 = tool/config gap · 2 = refused (branch gate).
# Run: powershell -File "<skill>\references\tools\kb-preflight.ps1" -RepoRoot .
#      This script reads config/paths and strictly validates state; it reads no KB documents and writes nothing.

param([string]$OnBranch = '', [string]$RepoRoot = '', [string]$Config = '')

. (Join-Path $PSScriptRoot 'kb-common.ps1')
$ctx = Initialize-KbContext -RepoRoot $RepoRoot -Config $Config -OnBranch $OnBranch
Invoke-KbPreflight -Context $ctx -ToolsDir $PSScriptRoot
