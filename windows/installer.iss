[Setup]
AppId=com.malpern.keycap-launcher
AppName=Keycap Launcher
AppVersion=0.1.0
DefaultDirName={localappdata}\Programs\Keycap Launcher
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
OutputDir=..\build
OutputBaseFilename=Keycap-Launcher-Windows-x64
UninstallDisplayIcon={app}\KeycapLauncher.exe
[Files]
Source: "..\build\windows\Release\KeycapLauncher.exe"; DestDir: "{app}"
[Tasks]
Name: login; Description: "Start Keycap Launcher when I sign in"; Flags: unchecked
[Icons]
Name: "{userprograms}\Keycap Launcher"; Filename: "{app}\KeycapLauncher.exe"
Name: "{userstartup}\Keycap Launcher"; Filename: "{app}\KeycapLauncher.exe"; Parameters: "--background"; Tasks: login
[Run]
Filename: "{app}\KeycapLauncher.exe"; Description: "Open Keycap Launcher"; Flags: postinstall nowait skipifsilent
[Registry]
Root: HKCU; Subkey: "Software\Keycap Launcher"; Flags: uninsdeletekey
