# Read-only Windows maintenance inventory. Registrations can be stale or disabled.
# Apps uses classic Uninstall metadata only. Startup uses named Run/RunOnce values
# and direct .lnk/.url files in the two Startup folders. Command data, shortcut
# targets, task registrations, services and packaged app StartupTasks stay unread.

function Read-OpenRelaxInstalledProgramEntries {
    param([Microsoft.Win32.RegistryKey]$Key, [string]$Scope, [hashtable]$Result)

    $options = [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames
    foreach ($name in $Key.GetSubKeyNames()) {
        $entry = $null
        try {
            $entry = $Key.OpenSubKey($name, $false)
            if ($null -eq $entry) {
                $Result.Skipped++
                continue
            }
            $Result.Rows.Add(@{
                Key = $name
                Scope = $Scope
                Name = $entry.GetValue('DisplayName', '', $options)
                Version = $entry.GetValue('DisplayVersion', '', $options)
                Publisher = $entry.GetValue('Publisher', '', $options)
                SystemComponent = $entry.GetValue('SystemComponent', 0, $options)
            })
        } catch {
            $Result.Skipped++
        } finally {
            if ($null -ne $entry) { $entry.Dispose() }
        }
    }
}

function Read-OpenRelaxInventoryRegistry([string]$Kind) {
    $result = @{ Sources = 0; Skipped = 0; Rows = [Collections.Generic.List[hashtable]]::new() }
    $is64Bit = [Environment]::Is64BitOperatingSystem
    $views = @(if ($is64Bit) { [Microsoft.Win32.RegistryView]::Registry64 }; [Microsoft.Win32.RegistryView]::Registry32)
    $locations = if ($Kind -eq 'Apps') { 'Uninstall' } else { 'Run','RunOnce' }
    foreach ($scope in 'User','Machine') {
        # HKCU\Software is shared on supported Windows. HKLM\Software is redirected.
        $scopeViews = $views
        if ($scope -eq 'User') { $scopeViews = @($views[0]) }
        $hive = if ($scope -eq 'User') { 'CurrentUser' } else { 'LocalMachine' }
        foreach ($view in $scopeViews) {
            foreach ($location in $locations) {
                $baseKey = $null
                $key = $null
                try {
                    $baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, $view)
                    $key = $baseKey.OpenSubKey("Software\Microsoft\Windows\CurrentVersion\$location", $false)
                    if ($null -ne $key) {
                        if ($Kind -eq 'Apps') {
                            Read-OpenRelaxInstalledProgramEntries -Key $key -Scope $scope -Result $result
                        } else {
                            $source = $location
                            if ($is64Bit -and $view -eq [Microsoft.Win32.RegistryView]::Registry32) { $source += ' (32-bit)' }
                            foreach ($name in $key.GetValueNames()) {
                                if ([string]::IsNullOrWhiteSpace($name)) { continue }
                                $result.Rows.Add(@{ Name = $name; Scope = $scope; Source = $source })
                            }
                        }
                    }
                    $result.Sources++
                } catch {
                    $result.Skipped++
                } finally {
                    if ($null -ne $key) { $key.Dispose() }
                    if ($null -ne $baseKey) { $baseKey.Dispose() }
                }
            }
        }
    }
    return $result
}

function Get-OpenRelaxStartupFolderPath([string]$Scope) {
    $folder = if ($Scope -eq 'User') { 'Startup' } else { 'CommonStartup' }
    return [Environment]::GetFolderPath($folder, [Environment+SpecialFolderOption]::DoNotVerify)
}

function Read-OpenRelaxStartupFolders([hashtable]$Result) {
    foreach ($scope in 'User','Machine') {
        try {
            $path = Get-OpenRelaxStartupFolderPath -Scope $scope
            if ([string]::IsNullOrWhiteSpace($path)) {
                $Result.Skipped++
                continue
            }
            foreach ($file in [IO.Directory]::EnumerateFiles($path)) {
                if ([IO.Path]::GetExtension($file) -notin '.lnk','.url') { continue }
                $Result.Rows.Add(@{ Name = [IO.Path]::GetFileName($file); Scope = $scope; Source = 'Startup Folder' })
            }
            $Result.Sources++
        } catch [IO.DirectoryNotFoundException] {
            # A Startup folder need not have been created yet.
            $Result.Sources++
        } catch {
            $Result.Skipped++
        }
    }
}

