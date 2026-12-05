; Windows 安装包脚本（Inno Setup 6）喵～
; 装到当前用户目录，不需要管理员权限喵～
#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
AppId={{53D665A4-ED91-4BDC-95C6-33C2417EAFBF}
AppName=XHTI Fetch
AppVersion={#AppVersion}
AppPublisher=星晖科创 XHTI
AppPublisherURL=https://www.xhti.com.cn
DefaultDirName={localappdata}\Programs\XHTI Fetch
DefaultGroupName=XHTI Fetch
PrivilegesRequired=lowest
OutputBaseFilename=XHTI-Tools-{#AppVersion}-windows-x64-setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\xhti_fetch.exe
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{group}\XHTI Fetch"; Filename: "{app}\xhti_fetch.exe"
Name: "{autodesktop}\XHTI Fetch"; Filename: "{app}\xhti_fetch.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\xhti_fetch.exe"; Description: "打开 XHTI Fetch"; Flags: nowait postinstall skipifsilent
