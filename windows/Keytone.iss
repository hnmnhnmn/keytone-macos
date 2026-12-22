; Packs release\Keytone-Setup-<version>.exe. Installs for the current user, so no administrator is needed.
#define Version Trim(FileRead(FileOpen("..\VERSION")))
[Setup]
AppId={{6B0B6B7C-3E0D-4B57-9C1E-6A7D2C5F1E93}
AppName=Keytone
AppVersion={#Version}
AppPublisher=Huy
AppPublisherURL=https://github.com/hnmnhnmn/keytone-macos
DefaultDirName={localappdata}\Programs\Keytone
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
MinVersion=10.0.17763
OutputDir=..\release
OutputBaseFilename=Keytone-Setup-{#Version}
SetupIconFile=obj\assets\Keytone.ico
UninstallDisplayIcon={app}\Keytone.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=no
ShowLanguageDialog=no
[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "de"; MessagesFile: "compiler:Languages\German.isl"
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"
Name: "ja"; MessagesFile: "compiler:Languages\Japanese.isl"
Name: "pt"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"
Name: "ru"; MessagesFile: "compiler:Languages\Russian.isl"
[Files]
Source: "bin\Release\net48\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
[Icons]
Name: "{autoprograms}\Keytone"; Filename: "{app}\Keytone.exe"
[Run]
Filename: "{app}\Keytone.exe"; Description: "{cm:LaunchProgram,Keytone}"; Flags: nowait postinstall
[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/f /im Keytone.exe"; Flags: runhidden; RunOnceId: "Quit"
[Registry]
Root: HKCU; Subkey: "Software\Keytone"; Flags: uninsdeletekey dontcreatekey
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "Keytone"; ValueType: none; Flags: uninsdeletevalue dontcreatekey
[Code]
// An update replaces the running copy.
function PrepareToInstall(var NeedsRestart: Boolean): String;
var Code: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/f /im Keytone.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Sleep(500);
  Result := '';
end;
