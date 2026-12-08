; 设置窗口的插件页和资料库页。插件和记录都用临时文件夹里的副本，不动真实的。结果写入 paneltest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn VarUnset, StdOut
Persistent
CoordMode "Mouse", "Screen"
#Include ..\lib\Json.ahk
#Include testlib.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\CodexSession.ahk
#Include ..\lib\NetClient.ahk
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

TestStart(A_ScriptDir "\paneltest_result.txt", "插件页和资料库页")
OnError(TestCrash)
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -150000)

EnablePerMonitorDpi()
data := EnvGet("LOCALAPPDATA") "\quickAI"
box := data "\tmp\paneltest"
try DirDelete(box, true)
DirCreate(box)
DirCopy(A_ScriptDir "\..\modules", box "\modules")
for name in ["04-word-count", "05-join-lines"]
    DirCopy(A_ScriptDir "\..\examples\" name, box "\examples\" name)
try DirDelete(box "\modules\04-word-count", true)
try DirDelete(box "\modules\05-join-lines", true)
FileAppend("[General]`nProvider=claude`nTimeoutSec=30`n", box "\actions.ini", "UTF-8-RAW")
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"
PluginGate.file := box "\allowed.txt"
Library.dir := box "\library"
Library.AddSource(Library.Create({title: "【测试】周末聚餐", summary: "周日晚上七点聚餐，老地方。", tags: ["聚餐"], keywords: ["吃饭"], related: []})
    , {text: "【quickAI测试】聚餐改到周日了", source: "Weixin", b64: ""})
Library.Create({title: "【测试】停水通知", summary: "周一上午停水。", tags: ["停水"], keywords: [], related: []})

class StubApp {
    useWeb := true
    reloads := 0
    configPath := ""
    __New(path) {
        this.configPath := path
        this.cfg := AppConfig(path)
    }
    LoadConfig(notify) {
        this.cfg := AppConfig(this.configPath)
        this.reloads += 1
    }
    WriteConfig(values) {
        txt := FileRead(this.configPath, "UTF-8")
        for key, value in values {
            pattern := "im)^[ \t]*" key "[ \t]*=.*$"
            txt := RegExMatch(txt, pattern) ? RegExReplace(txt, pattern, key "=" value) : StrReplace(txt, "[General]", "[General]`n" key "=" value)
        }
        FileOpen(this.configPath, "w", "UTF-8-RAW").Write(txt)
    }
    StartupEnabled() => false
    ToggleDebug() => 0
}
app := StubApp(box "\actions.ini")

WaitFor(fn, secs := 15) {
    end := A_TickCount + secs * 1000
    while (A_TickCount < end) {
        if fn()
            return true
        Sleep(50)
    }
    return false
}
Js(win, code) => win.wv.ExecuteScriptAsync(code).await()
Count(win, selector) => Integer(Js(win, "document.querySelectorAll('" selector "').length"))
Click(win, selector) => Js(win, "document.querySelector('" selector "').click()")
Txt(win, selector) => Js(win, "document.querySelector('" selector "')?.textContent || ''")
Names(app) {
    out := ""
    for a in app.cfg.actions
        out .= a.name " "
    return out
}
Row(id) => '.page [data-id="' id '"]'
Snap(win, name) {
    WinSetAlwaysOnTop(true, "ahk_id " win.gui.Hwnd)
    WinActivate("ahk_id " win.gui.Hwnd)
    Sleep(700)
    WinGetPos(&x, &y, &width, &height, "ahk_id " win.gui.Hwnd)
    r := ScreenSnip._Grab(x, y, width, height)
    Library.WritePng(A_ScriptDir "\paneltest_" name ".png", r.b64)
}

Main() {
    win := SettingsWindow.Open(app, "plugins")
    WaitFor(() => win.ready && win.wv), WaitFor(() => Count(win, ".page [data-id]") > 0)
    Section("插件页", "分“功能 / 已安装 / 未安装”三组", win)
    Check("左侧页面", "设置、插件、资料库", Count(win, "#nav button") = 3)
    Check("功能", "资料库和缩写替换在运行", InStr(Txt(win, Row("library")), "运行中") && InStr(Txt(win, Row("snippets")), "运行中"))
    Check("已安装", "翻译、聊天、词典；没有重复的“存入资料库”", Count(win, Row("01-translate")) = 1 && Count(win, Row("04-keep")) = 0)
    Check("未安装", "两个示例", InStr(Txt(win, Row("04-word-count")), "未安装") && InStr(Txt(win, Row("05-join-lines")), "未安装"))
    Check("底部保存按钮", "插件页上不显示", Js(win, "document.querySelector('footer').hidden") = "true")
    Snap(win, "plugins")

    Click(win, Row("03-dictionary") " .switch input")
    Check("停用词典", "轮盘上没有了，状态已停用", WaitFor(() => !InStr(Names(app), "查词")) && WaitFor(() => InStr(Txt(win, Row("03-dictionary")), "已停用")))
    Click(win, Row("03-dictionary") " .switch input")
    Check("再启用", "轮盘上回来了", WaitFor(() => InStr(Names(app), "查词")))
    Click(win, Row("library") " .switch input")
    Check("停用资料库", "轮盘的存入项一起消失，写进配置", WaitFor(() => !InStr(Names(app), "资料库")) && app.cfg.general["Library"] = "0")
    Click(win, Row("library") " .switch input")
    Check("启用资料库", "恢复", WaitFor(() => InStr(Names(app), "资料库")) && app.cfg.general["Library"] = "1")

    Click(win, Row("05-join-lines") " button.primary")
    Check("点“安装”", "进轮盘，移到已安装", WaitFor(() => InStr(Names(app), "合并换行")) && WaitFor(() => InStr(Txt(win, Row("05-join-lines")), "首次运行前会先问你")))
    plugin := ""
    for a in app.cfg.actions
        if (a.name = "合并换行")
            plugin := a
    out := {done: false, text: ""}
    sess := CliAgentSession({name: "t", command: PluginGate.Command(plugin)})
    sess.Ask("这是从论文里复`n制的一段 exam-`nple sen-`ntences`n`n第二段", 30, (*) => 0, (r) => (out.text := r.text, out.done := true))
    WaitFor(() => out.done, 30)
    Check("装好的插件能运行", "换行接上、连字符去掉、分段保留", InStr(out.text, "复制的一段 example sentences") && InStr(out.text, "第二段"))
    asked := []
    PluginsPage.confirm := (text) => (asked.Push(text), false)
    Click(win, Row("05-join-lines") " button.danger")
    Check("卸载时选“否”", "插件还在", WaitFor(() => asked.Length = 1) && DirExist(box "\modules\05-join-lines"))
    PluginsPage.confirm := (text) => true
    Click(win, Row("05-join-lines") " button.danger")
    Check("卸载时选“是”", "移出轮盘，回到未安装", WaitFor(() => !DirExist(box "\modules\05-join-lines")) && WaitFor(() => InStr(Txt(win, Row("05-join-lines")), "未安装")))
    Check("内置项目", "没有卸载按钮", Count(win, Row("02-chat") " button.danger") = 0 && PluginsPage.Uninstall(app, "02-chat") != "")
    Check("路径写法的名字", "拒绝卸载", PluginsPage.Uninstall(app, "..") != "" && DirExist(box "\modules"))

    Section("资料库页", "列出记录、能搜、能看来源、能删", win)
    Click(win, "#nav [data-page=library]")
    Check("列表", "2 条", WaitFor(() => Count(win, "button.row.item") = 2))
    Js(win, "(()=>{const q=document.querySelector('[data-q]');q.value='吃饭';q.dispatchEvent(new Event('input'))})()")
    Check("搜“吃饭”", "只剩聚餐那条", WaitFor(() => Count(win, "button.row.item") = 1) && InStr(Txt(win, "button.row.item"), "聚餐"))
    Snap(win, "library")
    Click(win, "button.row.item")
    Check("点开", "看到结论、来源原话和出处", WaitFor(() => InStr(Txt(win, "[data-note]"), "改到周日了")) && InStr(Txt(win, "[data-note]"), "Weixin") && InStr(Txt(win, "[data-note]"), "周日晚上七点"))
    Snap(win, "note")
    LibraryPage.confirm := (text) => true
    Click(win, "[data-note] .btn.danger")
    Check("删除", "记录进回收站，列表更新", WaitFor(() => Library.All().Length = 1) && WaitFor(() => Count(win, "button.row.item") = 0))

    Section("设置页", "原来的设置还在", win)
    Click(win, "#nav [data-page=settings]")
    Check("切回设置", "有引擎卡片和保存按钮", Count(win, ".engine") > 2 && Js(win, "document.querySelector('footer').hidden") = "false")
    Check("重复打开", "用同一个窗口跳到指定页", SettingsWindow.Open(app, "library") = win && WaitFor(() => Js(win, "document.querySelector('footer').hidden") = "true"))
    win.Close()
    TestEnd()
}
SetTimer(Main, -200)
