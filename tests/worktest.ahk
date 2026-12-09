; Work with AI 自测：读类工具直接放行；写文件要经 onPermission 询问，允许才写、拒绝就不写。
; 会真实调用 claude（haiku，几句话）。文件都在 output\worktest 里。结果写入 worktest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn VarUnset, Off
Persistent
global APP_NAME := "quickAI", DATA_DIR := EnvGet("LOCALAPPDATA") "\quickAI"
#Include ..\lib\Json.ahk
#Include testlib.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\ClaudeStream.ahk
#Include ..\lib\CodexSession.ahk

TestStart(A_ScriptDir "\worktest_result.txt", "Work with AI：工具授权（会调用 claude）")
OnError(TestCrash)
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -400000)

box := A_ScriptDir "\..\output\worktest"
try DirDelete(box, true)
DirCreate(box)
FileAppend("ALPHA-731", box "\note.txt", "UTF-8-RAW")
claude := DetectClaude("")
args := '--safe-mode --model haiku --permission-mode default --permission-prompt-tool stdio --allowedTools "Read,Glob,Grep"'

Run1(prompt, decide, engine := "claude") {
    out := {done: false, text: "", asked: [], tools: []}
    s := engine = "codex" ? CodexSession(DetectCodex(""), "", "", true, box) : ClaudeSession(claude, args, false, box)
    s.onPermission := req => (out.asked.Push(req.tool ": " req.description), s.RespondPermission(req.id, decide(req), req.input))
    s.onTool := (name, input) => out.tools.Push(name)
    s.Ask(prompt, 120, (*) => 0, r => (out.text := r.text, out.done := true))
    end := A_TickCount + 150000
    while !out.done && A_TickCount < end
        Sleep(100)
    s.Close()
    return out
}

Main() {
    Section("读取文件", "不询问，直接读到内容")
    r := Run1("Read the file note.txt in the current folder and tell me exactly what it contains.", req => true)
    Check("读取", "回答里有文件内容", InStr(r.text, "ALPHA-731"))
    Check("读取不询问", "没有触发授权请求", r.asked.Length = 0)
    Check("工具提示", "收到了使用工具的通知", r.tools.Length > 0)

    Section("写文件，允许", "询问一次，允许后文件出现")
    r := Run1("Create a file named allowed.txt in the current folder containing the text OK, then reply done.", req => true)
    Check("询问", "至少问了一次", r.asked.Length >= 1)
    Check("允许后", "文件存在", FileExist(box "\allowed.txt") != "")

    Section("写文件，拒绝", "拒绝后文件不会出现")
    r := Run1("Create a file named denied.txt in the current folder containing the text NO, then reply done.", req => false)
    Check("拒绝前询问", "至少问了一次", r.asked.Length >= 1)
    Check("拒绝后", "文件不存在", FileExist(box "\denied.txt") = "")
    Section("Codex：写文件，允许", "询问，允许后文件出现")
    r := Run1("Create a file named codex_allowed.txt in the current folder containing the text OK, then reply done.", req => true, "codex")
    Check("Codex 询问", "至少问了一次", r.asked.Length >= 1)
    Check("Codex 允许后", "文件存在", FileExist(box "\codex_allowed.txt") != "")
    Section("Codex：写文件，拒绝", "拒绝后文件不会出现")
    r := Run1("Create a file named codex_denied.txt in the current folder containing the text NO, then reply done.", req => false, "codex")
    Check("Codex 拒绝前询问", "至少问了一次", r.asked.Length >= 1)
    Check("Codex 拒绝后", "文件不存在", FileExist(box "\codex_denied.txt") = "")
    TestEnd()
}
SetTimer(Main, -200)
