#requires -Version 5.1
#requires -RunAsAdministrator
<#
.SYNOPSIS
Configure gaming, power, storage and desktop preferences without risky tuning.
#>
[CmdletBinding(SupportsShouldProcess)]
param()
$ErrorActionPreference = 'Stop'

# --- Settings ---
$EnableGameMode            = $true
$DisableBackgroundCapture  = $true # Keep manual recording / screenshots available.
$DisableMouseAcceleration  = $true
$DisableAccessibilityHotkeys = $false # Opt in; preserves other accessibility flags.
$DisableTransparency       = $false
$DisableTaskbarAnimations  = $false
$DisableFastStartup        = $true
$DisableHibernation         = $false # Also disables Fast Startup and frees disk space.
$UseHighPerformancePlan     = $false # Balanced is normally a good default.
$EnableHAGS                 = $true  # Test with your GPU and drivers.
$EnableStorageSense         = $false # Verify cleanup settings before opting in, might be on by default.
$RecycleBinCleanupDays      = 0 # Never auto-delete Recycle Bin contents; 30 is optional.
$ShowFileExtensions         = $true
$ShowHiddenFiles            = $true
$OpenExplorerToThisPC       = $true
$DisableShakeToMinimize      = $true
$DisableSnapSuggestions     = $false
$HideTaskViewButton          = $false
$HideSearchBox               = $true
$DisableRestartableApps      = $true

# DNS
$ConfigureDNS = $true
$DNSServersIPv4 = @('1.1.1.1', '1.0.0.1') # Cloudflare DNS

# --- Implementation ---
$os = Get-CimInstance Win32_OperatingSystem
if ($PSVersionTable.PSEdition -ne 'Desktop' -or [int]$os.BuildNumber -lt 22000 -or $os.ProductType -ne 1) {
    throw 'Use Windows PowerShell 5.1 on Windows 11.'
}
if ($RecycleBinCleanupDays -lt 0 -or $RecycleBinCleanupDays -gt 365) { throw 'RecycleBinCleanupDays must be 0 to 365.' }
$script:controller = $PSCmdlet
$script:failures = 0
$user = 'HKCU:\Software\Microsoft\Windows\CurrentVersion'
$advanced = "$user\Explorer\Advanced"

