#ifndef AppVersion
  #define AppVersion "1.5.2"
#endif
#ifndef StageDir
  #define StageDir "..\build\win-stage\simple-download-manager"
#endif
#ifndef OutDir
  #define OutDir "..\build"
#endif

[Setup]
AppId={{8E74A2B1-5F2C-4D88-9F1A-6E13B5E92E44}
AppName=Simple Download Manager
AppVersion={#AppVersion}
AppPublisher=SanthoshKumar G
AppPublisherURL=https://github.com/gskumar-lab/oma-qdl
DefaultDirName={localappdata}\Programs\Simple Download Manager
DefaultGroupName=Simple Download Manager
PrivilegesRequired=lowest
OutputDir={#OutDir}
OutputBaseFilename=simple-download-manager-{#AppVersion}-win64-setup
SetupIconFile=..\pkgbuild\simple-download-manager.ico
UninstallDisplayIcon={app}\simple-download-manager.exe
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[Files]
Source: "{#StageDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Simple Download Manager"; Filename: "{app}\simple-download-manager.exe"
Name: "{autodesktop}\Simple Download Manager"; Filename: "{app}\simple-download-manager.exe"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Classes\simple-download-manager"; ValueType: string; ValueData: "URL:Simple Download Manager Protocol"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\simple-download-manager"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\simple-download-manager\DefaultIcon"; ValueType: string; ValueData: """{app}\simple-download-manager.exe"",0"
Root: HKCU; Subkey: "Software\Classes\simple-download-manager\shell\open\command"; ValueType: string; ValueData: """{app}\simple-download-manager.exe"" ""%1"""

[Run]
Filename: "{app}\simple-download-manager.exe"; Description: "{cm:LaunchProgram,Simple Download Manager}"; Flags: nowait postinstall skipifsilent
