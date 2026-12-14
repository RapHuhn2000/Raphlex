; Inno-Setup-Skript für den Raphlex-Windows-Installer.
; Aufruf (aus der CI):
;   iscc /DAppVersion=1.2.3 /DSourceDir=<Release-Ordner> /DOutputDir=<Ziel> /DOutputBaseName=<Dateiname> installer\windows\raphlex.iss

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\dist"
#endif
#ifndef OutputBaseName
  #define OutputBaseName "Raphlex-" + AppVersion + "-windows-x64-setup"
#endif

#define AppName "Raphlex"
#define AppPublisher "RapHuhn2000"
#define AppUrl "https://github.com/RapHuhn2000/Raphlex"
#define AppExeName "raphlex.exe"

[Setup]
AppId={{6C1F0B6E-3A0D-4E3B-9F7C-5B2A8D1E4F70}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppUrl}
AppSupportURL={#AppUrl}/issues
AppUpdatesURL={#AppUrl}/releases
AppCopyright=Copyright (c) 2026 {#AppPublisher}
VersionInfoVersion={#AppVersion}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
LicenseFile=..\..\LICENSE
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBaseName}
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; Ermöglicht stille Updates durch den In-App-Updater (/VERYSILENT).
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
CloseApplications=force
RestartApplications=no
; Windows-Symbol-Cache nach Updates auffrischen (neues App-Icon in Taskleiste/Startmenü).
ChangesAssociations=yes

[Languages]
Name: "german"; MessagesFile: "compiler:Languages\German.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{group}\{cm:UninstallProgram,{#AppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
; Symbol-Cache leeren, damit angeheftete Taskleisten-Symbole das neue Icon zeigen.
Filename: "{sys}\ie4uinit.exe"; Parameters: "-show"; Flags: runhidden skipifdoesntexist
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
; Nach einem stillen Update (In-App-Updater) automatisch neu starten.
Filename: "{app}\{#AppExeName}"; Flags: nowait; Check: WizardSilent
