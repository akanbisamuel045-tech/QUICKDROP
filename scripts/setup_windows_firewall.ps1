<#
.SYNOPSIS
    Configures Windows Defender Firewall inbound rules for QuickDrop on Private networks.
.DESCRIPTION
    Creates (or removes with -Remove) inbound firewall rules allowing QuickDrop to
    discover and transfer files with Android and other Windows devices on Private Wi-Fi/LAN networks:
      - TCP 53317 (Encrypted HTTPS file transfers)
      - UDP 53318 (QuickDrop LAN peer discovery)
      - UDP 5353  (mDNS / Bonjour discovery)
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\setup_windows_firewall.ps1
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\setup_windows_firewall.ps1 -Remove
#>
[CmdletBinding()]
param(
    [switch]$Remove,
    [switch]$IncludePublic
)

$ErrorActionPreference = 'Stop'

$currentPrincipal = New-Object Security.Principal.WindowsPrincipal(
    [Security.Principal.WindowsIdentity]::GetCurrent()
)
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Administrator privileges are required to modify Windows Defender Firewall." -ForegroundColor Yellow
    Write-Host "Right-click PowerShell -> 'Run as administrator' and re-run:" -ForegroundColor Yellow
    Write-Host "  powershell -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -ForegroundColor Cyan
    exit 1
}

$rules = @(
    @{ Name = 'QuickDrop HTTPS Transfer (TCP 53317)'; Protocol = 'TCP'; LocalPort = '53317' },
    @{ Name = 'QuickDrop LAN Discovery (UDP 53318)';  Protocol = 'UDP'; LocalPort = '53318' },
    @{ Name = 'QuickDrop mDNS Discovery (UDP 5353)';  Protocol = 'UDP'; LocalPort = '5353'  }
)

$profiles = if ($IncludePublic) { @('Private', 'Public') } else { @('Private') }

if (-not $Remove) {
    $netProfiles = Get-NetConnectionProfile -ErrorAction SilentlyContinue
    $publicWifi = $netProfiles | Where-Object { $_.NetworkCategory -eq 'Public' }
    if ($publicWifi -and -not $IncludePublic) {
        Write-Host "Note: Active network(s) currently set to Public: $($publicWifi.Name -join ', ')." -ForegroundColor Yellow
        Write-Host "Switch Wi-Fi to Private in Windows Settings, or re-run with -IncludePublic." -ForegroundColor Yellow
    }
}

foreach ($rule in $rules) {
    $existing = Get-NetFirewallRule -DisplayName $rule.Name -ErrorAction SilentlyContinue
    if ($Remove) {
        if ($existing) {
            Remove-NetFirewallRule -DisplayName $rule.Name
            Write-Host "Removed firewall rule: $($rule.Name)" -ForegroundColor Green
        } else {
            Write-Host "Rule not present: $($rule.Name)" -ForegroundColor DarkGray
        }
        continue
    }

    if ($existing) {
        Set-NetFirewallRule -DisplayName $rule.Name -Enabled True -Profile $profiles -Action Allow | Out-Null
        Write-Host "Updated existing rule: $($rule.Name) ($($profiles -join ', '))" -ForegroundColor Green
    } else {
        New-NetFirewallRule `
            -DisplayName $rule.Name `
            -Direction Inbound `
            -Action Allow `
            -Protocol $rule.Protocol `
            -LocalPort $rule.LocalPort `
            -Profile $profiles | Out-Null
        Write-Host "Created firewall rule: $($rule.Name) ($($profiles -join ', '))" -ForegroundColor Green
    }
}

if (-not $Remove) {
    Write-Host "`nQuickDrop firewall rules are active for: $($profiles -join ', ')." -ForegroundColor Cyan
}

