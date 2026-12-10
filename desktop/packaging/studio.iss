[Setup]
AppId={{CA4AD848-FAAC-4708-A0BE-8074739D7273}
AppName=Game Dubbing Studio
AppVersion={#StudioVersion}
AppPublisher=Hecatoncheir
DefaultDirName={localappdata}\Programs\Game Dubbing Studio
DefaultGroupName=Game Dubbing Studio
UninstallDisplayIcon={app}\game_dubbing_studio.exe
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
Compression=lzma2
SolidCompression=yes
OutputDir={#DistDir}
OutputBaseFilename={#AssetName}
SetupIconFile=..\windows\runner\resources\app_icon.ico

[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Files]
Source: "{#BundleDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Game Dubbing Studio"; Filename: "{app}\game_dubbing_studio.exe"

[Run]
Filename: "{app}\game_dubbing_studio.exe"; Description: "{cm:LaunchProgram,Game Dubbing Studio}"; Flags: nowait postinstall skipifsilent
