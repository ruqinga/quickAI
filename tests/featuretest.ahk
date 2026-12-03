; 功能自测（需先运行 tests\api_mock.py 18765）：
;   参数 chat：聊天窗口拖入文件（样例由 make_file_samples.py 生成），检查读出的文字，截图，再发送
;   参数 dict：查词窗口——本地收录的词、本地没有的词（AI 解释）、短语（AI 解释）
; 结果写到 featuretest_result.txt，窗口位置写到 settings_rect.txt 供 shot.ps1 截图
#Requires AutoHotkey v2.0
#Warn VarUnset, StdOut
#Include ..\lib\Json.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\ClaudeStream.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\CodexSession.ahk
#Include ..\lib\ScreenSnip.ahk
#Include ..\lib\WinOcr.ahk
#Include ..\lib\NetClient.ahk
#Include ..\lib\TurnSession.ahk
global APP_NAME := "quickAI"
EnablePerMonitorDpi()
mode := A_Args.Length ? A_Args[1] : "chat"
global out := A_ScriptDir "\featuretest_result.txt"
W(s) => FileAppend(s "`n", out, "UTF-8")
dir := A_Temp "\quickai_feature_test"
DirCreate(dir)
ini := dir "\actions.ini"
FileOpen(ini, "w", "UTF-8").Write("[General]`r`nProvider=api:Mock`r`nTimeoutSec=30`r`n`r`n[Api.Mock]`r`nBaseUrl=http://127.0.0.1:18765`r`nApiKey=good-key`r`nModel=m1`r`nVision=0`r`n")
WebWindow.uiDir := A_ScriptDir "\..\ui"
WebWindow.dataDir := EnvGet("LOCALAPPDATA") "\quickAI\webview-test"
NetClient.dataDir := EnvGet("LOCALAPPDATA") "\quickAI\webview-net-test"
NetClient.uiDir := A_ScriptDir "\..\ui"
TurnSession.tmpDir := dir

class MockApp {
    cfg := AppConfig(A_Temp "\quickai_feature_test\actions.ini")
    Snapshot() => this
    NewSession(a, sid := "") => ApiSession(this.cfg.Engine("api:Mock"))
    ArgsFor(a) => ""
    TriggerAllowed() => false
}
global App := MockApp()
global win := ""

B64(path) {
    buf := FileRead(path, "RAW")
    DllCall("crypt32\CryptBinaryToStringW", "Ptr", buf, "UInt", buf.Size, "UInt", 0x40000001, "Ptr", 0, "UInt*", &n := 0)
    s := Buffer(n * 2)
    DllCall("crypt32\CryptBinaryToStringW", "Ptr", buf, "UInt", buf.Size, "UInt", 0x40000001, "Ptr", s, "UInt*", &n)
    return StrGet(s, n)
}
Rect() {
    WinGetPos(&x, &y, &ww, &hh, "ahk_id " win.gui.Hwnd)
    FileOpen(A_ScriptDir "\settings_rect.txt", "w").Write(x " " y " " ww " " hh)
}
Eval(js, label) => win.wv.ExecuteScriptAsync(js).then(r => W(label ": " r))

if (mode = "chat") {
    win := WebChatWindow(App, {title: "Chat with AI", busyText: "思考中…", prompt: "", args: ""}, "", A_ScreenWidth // 2, A_ScreenHeight // 3)
    SetTimer(ChatDrop, -2500)
} else {
    win := WebDictionaryWindow(A_Args.Length > 1 ? A_Args[2] : "hello", A_ScreenWidth // 2, A_ScreenHeight // 3)
    SetTimer(() => (Rect(), SetTimer(() => ExitApp(), -3000)), -6000)
}

ChatDrop() {
    js := "window.__files = ["
    loop files A_ScriptDir "\samples\files\*.*"
        js .= "['" A_LoopFileName "','" B64(A_LoopFileFullPath) "'],"
    js .= "['截图.png','" B64(A_ScriptDir "\samples\ocr_sample.png") "']];"
        . "(async () => { const list = window.__files.map(([n, b]) => new File([Uint8Array.from(atob(b), c => c.charCodeAt(0))], n));"
        . " window.__read = []; for (const f of list) { const r = await readDroppedFile(f); window.__read.push([r.name, r.kind, (r.text || '').slice(0, 90), r.note || '']); }"
        . " await addFiles(list); window.__done = 1; })()"
    win.wv.ExecuteScriptAsync(js)
    SetTimer(ChatCheck, -4000)
}
ChatCheck() {
    win.wv.ExecuteScriptAsync("JSON.stringify(window.__read)").then(r => (W("read: " r), Rect(), SetTimer(ChatSend, -2500)))
}
ChatSend() {
    win.wv.ExecuteScriptAsync("input.value='这些文件讲了什么？'; send()")
    SetTimer(() => (Rect(), SetTimer(() => ExitApp(), -3000)), -3500)
}
SetTimer(() => (W("TIMEOUT"), ExitApp()), -40000)
