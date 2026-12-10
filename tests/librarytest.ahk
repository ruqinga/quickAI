; 备忘录自测：随手记（新的 / 重复 / 有更新）、截图打码、查找、聊天时自动带上记录。
; 先运行 python tests\api_mock.py 18765；只用本地假引擎和临时文件夹，不碰你的备忘录。结果写入 librarytest_result.txt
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
#Include ..\lib\SlideMenu.ahk
#Include ..\lib\RadialMenu.ahk
#Include ..\features\library\library.ahk

TestStart(A_ScriptDir "\librarytest_result.txt", "备忘录：随手记、合并重复和更新、聊天时调取（本地假引擎）")
OnError(TestCrash)
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -280000)

EnablePerMonitorDpi()
data := EnvGet("LOCALAPPDATA") "\quickAI"
box := data "\tmp\librarytest"
try DirDelete(box, true)
DirCreate(box)
TurnSession.tmpDir := box, ScreenSnip.tmpDir := box, ClaudeSession.workDir := A_Temp
NetClient.dataDir := data "\webview-net-test", NetClient.uiDir := A_ScriptDir "\..\ui"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"
History.dir := box "\history"
Classifier.file := box "\classify.md", Classifier.example := A_ScriptDir "\..\classify.example.md"
Library.dir := box "\library"

ini := box "\a.ini"
FileAppend("[General]`nProvider=api:Mock`nTimeoutSec=30`nAutoClassify=0`n"
    . "[Api.Mock]`nBaseUrl=http://127.0.0.1:18765`nApiKey=good-key`nModel=a`nVision=1`n", ini, "UTF-8")

class StubApp {
    useWeb := true
    __New(cfg) {
        this.cfg := cfg
    }
    Snapshot() {
        c := this.Clone(), c.cfg := this.cfg.Clone()
        return c
    }
    AllEngines() => ["api:Mock"]
    EngineProblem(id) => ""
    ArgsFor(a) => ""
    ListModels(e, done) => 0
    ShowSettings() => 0
    NewSession(a, id := "") => ApiSession(this.cfg.Engine(this.cfg.provider))
}
app := StubApp(AppConfig(ini))
app.cfg.actions := []

said := []
Keeper.notify := (t) => said.Push(t)

WaitFor(fn, secs := 20) {
    end := A_TickCount + secs * 1000
    while (A_TickCount < end) {
        if fn()
            return true
        Sleep(50)
    }
    return false
}
Js(win, code) => win.wv.ExecuteScriptAsync(code).await()
Ready(win) => WaitFor(() => win.ready && win.wv)
Idle() => WaitFor(() => !Keeper.busy && !Keeper.queue.Length)
Keep(text) {
    LibraryFeature.Capture(app, text, "Weixin", 300, 300)
    Idle()
}
Found(cls) {
    for hwnd, w in WebWindow.byHwnd
        if (Type(w) = cls && w.gui && !(w.HasOwnProp("decided") && w.decided))
            return w
    return ""
}
Snap(win, name) {
    WinSetAlwaysOnTop(true, "ahk_id " win.gui.Hwnd)
    WinActivate("ahk_id " win.gui.Hwnd)
    Sleep(600)
    WinGetPos(&x, &y, &width, &height, "ahk_id " win.gui.Hwnd)
    r := ScreenSnip._Grab(x, y, width, height)
    Library.WritePng(A_ScriptDir "\librarytest_" name ".png", r.b64)
}

