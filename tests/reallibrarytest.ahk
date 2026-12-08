; 用真实的 Claude 验证备忘录：判断新的 / 重复 / 有更新，几天后换个说法能问到（消耗少量额度）。
; 内容都是编的测试句子，存在临时文件夹。结果写入 reallibrarytest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn VarUnset, StdOut
Persistent
#Include ..\lib\Json.ahk
#Include testlib.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\CodexSession.ahk
#Include ..\lib\ScreenSnip.ahk
#Include ..\features\library\library.ahk

TestStart(A_ScriptDir "\reallibrarytest_result.txt", "用真实的 Claude 记录和查询备忘录（消耗少量额度）")
OnError(TestCrash)
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -400000)
OnExit((*) => WarmPool.Shutdown())

data := EnvGet("LOCALAPPDATA") "\quickAI"
box := data "\tmp\reallibrarytest"
try DirDelete(box, true)
DirCreate(box)
DirCreate(data "\work")
ClaudeSession.workDir := data "\work"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"
Library.dir := box "\library"

class StubApp {
    __New(cfg) {
        this.cfg := cfg
    }
    Snapshot() {
        c := this.Clone(), c.cfg := this.cfg.Clone()
        return c
    }
    useWeb := true
    AllEngines() => ["claude"]
    EngineProblem(id) => ""
    ArgsFor(a) => Trim(this.cfg.extraArgs " " a.args)
    ListModels(e, done) => 0
    NewSession(a, id := "") => ClaudeSession(DetectClaude(this.cfg.claudePathSetting), this.ArgsFor(a))
}
cfg := AppConfig(A_ScriptDir "\..\actions.example.ini")
cfg.provider := "claude"
app := StubApp(cfg)
said := []
Keeper.notify := (t) => said.Push(t)

Merge() {
    for hwnd, w in WebWindow.byHwnd
        if (Type(w) = "ConfirmWindow" && w.gui && !w.decided)
            return w
    return ""
}
Keep(text) {
    LibraryFeature.Capture(app, text, "Weixin", 300, 300)
    end := A_TickCount + 90000
    while ((Keeper.busy || Keeper.queue.Length) && !Keeper.pending && A_TickCount < end)
        Sleep(200)
}
Dump() {
    for n in Library.All()
        W("   记录：" n.title " ｜ " n.summary " ｜ 标签 " Library.Join(n.tags, "、") " ｜ 检索词 " Library.Join(n.keywords, "、"))
}
Ask(question) {
    refs := LibrarySearch.Search(question)
    sess := app.NewSession({args: ""})
    result := {done: false, text: ""}
    sess.Ask((refs.Length ? LibraryRecall.Context(refs) : "") question, 90, (*) => 0
        , (r) => (result.text := r.ok ? r.text : "出错", result.done := true))
    end := A_TickCount + 90000
    while (!result.done && A_TickCount < end)
        Sleep(200)
    sess.Close()
    W("   问：" question " → 查到 " refs.Length " 条；答：" StrReplace(result.text, "`n", " "))
    return result.text
}

Main() {
    Section("记第一条消息", "建一条记录，带标签和换说法的检索词")
    Keep("小王（quickAI测试）：这周六晚上七点聚餐，在老地方，你带两瓶饮料")
    Dump()
    Check("记录", "1 条，结论含七点，有标签", Library.All().Length = 1 && Library.All()[1].summary ~= "七点|19:00|7\s*点|7:00" && Library.All()[1].tags.Length)

    Section("同样的意思再收到一次", "判为重复，不新建")
    Keep("小王（quickAI测试）：别忘了啊，周六晚上7点老地方吃饭，带两瓶饮料")
    Check("记录", "还是 1 条，没有弹更新窗口", Library.All().Length = 1 && !Merge())

    Section("无关的消息", "另建一条")
    Keep("物业（quickAI测试）：下周一上午九点到十一点停水")
    Dump()
    Check("记录", "2 条", Library.All().Length = 2 && !Merge())

    Section("聚餐改期", "判为更新，弹窗问要不要覆盖")
    Keep("小王（quickAI测试）：周六那顿饭改到周日了，时间地点不变")
    dlg := Merge()
    Check("弹窗", "出现，建议的说法含周日和七点", dlg != "" && dlg.fresh.summary ~= "周日|13" && dlg.fresh.summary ~= "七点|19|7")
    if dlg {
        W("   原来：" dlg.target.summary)
        W("   建议：" dlg.fresh.summary)
        W("   问话：" dlg.fresh.question)
        W("   打字回复：时间改成晚上八点")
        Reply(dlg, "时间改成晚上八点")
        W("   打算记成：" StrReplace(dlg.proposal, "`n", " / ") (dlg.decided ? "（已直接记下）" : ""))
        if !dlg.decided
            Reply(dlg, "是的")
    }
    Check("改完后", "仍是 2 条，时间是八点", Library.All().Length = 2 && AnySummary("八点|20:00|8点"))

    Section("几天后换个说法问", "答出周日八点")
    r := Ask("那天说吃饭是几点来着？")
    Check("时间", "八点，周日", r ~= "八点|20:00|8\s*点|8:00" && r ~= "周日|13")

    Section("回复别人时自动调取", "补上改期后的时间地点")
    r := Ask("朋友问我周末那个饭局到底哪天、在哪，帮我回一句")
    Check("回复", "含周日和老地方", InStr(r, "周日") && InStr(r, "老地方"))
    Section("分三次补充同一件事", "并进同一条，最后能说出全貌")
    Library.dir := box "\trip"
    Keep("阿李（quickAI测试）：下周六去海边玩，早上八点在车站集合")
    Accept()
    Keep("阿李（quickAI测试）：对了，记得带泳衣和防晒霜")
    Accept()
    Keep("阿李（quickAI测试）：车费每人 15 欧，上车前给我")
    Accept()
    Dump()
    Check("记录数", "三次补充合成 1 条", Library.All().Length = 1)
    r := Ask("去海边那事整个是什么安排？")
    Check("全貌", "时间、地点、要带的、费用都在", InStr(r, "八点") + InStr(r, "车站") + InStr(r, "泳衣") + InStr(r, "防晒") > 0 && InStr(r, "车站") && InStr(r, "泳衣") && InStr(r, "15"))
    TestEnd()
}
; 弹出更新窗口就照建议的版本更新
Accept() {
    if !(dlg := Keeper.pending) {
        W("   （没有弹窗：" said[said.Length] "）")
        return
    }
    W("   弹窗建议：" StrReplace(dlg.fresh.summary, "`n", " / "))
    W("   问话：" dlg.fresh.question)
    Reply(dlg, "是的")
    Sleep(300)
}
; 在确认对话里打一句话，等 AI 回应
Reply(dlg, text) {
    dlg.OnMessage(Map("type", "say", "text", text))
    end := A_TickCount + 90000
    while (dlg.busy && A_TickCount < end)
        Sleep(200)
}
AnySummary(pattern) {
    for n in Library.All()
        if (n.summary ~= pattern)
            return true
    return false
}
SetTimer(Main, -200)
