; 翻译窗口自测：英→中、中→英（含解释/替换表达）、截图（PNG base64）→ 识别并翻译
; 结果写入 tests\translatetest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent
CoordMode "Mouse", "Screen"
CoordMode "ToolTip", "Screen"
#Include ..\lib\Json.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\ClaudeStream.ahk
#Include ..\lib\ScreenSnip.ahk

DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")
global OUTF := A_ScriptDir "\translatetest_result.txt"
try FileDelete(OUTF)
W(s) => FileAppend(s "`n", OUTF, "UTF-8")

dataDir := EnvGet("LOCALAPPDATA") "\quickAI"
DirCreate(dataDir "\work"), DirCreate(dataDir "\tmp")
ClaudeSession.workDir := dataDir "\work"
ScreenSnip.tmpDir := dataDir "\tmp"
cfg := AppConfig(A_ScriptDir "\..\actions.ini")
global claude := DetectClaude(cfg.claudePathSetting), args := Trim(cfg.extraArgs)
global tr := cfg.actions[1]
W("action: " tr.name " type=" tr.type " needSel=" tr.needSelection)

; 截图：在屏幕上显示一段英文，截下来
ToolTip("The quarterly report is due next Friday. Please send me your feedback by Wednesday.", 200, 200)
Sleep(400)
WinGetPos(&tx, &ty, &tw, &th, "ahk_class tooltips_class32")
global shot := ScreenSnip._Grab(tx, ty, tw, th)
ToolTip()
W("shot: " (shot ? shot.w "x" shot.h " bytes=" shot.bytes " b64len=" StrLen(shot.b64) : "FAILED"))

global s := ClaudeSession(claude, args)
global cases := [
    ; 与翻译窗口一致：规则只随第一条发送
    ["中→英（正式）", tr.prompt "`n`n---`n以下是我的第一条消息：`n`n" "我把整理好的结果放在附件里了，明天开会前发给您可以吗？"],
    ["英→中（正确英文）", "I'd appreciate it if you could take a look at the draft before the meeting."],
    ["英→中（语法错误多）", "Yesterday I have send the file to the team, but they says the numbers are too high and not match with the report."],
    ["西语→中", "Le informamos que debe presentar el formulario antes del 15 de noviembre para completar su solicitud."],
]
if shot
    cases.Push(["截图", [Map("type", "image", "source", Map("type", "base64", "media_type", "image/png", "data", shot.b64))
        , Map("type", "text", "text", tr.imagePrompt)]])
global i := 0
NextCase()

NextCase() {
    global i
    i++
    if (i > cases.Length) {
        s.Close()
        W("DONE")
        ExitApp()
    }
    t0 := A_TickCount
    s.Ask(cases[i][2], 120, (d) => 0, (r) => (W("`n===== " cases[i][1] " ok=" r.ok " " Round((A_TickCount - t0) / 1000, 1) "s`n" (r.ok ? r.text : r.error)), NextCase()))
}
