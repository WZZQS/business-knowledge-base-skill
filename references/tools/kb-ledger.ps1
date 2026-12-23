# kb-ledger.ps1 — ledger, anchor, cap and baseline checks.
# Dot-sourced by reconcile-coverage.ps1; it uses the caller's $issues list and does not exit.

# ---------- 5. COMMIT BACKLOG (ledger vs main-branch commits, commit-anchored) ----------
# The state has two independent facts:
#   scanCursor      = how far commit inspection has progressed;
#   verifiedThrough = the last commit for which the FULL gate passed.
# Only the latter is a knowledge baseline. A pending row or another failed check may
# advance scanCursor, but must never make KB_BASELINE claim that knowledge reflects HEAD.
$stateRel  = [string](Cfg 'StateDoc')
$statePath = Join-Path $Kb $stateRel
$ledger    = Read-Text (Join-Path $Kb ([string](Cfg 'ChangesDoc')))
$headFull = (& git -C "$root" rev-parse HEAD 2>$null | Select-Object -First 1)
$headFull = if ($headFull) { ([string]$headFull).Trim() } else { '' }
$state = Get-KbStateStatus $statePath $headFull $root
$scanCursor = $state.ScanCursor
$verifiedThrough = $state.VerifiedThrough
$auditFrom = $state.AuditFrom
$includeScanCursor = $state.IncludeScanCursor
$newScanCursor = $scanCursor
$newVerifiedThrough = $verifiedThrough
$newAuditFrom = $auditFrom
$newIncludeScanCursor = $includeScanCursor
$newScanAt = $state.ScanUpdatedAt
$newVerifiedAt = $state.VerifiedAt
$scanValid = [bool]$state.Valid
$verifiedValid = ([bool]$state.Valid -and [bool]$verifiedThrough)
$ledgerGap = @()
$kbSelfCommits = @()
if (-not $state.Valid) {
    Write-Output "ledger-commit:  STATE GATE BLOCKED - state must be migrated/corrected before reconciliation."
    foreach ($e in $state.Errors) { Write-Output ("  - " + $e) }
    $issues.Add('state')
}

