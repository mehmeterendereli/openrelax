param([Parameter(Mandatory)][string]$Work, [switch]$KeepArtifacts)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$inventoryPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'lib\OpenRelax.Inventory.ps1'
if (-not (Test-Path -LiteralPath $inventoryPath -PathType Leaf)) {
    throw 'The read-only maintenance inventory is missing.'
}
. (Join-Path $PSScriptRoot 'test-support.ps1')
. $inventoryPath
if (-not (Get-Command Get-OpenRelaxAppUpdatePreview -CommandType Function -ErrorAction SilentlyContinue)) {
    throw 'The read-only WinGet update preview is missing.'
}

function Assert-Inventory($Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}

# Stub the OS registry reader so the fixture cannot access or change the real registry.
function Read-OpenRelaxInventoryRegistry([string]$Kind) {
    $fixture = $script:RegistryFixture[$Kind]
    return @{
        Sources = $fixture.Sources
        Skipped = $fixture.Skipped
        Rows = [Collections.Generic.List[hashtable]]::new([hashtable[]]$fixture.Rows)
    }
}
function Get-OpenRelaxStartupFolderPath([string]$Scope) { return (Join-Path $script:FolderFixture $Scope) }

$script:RegistryFixture = @{
    Apps = @{ Sources = 3; Skipped = 1; Rows = @(
        @{ Key = 'VendorProduct'; Scope = 'Machine'; Name = 'Example'; Version = '1.0'; Publisher = 'Vendor'; SystemComponent = 0 }
        @{ Key = 'VendorProduct'; Scope = 'Machine'; Name = 'Example'; Version = '1.0'; Publisher = 'Vendor'; SystemComponent = 0 }
        @{ Key = 'VendorProduct'; Scope = 'Machine'; Name = 'Example'; Version = '2.0'; Publisher = 'Vendor'; SystemComponent = 0 }
        @{ Key = 'SecondProduct'; Scope = 'Machine'; Name = 'Example'; Version = '1.0'; Publisher = 'Vendor'; SystemComponent = 0 }
        @{ Key = 'VendorProduct'; Scope = 'User'; Name = 'Example'; Version = '1.0'; Publisher = 'Vendor'; SystemComponent = 0 }
        @{ Key = 'ZebraProduct'; Scope = 'Machine'; Name = 'Zebra'; Version = '1.0'; Publisher = 'Vendor'; SystemComponent = 0 }
        @{ Key = 'AlphaProduct'; Scope = 'Machine'; Name = 'Alpha'; Version = '1.0'; Publisher = 'Vendor'; SystemComponent = 0 }
        @{ Key = 'Hidden'; Scope = 'Machine'; Name = 'Hidden'; Version = ''; Publisher = ''; SystemComponent = 1 }
        @{ Key = 'Empty'; Scope = 'User'; Name = ' '; Version = ''; Publisher = ''; SystemComponent = 0 }
    ) }
    Startup = @{ Sources = 4; Skipped = 0; Rows = @(
        @{ Scope = 'User'; Name = 'Updater'; Source = 'Run' }
        @{ Scope = 'Machine'; Name = 'Updater'; Source = 'RunOnce' }
        @{ Scope = 'Machine'; Name = 'Updater'; Source = 'RunOnce (32-bit)' }
    ) }
}

function Test-OpenRelaxInventoryContracts([hashtable]$Workspace) {
    $script:FolderFixture = $Workspace.Path
    $userDirectory = Join-Path $Workspace.Path 'User'
    [void][IO.Directory]::CreateDirectory($userDirectory)
    foreach ($file in 'on-login.lnk','dashboard.url','desktop.ini','unrelated.txt') {
        [IO.File]::WriteAllText((Join-Path $userDirectory $file), 'Sentinel contents that must not be read as a shortcut.')
    }
    [void][IO.Directory]::CreateDirectory((Join-Path $userDirectory 'not-a-file.lnk'))

    $apps = Get-OpenRelaxInventory -Kind Apps
    Assert-Inventory ($apps -is [hashtable] -and $apps.Status -eq 'Partial' -and $apps.Skipped -eq 1) 'A blocked source must produce a partial inventory.'
    Assert-Inventory ($apps.Rows.Count -eq 6) 'Only identical same-key rows should be deduplicated. Hidden and nameless entries must be omitted.'
    Assert-Inventory (($apps.Rows.Name -join ',') -ceq 'Alpha,Example,Example,Example,Example,Zebra') 'Apps must be sorted by display name.'
    Assert-Inventory (@($apps.Rows | Where-Object { $_.Version -eq '2.0' }).Count -eq 1) 'Same-name different versions must be retained.'
    Assert-Inventory (@($apps.Rows | Where-Object { $_.Scope -eq 'User' }).Count -eq 1) 'User and machine registrations must remain separate.'
    Assert-Inventory ((($apps.Rows[0].Keys | Sort-Object) -join ',') -ceq 'Name,Publisher,Scope,Version') 'Apps may only expose safe display metadata.'

    $startup = Get-OpenRelaxInventory -Kind Startup
    Assert-Inventory ($startup.Status -eq 'Success' -and $startup.Skipped -eq 0 -and $startup.Rows.Count -eq 5) 'Startup should list both registry views and direct shortcuts. Missing Startup folders are normal.'
    Assert-Inventory (@($startup.Rows | Where-Object { $_.Source -eq 'Startup Folder' -and $_.Scope -eq 'User' }).Count -eq 2) 'Only files with supported shortcut extensions belong in this inventory.'
    Assert-Inventory ((($startup.Rows[0].Keys | Sort-Object) -join ',') -ceq 'Name,Scope,Source') 'Startup may only expose entry name, scope and source.'
    Assert-Inventory (($startup.Rows.Name -join ',') -ceq 'dashboard.url,on-login.lnk,Updater,Updater,Updater') 'Startup entries must be sorted by display name.'

    $script:RegistryFixture.Apps = @{ Sources = 0; Skipped = 1; Rows = @() }
    $failed = Get-OpenRelaxInventory -Kind Apps
    Assert-Inventory ($failed.Status -eq 'Failed' -and $failed.Skipped -eq 1 -and $failed.Rows.Count -eq 0) 'An unreadable inventory must not appear empty and successful.'
    $script:RegistryFixture.Apps = @{ Sources = 2; Skipped = 0; Rows = @() }
    $empty = Get-OpenRelaxInventory -Kind Apps
    Assert-Inventory ($empty.Status -eq 'Success' -and $empty.Skipped -eq 0 -and $empty.Rows.Count -eq 0) 'A readable inventory with no registrations is successful.'
}

