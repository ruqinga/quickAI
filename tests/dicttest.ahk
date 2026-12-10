; quickAI 界面预览：把每个页面各截一张图（tests\gallery_*.png），改样式后对照检查。
; 先运行 python tests\api_mock.py 18765；内容都是编的，用临时文件夹。截图期间请不要动鼠标。
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn All, Off
Persistent
CoordMode "Mouse", "Screen"
#Include ..\lib\Json.ahk
#Include testlib.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\CodexSession.ahk
#Include ..\lib\NetClient.ahk
#Include ..\lib\DictData.ahk
#Include ..\lib\TurnSession.ahk
#Include ..\lib\ScreenSnip.ahk
#Include ..\lib\Workspace.ahk
#Include ..\lib\Plugins.ahk
#Include ..\lib\SlideMenu.ahk
#Include ..\lib\RadialMenu.ahk
#Include ..\lib\Snippets.ahk
#Include ..\lib\SettingsWindow.ahk
#Include ..\features\library\library.ahk
#Include ..\features\plugins\plugins.ahk

TestStart(A_ScriptDir "\dicttest_result.txt", "本地词典：首次查词询问下载")
OnError(TestCrash)
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -150000)

EnablePerMonitorDpi()
data := EnvGet("LOCALAPPDATA") "\quickAI"
global DATA_DIR := data "\tmp\dicttest"
try DirDelete(DATA_DIR, true)
DirCreate(DATA_DIR)
box := data "\tmp\gallery"
try DirDelete(box, true)
DirCreate(box)
DirCopy(A_ScriptDir "\..\modules", box "\modules")
DirCopy(A_ScriptDir "\..\examples", box "\examples")
try FileDelete(box "\modules\*\*.local.md")   ; 截图会给别人看，不带个人提示词
FileAppend("[General]`nProvider=api:Mock`nTimeoutSec=30`nAutoClassify=0`n"
    . "[Api.Mock]`nBaseUrl=http://127.0.0.1:18765`nApiKey=good-key`nModel=a`nVision=1`n", box "\actions.ini", "UTF-8-RAW")
TurnSession.tmpDir := box, ScreenSnip.tmpDir := box, ClaudeSession.workDir := A_Temp
NetClient.dataDir := data "\webview-net-test", NetClient.uiDir := A_ScriptDir "\..\ui"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"
History.dir := box "\history"
Classifier.file := box "\classify.md", Classifier.example := A_ScriptDir "\..\classify.example.md"
PluginGate.file := box "\allowed.txt"
Library.dir := box "\library"
note := Library.Create({title: "周末聚餐", summary: "- 周六晚上七点聚餐`n- 地点在老地方", tags: ["聚餐", "朋友"], keywords: ["吃饭"], related: []})
Library.AddSource(note, {text: "周六晚上七点聚餐，老地方", source: "Weixin", b64: ""})

class StubApp {
    useWeb := true
    __New(path) {
        this.configPath := path
        this.cfg := AppConfig(path)
    }
    Snapshot() {
        c := this.Clone(), c.cfg := this.cfg.Clone()
        return c
    }
    AllEngines() => ["api:Mock"]
    EngineProblem(id) => ""
    ArgsFor(a) => ""
    ListModels(e, done) => 0
    ShowSettings(*) => 0
    StartupEnabled() => false
    LoadConfig(*) => 0
    NewSession(a, id := "") => ApiSession(this.cfg.Engine(this.cfg.provider))
}
app := StubApp(box "\actions.ini")

Action(type) {
    for a in app.cfg.actions
        if (a.type = type)
            return a
}
Ready(win, wait := 900) {
    end := A_TickCount + 15000
    while (!(win.ready && win.wv) && A_TickCount < end)
        Sleep(50)
    Sleep(wait)
}
Js(win, code) => win.wv.ExecuteScriptAsync(code).await()
Idle(win) {
    end := A_TickCount + 15000
    while (win.HasOwnProp("busy") && win.busy && A_TickCount < end)
        Sleep(100)
    Sleep(500)
}
Snap(win, name) {
    WinSetAlwaysOnTop(true, "ahk_id " win.gui.Hwnd)
    WinActivate("ahk_id " win.gui.Hwnd)
    Sleep(800)
    WinGetPos(&x, &y, &width, &height, "ahk_id " win.gui.Hwnd)
    r := ScreenSnip._Grab(x, y, width, height)
    Library.WritePng(A_ScriptDir "\gallery_" name ".png", r.b64)
    W("已截图 " name)
}

Section("没装词典：第一次查词", "出现下载询问条；查词不被阻塞（改由 AI 解释）")
Check("起始状态", "没有安装", !DictData.Installed())
t := WebTranslateWindow(app, Action("translate"), "memory", 300, 300)
Ready(t, 2500)
Check("询问条", "显示", Js(t, "document.getElementById('dictbar').hidden") = "false")
Check("询问内容", "含大小", InStr(Js(t, "document.getElementById('dictmsg').textContent"), "13 MB") > 0)
Section("点暂不", "条消失，之后再查词不再问")
t.OnMessage(Map("type", "dictDecline"))
Check("记录", "已记下", DictData.Declined())
t.Close()
Sleep(300)
t := WebTranslateWindow(app, Action("translate"), "language", 300, 300)
Sleep(2000)
Check("再次查词", "不再询问", Js(t, "document.getElementById('dictbar').hidden") = "true")
t.Close()
Section("移除", "移除后清除“暂不”记录")
FileAppend("x", DictData.Dir() "\a.json"), FileAppend("ok", DictData.Dir() "\.ready")
Check("手动装好", "状态是 ready", DictData.State() = "ready")
DictData.Remove()
Check("移除后", "状态是 missing，且不再记得“暂不”", DictData.State() = "missing" && !DictData.Declined())
TestEnd()
