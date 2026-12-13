; ==================================================
; Fallback version for local builds. CI passes the pubspec version in:
;   ISCC /DAppVersion=<x.y.z> /DBuildNumber=<n> setup.iss
; ISPP deletes an existing variable before assigning it, so these #defines stay
; inside #ifndef for the command-line values to survive.
#ifndef AppVersion
#define AppVersion "2.0.0"
#endif
#ifndef BuildNumber
#define BuildNumber "1"
#endif
; ==================================================

#define FullVersion AppVersion + "." + BuildNumber

[Setup]
AppName=GroovyBox
AppVersion={#AppVersion}
AppPublisher=dev.solsynth
AppPublisherURL=https://solsynth.dev
AppUpdatesURL=https://github.com/Solsynth/GroovyBox/releases
AppCopyright=Copyright © 2026 dev.solsynth
VersionInfoVersion={#FullVersion}
UninstallDisplayName=GroovyBox
UninstallDisplayIcon={app}\GroovyBox.exe

DefaultDirName={commonpf}\GroovyBox
; Reuse the directory of an existing installation so an unattended update
; (/SILENT) replaces the same files the running build came from.
UsePreviousAppDir=yes

OutputDir=.\Installer
OutputBaseFilename=windows-x86_64-setup
SetupIconFile=.\windows\runner\resources\app_icon.ico

Compression=lzma2/ultra64
SolidCompression=yes
LZMAUseSeparateProcess=yes
LZMANumBlockThreads=4

ArchitecturesAllowed=x64compatible
PrivilegesRequired=admin

[Files]
Source: ".\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\GroovyBox"; Filename: "{app}\GroovyBox.exe"; IconFilename: "{app}\GroovyBox.exe"
Name: "{group}\{cm:UninstallProgram,GroovyBox}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\GroovyBox"; Filename: "{app}\GroovyBox.exe"; Tasks: desktopicon

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Run]
Filename: "{app}\GroovyBox.exe"; Description: "Launch GroovyBox"; Flags: nowait postinstall skipifsilent
; The updater runs this installer with /SILENT, and Setup closes the running
; GroovyBox through the Restart Manager before replacing its files. Nothing is
; left on screen afterwards and RestartApplications cannot bring it back
; (Flutter's Windows runner never calls RegisterApplicationRestart), so relaunch
; the installed build with the original, non-elevated user token.
Filename: "{app}\GroovyBox.exe"; Flags: nowait runasoriginaluser skipifnotsilent

; Stop the app before removing files locked by Flutter/WebView2.
[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/F /T /IM GroovyBox.exe"; Flags: runhidden waituntilterminated skipifdoesntexist

[UninstallDelete]
Type: files; Name: "{group}\GroovyBox.lnk"
Type: files; Name: "{autodesktop}\GroovyBox.lnk"
