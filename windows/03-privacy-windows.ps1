#requires -Version 5.1
#requires -RunAsAdministrator
<#
.SYNOPSIS
Reduce Windows diagnostics, cloud integration, advertising and recommendations.
#>
[CmdletBinding(SupportsShouldProcess)]
param()
$ErrorActionPreference = 'Stop'

# --- Settings: false skips a change; it does not undo earlier changes ---
$ReduceDiagnostics        = $true
$DisableAdvertising       = $true
$DisableRecommendations   = $true
$DisableFeedbackPrompts    = $true
$DisableActivityHistory   = $true
$DisableInputPersonalization = $true
$DisableCloudSearch       = $true
$DisableWebSuggestions    = $true
$DisableSearchHighlights  = $true
$DisableSpotlight         = $true
$DisableWidgets           = $true
$DisableRecallSnapshots   = $true
$DisableClipboardHistory  = $false # Win+V.
$DisableClipboardSync     = $true
$DisablePeerUpdates       = $true # Windows Update still works.
$DisableLocation          = $false
$DisableErrorReporting    = $false # Keep crash diagnostics for troubleshooting.
$HideRecentFiles          = $false
$HideFrequentFolders      = $false

# --- Implementation ---
$os = Get-CimInstance Win32_OperatingSystem
if ($PSVersionTable.PSEdition -ne 'Desktop' -or [int]$os.BuildNumber -lt 22000 -or $os.ProductType -ne 1) {
    throw 'Use Windows PowerShell 5.1 on Windows 11.'
}
# HKLM = machine policy; HKCU = account running this script.
# Policy support varies by edition. Some HKCU preferences are best-effort.
$machine = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows'
$userPolicy = 'HKCU:\SOFTWARE\Policies\Microsoft\Windows'
$user = 'HKCU:\Software\Microsoft\Windows\CurrentVersion'
$script:controller = $PSCmdlet
$script:failures = 0

function Set-Dword($Path, $Name, [int]$Value) {
    if ($script:controller.ShouldProcess("$Path\$Name", "Set DWORD to $Value")) {
        try {
            if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
            New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType DWord -Force | Out-Null
            Write-Host "Set $Name = $Value"
        } catch { $script:failures++; Write-Warning "${Path}\${Name}: $_" }
    }
}

if ($ReduceDiagnostics) {
    Set-Dword "$machine\DataCollection" AllowTelemetry 1
}
if ($DisableAdvertising) {
    Set-Dword "$machine\AdvertisingInfo" DisabledByGroupPolicy 1
    Set-Dword "$user\AdvertisingInfo" Enabled 0
    Set-Dword "$user\Privacy" TailoredExperiencesWithDiagnosticDataEnabled 0
    Set-Dword "$userPolicy\CloudContent" DisableTailoredExperiencesWithDiagnosticData 1
}
if ($DisableRecommendations) {
    Set-Dword "$machine\CloudContent" DisableSoftLanding 1
    foreach ($name in @('SilentInstalledAppsEnabled', 'SoftLandingEnabled', 'SystemPaneSuggestionsEnabled')) {
        Set-Dword "$user\ContentDeliveryManager" $name 0
    }
    Set-Dword "$user\Explorer\Advanced" ShowSyncProviderNotifications 0
    Set-Dword "$user\Explorer\Advanced" Start_IrisRecommendations 0
    Set-Dword "$user\UserProfileEngagement" ScoobeSystemSettingEnabled 0
}
if ($DisableFeedbackPrompts) {
    Set-Dword "$machine\DataCollection" DoNotShowFeedbackNotifications 1
    Set-Dword 'HKCU:\Software\Microsoft\Siuf\Rules' NumberOfSIUFInPeriod 0
}
if ($DisableActivityHistory) {
    foreach ($name in @('EnableActivityFeed', 'PublishUserActivities', 'UploadUserActivities')) {
        Set-Dword "$machine\System" $name 0
    }
}
if ($DisableInputPersonalization) {
    Set-Dword 'HKLM:\SOFTWARE\Policies\Microsoft\InputPersonalization' AllowInputPersonalization 0
    Set-Dword 'HKCU:\Software\Microsoft\InputPersonalization' RestrictImplicitInkCollection 1
    Set-Dword 'HKCU:\Software\Microsoft\InputPersonalization' RestrictImplicitTextCollection 1
    Set-Dword 'HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore' HarvestContacts 0
}
if ($DisableCloudSearch)      { Set-Dword "$machine\Windows Search" AllowCloudSearch 0 }
if ($DisableWebSuggestions)   { Set-Dword "$userPolicy\Explorer" DisableSearchBoxSuggestions 1 }
if ($DisableSearchHighlights) { Set-Dword "$machine\Windows Search" EnableDynamicContentInWSB 0 }
if ($DisableSpotlight) {
    Set-Dword "$userPolicy\CloudContent" DisableWindowsSpotlightFeatures 1
    Set-Dword "$userPolicy\CloudContent" DisableThirdPartySuggestions 1
}
if ($DisableWidgets) {
    Set-Dword 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' AllowNewsAndInterests 0
    Set-Dword "$user\Explorer\Advanced" TaskbarDa 0
}
if ($DisableRecallSnapshots) { Set-Dword "$machine\WindowsAI" DisableAIDataAnalysis 1 }
if ($DisableClipboardHistory) {
    Set-Dword "$machine\System" AllowClipboardHistory 0
    Set-Dword 'HKCU:\Software\Microsoft\Clipboard' EnableClipboardHistory 0
}
if ($DisableClipboardSync) {
    Set-Dword "$machine\System" AllowCrossDeviceClipboard 0
}
if ($DisablePeerUpdates) { Set-Dword "$machine\DeliveryOptimization" DODownloadMode 0 }
if ($DisableLocation) { Set-Dword "$machine\LocationAndSensors" DisableLocation 1 }
if ($DisableErrorReporting) { Set-Dword "$machine\Windows Error Reporting" Disabled 1 }
if ($HideRecentFiles) { Set-Dword "$user\Explorer" ShowRecent 0 }
if ($HideFrequentFolders) { Set-Dword "$user\Explorer" ShowFrequent 0 }

if ($script:failures) { throw "$script:failures registry change(s) failed. Review warnings above." }
if ($WhatIfPreference) { Write-Host 'Preview finished. No changes made.' }
else { Write-Host 'Privacy settings written. Restart and verify in Settings.' }
