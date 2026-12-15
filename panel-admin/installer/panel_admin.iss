; Instalador de Windows del panel de administración (Inno Setup 6).
; Lo compila el flujo .github/workflows/panel-instalador.yml:
;   iscc /DAppVersion=1.0.0 panel-admin\installer\panel_admin.iss

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId={{6B0C3E5A-8F1D-4C7B-9A2E-2D5F7C1B9E40}
AppName=Panel de administración
AppVersion={#AppVersion}
AppPublisher=Alvaro
DefaultDirName={localappdata}\Programs\Panel de administracion
DefaultGroupName=Panel de administración
DisableProgramGroupPage=yes
; Sin permisos de administrador: se instala solo para tu usuario.
PrivilegesRequired=lowest
OutputDir=..\build\installer
OutputBaseFilename=PanelAdmin-{#AppVersion}-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\panel_admin.exe
SetupIconFile=..\windows\runner\resources\app_icon.ico

[Languages]
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "desktopicon"; Description: "Crear un acceso directo en el escritorio"; GroupDescription: "Accesos directos:"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Panel de administración"; Filename: "{app}\panel_admin.exe"
Name: "{autodesktop}\Panel de administración"; Filename: "{app}\panel_admin.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\panel_admin.exe"; Description: "Abrir el panel"; Flags: nowait postinstall skipifsilent
