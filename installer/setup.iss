#ifndef Payload
#error Payload directory required
#endif
#ifndef Version
#define Version "0.34.0"
#endif
[Setup]
#ifdef Trial
AppId=SimLab.STM32F103.Trial33C
DefaultDirName={localappdata}\Programs\SimLab-Trial33C
#else
AppId=SimLab.STM32F103.Desktop
DefaultDirName={localappdata}\Programs\SimLab
#endif
AppName=SimLab
AppVersion={#Version}
AppVerName=SimLab {#Version} · 完整版
DisableDirPage=no
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern dark
WizardSizePercent=115
DisableWelcomePage=no
DisableProgramGroupPage=yes
OutputDir=..\.build-local
#ifdef Trial
OutputBaseFilename=SimLab-Check
#else
OutputBaseFilename=SimLab-Setup-x64
#endif
Compression=lzma2/fast
SolidCompression=yes
UninstallDisplayIcon={app}\SimLab.exe
CloseApplications=yes
RestartApplications=no
ChangesAssociations=yes
UsePreviousAppDir=yes
UsePreviousTasks=yes
[Languages]
Name: "zh"; MessagesFile: "..\.build-local\zh.isl"
[Messages]
WelcomeLabel1=安装 SimLab
WelcomeLabel2=STM32F103  ·  3D 仿真工作台%n%n完整版包含 3D 实验、C 编译器、clangd 代码补全和 HAL GPIO 支持。%n%n请选择当前账户可写的专用文件夹。工程和编译记录将单独保存。
[Files]
Source: "{#Payload}\*"; Excludes: "Run-Managed.cmd,使用说明.txt,tests\portable.ps1,tools\setup-hal.ps1,__pycache__\*,*.pyc"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs
[Run]
Filename: "{app}\SimLab.exe"; Description: "启动 SimLab"; Flags: nowait postinstall skipifsilent
#ifdef Trial
#define LinkName "SimLab Trial33C"
#define Ext ".simlab33ctest"
#define Prog "SimLab.Trial33C"
#else
#define LinkName "SimLab"
#define Ext ".simlab"
#define Prog "SimLab.Project"
#endif
[Tasks]
Name: "desktop"; Description: "创建桌面快捷方式"
Name: "associate"; Description: "使用 SimLab 打开 {#Ext} 工程文件"
[Icons]
#ifndef Trial
Name: "{userprograms}\SimLab 检查更新"; Filename: "{app}\SimLab.exe"; Parameters: "--update"; WorkingDir: "{app}"
#endif
Name: "{userprograms}\{#LinkName}"; Filename: "{app}\SimLab.exe"; WorkingDir: "{app}"
Name: "{userdesktop}\{#LinkName}"; Filename: "{app}\SimLab.exe"; WorkingDir: "{app}"; Tasks: desktop
[Registry]
Root: HKCU; Subkey: "Software\Classes\{#Ext}\OpenWithProgids"; ValueType: none; ValueName: "{#Prog}"; Flags: uninsdeletevalue uninsdeletekeyifempty; Tasks: associate
Root: HKCU; Subkey: "Software\Classes\{#Ext}"; ValueType: string; ValueData: "{#Prog}"; Flags: createvalueifdoesntexist; Tasks: associate
Root: HKCU; Subkey: "Software\Classes\{#Prog}"; ValueType: string; ValueData: "SimLab 工程"; Flags: uninsdeletekey; Tasks: associate
Root: HKCU; Subkey: "Software\Classes\{#Prog}\DefaultIcon"; ValueType: string; ValueData: """{app}\SimLab.exe"",0"; Tasks: associate
Root: HKCU; Subkey: "Software\Classes\{#Prog}\shell\open\command"; ValueType: string; ValueData: """{app}\SimLab.exe"" ""%1"""; Tasks: associate
[Code]
procedure CurUninstallStepChanged(Step: TUninstallStep);
var
  Current: String;
begin
  if (Step = usPostUninstall) and RegQueryStringValue(HKCU, 'Software\Classes\{#Ext}', '', Current)
     and (Current = '{#Prog}') then begin
    RegDeleteValue(HKCU, 'Software\Classes\{#Ext}', '');
    RegDeleteKeyIfEmpty(HKCU, 'Software\Classes\{#Ext}');
  end;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  Entry: TFindRec;
  Path: String;
begin
  Result := True;
  if CurPageID <> wpSelectDir then exit;
  Path := AddBackslash(WizardDirValue);
  if FileExists(Path + 'SimLab.exe') and FileExists(Path + 'godot_project\Main.tscn') then exit;
  if FindFirst(Path + '*', Entry) then
  try
    repeat
      if (Entry.Name <> '.') and (Entry.Name <> '..') then begin
        SuppressibleMsgBox('请选择空文件夹，以免覆盖其他文件。', mbError, MB_OK, IDOK);
        Result := False;
        exit;
      end;
    until not FindNext(Entry);
  finally
    FindClose(Entry);
  end;
end;
