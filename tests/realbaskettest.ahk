; 用真实的 Claude 验证资料篮候选（消耗少量额度）。资料是测试自己画的假聊天截图。结果写入 realbaskettest_result.txt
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
#Include ..\lib\Basket.ahk
#Include ..\lib\BasketWindows.ahk

TestStart(A_ScriptDir "\realbaskettest_result.txt", "用真实的 Claude 做资料篮候选（消耗少量额度）")
OnError(TestCrash)
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -200000)
OnExit((*) => WarmPool.Shutdown())

data := EnvGet("LOCALAPPDATA") "\quickAI"
DirCreate(data "\work")
ClaudeSession.workDir := data "\work"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"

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
cfg.provider := "claude"
app := StubApp(cfg)

; 在页面里画一张假的微信对话
Draw(win) {
    Js := "(()=>{const c=document.createElement('canvas');c.width=520;c.height=230;const x=c.getContext('2d');"
        . "x.fillStyle='#ededed';x.fillRect(0,0,520,230);x.font='18px Microsoft YaHei';"
        . "const bubble=(left,top,color,text)=>{x.fillStyle=color;x.fillRect(left,top,320,40);x.fillStyle='#111';x.fillText(text,left+12,top+26)};"
        . "x.fillStyle='#888';x.fillText('小王（quickAI测试）',16,24);"
        . "bubble(16,34,'#fff','这周六晚上七点聚餐，在老地方');"
        . "bubble(184,92,'#95ec69','好的，我记下了');"
        . "bubble(16,150,'#fff','你能带两瓶饮料来吗？');"
        . "return c.toDataURL('image/png').split(',')[1]})()"
    return Trim(win.wv.ExecuteScriptAsync(Js).await(), '"')
}
Ask(win, mode, draft) {
    win.Generate(mode, draft)
    end := A_TickCount + 90000
    while (win.busy && A_TickCount < end)
        Sleep(200)
    out := ""
    for c in win.list
        out .= "[" c.text "]" (c.basis != "" ? " 依据：" c.basis : "") "  "
    Sleep(300)
    shown := win.wv.ExecuteScriptAsync("results.textContent").await()
    W("   返回：" (out != "" ? StrReplace(out, "`n", " ") : shown))
    return {text: out, shown: shown, count: win.list.Length}
}

Main() {
    Basket.Clear()
    win := CandidateWindow.Open(app, 0, "", 300, 100)
    while !(win.ready && win.wv)
        Sleep(50)
    Sleep(500)
    Basket.AddImage(Draw(win), "Weixin")
    win.Refresh()

    Section("根据聊天截图拟回复", "1 到 3 条，回应“带两瓶饮料”", win)
    r := Ask(win, "reply", "可以带")
    Check("拟回复", "给出 1 到 3 条，提到饮料或可以带", r.count >= 1 && r.count <= 3 && r.text ~= "饮料|带")

    Section("从资料里找日期时间", "周六晚上七点，并附原话", win)
    r := Ask(win, "complete", "之前说几号几点聚餐来着")
    Check("找得到的信息", "周六七点，带依据", InStr(r.text, "周六") && r.text ~= "七点|7" && InStr(r.text, "依据"))

    Section("问资料里没有的事", "说没找到，不编", win)
    r := Ask(win, "complete", "之前说聚餐每个人交多少钱来着")
    Check("找不到的信息", "不编造金额", InStr(r.shown, "没找到") || !(r.text ~= "\d+\s*(元|块|欧)"))
    Section("汇总资料", "列出聚餐时间地点和还没回复的饮料问题", win)
    r := Ask(win, "summary", "")
    Check("汇总", "有时间、饮料，并注明资料编号", InStr(r.text, "周六") && InStr(r.text, "饮料") && InStr(r.text, "资料 1"))
    win.Close()
    TestEnd()
}
SetTimer(Main, -200)
