#Requires -Version 5.1
<#
.SYNOPSIS
  Installs, verifies, or uninstalls Cupo and cupo-probe on Windows 11 / Windows 10.

.DESCRIPTION
  User-scoped installer (no Administrator elevation required):
    - Verifies Microsoft Edge WebView2 Runtime presence (required by Tauri v2).
    - Installs cupo.exe and cupo-probe.exe into %LOCALAPPDATA%\Programs\Cupo.
    - Adds the install directory to the User PATH so `cupo` and `cupo-probe`
      work directly in Windows Terminal, PowerShell, and Command Prompt.
    - Optionally creates a Start Menu shortcut and HKCU Run startup entry.
    - Supports -CheckOnly diagnostics and clean -Uninstall (preserving user data
      in %LOCALAPPDATA%\Cupo unless -PurgeData is explicitly specified).

.EXAMPLE
  .\install-windows.ps1 -CheckOnly

.EXAMPLE
  .\install-windows.ps1 -RegisterStartup

.EXAMPLE
  .\install-windows.ps1 -Uninstall
#>

[CmdletBinding()]
param(
  [string]$SourceDir = '',
  [string]$InstallDir = (Join-Path $env:LOCALAPPDATA 'Programs\Cupo'),
  [switch]$RegisterStartup,
  [switch]$SkipPath,
  [switch]$SkipShortcuts,
  [switch]$CheckOnly,
  [switch]$Uninstall,
  [switch]$PurgeData
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RunKeyPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$RunValueName = 'Cupo'
$WebView2ClientGuid = '{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}'
$StartMenuShortcut = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Cupo.lnk'
$DataDir = Join-Path $env:LOCALAPPDATA 'Cupo'

function Write-Status {
  param(
    [ValidateSet('INFO', 'OK', 'WARN', 'FAIL')]
    [string]$Level,
    [string]$Message
  )
  Write-Host ("[{0,4}] {1}" -f $Level, $Message)
}

function Get-WebView2Version {
  $regPaths = @(
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\$WebView2ClientGuid",
    "HKLM:\SOFTWARE\Microsoft\EdgeUpdate\Clients\$WebView2ClientGuid",
    "HKCU:\Software\Microsoft\EdgeUpdate\Clients\$WebView2ClientGuid"
  )

  foreach ($path in $regPaths) {
    if (Test-Path -LiteralPath $path) {
      $props = Get-ItemProperty -LiteralPath $path -ErrorAction SilentlyContinue
      if ($null -ne $props -and -not [string]::IsNullOrWhiteSpace($props.pv) -and $props.pv -ne '0.0.0.0') {
        return [string]$props.pv
      }
    }
  }
  return $null
}

function Resolve-BinarySourceDir {
  param([string]$RequestedDir)

  $candidates = @()
  if (-not [string]::IsNullOrWhiteSpace($RequestedDir)) {
    $candidates += $RequestedDir
  }

  $scriptDir = Split-Path -Parent $PSCommandPath
  $repoDesktopTarget = Join-Path (Split-Path -Parent (Split-Path -Parent $scriptDir)) 'target\release'
  $candidates += $scriptDir
  $candidates += $repoDesktopTarget

  foreach ($dir in $candidates) {
    if ([string]::IsNullOrWhiteSpace($dir) -or -not (Test-Path -LiteralPath $dir)) {
      continue
    }
    $guiPath = Join-Path $dir 'cupo.exe'
    $probePath = Join-Path $dir 'cupo-probe.exe'
    if ((Test-Path -LiteralPath $guiPath) -or (Test-Path -LiteralPath $probePath)) {
      return (Resolve-Path -LiteralPath $dir).Path
    }
  }
  return $null
}

function Add-UserPathEntry {
  param([string]$Entry)

  $normalized = $Entry.TrimEnd('\')
  $current = [Environment]::GetEnvironmentVariable('Path', 'User')
  $parts = @()
  if (-not [string]::IsNullOrWhiteSpace($current)) {
    $parts = $current -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
  }

  $alreadyPresent = $false
  foreach ($part in $parts) {
    if ($part.TrimEnd('\') -ieq $normalized) {
      $alreadyPresent = $true
      break
    }
  }

  if (-not $alreadyPresent) {
    $updated = (($parts + $normalized) -join ';')
    [Environment]::SetEnvironmentVariable('Path', $updated, 'User')
    Write-Status -Level 'OK' -Message "Added to User PATH: $normalized"
  } else {
    Write-Status -Level 'OK' -Message "User PATH already contains: $normalized"
  }
}

function Remove-UserPathEntry {
  param([string]$Entry)

  $normalized = $Entry.TrimEnd('\')
  $current = [Environment]::GetEnvironmentVariable('Path', 'User')
  if ([string]::IsNullOrWhiteSpace($current)) {
    return
  }

  $kept = $current -split ';' | Where-Object {
    -not [string]::IsNullOrWhiteSpace($_) -and ($_.TrimEnd('\') -ine $normalized)
  }
  [Environment]::SetEnvironmentVariable('Path', ($kept -join ';'), 'User')
  Write-Status -Level 'OK' -Message "Removed from User PATH: $normalized"
}

function New-StartMenuShortcut {
  param(
    [string]$TargetExe,
    [string]$ShortcutPath,
    [string]$IconPath
  )

  $shell = New-Object -ComObject WScript.Shell
  $shortcut = $shell.CreateShortcut($ShortcutPath)
  $shortcut.TargetPath = $TargetExe
  $shortcut.WorkingDirectory = Split-Path -Parent $TargetExe
  $shortcut.Description = 'Cupo — AI Agent Quota & Usage Monitor'
  if (Test-Path -LiteralPath $IconPath) {
    $shortcut.IconLocation = "$IconPath,0"
  }
  $shortcut.Save()
  Write-Status -Level 'OK' -Message "Created Start Menu shortcut: $ShortcutPath"
}

function Invoke-EnvironmentCheck {
  $osVersion = [System.Environment]::OSVersion.Version
  Write-Status -Level 'INFO' -Message ("Windows Version: {0}.{1}.{2}" -f $osVersion.Major, $osVersion.Minor, $osVersion.Build)

  $wv2 = Get-WebView2Version
  if ($null -ne $wv2) {
    Write-Status -Level 'OK' -Message "Microsoft Edge WebView2 Runtime detected (v$wv2)"
  } else {
    Write-Status -Level 'WARN' -Message 'Microsoft Edge WebView2 Runtime was NOT detected.'
    Write-Status -Level 'INFO' -Message 'Install it via: winget install --id Microsoft.EdgeWebView2Runtime -e'
  }

  $resolvedSrc = Resolve-BinarySourceDir -RequestedDir $SourceDir
  if ($null -ne $resolvedSrc) {
    Write-Status -Level 'OK' -Message "Found Cupo build artifacts in: $resolvedSrc"
  } else {
    Write-Status -Level 'WARN' -Message 'No prebuilt cupo.exe / cupo-probe.exe found beside script or in desktop\target\release'
  }

  if (Test-Path -LiteralPath (Join-Path $InstallDir 'cupo.exe')) {
    Write-Status -Level 'OK' -Message "Cupo is currently installed at: $InstallDir"
  } else {
    Write-Status -Level 'INFO' -Message "Cupo is not yet installed at: $InstallDir"
  }

  return ($null -ne $wv2)
}

function Invoke-Uninstall {
  Write-Status -Level 'INFO' -Message "Uninstalling Cupo from $InstallDir ..."

  Get-Process -Name 'cupo' -ErrorAction SilentlyContinue | ForEach-Object {
    try {
      $_.CloseMainWindow() | Out-Null
      if (-not $_.WaitForExit(3000)) {
        $_ | Stop-Process -Force -ErrorAction SilentlyContinue
      }
      Write-Status -Level 'OK' -Message 'Stopped running Cupo process'
    } catch {
      Write-Status -Level 'WARN' -Message "Could not stop running Cupo process: $($_.Exception.Message)"
    }
  }

  if (Test-Path -LiteralPath $RunKeyPath) {
    $runProps = Get-ItemProperty -LiteralPath $RunKeyPath -Name $RunValueName -ErrorAction SilentlyContinue
    if ($null -ne $runProps) {
      Remove-ItemProperty -LiteralPath $RunKeyPath -Name $RunValueName -ErrorAction SilentlyContinue
      Write-Status -Level 'OK' -Message 'Removed HKCU startup registry entry'
    }
  }

  if (Test-Path -LiteralPath $StartMenuShortcut) {
    Remove-Item -LiteralPath $StartMenuShortcut -Force
    Write-Status -Level 'OK' -Message "Removed Start Menu shortcut: $StartMenuShortcut"
  }

  Remove-UserPathEntry -Entry $InstallDir

  if (Test-Path -LiteralPath $InstallDir) {
    Remove-Item -LiteralPath $InstallDir -Recurse -Force
    Write-Status -Level 'OK' -Message "Removed install directory: $InstallDir"
  }

  if ($PurgeData -and (Test-Path -LiteralPath $DataDir)) {
    Remove-Item -LiteralPath $DataDir -Recurse -Force
    Write-Status -Level 'OK' -Message "Removed Cupo data directory: $DataDir"
  } elseif (Test-Path -LiteralPath $DataDir) {
    Write-Status -Level 'INFO' -Message "Preserved user data in $DataDir (re-run with -Uninstall -PurgeData to delete)"
  }

  Write-Status -Level 'OK' -Message 'Cupo uninstall complete.'
}

if ($Uninstall) {
  Invoke-Uninstall
  exit 0
}

$hasWebView2 = Invoke-EnvironmentCheck

if ($CheckOnly) {
  if ($hasWebView2) {
    Write-Status -Level 'OK' -Message 'Environment check passed (no files modified).'
    exit 0
  }
  Write-Status -Level 'FAIL' -Message 'WebView2 Runtime is missing. Install Microsoft Edge WebView2 Runtime first.'
  exit 1
}

if (-not $hasWebView2) {
  Write-Status -Level 'FAIL' -Message 'Cannot complete installation: Microsoft Edge WebView2 Runtime is required.'
  Write-Status -Level 'INFO' -Message 'Run: winget install --id Microsoft.EdgeWebView2Runtime -e'
  exit 1
}

$resolvedSource = Resolve-BinarySourceDir -RequestedDir $SourceDir
if ($null -eq $resolvedSource) {
  Write-Status -Level 'FAIL' -Message 'Could not find cupo.exe or cupo-probe.exe. Pass -SourceDir <path> or build desktop workspace first.'
  exit 1
}

New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null

# Verify optional SHA256SUMS.txt if supplied alongside release binaries
$sumsFile = Join-Path $resolvedSource 'SHA256SUMS.txt'
if (Test-Path -LiteralPath $sumsFile) {
  foreach ($line in Get-Content -LiteralPath $sumsFile) {
    if ($line -match '^\s*([0-9a-fA-F]{64})\s+\*?(.+?)\s*$') {
      $expectedHash = $Matches[1].ToLowerInvariant()
      $fileName = $Matches[2]
      $candidateFile = Join-Path $resolvedSource $fileName
      if (Test-Path -LiteralPath $candidateFile) {
        $actualHash = (Get-FileHash -LiteralPath $candidateFile -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actualHash -ne $expectedHash) {
          throw "SHA-256 mismatch for $fileName (expected $expectedHash, got $actualHash)"
        }
        Write-Status -Level 'OK' -Message "Verified SHA-256 checksum for $fileName"
      }
    }
  }
}

$installedCount = 0
foreach ($binary in @('cupo.exe', 'cupo-probe.exe')) {
  $srcBin = Join-Path $resolvedSource $binary
  if (Test-Path -LiteralPath $srcBin) {
    Copy-Item -LiteralPath $srcBin -Destination (Join-Path $InstallDir $binary) -Force
    Write-Status -Level 'OK' -Message "Installed $binary -> $InstallDir"
    $installedCount++
  }
}

if ($installedCount -eq 0) {
  Write-Status -Level 'FAIL' -Message "No binaries copied from $resolvedSource"
  exit 1
}

# Copy Windows icon if available in packaging/icons
$scriptDir = Split-Path -Parent $PSCommandPath
$repoIcon = Join-Path (Split-Path -Parent $scriptDir) 'icons\icon.ico'
$installedIcon = Join-Path $InstallDir 'icon.ico'
if (Test-Path -LiteralPath $repoIcon) {
  Copy-Item -LiteralPath $repoIcon -Destination $installedIcon -Force
}

if (-not $SkipPath) {
  Add-UserPathEntry -Entry $InstallDir
}

$installedGui = Join-Path $InstallDir 'cupo.exe'
if (-not $SkipShortcuts -and (Test-Path -LiteralPath $installedGui)) {
  New-StartMenuShortcut -TargetExe $installedGui -ShortcutPath $StartMenuShortcut -IconPath $installedIcon
}

if ($RegisterStartup -and (Test-Path -LiteralPath $installedGui)) {
  if (-not (Test-Path -LiteralPath $RunKeyPath)) {
    New-Item -Path $RunKeyPath -Force | Out-Null
  }
  Set-ItemProperty -LiteralPath $RunKeyPath -Name $RunValueName -Value "`"$installedGui`" --tray"
  Write-Status -Level 'OK' -Message "Registered HKCU login startup entry: $RunValueName"
}

Write-Host ''
Write-Status -Level 'INFO' -Message '=== Cupo Windows 11 Verification Checklist ==='
Write-Host '  1. Open a new Windows Terminal and run: cupo-probe --demo --json'
Write-Host '  2. Launch Cupo in demo mode:            cupo --demo'
Write-Host '  3. Pin Cupo in the System Tray overflow so the quota badge stays visible'
Write-Host '  4. Check docs/WINDOWS.md for Windows Credential Manager & WSL2 interop setup'
Write-Host ''
