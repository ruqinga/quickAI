; 第 2 批自测：选中文件 / 文件夹、拖入窗口、缩写替换。
; 先运行 python tests\api_mock.py 18765；只用本地假引擎。结果写入 batch2test_result.txt
; 缩写部分会在测试自己的输入框里模拟打字；测试期间请不要动键盘。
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
#Include ..\lib\FileActions.ahk
#Include ..\lib\Snippets.ahk

TestStart(A_ScriptDir "\batch2test_result.txt", "选中文件、拖入窗口、缩写替换（本地假引擎）")
OnError(TestCrash)
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -150000)

EnablePerMonitorDpi()
data := EnvGet("LOCALAPPDATA") "\quickAI"
box := data "\tmp\batch2test"
try DirDelete(box, true)
DirCreate(box "\folder\sub")
TurnSession.tmpDir := box, ScreenSnip.tmpDir := box, ClaudeSession.workDir := A_Temp
NetClient.dataDir := data "\webview-net-test", NetClient.uiDir := A_ScriptDir "\..\ui"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"
History.dir := box "\history"
Classifier.file := box "\classify.md", Classifier.example := A_ScriptDir "\..\classify.example.md"
PluginGate.file := box "\allowed.txt"

FileAppend("【quickAI测试】文件正文：周五下午三点开会。", box "\测试笔记.txt", "UTF-8-RAW")
FileAppend("【quickAI测试】文件夹里的文件", box "\folder\里面.txt", "UTF-8-RAW")
FileAppend("MZ", box "\program.exe")
png := "iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAEUlEQVR4nGPQyHuGFTEMLQkA72RfATlaKPcAAAAASUVORK5CYII="
DllCall("crypt32\CryptStringToBinaryW", "Str", png, "UInt", 0, "UInt", 1, "Ptr", 0, "UInt*", &n := 0, "Ptr", 0, "Ptr", 0)
bin := Buffer(n)
DllCall("crypt32\CryptStringToBinaryW", "Str", png, "UInt", 0, "UInt", 1, "Ptr", bin, "UInt*", &n, "Ptr", 0, "Ptr", 0)
f := FileOpen(box "\图.png", "w"), f.RawWrite(bin), f.Close()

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

Action(type, name, prompt := "", extra := "") {
    s := Map("Name", name, "Type", type, "Title", "quickAI 测试 · " name)
    if extra
        for k, v in extra
            s[k] := v
    return AppConfig.MakeAction(s, name, box, prompt)
}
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
Count(win, selector) => Integer(Js(win, "document.querySelectorAll('" selector "').length"))
Ready(win) => WaitFor(() => win.ready && win.wv)
Asked(win) {
    c := win.memory.turns[-1].ask
    if !(c is Array)
        return c
    out := ""
    for block in c
        out .= block["type"] = "text" ? block["text"] : "<图片>"
    return out
}
SetClipboardFiles(paths) {
    chars := 1
    for p in paths
        chars += StrLen(p) + 1
    h := DllCall("GlobalAlloc", "UInt", 0x42, "UPtr", 20 + chars * 2, "Ptr")
    ptr := DllCall("GlobalLock", "Ptr", h, "Ptr")
    NumPut("UInt", 20, ptr), NumPut("UInt", 1, ptr, 16)
    at := ptr + 20
    for p in paths
        at += StrPut(p, at, "UTF-16")   ; 返回写入的字节数
    DllCall("GlobalUnlock", "Ptr", h)
    DllCall("OpenClipboard", "Ptr", A_ScriptHwnd)
    DllCall("EmptyClipboard")
    DllCall("SetClipboardData", "UInt", 15, "Ptr", h)
    DllCall("CloseClipboard")
}
; 让页面里出现一个带真实磁盘路径的文件对象，再像拖放一样丢到页面上
Drop(win, path) {
    Js(win, "if(!document.getElementById('qa-input')){const i=document.createElement('input');i.type='file';i.id='qa-input';i.hidden=true;document.body.append(i)}")
    r := Json.Parse(win.wv.CallDevToolsProtocolMethodAsync("Runtime.evaluate", Json.Stringify(Map("expression", "document.getElementById('qa-input')"))).await())
    win.wv.CallDevToolsProtocolMethodAsync("DOM.setFileInputFiles", Json.Stringify(Map("files", [path], "objectId", r["result"]["objectId"]))).await()
    Js(win, "(()=>{const dt=new DataTransfer();dt.items.add(document.getElementById('qa-input').files[0]);"
        . "document.dispatchEvent(new DragEvent('drop',{dataTransfer:dt,bubbles:true,cancelable:true}))})()")
}

