; Windows installer of Iris (Inno Setup 6.3 or later). Built by tools/ci/package.sh from the staged package (the export, config/,
; licenses/, docs/ and the app-local C++ runtime):
;   ISCC -DAppVersion=<version> -DSourceDir=<staged package> -DOutputDir=<dist> tools\installer\iris.iss
; writes <dist>\Iris-<version>-windows-x64-setup.exe.
;
; For all users (administrator, the default): C:\Program Files\Iris, a Windows Firewall rule for Iris (Sen's ether
; transport: discovery and data from hosts on other PCs). For the current user only (no administrator; the setup asks,
; or /CURRENTUSER): %LOCALAPPDATA%\Programs\Iris, no firewall rule (Windows asks at the first start).
; The configuration is config\ next to Iris.exe, writable by the users. An upgrade keeps it as the site left it; the
; release's own configuration is always in config.default\ to compare with. Uninstalling leaves config\.
; Silent: Iris-<version>-windows-x64-setup.exe /VERYSILENT [/CURRENTUSER] [/DIR=...] [/TASKS="firewall,desktopicon"]

#ifndef AppVersion
  #define AppVersion "0.0.0-dev"
#endif
#ifndef SourceDir
  #error Define SourceDir: the staged package (tools/ci/package.sh)
#endif
#ifndef OutputDir
  #define OutputDir "."
#endif

[Setup]
AppId={{6A0E4B9C-3F27-4D51-9E8A-1C5B7D2F4A63}
AppName=Iris
AppVersion={#AppVersion}
AppVerName=Iris {#AppVersion}
AppPublisher=Iris project
AppPublisherURL=https://github.com/Sanmopre/Iris
AppSupportURL=https://www.santiagomoliner.com/Iris/
AppComments=Image generator driven over Sen
DefaultDirName={autopf}\Iris
DefaultGroupName=Iris
DisableProgramGroupPage=yes
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=dialog commandline
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#OutputDir}
OutputBaseFilename=Iris-{#AppVersion}-windows-x64-setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
UninstallDisplayIcon={app}\Iris.exe
UninstallDisplayName=Iris {#AppVersion}
CloseApplications=yes
SetupLogging=yes

[Tasks]
Name: firewall; Description: "Allow Iris through Windows Firewall (Sen: hosts on other PCs)"; Check: IsAdminInstallMode
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[Dirs]
Name: "{app}\config"; Permissions: users-modify

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Excludes: "\config\*"; Flags: recursesubdirs createallsubdirs ignoreversion
; The site's configuration: written once, kept on upgrades and on uninstall
Source: "{#SourceDir}\config\*"; DestDir: "{app}\config"; Flags: recursesubdirs createallsubdirs onlyifdoesntexist uninsneveruninstall
; The release's configuration, to compare with
Source: "{#SourceDir}\config\*"; DestDir: "{app}\config.default"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{autoprograms}\Iris\Iris"; Filename: "{app}\Iris.exe"; WorkingDir: "{app}"
Name: "{autoprograms}\Iris\Check the configuration"; Filename: "{cmd}"; Parameters: "/k ""Iris.console.exe --headless --check-config"""; WorkingDir: "{app}"; Comment: "Checks config\ against the interface's schemas"
Name: "{autoprograms}\Iris\Configuration folder"; Filename: "{app}\config"
Name: "{autoprograms}\Iris\Logs and crash reports"; Filename: "{cmd}"; Parameters: "/c start """" ""%APPDATA%\Godot\app_userdata\Iris\logs"""; Flags: runminimized; Comment: "Godot's logs and crash-*.zip of this user"
Name: "{autoprograms}\Iris\Interface Control Document"; Filename: "{app}\docs\Iris_Sen_ICD.pdf"; Check: FileExists(ExpandConstant('{app}\docs\Iris_Sen_ICD.pdf'))
Name: "{autoprograms}\Iris\Documentation"; Filename: "https://www.santiagomoliner.com/Iris/"
Name: "{autoprograms}\Iris\Uninstall Iris"; Filename: "{uninstallexe}"
Name: "{autodesktop}\Iris"; Filename: "{app}\Iris.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""Iris"""; Flags: runhidden; Tasks: firewall
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall add rule name=""Iris"" dir=in action=allow program=""{app}\Iris.exe"" enable=yes profile=any"; Flags: runhidden; Tasks: firewall; StatusMsg: "Adding the firewall rule..."
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall add rule name=""Iris"" dir=in action=allow program=""{app}\Iris.console.exe"" enable=yes profile=any"; Flags: runhidden; Tasks: firewall
Filename: "{app}\Iris.exe"; Description: "Start Iris"; WorkingDir: "{app}"; Flags: postinstall nowait skipifsilent unchecked

[UninstallRun]
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""Iris"""; Flags: runhidden; RunOnceId: "IrisFirewall"; Check: IsAdminInstallMode

[UninstallDelete]
Type: filesandordirs; Name: "{app}\config.default"