function Set-RegistryValue($Path, $Name, $Value, $Type = 'DWord') {
    if ($script:controller.ShouldProcess("$Path\$Name", "Set $Type to $Value")) {
        try {
            if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
            New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
            Write-Host "Set $Name = $Value"
        } catch { $script:failures++; Write-Warning "${Path}\${Name}: $_" }
    }
}
function Invoke-PowerCfg([string[]]$Arguments) {
    if ($script:controller.ShouldProcess('Windows power settings', "powercfg $Arguments")) {
        try {
            powercfg.exe @Arguments
            if ($LASTEXITCODE -ne 0) { throw "powercfg exit code $LASTEXITCODE" }
        } catch { $script:failures++; Write-Warning "Power configuration: $_" }
    }
}
function Set-CloudflareDNS {
    $adapters = @(
        Get-NetAdapter -Physical |
            Where-Object {
                $_.Status -eq 'Up' -and $_.HardwareInterface
            }
    )

    if (-not $adapters.Count) {
        $script:failures++
        Write-Warning 'No active physical network adapters found.'
        return
    }

    foreach ($adapter in $adapters) {
        $alias = $adapter.Name

        if ($script:controller.ShouldProcess(
            "Network adapter: $alias",
            "Set IPv4 DNS to $($DNSServersIPv4 -join ', ')"
        )) {
            try {
                Set-DnsClientServerAddress `
                    -InterfaceIndex $adapter.InterfaceIndex `
                    -ServerAddresses $DNSServersIPv4 `
                    -ErrorAction Stop

                Write-Host "Configured Cloudflare DNS on $alias"
            }
            catch {
                $script:failures++
                Write-Warning "DNS configuration failed on ${alias}: $_"
            }
        }
    }

    if (-not $WhatIfPreference) {
        Clear-DnsClientCache
        Write-Host 'DNS cache cleared.'
    }
}

# Gaming and input
if ($EnableGameMode) {
    Set-RegistryValue 'HKCU:\Software\Microsoft\GameBar' AutoGameModeEnabled 1
    Set-RegistryValue 'HKCU:\Software\Microsoft\GameBar' AllowAutoGameMode 1
}
if ($DisableBackgroundCapture) {
    Set-RegistryValue "$user\GameDVR" HistoricalCaptureEnabled 0
}
if ($DisableMouseAcceleration) {
    foreach ($name in @('MouseSpeed', 'MouseThreshold1', 'MouseThreshold2')) {
        Set-RegistryValue 'HKCU:\Control Panel\Mouse' $name '0' 'String'
    }
}
if ($DisableAccessibilityHotkeys) {
    # Clear only HOTKEYACTIVE (0x4), rather than replacing all feature flags.
    foreach ($key in @('StickyKeys', 'Keyboard Response', 'ToggleKeys')) {
        $path = "HKCU:\Control Panel\Accessibility\$key"
        try {
            $flags = [int](Get-ItemPropertyValue -LiteralPath $path -Name Flags)
            Set-RegistryValue $path Flags ([string]($flags -band (-bnot 4))) 'String'
        } catch { $script:failures++; Write-Warning "Accessibility ${key}: $_" }
    }
}
if ($EnableHAGS) {
    Set-RegistryValue 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' HwSchMode 2
}

# Network and DNS
if ($ConfigureDNS) {
    Set-CloudflareDNS
}

# Power and storage
if ($DisableFastStartup) {
    Set-RegistryValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' HiberbootEnabled 0
}
if ($DisableHibernation) { Invoke-PowerCfg -Arguments @('/hibernate', 'off') }
if ($UseHighPerformancePlan) { Invoke-PowerCfg -Arguments @('/setactive', 'SCHEME_MIN') }
if ($EnableStorageSense) {
    $storage = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\StorageSense'
    $failuresBeforeStorage = $script:failures
    Set-RegistryValue $storage ConfigStorageSenseDownloadsCleanupThreshold 0
    Set-RegistryValue $storage ConfigStorageSenseRecycleBinCleanupThreshold $RecycleBinCleanupDays
    Set-RegistryValue $storage ConfigStorageSenseCloudContentDehydrationThreshold 0
    if ($script:failures -eq $failuresBeforeStorage) {
        Set-RegistryValue $storage AllowStorageSenseGlobal 1
    }
}

# Desktop and Explorer (some settings take effect after sign-out / restart).
if ($DisableTransparency)      { Set-RegistryValue "$user\Themes\Personalize" EnableTransparency 0 }
if ($DisableTaskbarAnimations) { Set-RegistryValue $advanced TaskbarAnimations 0 }
if ($ShowFileExtensions)       { Set-RegistryValue $advanced HideFileExt 0 }
if ($ShowHiddenFiles)          { Set-RegistryValue $advanced Hidden 1 }
if ($OpenExplorerToThisPC)     { Set-RegistryValue $advanced LaunchTo 1 }
if ($DisableShakeToMinimize)    { Set-RegistryValue $advanced DisallowShaking 1 }
if ($DisableSnapSuggestions)   { Set-RegistryValue $advanced SnapAssist 0 }
if ($HideTaskViewButton)       { Set-RegistryValue $advanced ShowTaskViewButton 0 }
if ($HideSearchBox)            { Set-RegistryValue "$user\Search" SearchboxTaskbarMode 0 }
if ($DisableRestartableApps)   { Set-RegistryValue 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon' RestartApps 0 }

# No changes to services, page file, timers, CPU scheduling or security.
if ($script:failures) { throw "$script:failures operation(s) failed. Review warnings above." }
if ($WhatIfPreference) { Write-Host 'Preview finished. No changes made.' }
else { Write-Host 'Optimization settings written. Restart and verify in Settings.' }
