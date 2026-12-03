; 翻译窗口界面自测：带选中文字打开 → 自动翻译；接着连续发送两句（测试排队）；再模拟一张截图
; 45 秒后把窗口截图存到 tests\translateui.png
#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent
CoordMode "Mouse", "Screen"
#Include ..\lib\Json.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\ScreenSnip.ahk

EnablePerMonitorDpi()
dataDir := EnvGet("LOCALAPPDATA") "\quickAI"
DirCreate(dataDir "\tmp"), DirCreate(dataDir "\work")
ClaudeJob.tmpDir := dataDir "\tmp", ClaudeJob.workDir := dataDir "\work"
ScreenSnip.tmpDir := dataDir "\tmp"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := dataDir "\webview"
WebWindow.iconPath := A_ScriptDir "\..\assets\quickAI.ico"
WebWindow.Warmup()
cfg := AppConfig(A_ScriptDir "\..\actions.ini")
ClaudeSession.workDir := dataDir "\work"
ClaudePool.Configure(false, DetectClaude(cfg.claudePathSetting), Trim(cfg.extraArgs))
OnExit((*) => ClaudePool.Shutdown())
app := { cfg: cfg, claudePath: DetectClaude(cfg.claudePathSetting), ArgsFor: (self, a) => Trim(cfg.extraArgs " " a.args) }

sel := "Hi team,`n`nQuick update: the launch has been pushed back to next Thursday because we're still waiting on legal sign-off. "
    . "Please hold off on any external announcements until then.`n`nThanks,`nDana"
global tw := WebTranslateWindow(app, cfg.actions[1], sel, 300, 40)
SetTimer(SendMore, -2500)
SendMore() {
    global tw
    if !tw.ready
        return SetTimer(SendMore, -500)
    tw.wv.ExecuteScriptAsync("input.value='这个需求我们先放一放，等下个迭代再说。';send();input.value='Break a leg!';send()")
    ; 模拟截图：截一段 ToolTip 文字，走与“✂ 截图翻译”相同的后半段流程
    CoordMode("ToolTip", "Screen")
    ToolTip("Sorry for the late reply — I was out of office.", 1400, 900)
    Sleep(300)
    WinGetPos(&x, &y, &w, &h, "ahk_class tooltips_class32")
    shot := ScreenSnip._Grab(x, y, w, h)
    ToolTip()
    tw.Post(Map("type", "image", "src", "data:image/png;base64," shot.b64))
    tw._Enqueue([Map("type", "image", "source", Map("type", "base64", "media_type", "image/png", "data", shot.b64))
        , Map("type", "text", "text", cfg.actions[1].imagePrompt)])
}
SetTimer(Shoot, -45000)
Shoot() {
    global tw
    WinGetPos(&x, &y, &w, &h, "ahk_id " tw.gui.Hwnd)
    ScreenSnip.tmpDir := A_ScriptDir
    r := ScreenSnip._Grab(x, y, w, h)
    if r {
        bin := Buffer(0)
        DllCall("crypt32\CryptStringToBinaryW", "Str", r.b64, "UInt", 0, "UInt", 1, "Ptr", 0, "UInt*", &n := 0, "Ptr", 0, "Ptr", 0)
        bin := Buffer(n)
        DllCall("crypt32\CryptStringToBinaryW", "Str", r.b64, "UInt", 0, "UInt", 1, "Ptr", bin, "UInt*", &n, "Ptr", 0, "Ptr", 0)
        f := FileOpen(A_ScriptDir "\translateui.png", "w"), f.RawWrite(bin), f.Close()
    }
    ; 再把对话区滚到顶部拍一张
    tw.wv.ExecuteScriptAsync("log.scrollTop=0")
    Sleep(400)
    r := ScreenSnip._Grab(x, y, w, h)
    DllCall("crypt32\CryptStringToBinaryW", "Str", r.b64, "UInt", 0, "UInt", 1, "Ptr", 0, "UInt*", &n := 0, "Ptr", 0, "Ptr", 0)
    bin := Buffer(n)
    DllCall("crypt32\CryptStringToBinaryW", "Str", r.b64, "UInt", 0, "UInt", 1, "Ptr", bin, "UInt*", &n, "Ptr", 0, "Ptr", 0)
    f := FileOpen(A_ScriptDir "\translateui_top.png", "w"), f.RawWrite(bin), f.Close()
    tw.Close()
    ExitApp()
}
