# kb-common.ps1 — shared context, config loading, branch gate and preflight for the KB tools.
# Dot-source this file. It defines functions only; it writes nothing.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Resolve-KbRepoRoot([string]$RepoRoot) {
    if ($RepoRoot) { return (Resolve-Path -LiteralPath $RepoRoot).Path }
    return (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
}

function Get-KbConfigPath([string]$Root, [string]$Config) {
    if ($Config) {
        # A relative override belongs to the repo being inspected, not to the
        # caller's current directory (which may be another repo entirely).
        if ([System.IO.Path]::IsPathRooted($Config)) { return [System.IO.Path]::GetFullPath($Config) }
        return [System.IO.Path]::GetFullPath((Join-Path $Root $Config))
    }
    # The convention is the KB-root copy (docs/conf is the default KbRoot), kept next to
    # the documents it describes. A repo-root copy is still honoured for existing repos;
    # having both is ambiguous, so refuse instead of silently picking one.
    $kbCopy   = Join-Path $Root 'docs/conf/kb-tools.config.psd1'
    $rootCopy = Join-Path $Root 'kb-tools.config.psd1'
    $hasKb    = Test-Path -LiteralPath $kbCopy
    $hasRoot  = Test-Path -LiteralPath $rootCopy
    if ($hasKb -and $hasRoot) {
        Write-Output ("CONFIG AMBIGUOUS: both " + $kbCopy + " and " + $rootCopy + " exist; keep one (the KB-root copy is the convention) or pass -Config <path>.")
        exit 1
    }
    if ($hasRoot) { return $rootCopy }
    return $kbCopy
}

function Import-KbConfig([string]$CfgPath) {
    if (-not (Test-Path -LiteralPath $CfgPath)) {
        Write-Output ("CONFIG MISSING: " + $CfgPath + " - this tool holds no project facts; the repo must supply them (PORTING.md lists the keys).")
        exit 1
    }
    # A failed Import-PowerShellDataFile is not catchable in PS 5.1: it writes an error record
    # and returns nothing. Silence it and test for $null.
    $cfg = Import-PowerShellDataFile -Path $CfgPath -ErrorAction SilentlyContinue
    if ($null -eq $cfg) {
        Write-Output ("CONFIG INVALID: " + $CfgPath + " is not readable as a PowerShell data file (one @{ ... } hashtable, UTF-8 with BOM).")
        exit 1
    }
    return $cfg
}

function Get-KbConfigValue($Cfg, [string]$Key, [string]$CfgPath) {
    if ($Cfg.ContainsKey($Key)) { return $Cfg[$Key] }
    Write-Output ("CONFIG INCOMPLETE: key '" + $Key + "' is missing from " + $CfgPath + ".")
    exit 1
}

function Test-KbCommitAncestor([string]$Root, [string]$Ancestor, [string]$Descendant) {
    if (-not $Ancestor -or -not $Descendant) { return $false }
    & git -C "$Root" merge-base --is-ancestor $Ancestor $Descendant 2>$null | Out-Null
    return ($LASTEXITCODE -eq 0)
}

function Get-KbMainRefs([string]$Root, [string]$KbBranch) {
    $refs = New-Object System.Collections.Generic.List[string]
    $localRef = 'refs/heads/' + $KbBranch
    & git -C "$Root" show-ref --verify --quiet $localRef 2>$null
    if ($LASTEXITCODE -eq 0) { $refs.Add($localRef) }
    $remotes = @(& git -C "$Root" remote 2>$null | Where-Object { $_.Trim().Length -gt 0 })
    foreach ($remote in $remotes) {
        $remoteRef = 'refs/remotes/' + $remote + '/' + $KbBranch
        & git -C "$Root" show-ref --verify --quiet $remoteRef 2>$null
        if ($LASTEXITCODE -eq 0 -and -not $refs.Contains($remoteRef)) { $refs.Add($remoteRef) }
    }
    return @($refs)
}

function Get-KbStateValue($Obj, [string]$Name) {
    if ($null -eq $Obj) { return '' }
    $prop = $Obj.PSObject.Properties[$Name]
    if ($null -eq $prop -or $null -eq $prop.Value) { return '' }
    return [string]$prop.Value
}

