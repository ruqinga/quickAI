; DeepSeekSession 自测：先运行 python tests\deepseek_mock.py 18765，再运行本脚本
#Requires AutoHotkey v2.0
#Include ..\lib\Json.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\ClaudeStream.ahk
#Include ..\lib\DeepSeekSession.ahk
global out := A_ScriptDir "\deepseektest_result.txt", step := 0, deltas := 0
try FileDelete(out)
Log(s) => FileAppend(s "`n", out, "UTF-8")
url := "http://127.0.0.1:18765"
s := DeepSeekSession("good-key", "deepseek-chat", url)
s.Ask("你好", 20, OnDelta, r1)
OnDelta(d) {
    global deltas += 1
}
r1(r) {
    Log("turn1 ok=" r.ok " deltas=" deltas " text=" r.text " err=" r.error)
    s.Ask([Map("type", "text", "text", "第二句")], 20, (*) => 0, r2)
}
r2(r) {
    Log("turn2 ok=" r.ok " text=" r.text " history=" s.history.Length)
    s.Ask([Map("type", "image", "source", Map()), Map("type", "text", "text", "x")], 20, (*) => 0, r3)
}
r3(r) {
    Log("image ok=" r.ok " err=" r.error)
    bad := DeepSeekSession("bad-key", "", url)
    bad.Ask("hi", 20, (*) => 0, r4)
}
r4(r) {
    Log("badkey ok=" r.ok " err=" r.error)
    DeepSeekSession("", "", url).Ask("hi", 20, (*) => 0, r5)
}
r5(r) {
    Log("nokey ok=" r.ok " err=" r.error)
    DeepSeekSession("k", "", "http://127.0.0.1:1").Ask("hi", 20, (*) => 0, r6)
}
r6(r) {
    Log("noconn ok=" r.ok " err=" r.error)
    Log("leftover tmp files: " CountTmp())
    ExitApp
}
CountTmp() {
    n := 0
    loop files A_Temp "\ds_*"
        n++
    return n
}
SetTimer(() => (Log("TIMEOUT"), ExitApp()), -60000)
