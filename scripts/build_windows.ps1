<#
.SYNOPSIS
    Builds QuickDrop for Windows x64 using Visual Studio Build Tools (including VS 2026 / 18.x).
.DESCRIPTION
    Works around Flutter 3.29.x's hardcoded Visual Studio major-version mapping by
    detecting the installed Visual Studio generator via vswhere.exe (VS 2026 / 2022 / 2019),
    regenerating Windows Flutter CMake config, running CMake configure + INSTALL,
    and optionally packaging a portable QuickDrop-Windows-x64.zip bundle.
.EXAMPLE
    pwsh -File scripts/build_windows.ps1 -Configuration Release -PackageZip -BuildInstaller
#>
[CmdletBinding()]
param(
    [ValidateSet('Debug', 'Profile', 'Release')]
    [string]$Configuration = 'Release',
    [switch]$PackageZip,
    [switch]$BuildInstaller,
    [switch]$Clean,
    [switch]$KillRunning
)

$ErrorActionPreference = 'Stop'

$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$windowsDir = Join-Path $projectRoot 'windows'
$buildDir = Join-Path $projectRoot 'build\windows\x64'
$ephemeralDir = Join-Path $windowsDir 'flutter\ephemeral'

# 1. Locate Flutter SDK root.
$flutterCmd = Get-Command flutter -ErrorAction Stop
$flutterBinDir = Split-Path -Parent $flutterCmd.Source
$flutterRoot = (Resolve-Path (Join-Path $flutterBinDir '..')).Path
Write-Host "Flutter root : $flutterRoot"
Write-Host "Project root : $projectRoot"
Write-Host "Configuration: $Configuration"

