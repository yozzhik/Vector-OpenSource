#ifndef AppBuild
  #error AppBuild must be supplied
#endif
#ifndef BundleDir
  #error BundleDir must be supplied
#endif
#ifndef TargetDir
  #error TargetDir must be supplied
#endif
#ifndef IconPath
  #error IconPath must be supplied
#endif

[Setup]
AppId=VectorDesktop-OpenSource
AppName=Vector OpenSource
AppVersion=1.0.{#AppBuild}
DefaultDirName={localappdata}\Programs\Vector-OpenSource
DefaultGroupName=Vector OpenSource
SetupIconFile={#IconPath}
UninstallDisplayIcon={app}\vector.exe
UninstallDisplayName=Vector OpenSource
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#TargetDir}
OutputBaseFilename=Vector-Setup-x64-{#AppBuild}
Compression=lzma2
SolidCompression=yes
CloseApplications=yes
RestartApplications=no
LicenseFile={#BundleDir}\LICENSE

[Files]
Source: "{#BundleDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Vector OpenSource"; Filename: "{app}\vector.exe"; AppUserModelID: "yozzhik.VectorOpenSource"

[Run]
Filename: "{app}\vector.exe"; Description: "Launch Vector OpenSource"; Flags: nowait postinstall skipifsilent
