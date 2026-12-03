; 自测：真实调用 claude，验证 stdin/UTF-8、JSON 解析、超时、会话续接
; 运行：AutoHotkey64.exe tests\selftest.ahk  → 结果写入 tests\selftest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent
#Include ..\lib\Json.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\ClaudeStream.ahk
#Include ..\lib\CodexSession.ahk

global LOGFILE := A_ScriptDir "\selftest_result.txt"
try FileDelete(LOGFILE)
Log(s) => FileAppend(s "`n", LOGFILE, "UTF-8")

dataDir := EnvGet("LOCALAPPDATA") "\ClaudeQuickActions"
DirCreate(dataDir "\tmp"), DirCreate(dataDir "\work")
ClaudeSession.workDir := dataDir "\work"

global cfg := AppConfig(A_ScriptDir "\..\actions.ini")
global claude := DetectClaude(cfg.claudePathSetting)
global args := Trim(cfg.extraArgs)
Log("claude = " claude "`nargs = " args "`nactions = " cfg.actions.Length)
global tr := cfg.actions[1], chat := cfg.actions[2]

samples := Map()
samples["英文邮件"] := FileRead(A_ScriptDir "\samples\email_en.txt", "UTF-8")
samples["中文+emoji"] := FileRead(A_ScriptDir "\samples\mixed_emoji.txt", "UTF-8")
samples["超长文本"] := FileRead(A_ScriptDir "\samples\long_en.txt", "UTF-8")
samples["空选区"] := ""

global pending := 0
for name, text in samples {
    Log("`n===== 翻译 · " name "（" StrLen(text) " 字符）=====")
    if (tr.needSelection && Trim(text, " `t`r`n") = "") {
        Log("→ 提示：未检测到选中文字（不调用 claude）")
        continue
    }
    pending++
    StartTranslate(name, text)
}

StartTranslate(name, text) {
    t0 := A_TickCount
    stdin := FillTemplate(tr.prompt, Map("text", text))
    RunClaude(claude, stdin, args, cfg.timeoutSec, (r) => TranslateDone(name, r, t0))
}

TranslateDone(name, r, t0) {
    global pending
    Log("`n----- 结果 · " name "  ok=" r.ok "  用时 " Round((A_TickCount - t0) / 1000, 1) "s  输出 " StrLen(r.text) " 字符 -----")
    Log(r.ok ? r.text : r.error)
    if (--pending = 0)
        ChatTests()
}

; ---- 聊天：带上下文 → 续接 → 空选区 ----
ChatTests() {
    Log("`n===== Chat · 第 1 轮（带选中内容）=====")
    ctx := "Project Falcon kickoff is moved to Thursday 3pm. Owner: Priya 🚀"
    msg := FillTemplate(chat.prompt, Map("text", ctx, "input", "这段话里的负责人是谁？只回答名字。"))
    RunClaude(claude, msg, args, cfg.timeoutSec, Chat1)
}
Chat1(r) {
    Log("ok=" r.ok "  session=" r.sessionId "`n" (r.ok ? r.text : r.error))
    global sid := r.sessionId
    Log("`n===== Chat · 第 2 轮（--resume，测试是否记得上下文）=====")
    RunClaude(claude, "会议改到星期几、几点？只回答时间。", args " --resume " sid, cfg.timeoutSec, Chat2)
}
Chat2(r) {
    Log("ok=" r.ok "  session=" r.sessionId "  同一会话=" (r.sessionId = sid) "`n" (r.ok ? r.text : r.error))
    Log("`n===== Chat · 空选区（直接提问）=====")
    RunClaude(claude, "用一句话说你好，带一个 emoji。", args, cfg.timeoutSec, Chat3)
}
Chat3(r) {
    Log("ok=" r.ok "`n" (r.ok ? r.text : r.error))
    Log("`n===== 错误处理：claude 路径不存在 =====")
    RunClaude("C:\nope\claude.exe", "hi", args, 10, Err1)
}
Err1(r) {
    Log("ok=" r.ok "`n" r.error)
    Log("`n===== 错误处理：超时（TimeoutSec=2）=====")
    RunClaude(claude, "写一篇 2000 字的文章", args, 2, Err2)
}
Err2(r) {
    Log("ok=" r.ok "`n" r.error)
    Log("`n===== 错误处理：无效的 --resume 会话 =====")
    RunClaude(claude, "hi", args " --resume 00000000-0000-0000-0000-000000000000", 60, Err3)
}
Err3(r) {
    Log("ok=" r.ok "`n" r.error)
    Log("`n===== JSON 解析：\u 转义与代理对 =====")
    o := Json.Parse('{"a":"\u4f60\u597d \ud83d\ude80 \"q\" \\ line\nnext","b":[1,true,null]}')
    Log(o["a"] " | b.len=" o["b"].Length " b2=" o["b"][2])
    Log("`nDONE")
    ExitApp
}

; 一次问答（原 ClaudeJob 已移除，改用常驻会话 + SessionJob）
RunClaude(path, text, args, timeoutSec, cb) => SessionJob(ClaudeSession(path, args), text, timeoutSec, cb)
