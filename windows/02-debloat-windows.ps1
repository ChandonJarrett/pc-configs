#requires -Version 5.1
#requires -RunAsAdministrator
<#
.SYNOPSIS
Remove unwanted Windows apps and Recall without stripping system components.
#>
[CmdletBinding(SupportsShouldProcess)]
param()
$ErrorActionPreference = 'Stop'

# --- Settings: edit these before running ---
$CreateRestorePoint = $true
$RemoveConsumerApps = $true
$RemoveLegacyApps   = $true
$RemoveCopilot      = $true
$RemoveRecall       = $true
$RemoveWidgetsPack  = $true
$RemoveOneDrive     = $true # Make sure to unlink and back up synced files before running.
$RemoveXboxApp      = $true  # Set false if you use PC Game Pass.
$RemoveXboxExtras   = $false # Keep Xbox sign-in and related gaming support.
$RemoveGameBar      = $false
$RemoveMediaApps    = $true # Remove playback and recording apps by default.
$RemoveQuickAssist  = $true

# Exact package names only. Comment out any app you want to retain.
$ConsumerApps = @(
    'Clipchamp.Clipchamp'
    'Microsoft.BingNews'
    'Microsoft.BingWeather'
    'Microsoft.BingFinance'
    'Microsoft.BingSports'
    'Microsoft.Getstarted'
    'Microsoft.MicrosoftOfficeHub'
    'Microsoft.MicrosoftSolitaireCollection'
    'Microsoft.OutlookForWindows'
    'Microsoft.People'
    'Microsoft.PowerAutomateDesktop'
    'Microsoft.Todos'
    'Microsoft.WindowsFeedbackHub'
    'Microsoft.WindowsMaps'
    'Microsoft.YourPhone'
    'Microsoft.Windows.DevHome'
    'Microsoft.WindowsCommunicationsApps'
    'Microsoft.WindowsAlarms'
    'Microsoft.MicrosoftStickyNotes'
    'MicrosoftCorporationII.MicrosoftFamily'
    'MicrosoftTeams'
    'MSTeams'
)
$LegacyApps = @(
    'Microsoft.3DBuilder'
    'Microsoft.Microsoft3DViewer'
    'Microsoft.Print3D'
    'Microsoft.MixedReality.Portal'
    'Microsoft.SkypeApp'
    'Microsoft.OneConnect'
    'Microsoft.Messaging'
    'Microsoft.Wallet'
    'Microsoft.549981C3F5F10' # Cortana
)
$CustomRemoveApps = @(
    # 'Publisher.PackageName'
)

# --- Implementation ---
$os = Get-CimInstance Win32_OperatingSystem
if ($PSVersionTable.PSEdition -ne 'Desktop' -or [int]$os.BuildNumber -lt 22000 -or $os.ProductType -ne 1) {
    throw 'Use Windows PowerShell 5.1 on Windows 11.'
}
$failures = @()
$apps = @($CustomRemoveApps)
if ($RemoveConsumerApps) { $apps += $ConsumerApps }
if ($RemoveLegacyApps)   { $apps += $LegacyApps }
if ($RemoveCopilot)      { $apps += @('Microsoft.Copilot', 'Microsoft.MicrosoftCopilot') }
if ($RemoveWidgetsPack)  { $apps += 'MicrosoftWindows.Client.WebExperience' }
if ($RemoveXboxApp)      { $apps += @('Microsoft.GamingApp', 'Microsoft.XboxApp') }
if ($RemoveXboxExtras)   { $apps += @('Microsoft.Xbox.TCUI', 'Microsoft.XboxIdentityProvider', 'Microsoft.XboxSpeechToTextOverlay') }
if ($RemoveGameBar)      { $apps += @('Microsoft.XboxGamingOverlay', 'Microsoft.XboxGameOverlay') }
if ($RemoveMediaApps)    { $apps += @('Microsoft.ZuneMusic', 'Microsoft.ZuneVideo', 'Microsoft.WindowsSoundRecorder') }
if ($RemoveQuickAssist)  { $apps += @('MicrosoftCorporationII.QuickAssist', 'Microsoft.QuickAssist') }