# 2. Ensure dependencies and Windows plugin symlinks are up to date.
Push-Location $projectRoot
try {
    Write-Host "`n=== Running flutter pub get ===" -ForegroundColor Cyan
    & flutter pub get
    if ($LASTEXITCODE -ne 0) {
        throw "flutter pub get failed with exit code $LASTEXITCODE"
    }

    # Parse version from pubspec.yaml (e.g. 1.0.0+1).
    $pubspecPath = Join-Path $projectRoot 'pubspec.yaml'
    $versionLine = (Get-Content $pubspecPath | Select-String -Pattern '^\s*version:\s*([^\s#]+)').Matches[0].Groups[1].Value
    $verParts = $versionLine -split '\+'
    $semver = $verParts[0] -split '\.'
    $vMajor = if ($semver.Count -ge 1) { $semver[0] } else { '1' }
    $vMinor = if ($semver.Count -ge 2) { $semver[1] } else { '0' }
    $vPatch = if ($semver.Count -ge 3) { $semver[2] } else { '0' }
    $vBuild = if ($verParts.Count -ge 2) { $verParts[1] } else { '1' }

    # 3. Write windows/flutter/ephemeral/generated_config.cmake matching Flutter's schema.
    New-Item -ItemType Directory -Force -Path $ephemeralDir | Out-Null
    $escFlutterRoot = $flutterRoot.Replace('\', '\\')
    $escProjectRoot = $projectRoot.Replace('\', '\\')
    $escEphemeralDir = $ephemeralDir.Replace('\', '\\')
    $escPkgConfig = (Join-Path $projectRoot '.dart_tool\package_config.json').Replace('\', '\\')

    $isRelease = $Configuration -eq 'Release'
    $trackWidget = if ($Configuration -eq 'Debug') { 'true' } else { 'false' }
    $treeShake = if ($isRelease) { 'true' } else { 'false' }

    $generatedConfig = @"
# Generated code do not commit.
file(TO_CMAKE_PATH "$escFlutterRoot" FLUTTER_ROOT)
file(TO_CMAKE_PATH "$escProjectRoot" PROJECT_DIR)

set(FLUTTER_VERSION "$versionLine" PARENT_SCOPE)
set(FLUTTER_VERSION_MAJOR $vMajor PARENT_SCOPE)
set(FLUTTER_VERSION_MINOR $vMinor PARENT_SCOPE)
set(FLUTTER_VERSION_PATCH $vPatch PARENT_SCOPE)
set(FLUTTER_VERSION_BUILD $vBuild PARENT_SCOPE)

# Environment variables to pass to tool_backend.sh
list(APPEND FLUTTER_TOOL_ENVIRONMENT
  "FLUTTER_ROOT=$escFlutterRoot"
  "PROJECT_DIR=$escProjectRoot"
  "FLUTTER_EPHEMERAL_DIR=$escEphemeralDir"
  "FLUTTER_TARGET=lib\\main.dart"
  "DART_OBFUSCATION=false"
  "TRACK_WIDGET_CREATION=$trackWidget"
  "TREE_SHAKE_ICONS=$treeShake"
  "PACKAGE_CONFIG=$escPkgConfig"
)
"@
    Set-Content -Path (Join-Path $ephemeralDir 'generated_config.cmake') -Value $generatedConfig -Encoding UTF8

    # 4. Detect Visual Studio / Build Tools installation & CMake binary via vswhere.
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    if (-not (Test-Path $vswhere)) {
        throw "vswhere.exe not found at $vswhere. Install Visual Studio Build Tools with 'Desktop development with C++'."
    }
    $vsInstances = & $vswhere -all -products * -format json | ConvertFrom-Json
    if (-not $vsInstances) {
        throw "No Visual Studio installation detected by vswhere."
    }
    if ($vsInstances -isnot [System.Array]) {
        $vsInstances = @($vsInstances)
    }

    $selectedVs = $vsInstances |
        Sort-Object { [version]($_.installationVersion) } -Descending |
        Select-Object -First 1

    $vsPath = $selectedVs.installationPath
    $vsMajor = ([version]$selectedVs.installationVersion).Major
    $generator = switch ($vsMajor) {
        18 { 'Visual Studio 18 2026' }
        17 { 'Visual Studio 17 2022' }
        16 { 'Visual Studio 16 2019' }
        default { throw "Unsupported Visual Studio major version: $vsMajor ($($selectedVs.installationVersion))" }
    }

    $cmakeExe = Join-Path $vsPath 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
    if (-not (Test-Path $cmakeExe)) {
        $cmakeCmd = Get-Command cmake -ErrorAction SilentlyContinue
        if ($cmakeCmd) {
            $cmakeExe = $cmakeCmd.Source
        } else {
            throw "cmake.exe not found under $vsPath or PATH."
        }
    }

    Write-Host "Visual Studio: $($selectedVs.displayName) ($($selectedVs.installationVersion))"
    Write-Host "Generator    : $generator"
    Write-Host "CMake        : $cmakeExe"

    # 5. Clean CMake cache if requested or if a previous generator mismatched.
    $cacheFile = Join-Path $buildDir 'CMakeCache.txt'
    $needsCacheClean = $Clean.IsPresent
    if (-not $needsCacheClean -and (Test-Path $cacheFile)) {
        $cachedGenLine = Select-String -Path $cacheFile -Pattern '^CMAKE_GENERATOR:INTERNAL=(.*)$' | Select-Object -First 1
        if ($cachedGenLine -and $cachedGenLine.Matches[0].Groups[1].Value -ne $generator) {
            Write-Host "Cleaning stale CMakeCache (previous generator: $($cachedGenLine.Matches[0].Groups[1].Value))..." -ForegroundColor Yellow
            $needsCacheClean = $true
        }
    }
    if ($needsCacheClean -and (Test-Path $buildDir)) {
        Remove-Item -Path $cacheFile -Force -ErrorAction SilentlyContinue
        Remove-Item -Path (Join-Path $buildDir 'CMakeFiles') -Recurse -Force -ErrorAction SilentlyContinue
    }

    # 6. Ensure quickdrop.exe is not currently running (which locks the output EXE).
    $running = Get-Process -Name 'quickdrop' -ErrorAction SilentlyContinue
    if ($running) {
        if ($KillRunning) {
            Write-Host "Stopping running quickdrop.exe process(es)..." -ForegroundColor Yellow
            $running | Stop-Process -Force
            Start-Sleep -Seconds 1
        } else {
            throw "quickdrop.exe is currently running (PID: $($running.Id -join ', ')). Close QuickDrop or re-run with -KillRunning."
        }
    }

    # 7. Configure and build INSTALL target.
    Write-Host "`n=== Configuring CMake ($generator, x64) ===" -ForegroundColor Cyan
    & $cmakeExe -S $windowsDir -B $buildDir -G $generator -A x64 -DFLUTTER_TARGET_PLATFORM=windows-x64
    if ($LASTEXITCODE -ne 0) {
        throw "CMake configuration failed with exit code $LASTEXITCODE"
    }

    Write-Host "`n=== Building QuickDrop ($Configuration) ===" -ForegroundColor Cyan
    & $cmakeExe --build $buildDir --config $Configuration --target INSTALL
    if ($LASTEXITCODE -ne 0) {
        throw "CMake build failed with exit code $LASTEXITCODE"
    }

    $runnerDir = Join-Path $buildDir "runner\$Configuration"
    $exePath = Join-Path $runnerDir 'quickdrop.exe'
    if (-not (Test-Path $exePath)) {
        throw "Expected executable not found at $exePath"
    }

    $totalBytes = (Get-ChildItem -Path $runnerDir -Recurse -File | Measure-Object -Property Length -Sum).Sum
    Write-Host "`nBuilt Windows executable: $exePath" -ForegroundColor Green
    Write-Host ("Bundle size: {0:N2} MB" -f ($totalBytes / 1MB)) -ForegroundColor Green

    # 7. Optional portable ZIP package.
    if ($PackageZip) {
        $stageDir = Join-Path $buildDir 'QuickDrop-Windows-x64'
        $zipPath = Join-Path $buildDir 'QuickDrop-Windows-x64.zip'

        if (Test-Path $stageDir) {
            Remove-Item -Path $stageDir -Recurse -Force
        }
        if (Test-Path $zipPath) {
            Remove-Item -Path $zipPath -Force
        }

        New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
        Copy-Item -Path (Join-Path $runnerDir '*') -Destination $stageDir -Recurse -Force
        Copy-Item -Path (Join-Path $PSScriptRoot 'setup_windows_firewall.ps1') -Destination $stageDir -Force

        $readmeContent = @"
QuickDrop for Windows (x64)
===========================

1. Extract this entire ZIP folder anywhere on your PC (keep quickdrop.exe, all .dll files, and the data\ folder together).
2. Double-click quickdrop.exe to launch QuickDrop.
3. Received files are automatically saved to:
     %USERPROFILE%\Downloads\QuickDrop
   (You can change the save folder and device name anytime in the Settings tab.)

Connecting with Android & Other Windows PCs
-------------------------------------------
- Connect both devices to the same Wi-Fi network (or a mobile hotspot).
- Open QuickDrop on the receiving device and turn on "Ready to Receive".
- Devices appear automatically in "Nearby Devices" (or use "Connect by IP" with the IP address shown on the Receive tab).
- If another device cannot see your Windows PC, allow QuickDrop on Private networks in Windows Defender Firewall,
  or right-click PowerShell -> "Run as administrator" and run:
    powershell -ExecutionPolicy Bypass -File .\setup_windows_firewall.ps1
  Required Private-network ports:
    - TCP 53317 (Encrypted HTTPS file transfers)
    - UDP 53318 (QuickDrop LAN peer discovery)
    - UDP 5353  (mDNS / Bonjour discovery)
"@
        Set-Content -Path (Join-Path $stageDir 'README-Windows.txt') -Value $readmeContent -Encoding UTF8

        Compress-Archive -Path (Join-Path $stageDir '*') -DestinationPath $zipPath -CompressionLevel Optimal
        $zipInfo = Get-Item $zipPath
        Write-Host ("Packaged portable ZIP: {0} ({1:N2} MB)" -f $zipInfo.FullName, ($zipInfo.Length / 1MB)) -ForegroundColor Green
    }

    # 8. Optional single-file Windows installer (QuickDrop-Setup.exe via Inno Setup 6).
    if ($BuildInstaller) {
        Write-Host "`n=== Building QuickDrop-Setup.exe (Inno Setup) ===" -ForegroundColor Cyan
        $isccExe = $null
        $isccCmd = Get-Command iscc -ErrorAction SilentlyContinue
        if ($isccCmd) {
            $isccExe = $isccCmd.Source
        } else {
            $candidatePaths = @(
                (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
                "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
                "$env:ProgramFiles\Inno Setup 6\ISCC.exe"
            )
            foreach ($candidate in $candidatePaths) {
                if (Test-Path $candidate) {
                    $isccExe = $candidate
                    break
                }
            }
        }

        if (-not $isccExe) {
            throw "Inno Setup (ISCC.exe) not found. Install it with: winget install JRSoftware.InnoSetup"
        }

        $issScript = Join-Path $windowsDir 'installer\quickdrop.iss'
        if (-not (Test-Path $issScript)) {
            throw "Inno Setup script not found at $issScript"
        }

        $appVersionStr = $verParts[0]
        & $isccExe "/DAppVersion=$appVersionStr" "/DSourceDir=$runnerDir" "/DOutputDir=$buildDir" $issScript
        if ($LASTEXITCODE -ne 0) {
            throw "Inno Setup compiler failed with exit code $LASTEXITCODE"
        }

        $installerPath = Join-Path $buildDir 'QuickDrop-Setup.exe'
        if (-not (Test-Path $installerPath)) {
            throw "Expected installer not found at $installerPath"
        }
        $installerInfo = Get-Item $installerPath
        Write-Host ("Built Windows installer: {0} ({1:N2} MB)" -f $installerInfo.FullName, ($installerInfo.Length / 1MB)) -ForegroundColor Green
    }
} finally {
    Pop-Location
}

