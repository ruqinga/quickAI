; 检查更新自测：版本判断 + 设置窗口按钮（会向 GitHub 请求一次版本号）。结果写入 updatetest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn VarUnset, StdOut
Persistent
global APP_NAME := "quickAI"
#Include ..\lib\Json.ahk
global DATA_DIR := EnvGet("LOCALAPPDATA") "\quickAI\tmp\testdata"
#Include ..\lib\DictData.ahk
#Include testlib.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\CodexSession.ahk
#Include ..\lib\ScreenSnip.ahk
#Include ..\lib\NetClient.ahk
#Include ..\lib\TurnSession.ahk
#Include ..\lib\SettingsWindow.ahk

TestStart(A_ScriptDir "\updatetest_result.txt", "检查更新（会向 GitHub 请求一次版本号）")
OnError(TestCrash)
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -60000)

data := EnvGet("LOCALAPPDATA") "\quickAI"
NetClient.dataDir := data "\webview-net-test", NetClient.uiDir := A_ScriptDir "\..\ui"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"

    Section("版本比较", "能分清新版、最新和出错")
Check("读取本地版本号", "读到版本号", Update.Local() ~= "^\d+\.\d+")
Check("远端版本更高", "提示有新版本", Update.Judge(200, "", "0.10.0`n", "0.9.0").state = "newer")
Check("版本相同", "提示已是最新", Update.Judge(200, "", "0.2.0", "0.2.0").state = "latest")
Check("本地版本更高", "提示已是最新", Update.Judge(200, "", "0.1.0", "0.2.0").state = "latest")
Check("仓库里没有版本文件", "说明还没有发布版本号", InStr(Update.Judge(404, "", "404: Not Found", "0.2.0").text, "还没有"))
Check("无法联网", "提示检查失败", Update.Judge(0, "Failed to fetch", "", "0.2.0").state = "error")
Check("返回的不是版本号", "提示检查失败", Update.Judge(200, "", "<html>", "0.2.0").state = "error")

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
    Check("设置窗口", "显示当前版本号", js("document.getElementById('version').textContent") = '"' Update.Local() '"')
    Section("设置里的“检查更新”按钮", "显示版本并给出检查结果", win)
    js("document.getElementById('check-update').click()")
    end := A_TickCount + 25000
    while (js("document.getElementById('check-update').disabled") = "true" && A_TickCount < end)
        Sleep(200)
    W("   实际返回：" js("document.getElementById('update-text').textContent"))
    Check("检查完成后", "按钮恢复可点", js("document.getElementById('check-update').disabled") = "false")
    win.Close()
    TestEnd()
}
SetTimer(Main, -200)