function Get-KbStateStatus([string]$StatePath, [string]$Head, [string]$Root) {
    $errors = New-Object System.Collections.Generic.List[string]
    $status = [pscustomobject]@{
        Path = $StatePath; Exists = $false; Valid = $false; NeedsMigration = $false
        Object = $null; SchemaVersion = 0; ScanCursor = ''; VerifiedThrough = ''
        AuditFrom = ''; IncludeScanCursor = $false; ScanUpdatedAt = ''; VerifiedAt = ''
        Errors = $errors
    }
    if (-not (Test-Path -LiteralPath $StatePath)) {
        $errors.Add("state file missing: " + $StatePath + " - run 'kb init -RepoRoot <repo>' first")
        return $status
    }
    $status.Exists = $true
    $obj = $null
    try {
        $raw = Get-Content -LiteralPath $StatePath -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($raw)) { throw 'empty file' }
        $obj = $raw | ConvertFrom-Json -ErrorAction Stop
    } catch {
        $errors.Add("state file invalid: " + $StatePath + " - " + $_.Exception.Message)
        return $status
    }
    if ($null -eq $obj -or $obj -is [array] -or $obj -isnot [pscustomobject]) {
        $errors.Add("state file invalid: root must be one JSON object")
        return $status
    }
    $status.Object = $obj
    $names = @($obj.PSObject.Properties.Name)
    if ($names -notcontains 'schemaVersion') {
        $status.NeedsMigration = $true
        $errors.Add("legacy state has no schemaVersion; run 'kb migrate' (expected schema 3)")
        return $status
    }
    $schema = 0
    if (-not [int]::TryParse((Get-KbStateValue $obj 'schemaVersion'), [ref]$schema)) {
        $errors.Add('state schemaVersion must be an integer')
        return $status
    }
    $status.SchemaVersion = $schema
    if ($schema -ne 3) {
        if ($schema -eq 2) { $status.NeedsMigration = $true }
        $errors.Add('state schemaVersion ' + $schema + ' is not supported (expected 3); run ''kb migrate''')
        return $status
    }
    foreach ($field in @('scanCursor','verifiedThrough','auditFrom','includeScanCursor','scanUpdatedAt','verifiedAt')) {
        if ($names -notcontains $field) { $errors.Add('state field missing: ' + $field) }
    }
    if ($errors.Count -gt 0 -or [string]::IsNullOrWhiteSpace($Head)) { return $status }
    $scan = Get-KbStateValue $obj 'scanCursor'
    $verified = Get-KbStateValue $obj 'verifiedThrough'
    $audit = Get-KbStateValue $obj 'auditFrom'
    $include = $obj.includeScanCursor
    $status.ScanCursor = $scan
    $status.VerifiedThrough = $verified
    $status.AuditFrom = $audit
    $status.IncludeScanCursor = [bool]$include
    $status.ScanUpdatedAt = Get-KbStateValue $obj 'scanUpdatedAt'
    $status.VerifiedAt = Get-KbStateValue $obj 'verifiedAt'
    $fullHex = '^[0-9a-f]{' + $Head.Length + '}$'
    foreach ($pair in @(@('scanCursor',$scan), @('auditFrom',$audit))) {
        if ($pair[1] -notmatch $fullHex) {
            $errors.Add($pair[0] + ' must be a full hexadecimal commit SHA')
        }
    }
    if ($verified -and $verified -notmatch $fullHex) {
        $errors.Add('verifiedThrough must be empty or a full hexadecimal commit SHA')
    }
    if ($include -isnot [bool]) { $errors.Add('includeScanCursor must be a JSON boolean') }
    if ($errors.Count -gt 0) { return $status }
    foreach ($pair in @(@('scanCursor',$scan), @('auditFrom',$audit))) {
        & git -C $Root rev-parse --verify --quiet ($pair[1] + '^{commit}') 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { $errors.Add($pair[0] + ' is not a commit in this repo'); continue }
        if (-not (Test-KbCommitAncestor $Root $pair[1] $Head)) {
            $errors.Add($pair[0] + ' is not an ancestor of main HEAD')
        }
    }
    if ($verified) {
        & git -C $Root rev-parse --verify --quiet ($verified + '^{commit}') 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { $errors.Add('verifiedThrough is not a commit in this repo') }
        elseif (-not (Test-KbCommitAncestor $Root $verified $Head)) {
            $errors.Add('verifiedThrough is not an ancestor of main HEAD')
        }
    }
    if ($errors.Count -eq 0 -and $verified -and -not (Test-KbCommitAncestor $Root $verified $scan)) {
        $errors.Add('verifiedThrough is not an ancestor of scanCursor')
    }
    if ($errors.Count -eq 0 -and -not (Test-KbCommitAncestor $Root $audit $scan)) {
        $errors.Add('auditFrom is not an ancestor of scanCursor')
    }
    if ($errors.Count -eq 0 -and $include -and $scan -ne $audit) {
        $errors.Add('includeScanCursor may only be true when scanCursor equals auditFrom')
    }
    if ($errors.Count -eq 0) { $status.Valid = $true }
    return $status
}