Main() {
    txt := box "\测试笔记.txt", dir := box "\folder", exe := box "\program.exe", img := box "\图.png"
    chat := Action("chat", "对话")
    summary := Action("oneshot", "总结", "请用一句话总结：{text}")
    translate := Action("translate", "翻译", "【quickAI测试】翻译规则")
    dictionary := Action("dictionary", "查词")
    plug := Action("command", "列路径", "", Map("Accepts", "file, folder", "Command", 'python "{dir}\list.py"'))
    pdfOnly := Action("command", "只收PDF", "", Map("Accepts", "file", "Extensions", "pdf", "Command", "x"))

    Section("读取选中的文件", "从剪贴板拿到路径，普通文字不当成文件")
    saved := ClipSave()
    SetClipboardFiles([txt, dir])
    got := Files.FromClipboard()
    Check("复制了一个文件和一个文件夹", "得到两个路径", got && got.Length = 2 && got[1] = txt && got[2] = dir)
    A_Clipboard := "【quickAI测试】普通文字"
    Check("复制的是文字", "不当成文件", Files.FromClipboard() = "")
    ClipSet(saved)

    Section("按类型决定哪些功能可用", "处理不了的功能变灰")
    Check("文本文件", "对话、总结、翻译可用", Files.Accepts(chat, [txt]) && Files.Accepts(summary, [txt]) && Files.Accepts(translate, [txt]))
    Check("文本文件对查词", "不可用", !Files.Accepts(dictionary, [txt]))
    Check("文件夹", "只有对话和声明了 folder 的插件可用", Files.Accepts(chat, [dir]) && Files.Accepts(plug, [dir]) && !Files.Accepts(summary, [dir]))
    Check("程序文件", "AI 功能不可用，插件可用", !Files.Accepts(chat, [exe]) && Files.Accepts(plug, [exe]))
    Check("限定扩展名的插件", "只接受 pdf", !Files.Accepts(pdfOnly, [txt]))
    Check("发给 AI 的路径", "用户目录写成 ~", Files.ShortPath(EnvGet("USERPROFILE") "\a\b.txt") = "~\a\b.txt")

    menu := RadialMenu([chat, summary, translate, dictionary], A_ScreenWidth // 2, A_ScreenHeight // 2)
    menu.SetContext(0, "", [dir])
    Check("轮盘上选中文件夹", "只有对话亮着", !menu.dim[1] && menu.dim[2] && menu.dim[3] && menu.dim[4])
    menu.Destroy()
    list := SlideMenu([chat, dictionary], 200, 200, "a", "b")
    list.SetContext(0, "", [txt])
    Check("列表菜单上选中文件", "查词变灰", !list.dim[1] && list.dim[2])
    list.Destroy()

    c := RunOnFiles(app, chat, [txt], 200, 100)
    Ready(c)
    Section("对话处理选中的文件", "文件挂在输入框上方，等你提问", c)
    Check("选中文件后打开对话", "出现一个文件标签", WaitFor(() => Count(c, "#files .chip") = 1 && !InStr(Js(c, "document.querySelector('#files .s').textContent"), "读取中")))
    Check("还没提问时", "不自动发送", c.memory.turns.Length = 0)
    Js(c, "input.value='【quickAI测试】几点开会';send()")
    Check("提问后", "收到回答", WaitFor(() => c.memory.turns.Length = 1))
    Check("发给 AI 的内容", "文件正文、路径、问题都在", InStr(Asked(c), "周五下午三点") && InStr(Asked(c), 'path="') && InStr(Asked(c), "几点开会"))
    c.Close()

    s := RunOnFiles(app, summary, [txt, dir], 200, 100)
    Check("总结不接受文件夹", "不开窗口", s = "")
    s := RunOnFiles(app, summary, [txt], 200, 100)
    Ready(s)
    Section("总结功能处理文件", "自动发送，气泡里只显示功能名", s)
    Check("选中文件点总结", "自动得到回答", WaitFor(() => s.memory.turns.Length = 1))
    Check("发送内容", "带总结提示词和文件正文", InStr(Asked(s), "一句话总结") && InStr(Asked(s), "周五下午三点"))
    bubble := Js(s, "document.querySelector('.user').textContent")
    Check("气泡文字", "显示“总结”和文件名，不显示整段提示词", InStr(bubble, "总结") && InStr(bubble, "测试笔记") && !InStr(bubble, "一句话"))
    s.Close()

    d := RunOnFiles(app, chat, [dir], 200, 100)
    Ready(d)
    Section("选中文件夹", "只列出里面的名称，不读文件内容", d)
    WaitFor(() => Count(d, "#files .chip") = 1 && !InStr(Js(d, "document.querySelector('#files .s').textContent"), "读取中"))
    Js(d, "send()")
    WaitFor(() => d.memory.turns.Length = 1)
    Check("文件夹清单", "有文件名和子文件夹名", InStr(Asked(d), "里面.txt") && InStr(Asked(d), "[文件夹] sub"))
    Check("文件夹里的正文", "没有发送", !InStr(Asked(d), "文件夹里的文件"))
    d.Close()

    i := RunOnFiles(app, translate, [img], 200, 100)
    Ready(i)
    Section("翻译一张选中的图片", "自动发送图片，记录进回收站", i)
    Check("图片文件", "作为图片发送", WaitFor(() => i.memory.turns.Length = 1) && InStr(Asked(i), "<图片>") && InStr(Asked(i), "翻译规则"))
    Check("文件翻译的记录", "进回收站，不进历史列表", History.List().Length = 3 && History.List(true).Length = 1)
    i.Close()

    FileAppend("import sys`nsys.stdout.reconfigure(encoding='utf-8')`nprint('quickAI测试收到 %d 个路径' % len(sys.stdin.buffer.read().decode('utf-8').splitlines()))`n", box "\list.py", "UTF-8-RAW")
    PluginGate.Allow(plug)
    p := RunOnFiles(app, plug, [txt, exe], 200, 100)
    Ready(p)
    Section("命令插件处理文件", "路径逐行交给脚本", p)
    Check("插件收到的内容", "2 个路径", WaitFor(() => InStr(Js(p, "document.getElementById('result').textContent"), "收到 2 个路径")))
    p.Close()

    cw := WebChatWindow(app, chat, "", 200, 100)
    Ready(cw), Sleep(400)
    Section("把文件拖进聊天窗口", "同时拿到内容和路径", cw)
    Drop(cw, txt)
    Check("拖入文本文件", "出现文件标签", WaitFor(() => Count(cw, "#files .chip") = 1 && !InStr(Js(cw, "document.querySelector('#files .s').textContent"), "读取中")))
    Check("拖入后拿到的路径", "是磁盘上的完整路径", Js(cw, "files[0].path") = Json.Stringify(txt))
    Js(cw, "input.value='【quickAI测试】看一下';send()")
    WaitFor(() => cw.memory.turns.Length = 1)
    Check("发送内容", "带路径和正文", InStr(Asked(cw), 'path="' Files.ShortPath(txt) '"') && InStr(Asked(cw), "周五下午三点"))
    cw.Close()

    t := WebTranslateWindow(app, translate, "", 200, 100)
    Ready(t), Sleep(400)
    Section("把文件拖进翻译窗口", "直接翻译文件里的文字", t)
    Drop(t, txt)
    Check("拖入文本文件", "自动翻译", WaitFor(() => t.memory.turns.Length = 1) && InStr(Asked(t), "周五下午三点"))
    Drop(t, img)
    Check("拖入图片", "按截图翻译", WaitFor(() => t.memory.turns.Length = 2) && InStr(Asked(t), "<图片>"))
    t.Close()

    TestSnippets()
    TestEnd()
}

TestSnippets() {
    Section("缩写替换的规则文件", "读出缩写和多行内容")
    items := Snippets.Parse("说明文字`n[;a]`n第一行`n[1] 引用`n第三行`n`n[:b]`n{date}`n[notrigger]`n")
    Check("规则解析", "两个缩写，多行保留，[1] 不算缩写", items.Count = 2 && items[";a"] = "第一行`n[1] 引用`n第三行")
    Check("没有标点开头的 [名称]", "当作正文", InStr(items[":b"], "[notrigger]"))
    Check("日期占位符", "换成今天", Snippets.Expand("{date}") = FormatTime(, "yyyy-MM-dd"))
    Check("示例规则文件", "能读出 3 个缩写", Snippets.Parse(FileRead(A_ScriptDir "\..\snippets.example.txt", "UTF-8")).Count = 3)

    Snippets.file := box "\snippets.txt", Snippets.example := A_ScriptDir "\..\snippets.example.txt"
    FileAppend("[;qa1]`nquickAI测试：短替换`n[;qa2]`nquickAI测试第一行`n第二行`n", Snippets.file, "UTF-8-RAW")
    Snippets.Start(true, [])
    Section("在输入框里打缩写", "缩写被换成预设内容")
    g := Gui("+AlwaysOnTop", "quickAI 测试 · 缩写替换（请不要动键盘）")
    g.AddText("w420", "正在测：打 `;qa1 和 `;qa2`n正确结果：立即换成 quickAI 测试文字")
    edit := g.AddEdit("w420 r5")
    g.AddButton("", "quickAI 测试")
    g.Show()
    WinActivate(g)
    edit.Focus()
    Sleep(300)
    Check("当前输入状态检测", "能读到（中文状态下不替换）", IsInteger(Snippets.ImeComposing()))
    W("   打开测试窗口时是中文输入状态：" (Snippets.ImeComposing() ? "是" : "否"))
    DllCall("imm32\ImmAssociateContext", "Ptr", edit.Hwnd, "Ptr", 0)   ; 只关掉这个测试输入框的输入法
    g["Button1"].Focus(), edit.Focus()
    Sleep(300)
    if !WinWaitActive(g, , 3) || Snippets.ImeComposing() {
        W("SKIP | 实际打字 | " (WinActive(g) ? "当前是中文输入状态（缩写按设计不触发）" : "测试窗口没拿到焦点"))
        g.Destroy()
        return
    }
    SendLevel(1)
    SetKeyDelay(20, 10)
    type(s) => WinActive(g) ? (SendEvent("{Raw}" s), Sleep(700)) : 0
    type(";qa1")
    Check("打 `;qa1", "换成短文字，缩写本身消失", edit.Value = "quickAI测试：短替换")
    edit.Value := ""
    before := A_Clipboard := "【quickAI测试】原剪贴板"
    type(";qa2")
    Check("打 `;qa2（多行）", "两行内容完整插入", StrReplace(edit.Value, "`r") = "quickAI测试第一行`n第二行")
    W("   实际内容：[" StrReplace(StrReplace(edit.Value, "`r"), "`n", "⏎") "]")
    Check("插入后的剪贴板", "还原成原来的内容", A_Clipboard = before)
    FileDelete(Snippets.file)
    FileAppend("[;qa3]`nquickAI测试：改过的规则`n", Snippets.file, "UTF-8-RAW")
    Sleep(4000)
    edit.Value := ""
    type(";qa3")
    Check("改规则文件后几秒", "新缩写生效", edit.Value = "quickAI测试：改过的规则")
    edit.Value := ""
    type(";qa1")
    Check("删掉的缩写", "不再替换", edit.Value = ";qa1")
    Snippets.Start(false, [])
    edit.Value := ""
    type(";qa3")
    Check("设置里关掉缩写", "不替换", edit.Value = ";qa3")
    SendLevel(0)
    g.Destroy()
}
SetTimer(Main, -200)