function Test-OpenRelaxUpdatePreviewContracts {
    # The real AppX and network operations are never used by this fixture.
    function Get-OpenRelaxWinGetPath { return $script:FixtureWinGetPath }
    function Invoke-OpenRelaxInventoryProcess([Diagnostics.ProcessStartInfo]$Info, [int]$TimeoutMilliseconds) {
        $script:FixtureLaunch = $Info
        Assert-Inventory ($TimeoutMilliseconds -gt 0 -and $TimeoutMilliseconds -le 45000) 'WinGet preview requires a bounded wait.'
        return $script:FixtureWinGetResult
    }

    $script:FixtureWinGetPath = $null
    $script:FixtureLaunch = $null
    $unavailable = Get-OpenRelaxAppUpdatePreview
    Assert-Inventory ($unavailable.UpdateState -eq 'Unavailable' -and $null -eq $script:FixtureLaunch) 'An untrusted or absent WinGet must not fall back to executing a program.'

    $script:FixtureWinGetPath = 'C:\Program Files\WindowsApps\Fixture\winget.exe'
    $script:FixtureWinGetResult = @{ TimedOut = $false; ExitCode = 0; Output = "`r`n$([char]27)[32mExample 1.0 2.0$([char]27)[0m`r`n"; Error = '' }
    $available = Get-OpenRelaxAppUpdatePreview
    Assert-Inventory ($available.Status -eq 'Success' -and $available.UpdateState -eq 'Available') 'The independently captured preview should succeed.'
    Assert-Inventory ($available.Rows.Count -eq 0 -and $available.Skipped -eq 0 -and $available.UpdateOutput -ceq 'Example 1.0 2.0') 'Preview output must be plain text with no parsed rows.'
    Assert-Inventory ($script:FixtureLaunch.FileName -ceq $script:FixtureWinGetPath -and -not $script:FixtureLaunch.UseShellExecute) 'WinGet must use its resolved absolute path, without shell execution.'
    Assert-Inventory ($script:FixtureLaunch.Arguments -ceq 'upgrade --source winget --disable-interactivity') 'Only WinGet listing arguments are permitted.'
    Assert-Inventory ($script:FixtureLaunch.RedirectStandardInput -and $script:FixtureLaunch.RedirectStandardOutput -and $script:FixtureLaunch.RedirectStandardError) 'The preview must run with controlled standard streams.'

    $script:FixtureWinGetResult = @{ TimedOut = $false; ExitCode = -1978335189; Output = 'No applicable update found'; Error = '' }
    Assert-Inventory ((Get-OpenRelaxAppUpdatePreview).UpdateState -eq 'Available') 'No updates available is a valid preview.'
    $script:FixtureWinGetResult = @{ TimedOut = $false; ExitCode = 1; Output = ''; Error = 'Source agreements required' }
    $failed = Get-OpenRelaxAppUpdatePreview
    Assert-Inventory ($failed.Status -eq 'Failed' -and $failed.UpdateState -eq 'Failed' -and $failed.UpdateOutput -ceq 'Source agreements required') 'A refused source must report the diagnostic without retrying with agreement flags.'
    $script:FixtureWinGetResult = @{ TimedOut = $true; ExitCode = $null; Output = ''; Error = '' }
    Assert-Inventory ((Get-OpenRelaxAppUpdatePreview).UpdateState -eq 'Timeout') 'A timeout must be distinct from a failed preview.'
}

$workspace = New-TestWorkspace $Work
try {
    Test-OpenRelaxInventoryContracts -Workspace $workspace
    Test-OpenRelaxUpdatePreviewContracts
    Write-Host 'Read-only maintenance inventory contracts: 0 failed'
} finally {
    if (-not $KeepArtifacts) { Remove-TestWorkspace $workspace }
}
