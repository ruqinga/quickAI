; 设置窗口界面自测：用临时配置打开设置窗口，按参数执行一段页面脚本后写出窗口位置供截图（tests\shot.ps1）
; 参数 1 = 页面里执行的 JS（可空）；保存操作写入 settingsuitest_result.txt
#Requires AutoHotkey v2.0
#Warn VarUnset, StdOut
#Include ..\lib\Json.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\CodexSession.ahk
#Include ..\lib\ScreenSnip.ahk
#Include ..\lib\WinOcr.ahk
#Include ..\lib\NetClient.ahk
#Include ..\lib\TurnSession.ahk
#Include ..\lib\SettingsWindow.ahk
global APP_NAME := "quickAI", App := ""
EnablePerMonitorDpi()
tmpDir := A_Temp "\quickai_settings_test"
DirCreate(tmpDir "\modules")
FileCopy(A_ScriptDir "\..\actions.example.ini", tmpDir "\actions.ini", 1)
FileAppend("`r`n[Agent.Gemini]`r`nCommand=gemini`r`n`r`n[Api.OpenAI]`r`nBaseUrl=https://api.openai.com/v1`r`nApiKey=sk-test`r`nModel=gpt-4o-mini`r`nVision=1`r`n", tmpDir "\actions.ini", "UTF-8")
WebWindow.uiDir := A_ScriptDir "\..\ui"
WebWindow.dataDir := EnvGet("LOCALAPPDATA") "\quickAI\webview-test"
class MockApp {
    configPath := A_Temp "\quickai_settings_test\actions.ini"
    cfg := AppConfig(A_Temp "\quickai_settings_test\actions.ini")
    useWeb := true
    StartupEnabled() => false
    LoadConfig(*) => (this.cfg := AppConfig(this.configPath))
    ToggleStartup() => 0
    WriteConfig(v, agents := "", apis := "") => FileAppend("saved " Json.Stringify(v) "`n" Json.Stringify(agents) "`n" Json.Stringify(apis) "`n", A_ScriptDir "\settingsuitest_result.txt", "UTF-8")
}
global win := SettingsWindow(MockApp(), A_ScreenWidth // 2, A_ScreenHeight // 2)
global js := A_Args.Length ? A_Args[1] : ""
SetTimer(Shot, -2500)
Shot() {
    if (js != "")
        win.wv.ExecuteScript(js)
    Sleep(900)
    WinGetPos(&x, &y, &ww, &hh, "ahk_id " win.gui.Hwnd)
    FileOpen(A_ScriptDir "\settings_rect.txt", "w").Write(x " " y " " ww " " hh)
    Sleep(3500)
    ExitApp
}
