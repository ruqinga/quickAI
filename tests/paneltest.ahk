; 工作窗口的备忘录页和插件页、只剩设置的设置窗口。插件和记录都用临时文件夹里的副本，不动真实的。结果写入 paneltest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn VarUnset, StdOut
Persistent
CoordMode "Mouse", "Screen"
#Include ..\lib\Json.ahk
global DATA_DIR := EnvGet("LOCALAPPDATA") "\quickAI\tmp\testdata"
#Include ..\lib\DictData.ahk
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

TestStart(A_ScriptDir "\paneltest_result.txt", "工作窗口的备忘录页和插件页")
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
History.dir := box "\history"
Classifier.file := box "\classify.md", Classifier.example := A_ScriptDir "\..\classify.example.md"
Library.AddSource(Library.Create({title: "【测试】周末聚餐", summary: "周日晚上七点聚餐，老地方。", tags: ["聚餐"], keywords: ["吃饭"], related: []})
    , {text: "【quickAI测试】聚餐改到周日了", source: "Weixin", b64: ""})
Library.Create({title: "【测试】停水通知", summary: "周一上午停水。", tags: ["停水"], keywords: [], related: []})

class StubApp {
    useWeb := true
    reloads := 0
    paused := false
    Snapshot() {
        c := this.Clone(), c.cfg := this.cfg.Clone(), c.root := this
        return c
    }
    AllEngines() => ["claude"]
    EngineProblem(id) => ""
    ArgsFor(a) => ""
    ListModels(e, done) => 0
    NewSession(a, id := "") => ""
    ShowSettings() => 0
    TogglePause() => this.paused := !this.paused
    configPath := ""
    __New(path) {
        this.configPath := path
        this.cfg := AppConfig(path)
    }
    LoadConfig(notify) {
        this.cfg := AppConfig(this.configPath)
        this.reloads += 1
        g := this.cfg.general   ; 和主程序一样：配置里的存放位置立即生效
        Library.imageDir := g.Has("LibraryImageDir") ? g["LibraryImageDir"] : ""
        Library.dir := g.Has("LibraryDir") && g["LibraryDir"] != "" ? g["LibraryDir"] : box "\library"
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
Card := ".page .card"
MenuClick(win, label) => Js(win, "[...document.querySelectorAll('#menu button')].find(b=>b.textContent==='" label "').click()")
RightClick(win, selector) => Js(win, "document.querySelector('" selector "').dispatchEvent(new MouseEvent('contextmenu',{bubbles:true,cancelable:true,clientX:400,clientY:300}))")
Snap(win, name) {
    WinSetAlwaysOnTop(true, "ahk_id " win.gui.Hwnd)
    WinActivate("ahk_id " win.gui.Hwnd)
    Sleep(700)
    WinGetPos(&x, &y, &width, &height, "ahk_id " win.gui.Hwnd)
    r := ScreenSnip._Grab(x, y, width, height)
    Library.WritePng(A_ScriptDir "\paneltest_" name ".png", r.b64)
}

Main() {
    win := WorkspaceWindow.Open(app, "", "plugins")
    WaitFor(() => win.ready && win.wv), WaitFor(() => Count(win, ".page [data-id]") > 0)
    Section("插件页", "分“功能 / 已安装 / 未安装”三组", win)
    Check("左栏", "对话、工作、备忘录、插件、设置，从上到下", Js(win, "[...document.querySelectorAll('#ribbon button')].map(b=>b.textContent).join()") = '"对话,工作,备忘录,插件,设置"')
    Check("功能", "备忘录和缩写替换在运行", InStr(Txt(win, Row("library")), "运行中") && InStr(Txt(win, Row("snippets")), "运行中"))
    Check("已安装", "翻译、聊天、Work with AI；没有重复的“记到备忘录”", Count(win, Row("01-translate")) = 1 && Count(win, Row("04-keep")) = 0)
    Check("未安装", "两个示例", InStr(Txt(win, Row("04-word-count")), "未安装") && InStr(Txt(win, Row("05-join-lines")), "未安装"))
    Check("对话区", "插件页上收起", Js(win, "[...document.querySelectorAll('[data-chat]')].every(e=>e.offsetParent===null)") = "true")
    Snap(win, "plugins")

    Click(win, Row("03-work") " .switch input")
    Check("停用 Work with AI", "轮盘上没有了，状态已停用", WaitFor(() => !InStr(Names(app), "Work with AI")) && WaitFor(() => InStr(Txt(win, Row("03-work")), "已停用")))
    Click(win, Row("03-work") " .switch input")
    Check("再启用", "轮盘上回来了", WaitFor(() => InStr(Names(app), "Work with AI")))
    Click(win, Row("library") " .switch input")
    Check("停用备忘录", "轮盘的存入项一起消失，写进配置", WaitFor(() => !InStr(Names(app), "备忘录")) && app.cfg.general["Library"] = "0")
    Click(win, Row("library") " .switch input")
    Check("启用备忘录", "恢复", WaitFor(() => InStr(Names(app), "备忘录")) && app.cfg.general["Library"] = "1")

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
    Click(win, Row("05-join-lines") " button.danger")
    Check("点卸载", "不弹确认，直接移出轮盘，回到未安装",WaitFor(() => !DirExist(box "\modules\05-join-lines")) && WaitFor(() => InStr(Txt(win, Row("05-join-lines")), "未安装")))
    Check("内置项目", "没有卸载按钮", Count(win, Row("02-chat") " button.danger") = 0 && PluginsPage.Uninstall(app, "02-chat") != "")
    Check("路径写法的名字", "拒绝卸载", PluginsPage.Uninstall(app, "..") != "" && DirExist(box "\modules"))

    Section("备忘录页", "日历和标签能筛选，右键能删，能改存放位置", win)
    old := Library.Create({title: "【测试】旧账单", summary: "十一月的账单。", tags: ["账单"], keywords: [], related: []})
    old.created := old.updated := "2026-11-03", Library.Write(old)
    today := FormatTime(, "yyyy-MM-dd")
    Click(win, "#ribbon [data-nav=library]")
    Check("列表", "3 条，旧的排最后", WaitFor(() => Count(win, Card) = 3) && InStr(Txt(win, ".page .card:last-child"), "旧账单"))
    Check("日历", "今天有记号", Count(win, '.cal-day.today.has') = 1)
    Snap(win, "library")
    Click(win, '.cal-day[data-date="' today '"]')
    Check("点今天", "只剩今天的 2 条，并写明按哪天筛", WaitFor(() => Count(win, Card) = 2) && InStr(Txt(win, ".page [data-active]"), today))
    Click(win, '.cal-day[data-date="' today '"]')
    Check("再点一次", "恢复 3 条", WaitFor(() => Count(win, Card) = 3))
    Click(win, ".cal-nav")   ; 上个月
    if (SubStr(today, 1, 7) = "2026-12") {
        Click(win, '.cal-day[data-date="2026-11-03"]')
        Check("翻到上个月点 3 号", "只剩旧账单", WaitFor(() => Count(win, Card) = 1) && InStr(Txt(win, Card), "旧账单"))
        Click(win, '.page [data-active] .pill')
    }
    Click(win, '.pill[data-tag="聚餐"]')
    Check("点标签“聚餐”", "只剩聚餐那条", WaitFor(() => Count(win, Card) = 1) && InStr(Txt(win, Card), "聚餐"))
    Click(win, '.pill[data-tag="聚餐"]')
    Check("取消标签", "恢复 3 条", WaitFor(() => Count(win, Card) = 3))
    Js(win, "(()=>{const q=document.querySelector('[data-q]');q.value='吃饭';q.dispatchEvent(new Event('input'))})()")
    Check("搜“吃饭”", "只剩聚餐那条", WaitFor(() => Count(win, Card) = 1) && InStr(Txt(win, Card), "聚餐"))
    Click(win, Card)
    Check("点开", "看到结论、来源原话和出处", WaitFor(() => InStr(Txt(win, "[data-note]"), "改到周日了")) && InStr(Txt(win, "[data-note]"), "Weixin") && InStr(Txt(win, "[data-note]"), "周日晚上七点"))
    Snap(win, "note")
    oldTitle := Txt(win, "[data-note] h3")
    Js(win, "[...document.querySelectorAll('[data-note] .btn')].find(b=>b.textContent==='编辑').click()")
    Check("点编辑", "在页面里出现标题、标签、到期时间三个输入框和结论文本框，不跳去记事本", WaitFor(() => Count(win, "[data-note] input") = 3 && Count(win, "[data-note] textarea") = 1))
    Js(win, "(()=>{const [t,g]=document.querySelectorAll('[data-note] input');t.value='【测试】改过的聚餐';g.value='#聚餐, 改过';document.querySelector('[data-note] textarea').value='改到周六了。'})()")
    Js(win, "[...document.querySelectorAll('[data-note] .btn')].find(b=>b.textContent==='保存').click()")
    Check("保存", "回到详情页，显示新标题、新结论、新标签", WaitFor(() => InStr(Txt(win, "[data-note] h3"), "改过的聚餐")) && InStr(Txt(win, "[data-note]"), "改到周六了") && InStr(Txt(win, "[data-note] .tags"), "#改过"))
    Check("文件跟着改名", "新文件在，旧文件名没了，来源原话还在", FileExist(Library.dir "\【测试】改过的聚餐.md") && !FileExist(Library.dir "\" oldTitle ".md") && InStr(FileRead(Library.dir "\【测试】改过的聚餐.md", "UTF-8"), "聚餐改到周日了"))
    Click(win, "[data-note] .btn")
    Js(win, "(()=>{const q=document.querySelector('[data-q]');q.value='';q.dispatchEvent(new Event('input'))})()")
    WaitFor(() => Count(win, Card) = 3)
    RightClick(win, Card)
    Check("右键一条", "菜单里有打开、编辑、删除", Count(win, "#menu button") = 3)
    MenuClick(win, "删除")
    Check("删除一条", "不弹确认，进回收站，列表更新",WaitFor(() => Library.All().Length = 2) && WaitFor(() => Count(win, Card) = 2))
    Click(win, ".page .card .more")
    Check("“⋯”按钮", "同一个菜单", Count(win, "#menu button") = 3)
    Js(win, "document.getElementById('menu').remove()")

    other := box "\另一个 备忘录"
    pics := box "\图片"
    DirCreate(other), DirCreate(pics)
    Click(win, ".page [data-act=places]")
    LibraryPage.pickDir := (start, title) => InStr(title, "图片") ? pics : other
    Click(win, ".page [data-act=pick-notes]")
    Check("换记录文件夹", "写进配置，新文件夹是空的", WaitFor(() => Library.dir = other) && app.cfg.general["LibraryDir"] = other && WaitFor(() => Count(win, Card) = 0))
    Click(win, ".page [data-act=pick-images]")
    Check("选图片文件夹", "写进配置并显示出来", WaitFor(() => Library.imageDir = pics) && WaitFor(() => InStr(Txt(win, ".page [data-images]"), "图片")))
    Snap(win, "places")
    Click(win, ".page [data-act=reset-images]")
    Check("不留图", "清空图片文件夹", WaitFor(() => Library.imageDir = "") && WaitFor(() => InStr(Txt(win, ".page [data-images]"), "不留图")))
    Click(win, ".page [data-act=reset-notes]")
    Check("恢复默认", "原来的记录还在", WaitFor(() => Library.dir = box "\library") && WaitFor(() => Count(win, Card) = 2))

    Section("回到对话", "对话区和历史记录回来", win)
    Click(win, "#ribbon [data-nav=chat]")
    Check("对话页", "输入框可见，功能页收起", Js(win, "input.offsetParent!==null && [...document.querySelectorAll('.shell>.page')].every(e=>e.hidden)") = "true")
    Check("已开着时指定页面", "用同一个窗口跳过去", WorkspaceWindow.Open(app, "", "library") = win && WaitFor(() => Js(win, "document.querySelector('.page[data-page=library]').hidden") = "false"))
    win.Close()

    set := SettingsWindow.Open(app)
    WaitFor(() => set.ready && set.wv), WaitFor(() => Count(set, ".engine") > 2)
    Section("设置窗口", "只有设置，没有别的页", set)
    Check("没有左侧页签", "引擎卡片和保存按钮在", Count(set, "nav") = 0 && Count(set, ".engine") > 2 && Count(set, "footer #save") = 1)
    Click(set, "#paused")
    Check("暂停开关", "立即暂停", WaitFor(() => app.paused))
    Click(set, "#paused")
    Check("再点", "恢复", WaitFor(() => !app.paused))
    set.Close()
    TestEnd()
}
SetTimer(Main, -200)
