; 引擎自测：API（经 NetClient 隐藏 WebView）、命令行 agent、截图 OCR。
; 先运行 python tests\api_mock.py 18765，再运行本脚本；结果写入 enginetest_result.txt
#Requires AutoHotkey v2.0
#Warn VarUnset, StdOut
#Include ..\lib\Json.ahk
#Include ..\lib\WebView2\WebView2.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\ClaudeStream.ahk
#Include ..\lib\WinOcr.ahk
#Include ..\lib\NetClient.ahk
#Include ..\lib\TurnSession.ahk
global out := A_ScriptDir "\enginetest_result.txt", deltas := 0, steps := [], img := ""
try FileDelete(out)
W(s) => FileAppend(s "`n", out, "UTF-8")
OnError((e, m) => (W("ERR " e.Message " " e.Extra " line " e.Line), ExitApp(), 1))
NetClient.dataDir := EnvGet("LOCALAPPDATA") "\quickAI\webview-net-test"
NetClient.uiDir := A_ScriptDir "\..\ui"
TurnSession.tmpDir := A_Temp
ClaudeSession.workDir := A_Temp
url := "http://127.0.0.1:18765"
data := FileRead(A_ScriptDir "\samples\ocr_sample.png", "RAW")
DllCall("crypt32\CryptBinaryToStringW", "Ptr", data, "UInt", data.Size, "UInt", 0x40000001, "Ptr", 0, "UInt*", &n := 0)
b := Buffer(n * 2)
DllCall("crypt32\CryptBinaryToStringW", "Ptr", data, "UInt", data.Size, "UInt", 0x40000001, "Ptr", b, "UInt*", &n)
img := StrGet(b, n, "UTF-16")
shot := [Map("type", "image", "source", Map("data", img)), Map("type", "text", "text", "翻译截图")]
api := {name: "Mock", baseUrl: url, apiKey: "good-key", model: "m1", vision: 0}
apiV := {name: "MockV", baseUrl: url, apiKey: "good-key", model: "m1", vision: 1}
s1 := ApiSession(api)
py := FindOnPath("python")
agent := {name: "Fake", command: '"' py '" "' A_ScriptDir '\fake_agent.py"'}
a1 := CliAgentSession(agent)

Run1() => s1.Ask("你好", 20, CountDelta, r => (W("api turn1 ok=" r.ok " deltas=" deltas " text=" r.text " err=" r.error), Run2()))
Run2() => s1.Ask([Map("type", "text", "text", "第二句")], 20, (*) => 0, r => (W("api turn2 ok=" r.ok " text=" r.text " history=" s1.history.Length), Run3()))
Run3() => s1.Ask(shot, 20, (*) => 0, r => (W("api ocr ok=" r.ok " text=" SubStr(r.text, 1, 120) " err=" r.error), Run4()))
Run4() => ApiSession(apiV).Ask(shot, 20, (*) => 0, r => (W("api vision ok=" r.ok " text=" r.text " err=" r.error), Run5()))
Run5() => ApiSession({name: "Bad", baseUrl: url, apiKey: "bad", model: "m", vision: 0}).Ask("hi", 20, (*) => 0, r => (W("api badkey ok=" r.ok " err=" r.error), Run6()))
Run6() => ApiSession({name: "NoConn", baseUrl: "http://127.0.0.1:1", apiKey: "k", model: "m", vision: 0}).Ask("hi", 20, (*) => 0, r => (W("api noconn ok=" r.ok " err=" r.error), Run7()))
Run7() => ApiSession.ListModels(api, r => (W("api models ok=" r.ok " err=" r.error), Run8()))
Run8() => a1.Ask("你好 agent", 30, CountDelta, r => (W("agent turn1 ok=" r.ok " text=" StrReplace(r.text, "`n", "\n") " err=" r.error), Run9()))
Run9() => a1.Ask("第二个问题", 30, (*) => 0, r => (W("agent turn2 ok=" r.ok " text=" StrReplace(r.text, "`n", "\n")), Run10()))
Run10() => CliAgentSession({name: "Fail", command: agent.command " fail"}).Ask("x", 30, (*) => 0, r => (W("agent fail ok=" r.ok " err=" r.error), Run11()))
Run11() => CliAgentSession({name: "Missing", command: "no-such-agent-xyz --flag"}).Ask("x", 30, (*) => 0, r => (W("agent missing ok=" r.ok " err=" r.error), Run12()))
Run12() {
    global slow := CliAgentSession({name: "Slow", command: agent.command " slow"})
    slow.Ask("x", 120, (*) => 0, r => W("slow finished?! " r.ok))
    SetTimer(() => (pid := slow.pid, slow.Close(), SetTimer(() => (W("agent close: process alive after Close=" (ProcessExist(pid) ? 1 : 0))
        , Run13()), -800)), -1500)
}
; 预热：启动慢（1.5 秒）的 agent，预热后提问应明显更快；每轮结束后自动预备下一个进程；关闭后不留进程
Run13() {
    global warmA := CliAgentSession({name: "Warm", command: agent.command " slowstart"}, true)
    W("warm prespawned pre=" warmA.pre " alive=" (warmA.pid && ProcessExist(warmA.pid) ? 1 : 0))
    SetTimer(() => (t0 := A_TickCount, warmA.Ask("预热提问", 30, (*) => 0, r => (W("warm turn1 ok=" r.ok " ms=" (A_TickCount - t0) " bannerDropped=" (InStr(r.text, "banner") ? 0 : 1) " text=" StrReplace(r.text, "`n", " / ")), SetTimer(Run14, -2500)))), -2500)
}
Run14() {
    W("warm next prespawned pre=" warmA.pre)
    t0 := A_TickCount
    warmA.Ask("第二轮", 30, (*) => 0, r => (W("warm turn2 ok=" r.ok " ms=" (A_TickCount - t0) " text=" StrReplace(r.text, "`n", " / ")), Run15()))
}
Run15() {
    cold := CliAgentSession({name: "Cold", command: agent.command " slowstart"})
    t0 := A_TickCount
    cold.Ask("冷启动", 30, (*) => 0, r => (W("cold turn ok=" r.ok " ms=" (A_TickCount - t0)), cold.Close(), Run16()))
}
Run16() {
    fileA := CliAgentSession({name: "FileCmd", command: agent.command " {file}"}, true)
    W("warm with {file}: warm=" fileA.warm " pre=" fileA.pre)
    fileA.Close()
    SetTimer(() => (pid := warmA.pid, warmA.Close(), SetTimer(() => (W("warm close: process alive=" (pid && ProcessExist(pid) ? 1 : 0)), W("done"), ExitApp()), -800)), -1200)
}
CountDelta(d) {
    global deltas += 1
}
SetTimer(Run1, -100)
SetTimer(() => (W("TIMEOUT"), ExitApp()), -90000)
