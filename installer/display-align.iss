;; Display Align — Windows 사용자별 설치 인스톨러 (Inno Setup 6).
;;
;;  - 관리자 권한 불필요: %LOCALAPPDATA%\Programs\Display Align 에 설치.
;;  - 다국어: 한국어(installer/Korean.isl, 비공식 번역) + 영어(기본).
;;  - 앱이 실행 중이면 뮤텍스(Global\dev.displayalign.DisplayAlign.v1)로
;;    감지해 닫기를 안내한다.
;;
;; 빌드: tool/make_installer.ps1 (버전은 pubspec.yaml에서 주입).

#define MyAppName "Display Align"
#ifndef AppVersion
#define AppVersion "0.1.3"
#endif
#define MyAppExeName "display_alignment.exe"
#define MyAppMutex "Global\dev.displayalign.DisplayAlign.v1"

[Setup]
AppId={{9F6C2A81-4B3E-4D57-9A2C-1E8B7D60C5F4}
AppName={#MyAppName}
AppVersion={#AppVersion}
AppPublisher=Display Align
DefaultDirName={localappdata}\Programs\{#MyAppName}
; 사용자별 설치 — UAC 없이 설치/제거.
PrivilegesRequired=lowest
WizardStyle=modern
; 바로가기는 시작 메뉴 Programs 루트에 만든다({autoprograms}) — 하위 폴더를
; 쓰지 않으므로 그룹 페이지를 표시하지 않는다. DefaultGroupName을 지정하지
; 않으면 그 페이지의 기본값이 문자 그대로 "(Default)"가 되어, 사용자가 그대로
; 진행 시 "(Default)" 이름의 시작 메뉴 폴더가 만들어질 수 있다(지정 필수).
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
; 설치 중 언어 선택 대화상자(시스템 로케일이 기본 선택).
ShowLanguageDialog=yes
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
; 실행 중 감지 — 앱의 네임드 뮤텍스.
AppMutex={#MyAppMutex}
CloseApplications=no
Compression=lzma2/max
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build\installer
OutputBaseFilename=DisplayAlign-Setup-{#AppVersion}

[Languages]
Name: "ko"; MessagesFile: "Korean.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[CustomMessages]
; ko (Korean.isl에는 앱 고유 문구가 없으므로 여기서 정의)
ko.InstallRunningCheck=설치를 계속하려면 Display Align을 먼저 종료하세요.
en.InstallRunningCheck=Close Display Align before continuing setup.
ko.LaunchAfter=Display Align 실행
en.LaunchAfter=Launch Display Align

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; \
    GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; \
    Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
; 시작 메뉴 바로가기 — 앱이 매 실행 시 AUMID 속성을 다시 심는다(토스트 앱
; 이름 표기용, windows/runner/app_shortcut.cpp). 제거 시 인스톨러가 정리.
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; \
    Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchAfter}"; \
    Flags: nowait postinstall skipifsilent