function Assert-KbBranch([string]$Root, [string]$KbBranch, [string]$OnBranch) {
    $detected = $null
    try {
        $detected = (& git -C "$Root" rev-parse --abbrev-ref HEAD 2>$null | Select-Object -First 1)
    } catch {
        $detected = $null
    }
    if (-not $detected) {
        Write-Output "BRANCH GATE: REFUSED — could not determine the checked-out branch (is -RepoRoot a git repository?)."
        exit 2
    }
    $detected = ([string]$detected).Trim()
    if ($detected -cne 'HEAD') {
        if ($OnBranch -and $OnBranch -cne $detected) {
            Write-Output ("BRANCH GATE: REFUSED — -OnBranch '" + $OnBranch + "' contradicts the checked-out branch '" + $detected + "'.")
            exit 2
        }
        if ($detected -cne $KbBranch) {
            Write-Output ("BRANCH GATE: REFUSED — branch=" + $detected + ", this tool runs on '" + $KbBranch + "' only.")
            Write-Output ("  Off '" + $KbBranch + "' the knowledge base is READ-ONLY: consult it, do not write it, do not run KB tooling (governance rules: branch gate).")
            exit 2
        }
        return $detected
    }
    if (-not $OnBranch) {
        Write-Output "BRANCH GATE: REFUSED — detached HEAD cannot be attributed to the configured main branch."
        exit 2
    }
    if ($OnBranch -cne $KbBranch) {
        Write-Output ("BRANCH GATE: REFUSED — branch=" + $OnBranch + ", this tool runs on '" + $KbBranch + "' only.")
        Write-Output ("  Off '" + $KbBranch + "' the knowledge base is READ-ONLY: consult it, do not write it, do not run KB tooling (governance rules: branch gate).")
        exit 2
    }
    # A detached checkout is common in CI.  Merely naming the main branch is
    # not proof: the commit HEAD must be reachable from that branch (local or
    # remote-tracking).  This closes the old -OnBranch escape hatch.
    $mainRefs = @(Get-KbMainRefs $Root $KbBranch)
    if ($mainRefs.Count -eq 0) {
        Write-Output ("BRANCH GATE: REFUSED — detached HEAD cannot be verified: no local or remote-tracking ref exists for '" + $KbBranch + "'.")
        exit 2
    }
    foreach ($mainRef in $mainRefs) {
        if (Test-KbCommitAncestor $Root 'HEAD' $mainRef) { return $KbBranch }
    }
    Write-Output ("BRANCH GATE: REFUSED — detached HEAD is not an ancestor of '" + $KbBranch + "' (checked: " + ($mainRefs -join ', ') + ").")
    exit 2
}

function Initialize-KbContext([string]$RepoRoot, [string]$Config, [string]$OnBranch) {
    $root = Resolve-KbRepoRoot $RepoRoot
    $cfgPath = Get-KbConfigPath $root $Config
    $cfg = Import-KbConfig $cfgPath
    $kbBranch = [string](Get-KbConfigValue $cfg 'MainBranch' $cfgPath)
    $curBranch = Assert-KbBranch $root $kbBranch $OnBranch
    return [pscustomobject]@{
        Root = $root
        ConfigPath = $cfgPath
        Cfg = $cfg
        KbBranch = $kbBranch
        CurrentBranch = $curBranch
    }
}

function Get-KbToolsVersionInfo {
    $p = Join-Path $PSScriptRoot 'kb-tools.version.psd1'
    if (-not (Test-Path -LiteralPath $p)) {
        Write-Output ("VERSION MISSING: " + $p)
        exit 1
    }
    $v = Import-PowerShellDataFile -Path $p -ErrorAction SilentlyContinue
    if ($null -eq $v) {
        Write-Output ("VERSION INVALID: " + $p)
        exit 1
    }
    return $v
}

