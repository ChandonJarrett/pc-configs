#requires -Version 5.1
<#
.SYNOPSIS
Install selected desktop applications using exact WinGet package IDs.
Run in Windows PowerShell 5.1 as your everyday user. Installers can request elevation when needed.
#>
[CmdletBinding(SupportsShouldProcess)]
param()
$ErrorActionPreference = 'Stop'

# False leaves license prompts visible; read agreements before accepting.
$AcceptAgreements = $false
# Open Windows Default Apps after the install attempts.
$ConfigureDefaults = $true

# --- Apps: uncomment or remove entries to customize ---
$Apps = @(
    # Normal Desktop Apps
    'ImputNet.Helium'
    'Mozilla.Firefox'
    'Valve.Steam'
    'Discord.Discord'
    'Bitwarden.Bitwarden'
    'Obsidian.Obsidian'
    # Development Tools
    'Git.Git'
    'Microsoft.VisualStudioCode'
    'Notepad++.Notepad++'
    'Microsoft.PowerShell'
    'Microsoft.WindowsTerminal'
    'Docker.DockerDesktop'
    'Python.Python.3.14'
    'OpenJS.NodeJS.LTS'
    'GoLang.Go'
    'Rustlang.Rustup'
    # Media & Creative
    'VideoLAN.VLC'
    'PeterPawlowski.foobar2000'
    'DuongDieuPhap.ImageGlass'
    'SumatraPDF.SumatraPDF'
    'TheDocumentFoundation.LibreOffice'
    'BlenderFoundation.Blender'
    'KDE.Krita'
    'GIMP.GIMP.3'
    'Audacity.Audacity'
    'OBSProject.OBSStudio'
    'HandBrake.HandBrake'
    # Utilities
    '7zip.7zip'
    'voidtools.Everything'
    'Devolutions.UniGetUI'
    'Microsoft.PowerToys'
    'AntibodySoftware.WizTree'
    'ShareX.ShareX'
    'REALiX.HWiNFO'
    'CPUID.CPU-Z'
    'TechPowerUp.GPU-Z'
    'CrystalDewWorld.CrystalDiskInfo'
)


# --- Implementation ---
$os = Get-CimInstance Win32_OperatingSystem
if ($PSVersionTable.PSEdition -ne 'Desktop' -or [int]$os.BuildNumber -lt 22000 -or $os.ProductType -ne 1) {
    throw 'Use Windows PowerShell 5.1 on Windows 11.'
}
$failures = @()
if ($Apps.Count -and -not $WhatIfPreference -and -not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
    throw 'WinGet unavailable. Update App Installer through Microsoft Store.'
}
foreach ($id in ($Apps | Sort-Object -Unique)) {
    if ($PSCmdlet.ShouldProcess($id, 'Install from WinGet repository')) {
        try {
            $arguments = @('install', '--id', $id, '--exact', '--source', 'winget', '--no-upgrade')
            if ($AcceptAgreements) { $arguments += @('--accept-source-agreements', '--accept-package-agreements') }
            winget.exe @arguments
            if ($LASTEXITCODE -eq -1978335135) {
                Write-Host "$id is already installed."
            } elseif ($LASTEXITCODE -ne 0) {
                throw "WinGet exit code $LASTEXITCODE."
            }
        } catch {
            $failures += "${id}: $_"
            Write-Warning $failures[-1]
        }
    }
}

if ($ConfigureDefaults) {
    if ($PSCmdlet.ShouldProcess(
        'Windows Default Apps',
        'Open default application settings'
    )) {
        Write-Host @'

Recommended Default Applications:

    Web browser:
        Helium
        HTTP, HTTPS, .html, .htm

    Plain text:
        Notepad++
        .txt, .log, .ini, .cfg

    Source code & development:
        Visual Studio Code
        .py, .js, .ts, .go, .rs, .cs, .java, .c, .cpp, .rb
        .json, .xml, .yaml, .yml, .toml

    Video:
        VLC Media Player
        .mp4, .mkv, .avi, .mov, .webm, .flv, .wmv

    Audio:
        foobar2000
        .mp3, .flac, .wav, .m4a, .ogg, .opus, .aac

    Images:
        ImageGlass
        .jpg, .jpeg, .png, .webp, .bmp, .gif, .tiff

    Documents:
        SumatraPDF
        .pdf, .epub

    Archives:
        7-Zip
        .zip, .7z, .rar, .tar, .gz

    3D projects:
        Blender
        .blend

    Terminal:
        In Windows Terminal, open Settings > Startup.
        Set Default terminal application to Windows Terminal.

'@
        Start-Process 'ms-settings:defaultapps'
    }
}

if ($failures.Count) { throw "$($failures.Count) installation(s) need review." }