if ($scanValid) {
        $newLines = @()
        if ($headFull -and $scanCursor -ne $headFull) {
            $newLines = @(& git -C "$root" log "$scanCursor..$headFull" --no-merges --name-only --pretty=format:"%H|%an|%ad|%s" --date=short 2>$null)
        }
        if ($includeScanCursor) {
            $rootHeader = @(& git -C "$root" show -s --format="%H|%an|%ad|%s" --date=short $scanCursor 2>$null)
            $rootPaths = @(& git -C "$root" diff-tree --root --no-commit-id --name-only -r $scanCursor 2>$null | Where-Object { ([string]$_).Trim().Length -gt 0 })
            $newLines = @($rootHeader) + $rootPaths + $newLines
        }
        $commits = @(); $cur = $null
        foreach ($l in $newLines) {
            if ($l -match '^([0-9a-f]{7,40})\|(.+?)\|([0-9-]{10})\|(.*)$') {
                $cur = New-Object PSObject -Property @{
                    Sha   = $matches[1]; Short = $matches[1].Substring(0, 7)
                    Author = $matches[2]; Subject = $matches[4]
                    Paths = (New-Object System.Collections.Generic.List[string])
                }
                $commits += $cur
            } elseif ($l.Trim().Length -gt 0 -and $null -ne $cur) {
                $cur.Paths.Add($l.Trim())
            }
        }
        # A merge commit is not inherently empty: conflict resolution (or an "evil
        # merge") can introduce a change present in neither parent. --cc names only
        # files whose merge result differs from every parent, so clean merges do not
        # duplicate their branch commits while merge-only changes are still caught.
        $mergeLines = @()
        if ($headFull -and $scanCursor -ne $headFull) {
            $mergeLines = @(& git -C "$root" log "$scanCursor..$headFull" --merges --pretty=format:"%H|%an|%ad|%s" --date=short 2>$null)
        }
        foreach ($l in $mergeLines) {
            $mm = [regex]::Match([string]$l, '^([0-9a-f]{7,40})\|(.+?)\|([0-9-]{10})\|(.*)$')
            if (-not $mm.Success) { continue }
            $mergeSha = $mm.Groups[1].Value
            $candidateFiles = @(& git -C "$root" show --format= --name-only --cc $mergeSha 2>$null | Where-Object { ([string]$_).Trim().Length -gt 0 })
            if ($candidateFiles.Count -eq 0) { continue }
        # A line is merge-only only when its combined-diff prefix is all "+"
        # (or all "-") across EVERY parent column. Binary/empty/mode/rename-like
        # changes have no text hunk; for those compare the raw tree entry with
        # all parents. Clean content merges already have text hunks and no all-parent line.
        $combined = @()
        foreach ($candidate in $candidateFiles) {
            $candidate = ([string]$candidate).Trim()
            $revLine = & git -C "$root" rev-list --parents -n 1 $mergeSha 2>$null | Select-Object -First 1
            $parentTokens = @(([string]$revLine).Trim() -split '\s+')
            $nParents = $parentTokens.Count - 1
            if ($nParents -lt 2) { continue }
            $patch = @(& git -C "$root" show --format= --cc $mergeSha -- $candidate 2>$null)
            $inHunk = $false
            $hasHunk = $false
            $hasResidual = $false
            foreach ($pl in $patch) {
                $ps = [string]$pl
                if ($ps -match '^@@@') { $inHunk = $true; $hasHunk = $true; continue }
                if (-not $inHunk -or $ps.Length -lt $nParents) { continue }
                $prefix = $ps.Substring(0, $nParents)
                if ($prefix -match ('^\+{' + $nParents + '}$') -or $prefix -match ('^-{' + $nParents + '}$')) { $hasResidual = $true; break }
            }
            if (-not $hasResidual -and -not $hasHunk) {
                $entryLine = & git -C "$root" ls-tree $mergeSha -- $candidate 2>$null | Select-Object -First 1
                $resultEntry = if ($entryLine) {
                    $ep = ([string]$entryLine) -split '\s+', 4
                    if ($ep.Count -ge 3) { $ep[0] + ' ' + $ep[2] } else { [string]$entryLine }
                } else { '<missing>' }
                $allDifferent = $true
                for ($pi = 1; $pi -le $nParents; $pi++) {
                    $peLine = & git -C "$root" ls-tree $parentTokens[$pi] -- $candidate 2>$null | Select-Object -First 1
                    $parentEntry = if ($peLine) {
                        $ep = ([string]$peLine) -split '\s+', 4
                        if ($ep.Count -ge 3) { $ep[0] + ' ' + $ep[2] } else { [string]$peLine }
                    } else { '<missing>' }
                    if ($parentEntry -eq $resultEntry) { $allDifferent = $false; break }
                }
                if ($allDifferent) { $hasResidual = $true }
            }
            if ($hasResidual) { $combined += $candidate }
            }
            if ($combined.Count -eq 0) { continue }
            $cur = New-Object PSObject -Property @{
                Sha   = $mergeSha; Short = $mergeSha.Substring(0, 7)
                Author = $mm.Groups[2].Value; Subject = $mm.Groups[4].Value
                Paths = (New-Object System.Collections.Generic.List[string])
            }
            foreach ($p in $combined) { $cur.Paths.Add(([string]$p).Trim()) }
            $commits += $cur
        }
        # Only the ledger's commit column can register a commit. Hex strings in
        # change descriptions/other cells are prose, not an anchor.
        $ledgerShas = @()
        foreach ($ledgerMatch in [regex]::Matches($ledger, '(?m)^\|\s*[0-9-]{10}\s*\|.*$')) {
            $rowCells = $ledgerMatch.Value.TrimEnd("`r").Split('|')
            if ($rowCells.Count -lt 9) { continue }
            $cellSha = $rowCells[5].Trim().ToLowerInvariant()
            if ($cellSha -match '^[0-9a-f]{7,40}$') { $ledgerShas += $cellSha }
        }
        $ledgerShas = @($ledgerShas | Sort-Object -Unique)
        foreach ($c in $commits) {
            $businessPaths = @($c.Paths | Where-Object { $_ -notmatch $noLedgerNeed -and $_ -notmatch $kbSelfRe })
            $registered = @($ledgerShas | Where-Object { $_.StartsWith($c.Short) }).Count -gt 0
            if ($businessPaths.Count -gt 0 -and -not $registered) {
                $first = ($businessPaths | Select-Object -First 3) -join ' '
                $more  = if ($businessPaths.Count -gt 3) { ' …+' + ($businessPaths.Count - 3) } else { '' }
                $line  = ("{0} {1} {2} [{3}{4}]" -f $c.Short, $c.Author, $c.Subject, $first, $more)
                $ledgerGap += $line
            } elseif ($businessPaths.Count -eq 0 -and @($c.Paths | Where-Object { $_ -match $kbSelfRe }).Count -gt 0) {
                # Exempt KB-self commit: not a business gap, but name it so the producer records it in KB_CHANGES.md.
                $kbSelfCommits += ("{0} {1}" -f $c.Short, $c.Subject)
            }
        }
        Write-Output ("write-gate:  branch=" + $kbBranch + " (KB tooling allowed here; off '" + $kbBranch + "' every KB tool refuses, exit 2)")
        Write-Output ("ledger-commit:  since=" + $scanCursor.Substring(0, [Math]::Min(7, $scanCursor.Length)) + " new=" + $commits.Count + " unregistered=" + $ledgerGap.Count)
        if ($ledgerGap.Count -gt 0) {
            Write-Output "LEDGER GAPS (register in CHANGES.md with the commit column):"
            $ledgerGap | ForEach-Object { Write-Output ("  " + $_) }
            $issues.Add('ledger')
        } else {
            Write-Output "LEDGER GAPS: NONE"
            # scanCursor means "we inspected commits through here", not "the KB is verified".
            if ($headFull -and ($newScanCursor -ne $headFull -or $newIncludeScanCursor)) {
                $newScanCursor = $headFull
                $newIncludeScanCursor = $false
                $newScanAt = Get-Date -Format 'yyyy-MM-dd'
            }
        }
        if ($kbSelfCommits.Count -gt 0) {
            Write-Output ("kb-self:      " + $kbSelfCommits.Count + " commit(s) exempt from the business ledger (record these in KB_CHANGES.md):")
            $kbSelfCommits | ForEach-Object { Write-Output ("  " + $_) }
        }
}