function Get-KbRequiredTools {
    return @(
        'kb-common.ps1',
        'kb-init.ps1',
        'kb-migrate.ps1',
        'kb-preflight.ps1',
        'kb-ledger.ps1',
        'kb-tools.version.psd1',
        'check-md-style.ps1',
        'verify-knowledge-base.ps1',
        'reconcile-coverage.ps1',
        'check-single-source.ps1'
    )
}

function Get-KbKeyContract {
    return [pscustomobject]@{
        Required = @(
            'ConfigSchemaVersion', 'MainBranch', 'KbRoot', 'DomainDir', 'ScenarioDir',
            'FlowsDoc', 'EventsDoc', 'ChangesDoc', 'StateDoc', 'BaselineDoc', 'PanoramaDoc',
            'DomainListDoc', 'DomainListSection', 'StyleTargets', 'StyleFiles',
            'DomainSections', 'ScenarioSections', 'RetiredSectionRegex', 'RetiredFreshnessRegex', 'RetiredReviewerRegex',
            'SourceRoots', 'SourceFilePattern', 'TableScanRoot', 'TablePathFilter', 'TableNameRegex',
            'EventCodeRegex', 'EventCodeSamples', 'JobDir', 'JobFilePattern', 'JobNameSuffixRegex', 'JobNameSuffixReplacement',
            'ApiRoot', 'ApiFilePattern', 'NoLedgerNeedRegex', 'LedgerRowCap', 'MatrixFieldCap',
            'LedgerEffectVocab', 'PendingStatus', 'FedBackStatus',
            'MatrixSection', 'ExclusionSection', 'ProgressSection', 'JobSectionRegex', 'ApiSectionRegex'
        )
        Optional = @(
            'JobHandlerRegex', 'AllowEmptyChecks', 'SensitivePatternRegex',
            'SingleSourceMinLength', 'SingleSourceSimilarity', 'SingleSourceScope',
            'SingleSourceIgnoreRegex', 'SingleSourceIgnoreFiles', 'SingleSourceAllowPairs'
        )
        LayoutOnly = @('GovernanceDir', 'RegistryDir')
    }
}

function Test-KbText($Cfg, [string]$Key, $Errors) {
    if (-not $Cfg.ContainsKey($Key)) { return }
    if ([string]::IsNullOrWhiteSpace([string]$Cfg[$Key])) { [void]$Errors.Add($Key + ' is empty') }
}

function Test-KbInt($Cfg, [string]$Key, $Errors) {
    if (-not $Cfg.ContainsKey($Key)) { return }
    $n = 0
    if (-not [int]::TryParse([string]$Cfg[$Key], [ref]$n) -or $n -lt 1) {
        [void]$Errors.Add($Key + ' must be a positive integer')
    }
}

function Test-KbArray($Cfg, [string]$Key, $Errors, [switch]$AllowEmpty) {
    if (-not $Cfg.ContainsKey($Key)) { return }
    $a = @($Cfg[$Key])
    if ($a.Count -eq 0 -and -not $AllowEmpty) { [void]$Errors.Add($Key + ' must be a non-empty array') }
    foreach ($x in $a) {
        if ([string]::IsNullOrWhiteSpace([string]$x)) { [void]$Errors.Add($Key + ' contains an empty value'); break }
    }
}

function Test-KbRegex($Cfg, [string]$Key, $Errors, [switch]$AllowEmpty) {
    if (-not $Cfg.ContainsKey($Key)) { return }
    $v = [string]$Cfg[$Key]
    if ([string]::IsNullOrWhiteSpace($v)) {
        if (-not $AllowEmpty) { [void]$Errors.Add($Key + ' is empty; an empty regex disables the check') }
        return
    }
    try { $null = [regex]::new($v) } catch {
        [void]$Errors.Add($Key + ' is not a valid regex: ' + $_.Exception.Message)
    }
}

function Test-KbSectionRegex($Cfg, [string]$Key, $Errors) {
    if (-not $Cfg.ContainsKey($Key)) { return }
    $v = [string]$Cfg[$Key]
    if ([string]::IsNullOrWhiteSpace($v)) { [void]$Errors.Add($Key + ' is empty'); return }
    try { $null = [regex]::new('(?m)^##\s*\d*\.?\s*' + $v) } catch {
        [void]$Errors.Add($Key + ' is not a valid section regex: ' + $_.Exception.Message)
    }
}

