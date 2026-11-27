Unicode true
!include "MUI2.nsh"
!include "x64.nsh"
!include "WinVer.nsh"
Name "IPS Lichtpult"
OutFile "${OUTFILE}"
InstallDir "$LOCALAPPDATA\Programs\IPS Lichtpult"
RequestExecutionLevel user
SetCompressor /SOLID zlib
BrandingText "IchPrompteSongs"
VIProductVersion "1.2.0.0"
VIAddVersionKey /LANG=1031 "ProductName" "IPS Lichtpult"
VIAddVersionKey /LANG=1031 "FileDescription" "IPS Lichtpult installieren"
VIAddVersionKey /LANG=1031 "CompanyName" "IchPrompteSongs"
VIAddVersionKey /LANG=1031 "LegalCopyright" "Peer Breier - IchPrompteSongs"
VIAddVersionKey /LANG=1031 "FileVersion" "1.2"
!define MUI_ICON "MiniSpiderFX.ico"
!define MUI_UNICON "MiniSpiderFX.ico"
!define MUI_WELCOMEPAGE_TITLE "IPS Lichtpult installieren"
!define MUI_WELCOMEPAGE_TEXT "Klicke auf Installieren. Danach findest du das Lichtpult im Startmenü und auf dem Desktop."
!define MUI_PAGE_CUSTOMFUNCTION_SHOW WelcomeShow
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_TITLE "IPS Lichtpult ist bereit"
!define MUI_FINISHPAGE_TEXT "Öffne IPS Lichtpult über das Startmenü oder den Desktop. Im Lichtpult findest du die Kurzanleitung."
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "German"
!define uninstallKey "Software\Microsoft\Windows\CurrentVersion\Uninstall\IchPrompteSongs.MiniSpiderFX"

!macro checkClosed
    FindWindow $0 "MiniSpiderFXDesk"
    ${If} $0 != 0
        MessageBox MB_OK|MB_ICONINFORMATION "IPS Lichtpult ist geöffnet. Bitte schließe das Lichtpult und starte diesen Vorgang erneut." /SD IDOK
        SetErrorLevel 2
        Abort
    ${EndIf}
!macroend

Function WelcomeShow
    GetDlgItem $0 $HWNDPARENT 1
    SendMessage $0 ${WM_SETTEXT} 0 "STR:Installieren"
FunctionEnd

Function .onInit
    ${IfNot} ${RunningX64}
    ${OrIfNot} ${AtLeastBuild} 14393
        MessageBox MB_OK "Diese Ausgabe benötigt Windows 10 (ab Version 1607) oder Windows 11 mit 64 Bit." /SD IDOK
        SetErrorLevel 1
        Abort
    ${EndIf}
    SetRegView 64
    !insertmacro checkClosed
    ; Update the original per-user installation in place.
    ReadRegStr $0 HKCU "${uninstallKey}" "DisplayIcon"
    ${If} $0 == "$LOCALAPPDATA\Programs\MiniSpider FX\MiniSpiderFX.exe"
    ${OrIf} $0 == "$LOCALAPPDATA\Programs\MiniSpider FX\IPSLichtpult.exe"
        StrCpy $INSTDIR "$LOCALAPPDATA\Programs\MiniSpider FX"
    ${EndIf}
FunctionEnd

Function un.onInit
    SetRegView 64
    !insertmacro checkClosed
FunctionEnd

Section
    SetShellVarContext current
    SetOutPath "$INSTDIR"
    File "${PAYLOAD}/IPSLichtpult.exe"
    File "../docs/Kurzanleitung.pdf"
    File "../LICENSE"
    File "../NOTICE"
    File "../THIRD-PARTY-LICENSES.txt"
    SetOutPath "$INSTDIR\Lizenzen"
    File /oname=cpp-httplib.txt "vendor/cpp-httplib/LICENSE"
    File /oname=nlohmann-json.txt "vendor/nlohmann/LICENSE.MIT"
    File "licenses/Apache-2.0.txt"
    File "licenses/libcxx.txt"
    File "licenses/libcxxabi.txt"
    File "licenses/libunwind.txt"
    File "licenses/compiler-rt.txt"
    File "licenses/LLVM.txt"
    File "licenses/NSIS.txt"
    File "licenses/MinGW-w64.txt"
    SetOutPath "$INSTDIR"
    WriteUninstaller "$INSTDIR\Deinstallieren.exe"
    CreateShortcut "$SMPROGRAMS\IPS Lichtpult.lnk" "$INSTDIR\IPSLichtpult.exe"
    CreateShortcut "$DESKTOP\IPS Lichtpult.lnk" "$INSTDIR\IPSLichtpult.exe"
    ${If} $INSTDIR == "$LOCALAPPDATA\Programs\MiniSpider FX"
        Delete "$INSTDIR\MiniSpiderFX.exe"
        Delete "$SMPROGRAMS\MiniSpider FX.lnk"
        Delete "$DESKTOP\MiniSpider FX.lnk"
    ${EndIf}
    WriteRegStr HKCU "${uninstallKey}" "DisplayName" "IPS Lichtpult"
    WriteRegStr HKCU "${uninstallKey}" "DisplayVersion" "1.2"
    WriteRegStr HKCU "${uninstallKey}" "Publisher" "IchPrompteSongs"
    WriteRegStr HKCU "${uninstallKey}" "DisplayIcon" "$INSTDIR\IPSLichtpult.exe"
    WriteRegStr HKCU "${uninstallKey}" "UninstallString" '"$INSTDIR\Deinstallieren.exe"'
    WriteRegDWORD HKCU "${uninstallKey}" "NoModify" 1
    WriteRegDWORD HKCU "${uninstallKey}" "NoRepair" 1
SectionEnd

Section "Uninstall"
    SetShellVarContext current
    Delete "$SMPROGRAMS\IPS Lichtpult.lnk"
    Delete "$DESKTOP\IPS Lichtpult.lnk"
    Delete "$INSTDIR\IPSLichtpult.exe"
    Delete "$INSTDIR\Kurzanleitung.pdf"
    Delete "$INSTDIR\LICENSE"
    Delete "$INSTDIR\NOTICE"
    Delete "$INSTDIR\THIRD-PARTY-LICENSES.txt"
    Delete "$INSTDIR\Lizenzen\Apache-2.0.txt"
    Delete "$INSTDIR\Lizenzen\libcxx.txt"
    Delete "$INSTDIR\Lizenzen\libcxxabi.txt"
    Delete "$INSTDIR\Lizenzen\libunwind.txt"
    Delete "$INSTDIR\Lizenzen\compiler-rt.txt"
    Delete "$INSTDIR\Lizenzen\cpp-httplib.txt"
    Delete "$INSTDIR\Lizenzen\nlohmann-json.txt"
    Delete "$INSTDIR\Lizenzen\LLVM.txt"
    Delete "$INSTDIR\Lizenzen\NSIS.txt"
    Delete "$INSTDIR\Lizenzen\MinGW-w64.txt"
    RMDir "$INSTDIR\Lizenzen"
    Delete "$INSTDIR\Deinstallieren.exe"
    RMDir "$INSTDIR"
    DeleteRegKey HKCU "${uninstallKey}"
SectionEnd
