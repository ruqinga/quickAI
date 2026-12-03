; 设置窗口界面自测：用临时配置打开设置窗口，写出窗口位置供截图；参数 1 = 要点的引擎
#Requires AutoHotkey v2.0
#Warn All, StdOut
#Include ..\lib\Json.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\CodexSession.ahk
#Include ..\lib\ScreenSnip.ahk
#Include ..\lib\DeepSeekSession.ahk
#Include ..\lib\SettingsWindow.ahk
global APP_NAME := "quickAI"
EngineLabel(e) => e = "codex" ? "Codex" : e = "deepseek" ? "DeepSeek" : "Claude"
EnablePerMonitorDpi()
tmp := A_Temp "\quickai_settings_test"
DirCreate(tmp "\modules")
FileCopy(A_ScriptDir "\..\actions.example.ini", tmp "\actions.ini", 1)
ClaudeJob.tmpDir := tmp
WebWindow.uiDir := A_ScriptDir "\..\ui"
WebWindow.dataDir := EnvGet("LOCALAPPDATA") "\quickAI\webview-test"
class MockApp {
    configPath := A_Temp "\quickai_settings_test\actions.ini"
    cfg := AppConfig(A_Temp "\quickai_settings_test\actions.ini")
    StartupEnabled() => false
    LoadConfig(*) => (this.cfg := AppConfig(this.configPath))
    ToggleStartup() => 0
    WriteConfig(v) => FileAppend("saved " Json.Stringify(v) "`n", A_ScriptDir "\settingsuitest_result.txt", "UTF-8")
}
w := SettingsWindow(MockApp(), A_ScreenWidth // 2, A_ScreenHeight // 2)
engine := A_Args.Length ? A_Args[1] : "claude"
SetTimer(Shot, -3000)
Shot() {
    if (engine != "claude")
        w.wv.ExecuteScript("document.querySelector('[data-engine=" engine "]').click()")
    Sleep(600)
    WinGetPos(&x, &y, &ww, &hh, "ahk_id " w.gui.Hwnd)
    FileOpen(A_ScriptDir "\settings_rect.txt", "w").Write(x " " y " " ww " " hh)
    Sleep(4000)
    ExitApp
}