function Get-KbPreflightErrors($Context) {
    $Cfg = $Context.Cfg
    $root = $Context.Root
    $contract = Get-KbKeyContract
    $errors = New-Object System.Collections.Generic.List[string]

    foreach ($k in $contract.Required) {
        if (-not $Cfg.ContainsKey($k)) { [void]$errors.Add('missing key: ' + $k) }
    }

    if ($Cfg.ContainsKey('ConfigSchemaVersion')) {
        $schema = 0
        if (-not [int]::TryParse([string]$Cfg['ConfigSchemaVersion'], [ref]$schema) -or $schema -lt 1) {
            [void]$errors.Add('ConfigSchemaVersion must be a positive integer')
        } else {
            $tools = Get-KbToolsVersionInfo
            if ($schema -ne [int]$tools.ConfigSchemaVersion) {
                [void]$errors.Add('ConfigSchemaVersion ' + $schema + ' does not match tools schema ' + $tools.ConfigSchemaVersion)
            }
        }
    }

    $allowEmpty = @()
    if ($Cfg.ContainsKey('AllowEmptyChecks')) {
        $allowEmpty = @($Cfg['AllowEmptyChecks'])
        foreach ($v in $allowEmpty) {
            if ($v -notin @('tables', 'events', 'jobs', 'apis')) {
                [void]$errors.Add('AllowEmptyChecks has unknown value: ' + $v)
            }
        }
    }

    foreach ($k in @('MainBranch', 'KbRoot', 'DomainDir', 'ScenarioDir', 'FlowsDoc', 'EventsDoc', 'ChangesDoc',
                     'StateDoc', 'BaselineDoc', 'PanoramaDoc', 'DomainListDoc', 'SourceFilePattern',
                     'TableScanRoot', 'JobFilePattern', 'ApiRoot', 'ApiFilePattern',
                     'PendingStatus', 'FedBackStatus', 'MatrixSection', 'ExclusionSection', 'ProgressSection')) {
        Test-KbText $Cfg $k $errors
    }
    foreach ($k in @('DomainListSection', 'DomainSections', 'ScenarioSections', 'LedgerRowCap', 'MatrixFieldCap')) {
        Test-KbInt $Cfg $k $errors
    }
    Test-KbArray $Cfg 'StyleTargets' $errors
    Test-KbArray $Cfg 'StyleFiles' $errors -AllowEmpty
    Test-KbArray $Cfg 'SourceRoots' $errors
    Test-KbArray $Cfg 'LedgerEffectVocab' $errors
    Test-KbArray $Cfg 'EventCodeSamples' $errors -AllowEmpty:($allowEmpty -contains 'events')
    Test-KbArray $Cfg 'JobDir' $errors -AllowEmpty:($allowEmpty -contains 'jobs')
    foreach ($k in @('TablePathFilter', 'TableNameRegex', 'EventCodeRegex', 'JobNameSuffixRegex', 'NoLedgerNeedRegex')) {
        Test-KbRegex $Cfg $k $errors
    }
    foreach ($k in @('RetiredSectionRegex', 'RetiredFreshnessRegex', 'RetiredReviewerRegex')) {
        Test-KbRegex $Cfg $k $errors -AllowEmpty
    }
    Test-KbSectionRegex $Cfg 'JobSectionRegex' $errors
    Test-KbSectionRegex $Cfg 'ApiSectionRegex' $errors
    if ($Cfg.ContainsKey('JobHandlerRegex')) { Test-KbRegex $Cfg 'JobHandlerRegex' $errors -AllowEmpty }
    if ($Cfg.ContainsKey('SensitivePatternRegex')) { Test-KbRegex $Cfg 'SensitivePatternRegex' $errors -AllowEmpty }
    if ($Cfg.ContainsKey('PendingStatus') -and $Cfg.ContainsKey('FedBackStatus')) {
        if ([string]$Cfg['PendingStatus'] -ceq [string]$Cfg['FedBackStatus']) {
            [void]$errors.Add('PendingStatus and FedBackStatus must differ')
        }
    }
    if ($Cfg.ContainsKey('SingleSourceMinLength')) { Test-KbInt $Cfg 'SingleSourceMinLength' $errors }
    if ($Cfg.ContainsKey('SingleSourceSimilarity')) {
        $ssv = [double]$Cfg['SingleSourceSimilarity']
        if ($ssv -lt 0 -or $ssv -gt 1) { [void]$errors.Add('SingleSourceSimilarity must be between 0 and 1') }
    }
    if ($Cfg.ContainsKey('SingleSourceIgnoreRegex')) { Test-KbRegex $Cfg 'SingleSourceIgnoreRegex' $errors -AllowEmpty }
    if ($Cfg.ContainsKey('SingleSourceScope')) { Test-KbArray $Cfg 'SingleSourceScope' $errors }
    if ($Cfg.ContainsKey('SingleSourceIgnoreFiles')) { Test-KbArray $Cfg 'SingleSourceIgnoreFiles' $errors -AllowEmpty }
    if ($Cfg.ContainsKey('SingleSourceAllowPairs')) { Test-KbArray $Cfg 'SingleSourceAllowPairs' $errors -AllowEmpty }

    if ($Cfg.ContainsKey('KbRoot')) {
        $p = Join-Path $root ([string]$Cfg['KbRoot'])
        if (-not (Test-Path -LiteralPath $p)) { [void]$errors.Add('KbRoot does not exist: ' + $p) }
    }
    $bizRoots = @()
    if ($Cfg.ContainsKey('SourceRoots')) {
        $bizRoots = @($Cfg['SourceRoots'] | ForEach-Object { Join-Path $root ([string]$_) })
        foreach ($r in $bizRoots) {
            if (-not (Test-Path -LiteralPath $r)) { [void]$errors.Add('SourceRoots entry does not exist: ' + $r) }
        }
    }
    foreach ($k in @('TableScanRoot', 'ApiRoot')) {
        if ($Cfg.ContainsKey($k)) {
            $p = Join-Path $root ([string]$Cfg[$k])
            if (-not (Test-Path -LiteralPath $p)) { [void]$errors.Add($k + ' does not exist: ' + $p) }
        }
    }
    if ($Cfg.ContainsKey('StyleTargets')) {
        foreach ($t in @($Cfg['StyleTargets'])) {
            $p = Join-Path $root ([string]$t)
            if (-not (Test-Path -LiteralPath $p)) { [void]$errors.Add('StyleTargets entry does not exist: ' + $p) }
        }
    }
    if (-not ($allowEmpty -contains 'jobs') -and $Cfg.ContainsKey('JobDir') -and $bizRoots.Count -gt 0) {
        $jobDirs = @($bizRoots | ForEach-Object { $r = $_; @($Cfg['JobDir']) | ForEach-Object { Join-Path $r ([string]$_) } })
        $existing = @($jobDirs | Where-Object { Test-Path -LiteralPath $_ })
        if ($existing.Count -eq 0) { [void]$errors.Add('JobDir has no existing directory under SourceRoots: ' + ($jobDirs -join ', ')) }
    }

    return @($errors)
}

