; QuickDrop Windows Single-File Installer Script (Inno Setup 6)
; Compiles build\windows\x64\runner\Release into build\windows\x64\QuickDrop-Setup.exe

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif

#ifndef OutputDir
  #define OutputDir "..\..\build\windows\x64"
#endif

[Setup]
AppId={{7E8E7A26-4E7C-4D7B-9C4E-5F2B8A1D3E9F}
AppName=QuickDrop
AppVersion={#AppVersion}
AppVerName=QuickDrop {#AppVersion}
AppPublisher=QuickDrop
AppPublisherURL=https://github.com/akanbisamuel045-tech/QUICKDROP
AppSupportURL=https://github.com/akanbisamuel045-tech/QUICKDROP
AppUpdatesURL=https://github.com/akanbisamuel045-tech/QUICKDROP
DefaultDirName={autopf}\QuickDrop
DefaultGroupName=QuickDrop
AllowNoIcons=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=dialog
OutputDir={#OutputDir}
OutputBaseFilename=QuickDrop-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\quickdrop.exe
UninstallDisplayName=QuickDrop
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
DisableProgramGroupPage=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "firewall"; Description: "Allow QuickDrop through Windows Defender Firewall (Private networks)"; GroupDescription: "Network Discovery:"; Check: IsAdminInstallMode

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\..\scripts\setup_windows_firewall.ps1"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\QuickDrop"; Filename: "{app}\quickdrop.exe"
Name: "{autodesktop}\QuickDrop"; Filename: "{app}\quickdrop.exe"; Tasks: desktopicon

[Run]
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""{app}\setup_windows_firewall.ps1"""; StatusMsg: "Configuring Windows Defender Firewall for local discovery..."; Flags: runhidden waituntilterminated; Tasks: firewall; Check: IsAdminInstallMode
Filename: "{app}\quickdrop.exe"; Description: "{cm:LaunchProgram,QuickDrop}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""{app}\setup_windows_firewall.ps1"" -Remove"; RunOnceId: "RemoveQuickDropFirewallRules"; Flags: runhidden waituntilterminated; Check: IsAdminInstallMode