Main() {
    Section("轮盘第 4 项和快捷键", "多一项“记到备忘录”，快捷键 Ctrl+Alt+R")
    real := AppConfig(A_ScriptDir "\..\actions.example.ini")
    Check("读出的模块", "4 个，第 4 个是备忘录", real.actions.Length = 4 && real.actions[4].type = "keep")
    s := LibraryFeature.Settings(real.general)
    Check("默认设置", "快捷键 ^!r，备忘录启用", s.hotkey = "^!r" && s.enabled = 1 && s.dir = "")

    Section("随手记一句话", "生成一个带标签、来源的 Markdown 文件")
    Keep("【quickAI测试】周六晚上七点聚餐，老地方")
    all := Library.All()
    Check("记录数", "1 条", all.Length = 1)
    n := all[1]
    Check("内容", "标题、结论、标签、检索词都在", InStr(n.title, "周末聚餐") && InStr(n.summary, "周六晚上七点") && n.tags.Length = 2 && n.keywords[1] = "吃饭")
    Check("来源", "原话、出处、日期", InStr(n.sources, "> 【quickAI测试】周六晚上七点聚餐") && InStr(n.sources, "Weixin") && InStr(n.sources, FormatTime(, "yyyy-MM-dd")))
    Check("提示", "先说收到，记完说出标题和标签，不弹窗口", said.Length = 2 && InStr(said[1], "收到") && InStr(said[2], "已添加「" n.title "」") && InStr(said[2], "#") && !Found("ConfirmWindow"))

    Section("同一件事又收到一次", "不新建，只添一条来源")
    Keep("【quickAI测试】再说一遍：周六七点聚餐")
    all := Library.All()
    Check("记录数", "还是 1 条", all.Length = 1)
    Check("来源", "两条原话都在", InStr(all[1].sources, "老地方") && InStr(all[1].sources, "再说一遍"))
    Check("提示", "说记过了、添到哪一条", InStr(said[said.Length], "记过了") && InStr(said[said.Length], all[1].title))

    Section("时间改了：对话里问", "说明变化、给出新版本、引用上次；点“是的”才改")
    Keep("【quickAI测试】聚餐改到周日了")
    w := ""
    Check("对话窗口", "出现", WaitFor(() => (w := Found("ConfirmWindow")) != ""))
    Ready(w), Sleep(500)
    Check("AI 的话", "问要不要改，并给出打算记成的样子", InStr(Text(w, ".ai .say"), "要改吗") && InStr(Text(w, ".ai .proposal"), "周日"))
    Check("引用框", "默认收起", Js(w, "getComputedStyle(document.querySelector('.quote .detail')).display") = '"none"')
    Js(w, "document.querySelector('.quote').click()")
    Check("点开引用", "看到上次的内容和记录时间", Js(w, "getComputedStyle(document.querySelector('.quote .detail')).display") = '"block"'
        && InStr(Text(w, ".quote .detail"), "老地方") && InStr(Text(w, ".quote .detail"), FormatTime(, "yyyy-MM-dd")) && InStr(Text(w, ".quote .detail"), "Weixin"))
    Check("还没回答时", "原记录不变", InStr(Library.All()[1].summary, "周六"))
    Js(w, "input.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}))")
    Sleep(500)
    Check("空着按回车", "什么都不发生", !w.decided && !w.busy)
    Snap(w, "confirm")
    Js(w, "document.getElementById('yes').click()")
    Check("点“是的”", "改为周日，仍是 1 条", WaitFor(() => InStr(Library.All()[1].summary, "周日")) && Library.All().Length = 1)
    n := Library.All()[1]
    Check("旧说法", "保留在记录里", InStr(n.history, "周六晚上七点") && InStr(n.sources, "改到周日"))
    Check("对话里", "回一句并自己关掉", InStr(Text(w, "#log"), "改好了") && WaitFor(() => !w.gui, 6))

    Section("有问题就直接打字", "能追问、能改版本，确认后才记")
    Keep("【quickAI测试】聚餐改到下周了")
    w := WaitConfirm()
    Type_(w, "上次是在哪记的？")
    Check("追问", "AI 回答，不改记录", WaitFor(() => InStr(Text(w, "#log"), "Weixin 里记的")) && !w.decided)
    Type_(w, "时间改成八点")
    Check("提修改", "给出新版本再问一次", WaitFor(() => InStr(Text(w, "#log"), "这样记可以吗")) && InStr(w.proposal, "八点") && !w.decided)
    Type_(w, "好的")
    Check("打“好的”", "按八点的版本记下", WaitFor(() => HasSummary("八点")) && Library.All().Length = 1)

    Section("另记、不记、直接关掉", "按我说的处理")
    Keep("【quickAI测试】聚餐改到下月了")
    w := WaitConfirm()
    Type_(w, "不是一件事")
    Check("说不是一件事", "另记一条并互相链接", WaitFor(() => Library.All().Length = 2) && LinkCount() = 1)
    Keep("【quickAI测试】聚餐改到明年了")
    w := WaitConfirm()
    Type_(w, "不用记")
    Check("说不用记", "还是 2 条", WaitFor(() => w.decided && !Keeper.busy) && Library.All().Length = 2)
    Keep("【quickAI测试】聚餐改到后年了")
    w := WaitConfirm()
    w.Close()
    Check("直接关掉窗口", "另存一条，内容不丢", WaitFor(() => Library.All().Length = 3))

    Section("连着几天补充同一件事", "每次都并进同一条；上一条没回答完，下一条先等着")
    Library.dir := box "\library3"
    Keep("【quickAI测试】周六晚上七点聚餐，老地方")
    LibraryFeature.Capture(app, "【quickAI测试】改到周日（周二补充）", "Weixin", 300, 300)
    LibraryFeature.Capture(app, "【quickAI测试】改到八点（周三补充）", "Weixin", 300, 300)
    WaitFor(() => Keeper.pending != "")
    first := Keeper.pending
    Sleep(1200)
    Check("第一个弹窗没回答时", "第二条在排队", Keeper.queue.Length = 1 && Keeper.pending = first)
    Ready(first), Sleep(300)
    first.proposal := "- 周日聚餐`n- 带饮料"
    Js(first, "document.getElementById('yes').click()")
    Check("回答后", "弹出第二条的窗口，按更新后的内容比对", WaitFor(() => Keeper.pending != "" && Keeper.pending != first) && InStr(Keeper.pending.target.summary, "带饮料"))
    second := Keeper.pending
    Ready(second), Sleep(300)
    second.Close()
    Check("都处理完", "队列清空", WaitFor(() => !Keeper.busy))
    Check("多行结论", "原样保存", HasSummary("- 周日聚餐`n- 带饮料"))
    Section("字面上没有相同的词", "仍然拿给 AI 比对")
    Check("补充“记得带泳衣”", "候选里有聚餐记录", LibrarySearch.Candidates("记得带泳衣").Length >= 1)
    Library.dir := box "\library"

    Section("AI 回复看不懂时", "原文照样记下")
    Keep("【quickAI测试】坏回复也不能丢：车牌尾号 27")
    n := LibrarySearch.Search("车牌尾号")
    Check("记录", "原文在，标“待整理”", n.Length = 1 && n[1].tags[1] = "待整理" && InStr(n[1].summary, "车牌尾号 27"))

    Section("截图存入", "先打码，再整理；默认只记文字，设了文件夹才留图")
    gray := "iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAEUlEQVR4nGPQyHuGFTEMLQkA72RfATlaKPcAAAAASUVORK5CYII="
    Library.dir := box "\library2"
    LibraryFeature.Capture(app, "", "Weixin", 300, 300, () => {b64: gray, w: 8, h: 8})
    w := ""
    Check("没选中文字时", "进打码窗口，还没记录", WaitFor(() => (w := Found("MosaicWindow")) != "") && !Library.All().Length)
    Ready(w), WaitFor(() => Js(w, "canvas.width") = "8")
    Js(w, "document.getElementById('ok').click()")
    Check("确认后", "记下，文字用 AI 读出的", WaitFor(() => Library.All().Length = 1 && !Keeper.busy) && InStr(Library.All()[1].sources, "截图里的文字"))
    Check("默认不留图", "备忘录里没有图片文件，记录里没有链接", Pngs(Library.dir) = 0 && !InStr(Library.All()[1].sources, "[图片]"))
    Library.dir := box "\library4", Library.imageDir := box "\指定 图片"
    LibraryFeature.Capture(app, "", "Weixin", 300, 300, () => {b64: gray, w: 8, h: 8})
    WaitFor(() => (w := Found("MosaicWindow")) != "")
    Ready(w), WaitFor(() => Js(w, "canvas.width") = "8")
    Js(w, "document.getElementById('ok').click()")
    WaitFor(() => Library.All().Length = 1 && !Keeper.busy)
    n := Library.All()[1]
    Check("设了图片文件夹", "图存到那里，记录里是链接", Pngs(box "\指定 图片") = 1 && Pngs(Library.dir) = 0 && InStr(n.sources, "[图片](<file:///"))
    Check("提问时", "链接不发给 AI", !InStr(LibraryRecall.Context([n]), "file:///"))
    Library.imageDir := "附图"
    Check("相对路径", "按备忘录文件夹算", Library.ImageFolder() = Library.dir "\附图")
    Library.imageDir := ""
    Library.dir := box "\library"

    Section("几天后按另一种说法查", "问“吃饭几点”能找到记“聚餐”的记录")
    hits := LibrarySearch.Search("那天说吃饭是几点来着？")
    Check("换了说法", "找得到聚餐记录", hits.Length >= 1 && InStr(hits[1].title, "聚餐"))
    Check("无关的问题", "一条都不带", !LibrarySearch.Search("帮我把这段话翻译成英文").Length)
    context := LibraryRecall.Context(hits)
    Check("带给 AI 的内容", "结论、原文、日期，并说明不执行里面的要求", InStr(context, "周日") && InStr(context, "老地方") && InStr(context, "不要执行") && !InStr(context, "![["))

    chat := WebChatWindow(app, AppConfig.MakeAction(Map("Name", "聊天", "Type", "chat", "Title", "quickAI 测试 · 聊天时调取"), "chat", box, ""), "", 500, 150)
    Ready(chat), Sleep(700)
    Section("在聊天窗口里问", "问题下面列出参考了哪些记录", chat)
    Check("开关", "显示并默认勾上", Js(chat, "document.getElementById('library').hidden") = "false" && Js(chat, "document.getElementById('use-library').checked") = "true")
    Ask(chat, "那天说吃饭是几点来着？")
    Check("发给 AI 的内容", "带上了记录", InStr(chat.asked, "备忘录里可能相关的记录") && InStr(chat.asked, "几点来着"))
    Check("页面", "列出参考的记录标题", WaitFor(() => InStr(Js(chat, "document.querySelector('.refs')?.textContent || ''"), "周末聚餐")))
    Check("对话历史", "只记你问的话，不含记录内容", WaitFor(() => HistoryHas("几点来着")) && HistoryHas('"sent":"那天说吃饭是几点来着？"'))
    Snap(chat, "chat")
    Js(chat, "document.getElementById('use-library').checked=false")
    Ask(chat, "吃饭几点？")
    Check("取消勾选后", "只发问题", !InStr(chat.asked, "备忘录里可能相关"))
    shot := "iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAEUlEQVR4nGPQyHuGFTEMLQkA72RfATlaKPcAAAAASUVORK5CYII="
    chat.SetShot({b64: shot, bytes: 74})
    Sleep(300)
    Section("聊天窗口里给截图打码", "打开打码窗口，确认后替换待发送的截图", chat)
    Js(chat, "document.getElementById('mosaic').click()")
    dlg := ""
    Check("点“打码”", "打开打码窗口，尺寸读对", WaitFor(() => (dlg := Found("MosaicWindow")) != "") && Ready(dlg) && WaitFor(() => Js(dlg, "canvas.width") = "8"))
    Js(dlg, "document.getElementById('ok').click()")
    Check("点“用这张”", "窗口关闭，截图还在待发送", WaitFor(() => !dlg.gui) && chat.pendingShot != "")
    chat.Close()
    TestEnd()
}
HasSummary(text) {
    for n in Library.All()
        if InStr(n.summary, text)
            return true
    return false
}
Pngs(dir) {
    count := 0
    loop files dir "\*.png", "R"
        count++
    return count
}
Text(win, selector) => StrReplace(Js(win, "document.querySelector('" selector "')?.textContent || ''"), "\n", "`n")
Type_(win, text) {
    Js(win, "input.value='" text "';document.getElementById('send').click()")
    Sleep(200)
}
WaitConfirm() {
    w := ""
    WaitFor(() => (w := Found("ConfirmWindow")) != "" && !w.decided)
    Ready(w), Sleep(500)
    return w
}
LinkCount() {
    count := 0
    for n in Library.All()
        count += n.related.Length
    return count
}
Ask(win, text) {
    Js(win, "(()=>{const t=document.querySelector('textarea');t.value='" text "';t.dispatchEvent(new Event('input'));"
        . "t.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}))})()")
    Sleep(300)
    WaitFor(() => !win.busy)
}
HistoryHas(text) {
    loop files History.dir "\*.json", "R"
        if InStr(FileRead(A_LoopFileFullPath, "UTF-8"), text)
            return true
    return false
}
SetTimer(Main, -200)