function Assert-KbPreflight($Context, [string]$ToolsDir, [switch]$AllowUninitialized) {
    $errors = New-Object System.Collections.Generic.List[string]
    foreach ($t in Get-KbRequiredTools) {
        if (-not (Test-Path -LiteralPath (Join-Path $ToolsDir $t))) {
            [void]$errors.Add('missing tool: ' + $t)
        }
    }
    $cfgErrors = @(Get-KbPreflightErrors $Context)
    foreach ($e in $cfgErrors) { [void]$errors.Add($e) }
    if (-not $AllowUninitialized -and $errors.Count -eq 0) {
        $statePath = Join-Path (Join-Path $Context.Root ([string]$Context.Cfg['KbRoot'])) ([string]$Context.Cfg['StateDoc'])
        $head = (& git -C $Context.Root rev-parse HEAD 2>$null | Select-Object -First 1)
        $head = if ($head) { ([string]$head).Trim() } else { '' }
        $state = Get-KbStateStatus $statePath $head $Context.Root
        foreach ($e in $state.Errors) { [void]$errors.Add($e) }
    }
    if ($errors.Count -gt 0) {
        Write-Output "PREFLIGHT FAILED:"
        foreach ($e in $errors) { Write-Output ("  - " + $e) }
        exit 1
    }
}

function Invoke-KbPreflight($Context, [string]$ToolsDir) {
    Assert-KbPreflight $Context $ToolsDir
    $toolsVersion = Get-KbToolsVersionInfo
    Write-Output ("PREFLIGHT OK: tools=" + $toolsVersion.ToolsVersion + " · schema=" + $toolsVersion.ConfigSchemaVersion + " · repo=" + $Context.Root + " · branch=" + $Context.CurrentBranch + " · config=" + $Context.ConfigPath)
    exit 0
}