# ---------- 6. LEDGER BACKLOG (pending status must be closed, rules.md §6) ----------
$backlog = @()
foreach ($m in [regex]::Matches($ledger, '(?m)^\|\s*([0-9-]{10})\s*\|\s*(.+?)\s*\|\s*([^|]+?)\s*\|\s*([^|]+?)\s*\|\s*([^|]+?)\s*\|\s*' + $pendingEsc + '\s*\|')) {
    $backlog += ("{0} [{1}] {2} (source={3}, commit={4})" -f $m.Groups[1].Value, $m.Groups[3].Value.Trim(),
                 $m.Groups[2].Value.Trim(), $m.Groups[4].Value.Trim(), $m.Groups[5].Value.Trim())
}
Write-Output ("ledger:       " + $ledgerPending + "=" + $backlog.Count)
if ($backlog.Count -gt 0) {
    Write-Output ("LEDGER BACKLOG (update the owning docs per the governance rules, flip status to " + $ledgerFedBack + "):")
    $backlog | ForEach-Object { Write-Output ("  " + $_) }
    $issues.Add('backlog')
} else {
    Write-Output "LEDGER BACKLOG: NONE"
}

# ---------- 8. MATRIX STRUCTURAL-FACT LINT (constraints.md hard limit 7) ----------
$matrixFieldCap = [int](Cfg 'MatrixFieldCap')
$matrixFat = @()
foreach ($line in ($matrixBody -split "`r?`n")) {
    if ($line -notmatch '^\|') { continue }
    $cells = $line.Split('|')
    if ($cells.Count -lt 5) { continue }
    $semanticCell = $cells[3]                                  # 关键语义字段(引用代码)
    if ($semanticCell -match '^[\s:\-]+$') { continue }         # header / separator row
    $fieldCount = ([regex]::Matches($semanticCell, '`[^`]+`')).Count
    if ($fieldCount -gt $matrixFieldCap) {
        $previewText = $semanticCell.Trim()
        if ($previewText.Length -gt 70) { $previewText = $previewText.Substring(0, 70) + '…' }
        $tableName = $cells[1].Trim()
        if ($tableName.Length -gt 32) { $tableName = $tableName.Substring(0, 32) + '…' }
        $matrixFat += ("{0} | {1} field groups | {2}" -f $tableName, $fieldCount, $previewText)
    }
}
Write-Output ("matrix-lint:  rows over the " + $matrixFieldCap + "-field cap=" + $matrixFat.Count)
if ($matrixFat.Count -gt 0) {
    Write-Output "MATRIX STRUCTURAL FACTS (cite the code / codegraph instead of enumerating):"
    $matrixFat | ForEach-Object { Write-Output ("  " + $_) }
    $issues.Add('matrix-facts')
} else {
    Write-Output "MATRIX STRUCTURAL FACTS: NONE"
}

