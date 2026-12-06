; Установщик PharmShop VPN (Inno Setup). Версию передаёт workflow: iscc /DAppVersion=1.2.3 installer\setup.iss
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId={{6F1B7C3E-5A52-4F6E-9C2B-0D4E7A9B1C11}
AppName=PharmShop VPN
AppVersion={#AppVersion}
AppPublisher=PharmShop
DefaultDirName={autopf}\PharmShop VPN
DefaultGroupName=PharmShop VPN
OutputDir=..\dist
OutputBaseFilename=PharmShopVPN-Setup-{#AppVersion}
SetupIconFile=..\assets\icon.ico
UninstallDisplayIcon={app}\pharmshop_vpn.exe
Compression=lzma2
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
CloseApplications=yes
WizardStyle=modern

[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
Name: "desktopicon"; Description: "Создать значок на рабочем столе"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\PharmShop VPN"; Filename: "{app}\pharmshop_vpn.exe"
Name: "{autodesktop}\PharmShop VPN"; Filename: "{app}\pharmshop_vpn.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\pharmshop_vpn.exe"; Description: "Запустить PharmShop VPN"; Flags: nowait postinstall skipifsilent
