# QuickDrop

A cross-platform (Android, iOS, macOS, Windows) local-network file and folder transfer app built with Flutter and Clean Architecture.

QuickDrop discovers nearby devices automatically over UDP LAN multicast/broadcast (`224.0.0.167:53318`, with per-interface routing for Windows multi-NIC systems) and mDNS/Bonjour (`_quickdrop._tcp`), transfers files and nested folders over **HTTPS with SHA-256 certificate fingerprint pinning** and **Accept/Decline approval**, saves received files automatically into `Downloads/QuickDrop`, and supports **Connect by IP** and **BLE nearby peer hints**.

---

## Architecture

```text
lib/
├── core/            # Constants, Material 3 themes, byte formatter, Windows firewall notes
├── domain/          # Pure Dart entities and repository contracts (zero Flutter/3rd-party deps)
│   ├── entities/    # DiscoveredDevice, TransferItem, IncomingTransferRequest, PairingPayload
│   └── repositories/# DiscoveryRepository, TransferServer/ClientRepository, security exceptions
├── data/            # Platform integrations, mappers, DTOs, archives, TLS, HTTP/HTTPS, BLE, QR URI
│   ├── datasources/ # Bonsoir mDNS, Shelf server, dart:io client, RSA TLS, ZIP, BLE, file picker,
│   │                # permissions, wakelock, desktop window manager, local IPv4 lookup
│   ├── models/      # TXT mapper, transfer DTOs, quickdrop://connect URI codec
│   └── repositories/# DiscoveryRepositoryImpl
└── presentation/    # Provider state managers, responsive screens, and Material 3 widgets
    ├── providers/   # DiscoveryProvider, SenderProvider, ReceiverProvider, AppLifecycleCoordinator
    ├── screens/     # HomeShell, SenderScreen, ReceiverScreen
    └── widgets/     # DeviceTile, TransferItemTile, IncomingRequestDialog, PinEntryDialog,
                     # PairingQrDialog, DirectConnectDialog, DesktopDropZone
```

### 10-Stage Build Summary
1. **Foundation & Clean Architecture** — Flutter skeleton (`android`, `ios`, `macos`, `windows`) and pure-Dart domain entities.
2. **Local Discovery (mDNS)** — `bonsoir` service broadcasting/discovery with deduplication, self-filtering, and TXT attribute mapping.
3. **Basic Sender UI** — Material 3 theme, `file_picker` datasource, `DiscoveryProvider`, `SenderProvider`, and responsive `SenderScreen`.
4. **Basic Receiver UI** — `IncomingTransferRequest`, `ReceiverProvider`, approval dialog, queue tiles, and responsive `HomeShell` (`NavigationRail` / `NavigationBar`).
5. **HTTP Transfer Logic** — Embedded `shelf` + `shelf_router` server and streaming `dart:io` client with collision handling and path sanitization.
6. **Security & Handshake** — Locally generated RSA-2048 self-signed X.509 certificates, SHA-256 fingerprint pinning, and 4-digit PIN pairing with rolling 60s rate limiting (`429` after 5 failed attempts).
7. **Multi-File & Folder Handling** — File-backed `archive` ZIP compression/extraction with Zip Slip protection, symlink refusal, and temp file cleanup.
8. **Background Execution & Permissions** — Native Android/iOS/macOS permissions & entitlements, NDK `27.0.12077973`, Kotlin `2.2.0`, `wakelock_plus`, and `AppLifecycleCoordinator`.
9. **Desktop Enhancements** — `window_manager` sizing/title, `desktop_drop` drag-and-drop intake, platform-aware keyboard shortcuts, and Windows Firewall guidance.
10. **Offline Fallback (BLE & QR Pairing) + Final Polish** — `quickdrop://connect` URI codec, QR code display (`qr_flutter`), camera QR scanner (`mobile_scanner`), manual IP/URI connect, BLE nearby hints (`flutter_blue_plus` + `flutter_ble_peripheral`), and `compileSdk = 36`.

---

## Security Model

