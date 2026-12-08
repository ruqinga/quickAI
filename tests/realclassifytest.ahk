; 用真实的 Claude 验证自动分类和“让 AI 改分类规则”（消耗少量额度）。结果写入 realclassifytest_result.txt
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
#Include ..\lib\Workspace.ahk

TestStart(A_ScriptDir "\realclassifytest_result.txt", "用真实的 Claude 做自动分类和改分类规则（消耗少量额度）")
OnError(TestCrash)
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -180000)
OnExit((*) => WarmPool.Shutdown())

data := EnvGet("LOCALAPPDATA") "\quickAI"
box := data "\tmp\realclassify"
try DirDelete(box, true)
DirCreate(box)
ClaudeSession.workDir := box
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"
History.dir := box "\history"
Classifier.file := box "\classify.md", Classifier.example := A_ScriptDir "\..\classify.example.md"

class StubApp {
    __New(cfg) {
        this.cfg := cfg
    }
    Snapshot() {
        c := this.Clone(), c.cfg := this.cfg.Clone()
        return c
    }
    AllEngines() => ["claude"]
    EngineProblem(id) => ""
    ArgsFor(a) => Trim(this.cfg.extraArgs " " a.args)
    ListModels(e, done) => 0
    NewSession(a, id := "") => ClaudeSession(DetectClaude(this.cfg.claudePathSetting), this.ArgsFor(a))
}
cfg := AppConfig(A_ScriptDir "\..\actions.example.ini")
cfg.provider := "claude", cfg.actions := []
app := StubApp(cfg)

Main() {
    id := History.Append("", "chat", Map("user", "【quickAI测试】帮我回复这封邮件，说周五的组会我改到下午参加", "context", "各位好，周五组会定在上午十点。"
        , "sent", "…", "reply", "好的，邮件草稿如下：您好，周五上午我有事，改到下午参加……", "engine", "Claude"))
    Section("自动分类", "归入“邮件与消息”并起一个短标题")
    Classifier.Run(app, id)
    end := A_TickCount + 60000
    while (History.Load(id)["category"] = "" && A_TickCount < end)
        Sleep(200)
    W("   实际返回：" History.Load(id)["category"] " | " History.Load(id)["title"])
    Check("自动分类结果", "邮件与消息", History.Load(id)["category"] = "邮件与消息")

    ws := WorkspaceWindow.Open(app)
    while !(ws.ready && ws.wv)
        Sleep(50)
    Sleep(500)
    Section("让 AI 改分类规则", "多出投稿类别的草稿，保存前不写文件", ws)
    ws.OnMessage(Map("type", "rulesDraft", "instruction", "把投稿和审稿相关的单独分一类", "text", Classifier.Rules()))
    end := A_TickCount + 90000
    msg := ""
    while (A_TickCount < end && (msg = "" || msg = '"AI 修改中…"' || msg = '""')) {
        Sleep(500)
        msg := ws.wv.ExecuteScriptAsync("document.getElementById('rules-msg').textContent").await()
    }
    draft := StrReplace(ws.wv.ExecuteScriptAsync("document.getElementById('rules-text').value").await(), "\n", "`n")
    W("   AI 给出的草稿：`n" draft)
    Check("AI 改出的规则", "草稿里有投稿相关类别", InStr(draft, "投稿"))
    Check("点保存之前", "用户的规则文件不变", Classifier.Categories().Length = 5)
    ws.Close()
    TestEnd()
}
SetTimer(Main, -200)
