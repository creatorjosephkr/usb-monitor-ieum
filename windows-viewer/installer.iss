#ifndef MyAppVersion
  #define MyAppVersion "1.8.0"
#endif

[Setup]
AppId={{7F6A3C2E-4D1B-4E9A-9B72-IEUMWIN00001}
AppName=이음 (ieum)
AppVersion={#MyAppVersion}
AppPublisher=creatorjosephkr
AppPublisherURL=https://github.com/creatorjosephkr/usb-monitor-ieum
AppSupportURL=https://github.com/creatorjosephkr/usb-monitor-ieum
DefaultDirName={autopf}\ieum
DefaultGroupName=이음 (ieum)
OutputDir=dist
OutputBaseFilename=ieum-v{#MyAppVersion}-windows-setup
SetupIconFile=icon.ico
UninstallDisplayIcon={app}\icon.ico
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "korean"; MessagesFile: "compiler:Languages\Korean.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "dist\ieum-viewer.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "icon.ico"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\이음 (ieum)"; Filename: "{app}\ieum-viewer.exe"; IconFilename: "{app}\icon.ico"
Name: "{autodesktop}\이음 (ieum)"; Filename: "{app}\ieum-viewer.exe"; IconFilename: "{app}\icon.ico"; Tasks: desktopicon

[Run]
Filename: "{app}\ieum-viewer.exe"; Description: "{cm:LaunchProgram,이음 (ieum)}"; Flags: nowait postinstall skipifsilent