- **Encrypted Transport:** Receiver generates and persists a 2048-bit RSA self-signed X.509 certificate and serves over HTTPS whenever `securityContext` is configured.
- **Certificate Pinning:** The SHA-256 DER fingerprint is advertised via mDNS TXT (`fp`) and QR URI (`fp`). Senders verify the peer certificate with constant-time comparison inside `badCertificateCallback` and abort on any mismatch (`CertificateMismatchException`).
- **4-Digit Pairing PIN & Rate Limiting:** Generated with `Random.secure()` and checked in constant time **before** displaying the receiver's approval dialog. Missing/wrong PINs return `401`; more than 5 failed attempts per IP within 60 seconds return `429 Too Many Requests`.
- **Upload & Archive Safety:** One-time session tokens protect `/api/v1/transfer/upload`. Filenames are stripped via `p.basename` with collision suffixes (`photo (1).jpg`). Incoming folder ZIPs pre-validate every entry against path traversal (`..`), absolute paths, null bytes, and symlinks (Zip Slip protection) and clean up partial extractions and temp `.zip` files.

---

## Platform Setup & Build Notes

### Android
- Configured with `compileSdk = 36`, `minSdk = 23`, `ndkVersion = "27.0.12077973"`, Java 17, and Kotlin Gradle Plugin `2.2.0`.
- Permissions declared in `android/app/src/main/AndroidManifest.xml`: `INTERNET`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`, `ACCESS_NETWORK_STATE`, `WAKE_LOCK`, `NEARBY_WIFI_DEVICES` (`neverForLocation`), `READ_EXTERNAL_STORAGE` (`maxSdkVersion="32"`), `CAMERA`, `BLUETOOTH_SCAN` (`neverForLocation`), `BLUETOOTH_ADVERTISE`, `BLUETOOTH_CONNECT`, and legacy `BLUETOOTH` / `BLUETOOTH_ADMIN` (`maxSdkVersion="30"`).
- **JDK Note:** If Android Studio's bundled JBR is Java 25 (incompatible with Gradle 8.10.2), build with JDK 21:
  ```powershell
  $env:GRADLE_OPTS = '-Dorg.gradle.java.home="C:\Program Files\Eclipse Adoptium\jdk-21.0.13.10002-hotspot"'
  # Recommended small Release APKs (~18–20 MB each with R8 shrinking):
  flutter build apk --release --split-per-abi
  # Or a single universal Release APK (~56 MB):
  flutter build apk --release
  ```

### iOS (iPhone & iPad)
- Targets **iOS 14.0+** (`ios/Podfile`, `ios/Runner.xcodeproj/project.pbxproj`, and `ios/Flutter/AppFrameworkInfo.plist`) with display name **`QuickDrop`**, native **iOS Cupertino HIG UI** (`CupertinoTabBar`, frosted `IosNavigationBar`, borderless inset grouped cards, `CupertinoAlertDialog`, `CupertinoSlidingSegmentedControl`), and friendly device name resolution via `UIDevice.current.name` (`com.quickdrop.quickdrop/platform`).
- `ios/Runner/Info.plist` includes `NSLocalNetworkUsageDescription`, `NSBonjourServices` (`_quickdrop._tcp`), `NSPhotoLibraryUsageDescription`, `NSBluetoothAlwaysUsageDescription`, `NSBluetoothPeripheralUsageDescription`, `UIFileSharingEnabled`, and `LSSupportsOpeningDocumentsInPlace`.
- Received files are saved automatically to **Files app → On My iPhone → QuickDrop** (`Documents/QuickDrop`), customizable in **Settings**.
- **Build on a Mac (outputs `QuickDrop-iOS-unsigned.ipa`, plus optional Simulator build with `--simulator`):**
  ```bash
  chmod +x scripts/build_ios.sh
  ./scripts/build_ios.sh
  ```
- **Build from Windows via GitHub Actions (no Mac required):**
  Push this repository to GitHub and run the **Build QuickDrop for iOS** workflow ([.github/workflows/build_ios.yml](.github/workflows/build_ios.yml)) on `macos-latest` to download `QuickDrop-iOS-unsigned.ipa` from the run artifacts.
- **Installing on an iPhone:** The CI archive is unsigned (`--no-codesign`). Install by re-signing with **AltStore**, **SideStore**, or **Sideloadly**, or open `ios/Runner.xcworkspace` in Xcode, pick your Apple Developer Team under *Signing & Capabilities*, connect your iPhone, and press **Run**. When prompted for Local Network access on first launch, tap **Allow**.

### macOS
- Targets **macOS 11.0+** (`macos/Podfile` + `macos/Runner.xcodeproj/project.pbxproj`) with product name **`QuickDrop.app`**, initial window sizing (`960×680`, min `640×520`) via `window_manager` (`hiddenWindowAtLaunch()` in `MainFlutterWindow.swift`), and friendly macOS device name resolution (`Host.current().localizedName` via `com.quickdrop.quickdrop/platform`).
- `macos/Runner/Info.plist` includes `CFBundleDisplayName` (`QuickDrop`), `NSLocalNetworkUsageDescription`, `NSBonjourServices` (`_quickdrop._tcp`), and `NSBluetoothAlwaysUsageDescription`.
- Both `DebugProfile.entitlements` and `Release.entitlements` disable App Sandbox for direct DMG/ZIP distribution (so `~/Downloads/QuickDrop` saves directly to Finder's Downloads folder, custom save folders persist, and UDP LAN discovery `224.0.0.167:53318` works without Apple's App-Store-only multicast entitlement) while keeping `network.client`, `network.server`, `files.user-selected.read-write`, `files.downloads.read-write`, and `device.bluetooth`.
- **Build on a Mac (outputs `QuickDrop.app`, `QuickDrop-macOS.dmg`, and `QuickDrop-macOS.zip`):**
  ```bash
  chmod +x scripts/build_macos.sh
  ./scripts/build_macos.sh
  ```
- **Build from Windows via GitHub Actions (no Mac required):**
  Push this repository to GitHub and trigger the **Build QuickDrop for macOS** workflow ([.github/workflows/build_macos.yml](.github/workflows/build_macos.yml)) on `macos-latest` to download `QuickDrop-macOS.dmg` and `QuickDrop-macOS.zip` from the run artifacts.
- **First launch note (unsigned build):** Right-click `QuickDrop.app` → **Open** → **Open** (or run `xattr -cr /Applications/QuickDrop.app`), and click **Allow** when macOS asks for Local Network access.

### Windows
- **Build Single-File Installer (`QuickDrop-Setup.exe`) & Portable ZIP (works with Visual Studio 2026 / 2022 / 2019 + Inno Setup 6):**
  ```powershell
  pwsh -File scripts/build_windows.ps1 -Configuration Release -PackageZip -BuildInstaller
  ```
  - **Single-file Windows Installer (recommended):** `build/windows/x64/QuickDrop-Setup.exe` — installs QuickDrop with Start Menu & Desktop shortcuts, an Uninstaller in Windows *Installed Apps*, and automatic Windows Defender Firewall rules (Private networks).
  - **Standalone app folder:** `build/windows/x64/runner/Release/quickdrop.exe`
  - **Portable ZIP:** `build/windows/x64/QuickDrop-Windows-x64.zip`
  - Also built automatically via [.github/workflows/build_windows.yml](.github/workflows/build_windows.yml).
- **Windows Firewall (required for Windows ↔ Android and Windows ↔ Windows discovery):**
  Allow QuickDrop through **Windows Defender Firewall** on **Private networks** for:
  - Inbound/outbound **TCP `53317`** (HTTPS file transfers)
  - Inbound/outbound **UDP `53318`** (QuickDrop LAN peer discovery)
  - Inbound/outbound **UDP `5353`** (mDNS/Bonjour discovery)
  - Or run `scripts/setup_windows_firewall.ps1` from an elevated (Administrator) PowerShell prompt.
- **Received Files:** Automatically saved to `%USERPROFILE%\Downloads\QuickDrop` (customizable in the **Settings** tab).

---

## Verification

```powershell
flutter analyze
flutter test
```
