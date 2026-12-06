; Оболочка установщика. Сам установщик (окно в стиле приложения) — это Flutter-программа из installer_app/.
; Inno Setup здесь нужен только, чтобы выдать всё одним файлом PharmShopVPN-Setup-X.exe:
; он распаковывает ui.zip во временную папку, запускает pharmshop_setup.exe и передаёт ему аргументы (/VERYSILENT и др.).
; Версию передаёт workflow: iscc /DAppVersion=1.2.3 installer\setup.iss
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId={{6F1B7C3E-5A52-4F6E-9C2B-0D4E7A9B1C11}
AppName=PharmShop VPN
AppVersion={#AppVersion}
AppPublisher=PharmShop
CreateAppDir=no
Uninstallable=no
DisableWelcomePage=yes
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
DisableFinishedPage=yes
OutputDir=..\dist
OutputBaseFilename=PharmShopVPN-Setup-{#AppVersion}
SetupIconFile=..\assets\icon.ico
PrivilegesRequired=lowest
ArchitecturesInstallIn64BitMode=x64compatible
Compression=none

[Files]
Source: "ui.zip"; DestDir: "{tmp}"; Flags: dontcopy

[Code]
function InitializeSetup(): Boolean;
var
  Dir, Params, Tar: String;
  I, Code: Integer;
begin
  Result := False; { окна мастера Inno не нужны: всё показывает pharmshop_setup.exe }
  Dir := ExpandConstant('{tmp}\ui');
  ForceDirectories(Dir);
  ExtractTemporaryFile('ui.zip');
  if IsWin64 then
    Tar := ExpandConstant('{sysnative}\tar.exe')
  else
    Tar := ExpandConstant('{sys}\tar.exe');
  if not Exec(Tar, '-xf "' + ExpandConstant('{tmp}\ui.zip') + '" -C "' + Dir + '"', '', SW_HIDE, ewWaitUntilTerminated, Code) or (Code <> 0) then
  begin
    MsgBox('Не удалось распаковать установщик. Скачайте его заново.', mbError, MB_OK);
    Exit;
  end;
  Params := '';
  for I := 1 to ParamCount do
    Params := Params + ' "' + ParamStr(I) + '"';
  Exec(Dir + '\pharmshop_setup.exe', Params, Dir, SW_SHOW, ewWaitUntilTerminated, Code);
end;
