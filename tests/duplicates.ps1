[CmdletBinding()]
param([string]$Work = (Join-Path $env:TEMP ('openrelax-duplicates-' + [guid]::NewGuid().ToString('N'))), [switch]$KeepArtifacts)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-support.ps1')

function Assert-DuplicateTest([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}

$library = Join-Path (Split-Path -Parent $PSScriptRoot) 'lib\OpenRelax.Duplicates.ps1'
Assert-DuplicateTest (Test-Path -LiteralPath $library -PathType Leaf) 'Duplicate scanner is not available.'
. $library

$workspace = New-TestWorkspace $Work
$root = Join-Path $workspace.Path 'scan'
$nested = Join-Path $root 'nested'
$outside = Join-Path $workspace.Path 'outside'
$junction = Join-Path $root 'junction'
$lock = $null
try {
    [void][IO.Directory]::CreateDirectory($nested)
    [void][IO.Directory]::CreateDirectory($outside)
    $original = Join-Path $root 'original.bin'
    $copy = Join-Path $nested 'copy.bin'
    $alias = Join-Path $nested 'hardlink.bin'
    $different = Join-Path $root 'same-size.bin'
    $sentinel = Join-Path $outside 'outside.bin'
    $outsideChild = Join-Path $outside 'nested'
    [void][IO.Directory]::CreateDirectory($outsideChild)
    [IO.File]::WriteAllBytes($original, [byte[]]@(1, 2, 3, 4))
    [IO.File]::WriteAllBytes($copy, [byte[]]@(1, 2, 3, 4))
    [IO.File]::WriteAllBytes($different, [byte[]]@(4, 3, 2, 1))
    [IO.File]::WriteAllBytes($sentinel, [byte[]]@(1, 2, 3, 4))
    [IO.File]::WriteAllBytes((Join-Path $root 'unique.bin'), [byte[]]@(1, 2, 3))

    $result = @(Find-OpenRelaxDuplicates -Root $root)
    Assert-DuplicateTest ($result.Count -eq 1 -and $result[0] -is [hashtable]) 'Scan emitted more than one result or an unexpected type.'
    $result = $result[0]
    Assert-DuplicateTest ($result.Status -eq 'Success' -and $result.Skipped -eq 0 -and $result.Rows.Count -eq 2) 'Expected one complete duplicate group.'
    Assert-DuplicateTest (@($result.Rows | Where-Object { $_.Group -eq 1 -and $_.Size -eq 4 -and $_.Path -in @($original, $copy) }).Count -eq 2) 'Grouping ignored content or reported incorrect paths/bytes.'

    New-Item -ItemType HardLink -Path $alias -Target $original | Out-Null
    New-Item -ItemType Junction -Path $junction -Target $outside | Out-Null
    $offline = Join-Path $root 'offline.bin'
    [IO.File]::WriteAllBytes($offline, [byte[]]@(1, 2, 3, 4))
    [IO.File]::SetAttributes($offline, [IO.FileAttributes]::Offline)
    $result = Find-OpenRelaxDuplicates -Root $root
    Assert-DuplicateTest ($result.Status -eq 'Partial' -and $result.Skipped -ge 2 -and $result.Rows.Count -eq 2) 'A junction or offline placeholder was processed, or a hardlink was counted as a copy.'
    Assert-DuplicateTest (@($result.Rows | Where-Object Path -eq $copy).Count -eq 1 -and @($result.Rows | Where-Object { $_.Path -in @($original, $alias) }).Count -eq 1) 'Hardlinks were not collapsed to one physical identity.'

    $lock = [IO.File]::Open($copy, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None)
    $result = Find-OpenRelaxDuplicates -Root $root
    Assert-DuplicateTest ($result.Status -eq 'Partial' -and $result.Rows.Count -eq 0 -and $result.Skipped -ge 3) 'A locked candidate appeared in the results or was not counted as skipped.'
    $lock.Dispose(); $lock = $null

    $result = Find-OpenRelaxDuplicates -Root $junction
    Assert-DuplicateTest ($result.Status -eq 'Failed' -and $result.Rows.Count -eq 0) 'A linked scan root was accepted.'
    $result = Find-OpenRelaxDuplicates -Root (Join-Path $junction 'nested')
    Assert-DuplicateTest ($result.Status -eq 'Failed' -and $result.Rows.Count -eq 0) 'A scan root beneath a junction was accepted.'
    $result = Find-OpenRelaxDuplicates -Root 'scan'
    Assert-DuplicateTest ($result.Status -eq 'Failed' -and $result.Rows.Count -eq 0) 'A relative scan root was accepted.'
    $result = Find-OpenRelaxDuplicates -Root $root -Cancel { $true }
    Assert-DuplicateTest ($result.Status -eq 'Partial' -and $result.Cancelled -and -not $result.TimedOut -and $result.Rows.Count -eq 0) 'Cancellation did not return the expected status.'
    $result = Find-OpenRelaxDuplicates -Root $root -BudgetSec 1 -Cancel { [Threading.Thread]::Sleep(1100); $false }
    Assert-DuplicateTest ($result.Status -eq 'Partial' -and $result.TimedOut -and -not $result.Cancelled) 'The elapsed time limit did not return the expected status.'

    $largeRoot = Join-Path $workspace.Path 'large'
    [void][IO.Directory]::CreateDirectory($largeRoot)
    $bytes = New-Object byte[] (256KB + 1)
    [IO.File]::WriteAllBytes((Join-Path $largeRoot 'large-one.bin'), $bytes)
    [IO.File]::WriteAllBytes((Join-Path $largeRoot 'large-two.bin'), $bytes)
    $bytes[$bytes.Length - 1] = 1
    $differentTail = Join-Path $largeRoot 'different-tail.bin'
    [IO.File]::WriteAllBytes($differentTail, $bytes)
    $result = Find-OpenRelaxDuplicates -Root $largeRoot
    Assert-DuplicateTest ($result.Status -eq 'Success' -and $result.Rows.Count -eq 2 -and $result.Rows.Path -notcontains $differentTail) 'Hash ignored content in the last chunk.'

    Assert-DuplicateTest ([IO.File]::ReadAllBytes($sentinel)[0] -eq 1 -and [IO.File]::ReadAllBytes($copy)[3] -eq 4) 'Scan changed a fixture file.'
    Write-Host 'Duplicate scan fixtures passed: content and chunk boundaries, hardlinks, junctions, offline files, locked files, invalid roots, cancellation and budget. 0 failed.'
} finally {
    if ($lock) { $lock.Dispose() }
    # The parent verifier may retain fixture files and then clean the whole tree.
    if (Test-Path -LiteralPath $junction) { [IO.Directory]::Delete($junction) }
    if ($KeepArtifacts) { Write-Host "Artifacts: $($workspace.Path)" }
    else { Remove-TestWorkspace $workspace }
}