function Get-OpenRelaxInventory {
    param([Parameter(Mandatory)][ValidateSet('Apps','Startup')][string]$Kind)

    $result = Read-OpenRelaxInventoryRegistry -Kind $Kind
    # Windows PowerShell 5.1 needs expressions to sort by hashtable keys.
    if ($Kind -eq 'Startup') {
        Read-OpenRelaxStartupFolders -Result $result
        $rows = @($result.Rows | Sort-Object { $_.Name }, { $_.Scope }, { $_.Source })
    } else {
        # Registry keys are case-insensitive. Match display data by exact value so
        # another product key or another side-by-side version remains a distinct row.
        $seen = [Collections.Generic.HashSet[object]]::new()
        $rows = @(foreach ($entry in $result.Rows) {
            if ($entry.SystemComponent -eq 1 -or $entry.Name -isnot [string] -or [string]::IsNullOrWhiteSpace($entry.Name)) { continue }
            $version = if ($entry.Version -is [string]) { $entry.Version } else { '' }
            $publisher = if ($entry.Publisher -is [string]) { $entry.Publisher } else { '' }
            $identity = [Tuple[string,string,string,string,string]]::new($entry.Scope, $entry.Key.ToUpperInvariant(), $entry.Name, $version, $publisher)
            if ($seen.Add($identity)) {
                @{ Name = $entry.Name; Version = $version; Publisher = $publisher; Scope = $entry.Scope }
            }
        })
        $rows = @($rows | Sort-Object { $_.Name }, { $_.Scope }, { $_.Version }, { $_.Publisher })
    }

    $status = 'Success'
    if ($result.Skipped -gt 0) {
        $status = if ($result.Sources -eq 0 -and $rows.Count -eq 0) { 'Failed' } else { 'Partial' }
    }
    return @{ Status = $status; Rows = $rows; Skipped = $result.Skipped }
}

function Get-OpenRelaxWinGetPath {
    try {
        $publisher = 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US'
        $manifest = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\Modules\Appx\Appx.psd1'
        $appx = Microsoft.PowerShell.Core\Import-Module -Name $manifest -Scope Local -PassThru -ErrorAction Stop
        $getPackage = $appx.ExportedCmdlets['Get-AppxPackage']
        $getVolume = $appx.ExportedCmdlets['Get-AppxVolume']
        $package = & $getPackage -Name 'Microsoft.DesktopAppInstaller' -PackageTypeFilter Main -ErrorAction Stop |
            Where-Object {
                $_.PackageFamilyName -eq 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe' -and
                $_.Publisher -eq $publisher -and $_.PublisherId -eq '8wekyb3d8bbwe' -and
                $_.SignatureKind -in 'Store','System' -and -not $_.IsDevelopmentMode -and $_.Status -eq 'Ok' -and
                $_.PackageFullName -match '^Microsoft\.DesktopAppInstaller_[0-9]+(?:\.[0-9]+){3}_(?:x64|x86|arm64|arm|neutral)__8wekyb3d8bbwe$'
            } | Sort-Object Version -Descending | Select-Object -First 1
        if ($null -eq $package -or $package.InstallLocation -notmatch '^[A-Za-z]:\\') { return $null }

        # Compare the registered package against Windows' own deployment store,
        # never the execution alias, the process search path or a caller directory.
        $installed = [IO.Path]::GetFullPath($package.InstallLocation)
        $volumes = @(& $getVolume -ErrorAction Stop | Where-Object { -not $_.IsOffline -and $_.PackageStorePath -match '^[A-Za-z]:\\' })
        foreach ($volume in $volumes) {
            $store = [IO.Path]::GetFullPath($volume.PackageStorePath)
            $directory = [IO.Path]::Combine($store, $package.PackageFullName)
            if (-not $directory.Equals($installed, [StringComparison]::OrdinalIgnoreCase)) { continue }
            $exe = [IO.Path]::Combine($directory, 'winget.exe')
            $paths = @($store, $directory, $exe)
            foreach ($path in $paths) {
                if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) { return $null }
            }
            if (-not [IO.File]::Exists($exe)) { return $null }
            $signature = Microsoft.PowerShell.Security\Get-AuthenticodeSignature -LiteralPath $exe -ErrorAction Stop
            if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -ne $publisher) { return $null }
            return $exe
        }
    } catch {
        # Missing or inaccessible Windows components leave the preview unavailable.
        return $null
    }
    return $null
}