# ---------- 9. LEDGER ROW CAP (retention = the configured number of rows, rules.md §6) ----------
$ledgerCap = [int](Cfg 'LedgerRowCap')
$ledgerRowCount = ([regex]::Matches($ledger, '(?m)^\|\s*[0-9-]{10}\s*\|')).Count
Write-Output ("ledger-cap:   rows=" + $ledgerRowCount + " cap=" + $ledgerCap)
if ($ledgerRowCount -gt $ledgerCap) {
    Write-Output ("LEDGER OVER CAP (+" + ($ledgerRowCount - $ledgerCap) + "): trim the oldest rows (recoverable from git history)")
    $issues.Add('ledger-cap')
} else {
    Write-Output "LEDGER CAP: OK"
}

# ---------- 10. LEDGER ANCHOR RESOLVABILITY (FedBackStatus rows anchor to real main-branch work) ----------
$anchorBad     = @()
$anchorRows    = 0
$anchorSkipped = 0
foreach ($m in [regex]::Matches($ledger, '(?m)^\|\s*([0-9-]{10})\s*\|\s*(.+?)\s*\|\s*([^|]+?)\s*\|\s*([^|]+?)\s*\|\s*([^|]+?)\s*\|\s*' + $fedEsc + '\s*\|')) {
    $rowDate = $m.Groups[1].Value
    $rowText = $m.Groups[2].Value.Trim()
    $rowCommit = $m.Groups[5].Value.Trim()
    if ($rowCommit -eq '-' -or $rowCommit -eq '') { $anchorSkipped++; continue }
    $anchorRows++

    if ($rowCommit -match '^[0-9a-f]{7,40}$') {
        & git -C "$root" rev-parse --verify --quiet "$rowCommit^{commit}" 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) {
            $anchorBad += ("{0} commit={1} — UNRESOLVABLE (no such commit in this repo)" -f $rowDate, $rowCommit); continue
        }
        & git -C "$root" merge-base --is-ancestor $rowCommit HEAD 2>$null
        if ($LASTEXITCODE -ne 0) {
            $anchorBad += ("{0} commit={1} — not on the HEAD lineage (off-branch anchor)" -f $rowDate, $rowCommit); continue
        }
        # the commit must actually touch what the row claims: at least one cited token
        # (backticked identifier or path) found among the commit's NON-doc changed paths
        # or their content — a docs/config-only commit cannot anchor a business row,
        # and tokens that only hit .md files prove nothing (the KB may mention them)
        $changed    = @(& git -C "$root" show --format= --name-only $rowCommit 2>$null | Where-Object { $_.Trim().Length -gt 0 })
        $bizChanged = @($changed | Where-Object { $_ -notmatch $noLedgerNeed -and $_ -notmatch $kbSelfRe })
        if ($bizChanged.Count -eq 0) {
            $anchorBad += ("{0} commit={1} — changed only docs/config paths: cannot anchor a business row" -f $rowDate, $rowCommit); continue
        }
        $rawTokens = @([regex]::Matches($rowText, '`([^`]+)`') | ForEach-Object { $_.Groups[1].Value.Trim() } | Sort-Object -Unique)
        if ($rawTokens.Count -eq 0) {
            $anchorBad += ("{0} commit={1} — NO ANCHOR TOKEN: add a backticked identifier/path to the change text, or use '-' for a docs-only row" -f $rowDate, $rowCommit); continue
        }
        $tokens = @()
        $ineligible = @()
        foreach ($rawToken in $rawTokens) {
            if (-not $rawToken -or $rawToken -match '[*?\[\]]') { $ineligible += $rawToken; continue }
            if ($rawToken -match '[/\\]') {
                $normPath = $rawToken.Replace('\','/')
                while ($normPath.StartsWith('./')) { $normPath = $normPath.Substring(2) }
                if (-not $normPath -or $normPath.StartsWith('/') -or $normPath -match '(^|/)\.\.($|/)|//') {
                    $ineligible += $rawToken; continue
                }
                $tokens += [pscustomobject]@{ Kind = 'path'; Value = $normPath }
            } elseif ($rawToken -match '^[\p{L}\p{N}_][\p{L}\p{N}_.$-]*$') {
                $tokens += [pscustomobject]@{ Kind = 'identifier'; Value = $rawToken }
            } else {
                $ineligible += $rawToken
            }
        }
        if ($ineligible.Count -gt 0 -or $tokens.Count -eq 0) {
            $anchorBad += ("{0} commit={1} — cited tokens are not anchor-eligible ({2})" -f $rowDate, $rowCommit,
                           (($ineligible + $rawTokens | Select-Object -First 4) -join ', ')); continue
        }
        $bizNorm = @($bizChanged | ForEach-Object { ([string]$_).Replace('\','/') })
        $diffLines = @()
        $diffText = @(& git -C "$root" show --format= --unified=0 --no-color $rowCommit -- $bizChanged 2>$null)
        foreach ($diffLine in $diffText) {
            $dl = [string]$diffLine
            if ($dl.StartsWith('+++') -or $dl.StartsWith('---')) { continue }
            if ($dl.StartsWith('+') -or $dl.StartsWith('-')) { $diffLines += $dl.Substring(1) }
        }
        $hit = $false
        foreach ($t in $tokens) {
            if ($t.Kind -eq 'path') {
                if ($t.Value.EndsWith('/')) {
                    if (@($bizNorm | Where-Object { $_ -like ($t.Value + '*') }).Count -gt 0) { $hit = $true; break }
                } elseif ($bizNorm -contains $t.Value) { $hit = $true; break }
            } else {
                foreach ($line in $diffLines) {
                    if ($line.IndexOf($t.Value, [System.StringComparison]::Ordinal) -ge 0) { $hit = $true; break }
                }
                if ($hit) { break }
            }
        }
        if (-not $hit) {
            $anchorBad += ("{0} commit={1} — touches none of the cited tokens ({2}) in its code paths" -f $rowDate, $rowCommit,
                           (($tokens | Select-Object -First 4) -join ', '))
        }
    } else {
        # Branch-name placeholders are retired (templates.md §5.1): off-main writes are
        # forbidden, so a placeholder can never be backfilled. A fed-back row anchors to a
        # real merged SHA, or '-' for doc-only work — anything else is a false anchor.
        $anchorBad += ("{0} commit={1} — not a commit SHA: branch-name placeholders are retired; register the real merged " + $kbBranch + " SHA (or '-' for doc-only)" -f $rowDate, $rowCommit)
    }
}
Write-Output ("ledger-anchor: anchored=" + $anchorRows + " skipped(doc-only)=" + $anchorSkipped)
if ($anchorBad.Count -gt 0) {
    Write-Output ("LEDGER ANCHOR PROBLEMS (governance protocol: resolvable " + $kbBranch + " SHA, or '-' for doc-only; branch placeholders are retired):")
    $anchorBad | ForEach-Object { Write-Output ("  " + $_) }
    $issues.Add('ledger-anchor')
} else {
    Write-Output "LEDGER ANCHORS: OK"
}

# ---------- 11. LEDGER EFFECT (protocol.md §4: kb-effect declared on every row) ----------
$effectVocab = @((Cfg 'LedgerEffectVocab'))
$effectBad   = @()
$effectRows  = 0
$effectDist  = @{}
foreach ($m in [regex]::Matches($ledger, '(?m)^\|\s*[0-9-]{10}\s*\|.*$')) {
    $cells = $m.Value.TrimEnd("`r").Split('|')
    # | date | change | domain(s) | source | commit | status | kb-effect |  -> 9 pieces
    $effectRows++
    $rowDate = $cells[1].Trim(); $rowSha = $cells[5].Trim()
    if ($cells.Count -lt 9) {
        $effectBad += ("{0} commit={1} — kb-effect COLUMN MISSING (found {2} fields, expected 7)" -f $rowDate, $rowSha, ($cells.Count - 2)); continue
    }
    $val = $cells[7].Trim()
    if ($val -eq '') {
        $effectBad += ("{0} commit={1} — kb-effect EMPTY (declare it; never infer it from the change text)" -f $rowDate, $rowSha); continue
    }
    if ($effectVocab -notcontains $val) {
        $effectBad += ("{0} commit={1} — kb-effect '{2}' is outside the vocabulary" -f $rowDate, $rowSha, $val); continue
    }
    if ($effectDist.ContainsKey($val)) { $effectDist[$val]++ } else { $effectDist[$val] = 1 }
}
$effectDistText = (($effectVocab | Where-Object { $effectDist.ContainsKey($_) } | ForEach-Object { $_ + '=' + $effectDist[$_] }) -join ' ')
Write-Output ("ledger-effect: rows=" + $effectRows + " bad=" + $effectBad.Count + " [" + $effectDistText + "]")
if ($effectBad.Count -gt 0) {
    Write-Output "LEDGER EFFECT PROBLEMS (governance protocol: kb-effect is required and vocabulary-bound):"
    $effectBad | ForEach-Object { Write-Output ("  " + $_) }
    $issues.Add('ledger-effect')
} else {
    Write-Output "LEDGER EFFECT: OK"
}

# ---------- 12. STATE COMMIT + KNOWLEDGE BASELINE ----------
# Only a fully green run may set verifiedThrough. scanCursor is allowed to move on
# a ledger-gap-free pass even when other checks are red, so the next run does not
# re-report the same commits; it is not a promise that the docs reflect that commit.
$today = Get-Date -Format 'yyyy-MM-dd'
if (-not $headFull) { $issues.Add('head') }
$gatePassed = ($issues.Count -eq 0)
if ($gatePassed) {
    $newScanCursor = $headFull
    $newIncludeScanCursor = $false
    if (-not $newScanAt) { $newScanAt = $today }
    if ($newVerifiedThrough -ne $headFull -or -not $newVerifiedAt) { $newVerifiedAt = $today }
    $newVerifiedThrough = $headFull
}
if ($state.Valid -and $state.Exists -and $newScanCursor) {
    $nextState = @{
        schemaVersion     = 3
        scanCursor        = $newScanCursor
        verifiedThrough   = $newVerifiedThrough
        auditFrom         = $newAuditFrom
        includeScanCursor = [bool]$newIncludeScanCursor
        scanUpdatedAt     = $newScanAt
        verifiedAt        = $newVerifiedAt
        note              = 'scanCursor = inspected through; verifiedThrough = full gate passed through'
    }
    $stateJson = ($nextState | ConvertTo-Json) + "`r`n"
    [System.IO.File]::WriteAllText($statePath, $stateJson, (New-Object System.Text.UTF8Encoding($false)))
    if ($newScanCursor -ne $scanCursor) { Write-Output ("RECONCILE SCAN CURSOR: advanced to " + $newScanCursor.Substring(0, 7)) }
    if ($newVerifiedThrough -ne $verifiedThrough) { Write-Output ("VERIFIED BASELINE: advanced to " + $newVerifiedThrough.Substring(0, 7)) }
}

$verifiedForReportValid = ($verifiedValid -or ($state.Valid -and $gatePassed -and $newVerifiedThrough -eq $headFull))
$scanForReportValid = ($state.Valid -or ($gatePassed -and $newScanCursor -eq $headFull))
$baseShort = 'n/a'; $baseDate = 'n/a'; $beyond = 'n/a'
if ($newVerifiedThrough) {
    if ($verifiedForReportValid) {
        $baseShort = $newVerifiedThrough
        $baseDate = if ($newVerifiedAt) { $newVerifiedAt } else { 'n/a' }
        $beyondRaw = @(& git -C "$root" rev-list --count ($newVerifiedThrough + '..' + $headFull) 2>$null | Select-Object -First 1)
        if ($LASTEXITCODE -eq 0 -and $beyondRaw.Count -gt 0) { $beyond = [string]$beyondRaw[0] } else { $beyond = 'n/a' }
    } else {
        $baseShort = $newVerifiedThrough + ' (REJECTED/UNRESOLVABLE)'
    }
}
$scanShort = 'n/a'; $scanDate = 'n/a'; $scanBeyond = 'n/a'
if ($newScanCursor) {
    if ($scanForReportValid) {
        $scanShort = $newScanCursor
        $scanDate = if ($newScanAt) { $newScanAt } else { 'n/a' }
        $scanBeyondRaw = @(& git -C "$root" rev-list --count ($newScanCursor + '..' + $headFull) 2>$null | Select-Object -First 1)
        if ($LASTEXITCODE -eq 0 -and $scanBeyondRaw.Count -gt 0) { $scanBeyond = [string]$scanBeyondRaw[0] } else { $scanBeyond = 'n/a' }
    } else {
        $scanShort = $newScanCursor + ' (REJECTED)'
    }
}
$headShort = if ($headFull) { $headFull } else { 'unknown' }
$gateText = if ($issues.Count -gt 0) { 'COVERAGE GAPS: ' + ($issues -join ', ') } else { 'COVERAGE COMPLETE: NO GAPS' }
$baselineLines = @(
    '# KNOWLEDGE BASELINE (generated — do not edit by hand)'
    ''
    '> Written by `reconcile-coverage.ps1` on every run. `Knowledge reflects ... through` is the last commit for which the FULL gate passed and no pending backfill remained. `Last scanned ... through` is only inspection progress.'
    '> Anything merged after the verified baseline **may not be reflected** — a consuming AI must compare its checkout against this baseline before trusting the docs. A failed gate never advances the verified baseline.'
    ''
    '| field | value |'
    '| --- | --- |'
    ('| Knowledge reflects `' + $kbBranch + '` through | `' + $baseShort + '` (verified ' + $baseDate + ') |')
    ('| Last scanned `' + $kbBranch + '` through | `' + $scanShort + '` (scanned ' + $scanDate + ') |')
    ('| `' + $kbBranch + '` HEAD when generated | `' + $headShort + '` |')
    ('| Merged commits beyond the verified baseline | ' + $beyond + ' |')
    ('| Commits beyond the scan cursor | ' + $scanBeyond + ' |')
    ('| Open `' + $ledgerPending + '` rows | ' + $backlog.Count + ' |')
    ('| Gate result | `' + $gateText + '` |')
    ('| Generated at | ' + (Get-Date -Format 'yyyy-MM-dd HH:mm') + ' |')
)
$baselinePath = Join-Path $Kb ([string](Cfg 'BaselineDoc'))
[System.IO.File]::WriteAllText($baselinePath,
    (($baselineLines -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
Write-Output ("baseline:     verified " + $baseShort + " · scanned " + $scanShort + " · " + $beyond + " merged commit(s) beyond verified · " + $backlog.Count + " open backfill → " + [string](Cfg 'BaselineDoc'))
