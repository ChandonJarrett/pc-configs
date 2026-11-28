#requires -Version 5.1
#requires -RunAsAdministrator
<#
.SYNOPSIS
Read-only review of security, drivers, storage and startup configuration.
#>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'

# --- Settings ---
$CheckSecurity = $true
$CheckHardware = $true
$CheckStorage  = $true
$CheckStartup  = $true
$CheckPrivacy  = $true
$CheckApps     = $true

# --- Implementation ---
$os = Get-CimInstance Win32_OperatingSystem
if ($PSVersionTable.PSEdition -ne 'Desktop' -or [int]$os.BuildNumber -lt 22000 -or $os.ProductType -ne 1) {
    throw 'Use Windows PowerShell 5.1 on Windows 11.'
}
function Show-Check($Title, [scriptblock]$Check) {
    Write-Host "`n--- $Title ---" -ForegroundColor Cyan
    try { & $Check } catch { Write-Warning "Unavailable: $_" }
}
function Show-RegistryValue($Path, $Name) {
    $value = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue
    if ($null -eq $value) { Write-Host "$Name = not configured" }
    else { Write-Host "$Name = $($value.$Name)" }
}
Show-Check 'Windows version' {
    $os | Select-Object Caption, Version, BuildNumber, LastBootUpTime | Format-List
}
if ($CheckSecurity) {
    Show-Check 'Microsoft Defender' {
        Get-MpComputerStatus | Select-Object AntivirusEnabled, RealTimeProtectionEnabled, BehaviorMonitorEnabled, IsTamperProtected, AntivirusSignatureLastUpdated | Format-List
        Get-MpPreference | Select-Object MAPSReporting, SubmitSamplesConsent | Format-List
    }
    Show-Check 'Firewall' { Get-NetFirewallProfile | Select-Object Name, Enabled | Format-Table -AutoSize }
    Show-Check 'Secure Boot' { Confirm-SecureBootUEFI }
    Show-Check 'TPM' { Get-Tpm | Select-Object TpmPresent, TpmReady | Format-List }
    Show-Check 'Virtualization-based security' {
        Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard |
            Select-Object VirtualizationBasedSecurityStatus, SecurityServicesConfigured, SecurityServicesRunning | Format-List
    }
    Show-Check 'Drive encryption' { manage-bde.exe -status $env:SystemDrive }
    Show-Check 'Windows Recovery Environment' { reagentc.exe /info }
    Show-Check 'UAC' { Show-RegistryValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' EnableLUA }
    Show-Check 'Recent Windows hotfixes (not a complete update history)' {
        Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 5 HotFixID, InstalledOn | Format-Table -AutoSize
    }
}
if ($CheckHardware) {
    Show-Check 'Processor' { Get-CimInstance Win32_Processor | Select-Object Name, NumberOfCores, NumberOfLogicalProcessors | Format-List }
    Show-Check 'Graphics' { Get-CimInstance Win32_VideoController | Select-Object Name, DriverVersion, CurrentRefreshRate | Format-Table -AutoSize }
    Show-Check 'Memory' { Get-CimInstance Win32_PhysicalMemory | Select-Object Capacity, ConfiguredClockSpeed | Format-Table -AutoSize }
    Show-Check 'Devices reporting problems' {
        $bad = @(Get-PnpDevice -PresentOnly | Where-Object Status -ne 'OK')
        if ($bad.Count) { $bad | Select-Object Status, Class, FriendlyName | Format-Table -AutoSize }
        else { Write-Host 'None reported.' }
    }
    Show-Check 'Power plan' { powercfg.exe /getactivescheme }
}
if ($CheckStorage) {
    Show-Check 'Physical disks' { Get-PhysicalDisk | Select-Object FriendlyName, MediaType, HealthStatus, OperationalStatus | Format-Table -AutoSize }
    Show-Check 'Volumes' { Get-Volume | Select-Object DriveLetter, FileSystem, HealthStatus, SizeRemaining, Size | Format-Table -AutoSize }
    Show-Check 'TRIM (DisableDeleteNotify = 0 means enabled)' { fsutil.exe behavior query DisableDeleteNotify }
    Show-Check 'Page file' {
        Get-CimInstance Win32_ComputerSystem | Select-Object AutomaticManagedPagefile | Format-List
        Get-CimInstance Win32_PageFileUsage | Select-Object Name, AllocatedBaseSize, CurrentUsage, PeakUsage | Format-Table -AutoSize
    }
}
if ($CheckStartup) {
    Show-Check 'Startup applications (not all scheduled tasks)' {
        Get-CimInstance Win32_StartupCommand | Select-Object Name, Location, User | Format-Table -AutoSize
    }
}
if ($CheckPrivacy) {
    Show-Check 'Privacy policy values (configured, not proof of enforcement)' {
        $policy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows'
        Show-RegistryValue "$policy\DataCollection" AllowTelemetry
        Show-RegistryValue "$policy\System" AllowClipboardHistory
        Show-RegistryValue "$policy\System" AllowCrossDeviceClipboard
        Show-RegistryValue "$policy\WindowsAI" DisableAIDataAnalysis
        Show-RegistryValue "$policy\DeliveryOptimization" DODownloadMode
    }
    Show-Check 'Recall feature state' {
        $recall = Get-WindowsOptionalFeature -Online | Where-Object FeatureName -eq 'Recall'
        if ($recall) { $recall | Select-Object FeatureName, State | Format-Table }
        else { Write-Host 'Feature not listed on this build.' }
    }
}
if ($CheckApps) {
    Show-Check 'Installed app names (current user)' { Get-AppxPackage | Select-Object -ExpandProperty Name | Sort-Object -Unique }
    Show-Check 'WinGet availability' {
        if (Get-Command winget.exe -ErrorAction SilentlyContinue) { winget.exe --version }
        else { Write-Host 'WinGet unavailable.' }
    }
}
Write-Host "`nAudit finished. No settings changed. Review warnings and verify Windows Update in Settings."