function Invoke-OpenRelaxInventoryProcess([Diagnostics.ProcessStartInfo]$Info, [int]$TimeoutMilliseconds) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $process = [Diagnostics.Process]::Start($Info)
    try {
        $process.StandardInput.Close()
        $output = $process.StandardOutput.ReadToEndAsync()
        $errors = $process.StandardError.ReadToEndAsync()
        $exited = $process.WaitForExit($TimeoutMilliseconds)
        $remaining = [Math]::Max(0, $TimeoutMilliseconds - [int]$watch.ElapsedMilliseconds)
        if (-not $exited -or -not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($output, $errors), $remaining)) {
            return @{ TimedOut = $true; ExitCode = $null; Output = ''; Error = '' }
        }
        return @{ TimedOut = $false; ExitCode = $process.ExitCode; Output = $output.Result; Error = $errors.Result }
    } finally {
        try {
            if (-not $process.HasExited) {
                $process.Kill()
                [void]$process.WaitForExit(1000)
            }
        } catch {
            # The owned process can exit between HasExited and Kill.
        } finally {
            $process.Dispose()
        }
    }
}

function Get-OpenRelaxAppUpdatePreview {
    $result = @{ Status = 'Partial'; Rows = @(); Skipped = 0; UpdateOutput = ''; UpdateState = 'Unavailable' }
    $exe = Get-OpenRelaxWinGetPath
    if (-not $exe) { return $result }

    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $exe
    # The source restriction is permitted in WinGet's upgrade listing mode. A
    # package query, --all or any installer behavior argument would change modes.
    $info.Arguments = 'upgrade --source winget --disable-interactivity'
    $info.WorkingDirectory = [IO.Path]::GetDirectoryName($exe)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.EnvironmentVariables['PATH'] = [Environment]::SystemDirectory
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = [Text.Encoding]::UTF8
    $info.StandardErrorEncoding = [Text.Encoding]::UTF8
    try {
        $capture = Invoke-OpenRelaxInventoryProcess -Info $info -TimeoutMilliseconds 45000
    } catch {
        $result.Status = 'Failed'
        $result.UpdateState = 'Failed'
        return $result
    }
    if ($capture.TimedOut) {
        $result.Status = 'Failed'
        $result.UpdateState = 'Timeout'
        return $result
    }

    # Keep WinGet's localized text. Drop terminal escape/control sequences before
    # display and bound the UI payload; the text never supplies an application ID.
    $preview = ($capture.Output, $capture.Error -join "`r`n") -replace '\x1B\[[0-?]*[ -/]*[@-~]', ''
    $preview = ($preview -replace '[\x00-\x08\x0B-\x0C\x0E-\x1F\x7F]', '').Trim()
    if ($preview.Length -gt 65536) { $preview = $preview.Substring(0, 65536) + "`r`n[...]" }
    $result.UpdateOutput = $preview
    if ($capture.ExitCode -in 0,-1978335189) { # APPINSTALLER_CLI_ERROR_UPDATE_NOT_APPLICABLE
        $result.Status = 'Success'
        $result.UpdateState = 'Available'
    } else {
        $result.Status = 'Failed'
        $result.UpdateState = 'Failed'
    }
    return $result
}