# Guardrails for custom entries. Not a complete list of all Windows dependencies.
$protected = @(
    'Microsoft.WindowsStore', 'Microsoft.StorePurchaseApp', 'Microsoft.DesktopAppInstaller'
    'Microsoft.SecHealthUI', 'Microsoft.Windows.SecHealthUI', 'Microsoft.GamingServices'
    'Microsoft.Windows.StartMenuExperienceHost', 'Microsoft.Windows.ShellExperienceHost'
    'Microsoft.Windows.Search', 'Microsoft.AAD.BrokerPlugin', 'Microsoft.AccountsControl'
    'Microsoft.LockApp', 'Microsoft.WindowsTerminal', 'Microsoft.Win32WebViewHost'
    'Microsoft.MicrosoftEdge', 'Microsoft.MicrosoftEdge.Stable', 'Microsoft.MicrosoftEdgeDevToolsClient'
)
$apps = @($apps | Sort-Object -Unique | Where-Object {
    if ($_ -in $protected -or $_ -match '^Microsoft\.(VCLibs|NET\.Native|UI\.Xaml|WindowsAppRuntime|DirectXRuntime|WinJS|HEIF|HEVC|AV1|VP9|WebMedia|RawImage|Webp)') {
        Write-Warning "Protected package ignored: $_"
        $false
    } else { $true }
})

if ($CreateRestorePoint -and $PSCmdlet.ShouldProcess($env:SystemDrive, 'Enable System Protection and attempt restore point')) {
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\"
        Checkpoint-Computer -Description 'Before Windows customization' -RestorePointType MODIFY_SETTINGS -WarningAction Stop
    } catch { Write-Warning "Restore point not created: $_. A full backup is recommended." }
}

# Remove provisioning so these apps are not installed for new users.
Write-Host "`nRemoving provisioned apps..."
foreach ($package in (Get-AppxProvisionedPackage -Online | Where-Object DisplayName -in $apps)) {
    if ($PSCmdlet.ShouldProcess($package.PackageName, 'Remove provisioning')) {
        try { Remove-AppxProvisionedPackage -Online -PackageName $package.PackageName | Out-Null }
        catch {
            $failures += "Provisioning $($package.PackageName): $_"
            Write-Warning $failures[-1]
        }
    }
}

# Remove parent bundles first. Re-query afterwards to avoid stale package IDs.
Write-Host "`nRemoving installed apps..."
foreach ($type in @('Bundle', 'Main')) {
    $bundledNames = @()
    if ($type -eq 'Main') {
        $bundledNames = @(Get-AppxPackage -AllUsers -PackageTypeFilter Bundle | ForEach-Object { $_.Name })
    }
    $packages = Get-AppxPackage -AllUsers -PackageTypeFilter $type | Where-Object {
        $_.Name -in $apps -and -not $_.NonRemovable -and -not $_.IsFramework -and $_.Name -notin $bundledNames
    } | Sort-Object PackageFullName -Unique
    foreach ($package in $packages) {
        if ($PSCmdlet.ShouldProcess($package.PackageFullName, 'Uninstall for all users')) {
            try { Remove-AppxPackage -AllUsers -Package $package.PackageFullName }
            catch {
                $failures += "App $($package.PackageFullName): $_"
                Write-Warning $failures[-1]
            }
        }
    }
}

if ($RemoveRecall) {
    try {
        $recall = Get-WindowsOptionalFeature -Online | Where-Object FeatureName -eq 'Recall'
        if ($recall -and $recall.State -notin @('DisabledWithPayloadRemoved', 'DisablePending')) {
            if ($PSCmdlet.ShouldProcess('Recall', 'Disable feature and remove payload')) {
                Disable-WindowsOptionalFeature -Online -FeatureName Recall -Remove -NoRestart
            }
        } else { Write-Host 'Recall absent, removed, or pending disable.' }
    } catch { $failures += "Recall: $_"; Write-Warning $failures[-1] }
}

# OneDrive is a desktop application, not an Appx package.
if ($RemoveOneDrive) {
    Write-Warning 'Unlink OneDrive and verify your files are stored locally before uninstalling.'
    if ($PSCmdlet.ShouldProcess('Microsoft OneDrive', 'Uninstall via WinGet')) {
        try {
            if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
                throw 'WinGet unavailable. Open Settings > Apps to uninstall OneDrive.'
            }
            winget.exe uninstall --id Microsoft.OneDrive --exact
            # WinGet reports this code when no installed package matches.
            if ($LASTEXITCODE -eq -1978335212) {
                Write-Host 'OneDrive is already absent from WinGet.'
            } elseif ($LASTEXITCODE -ne 0) {
                throw "WinGet exit code $LASTEXITCODE."
            }
        } catch {
            $failures += "OneDrive: $_"
            Write-Warning $failures[-1]
        }
    }
}

if ($failures.Count) { throw "$($failures.Count) operation(s) failed. Review warnings above." }
if ($WhatIfPreference) { Write-Host 'Preview finished. No changes made.' }
else { Write-Host 'Debloat finished. Restart Windows when convenient.' }
