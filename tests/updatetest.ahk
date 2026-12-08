; 检查更新自测：版本判断 + 设置窗口按钮（会向 GitHub 请求一次版本号）。结果写入 updatetest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn VarUnset, StdOut
Persistent
global APP_NAME := "quickAI"
#Include ..\lib\Json.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\CodexSession.ahk
#Include ..\lib\ScreenSnip.ahk
#Include ..\lib\NetClient.ahk
#Include ..\lib\TurnSession.ahk
#Include ..\lib\SettingsWindow.ahk

global out := A_ScriptDir "\updatetest_result.txt"
try FileDelete(out)
W(s) => FileAppend(s "`n", out, "UTF-8")
Check(name, ok) => W((ok ? "PASS " : "FAIL ") name)
OnError((e, m) => (W("ERR " e.Message " " e.Extra " line " e.Line), ExitApp(1), 1))
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -60000)

data := EnvGet("LOCALAPPDATA") "\quickAI"
NetClient.dataDir := data "\webview-net-test", NetClient.uiDir := A_ScriptDir "\..\ui"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"

Check("local version read", Update.Local() ~= "^\d+\.\d+")
Check("newer", Update.Judge(200, "", "0.10.0`n", "0.9.0").state = "newer")
Check("same", Update.Judge(200, "", "0.2.0", "0.2.0").state = "latest")
Check("local ahead", Update.Judge(200, "", "0.1.0", "0.2.0").state = "latest")
Check("no file yet", InStr(Update.Judge(404, "", "404: Not Found", "0.2.0").text, "还没有"))
Check("offline", Update.Judge(0, "Failed to fetch", "", "0.2.0").state = "error")
Check("garbage page", Update.Judge(200, "", "<html>", "0.2.0").state = "error")

class StubApp {
    useWeb := true, configPath := ""
    __New(cfg) => this.cfg := cfg
    StartupEnabled() => false
}
Main() {
    SettingsWindow.Open(StubApp(AppConfig(A_ScriptDir "\..\actions.example.ini")))
    win := SettingsWindow.current
    while !(win.ready && win.wv)
        Sleep(50)
    Sleep(800)
    js := code => win.wv.ExecuteScriptAsync(code).await()
    Check("version shown", js("document.getElementById('version').textContent") = '"' Update.Local() '"')
    js("document.getElementById('check-update').click()")
    end := A_TickCount + 25000
    while (js("document.getElementById('check-update').disabled") = "true" && A_TickCount < end)
        Sleep(200)
    W("live answer: " js("document.getElementById('update-text').textContent"))
    Check("button usable again", js("document.getElementById('check-update').disabled") = "false")
    win.Close()
    ExitApp()
}
SetTimer(Main, -200)
