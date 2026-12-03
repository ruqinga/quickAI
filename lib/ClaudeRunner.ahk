; 异步调用 claude -p：输入写进临时文件后通过 stdin 传入，输出为 JSON，用定时器轮询，不阻塞界面
class ClaudeJob {
    static tmpDir := A_Temp
    static workDir := A_Temp
    static seq := 0

    ; onDone(res)：res.ok, res.text, res.sessionId, res.error
    __New(claudePath, stdinText, args, timeoutSec, onDone) {
        this.onDone := onDone
        this.done := false
        this.pid := 0
        this.hProc := 0
        this.timeoutSec := timeoutSec
        ClaudeJob.seq++
        base := ClaudeJob.tmpDir "\job_" A_TickCount "_" ClaudeJob.seq
        this.inFile := base ".in.txt"
        this.outFile := base ".out.txt"
        this.errFile := base ".err.txt"

        if (claudePath = "" || !FileExist(claudePath)) {
            this._FinishLater({ ok: false, text: "", sessionId: ""
                , error: "找不到 claude 程序。`n请确认已安装 Claude Code（在终端运行 claude --version 检查），"
                . "或在 actions.ini 的 [General] 里把 ClaudePath 填成 claude.exe 的完整路径，然后在托盘菜单里“重新加载配置”。" })
            return
        }
        try {
            FileAppend(stdinText, this.inFile, "UTF-8-RAW")
            cmd := A_ComSpec ' /d /s /c ""' claudePath '" -p --output-format json ' args
                . ' < "' this.inFile '" > "' this.outFile '" 2> "' this.errFile '""'
            Run(cmd, ClaudeJob.workDir, "Hide", &pid)
            this.pid := pid
            ; PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE
            this.hProc := DllCall("OpenProcess", "UInt", 0x101000, "Int", 0, "UInt", pid, "Ptr")
        } catch as e {
            this._FinishLater({ ok: false, text: "", sessionId: "", error: "无法启动 claude：" e.Message })
            return
        }
        this.start := A_TickCount
        this.timer := ObjBindMethod(this, "_Poll")
        SetTimer(this.timer, 150)
    }

    ; 用户关闭窗口时调用：结束进程，不再回调
    Cancel() {
        if this.done
            return
        this.done := true
        this._StopTimer()
        this._Kill()
        this._Cleanup()
    }

    _Poll() {
        if this.done
            return
        finished := false, code := ""
        if this.hProc {
            if (DllCall("WaitForSingleObject", "Ptr", this.hProc, "UInt", 0, "UInt") = 0) {
                finished := true
                c := 0
                DllCall("GetExitCodeProcess", "Ptr", this.hProc, "UInt*", &c)
                code := c
            }
        } else if !ProcessExist(this.pid) {
            finished := true
        }
        if finished {
            this._StopTimer()
            this._Complete(code)
        } else if (A_TickCount - this.start > this.timeoutSec * 1000) {
            this._StopTimer()
            this._Kill()
            this._Finish({ ok: false, text: "", sessionId: ""
                , error: "调用超时：超过 " this.timeoutSec " 秒仍未返回结果，已终止。`n"
                . "可能是网络慢或内容太长，可在 actions.ini 里调大 TimeoutSec。" })
        }
    }

    _Complete(code) {
        out := ReadTextSmart(this.outFile)
        err := ReadTextSmart(this.errFile)
        res := { ok: false, text: "", sessionId: "", error: "" }
        obj := ""
        try obj := Json.Parse(Trim(out, " `t`r`n"))
        if (obj is Map && obj.Has("type")) {
            res.sessionId := obj.Get("session_id", "")
            txt := obj.Get("result", "")
            if (obj.Get("is_error", false) || obj.Get("subtype", "success") != "success") {
                detail := Trim(txt "`n" err, " `t`r`n")
                if (detail = "")
                    detail := "subtype=" obj.Get("subtype", "") "  api_error_status=" obj.Get("api_error_status", "")
                res.error := FriendlyError(detail, code)
            } else {
                res.ok := true
                res.text := txt
            }
        } else {
            res.error := FriendlyError(Trim(err "`n" out, " `t`r`n"), code)
        }
        this._Finish(res)
    }

    _Finish(res) {
        this.done := true
        this._Cleanup()
        cb := this.onDone
        this.onDone := ""
        if cb
            try cb(res)
    }

    _FinishLater(res) {
        this.done := true
        cb := this.onDone
        this.onDone := ""
        SetTimer(() => cb(res), -10)
    }

    _StopTimer() {
        if this.HasOwnProp("timer") && this.timer
            SetTimer(this.timer, 0)
    }

    _Kill() {
        if this.pid
            try RunWait(A_ComSpec ' /c taskkill /T /F /PID ' this.pid ' >nul 2>&1', , "Hide")
    }

    _Cleanup() {
        if this.hProc {
            DllCall("CloseHandle", "Ptr", this.hProc)
            this.hProc := 0
        }
        for f in [this.inFile, this.outFile, this.errFile]
            try FileDelete(f)
    }
}

; 读取文本：优先按 UTF-8，不是合法 UTF-8 时按系统代码页（cmd 自身的报错是 GBK）
ReadTextSmart(path) {
    if !FileExist(path)
        return ""
    buf := FileRead(path, "RAW")
    if (buf.Size = 0)
        return ""
    ; MB_ERR_INVALID_CHARS = 8
    if DllCall("MultiByteToWideChar", "UInt", 65001, "UInt", 8, "Ptr", buf, "Int", buf.Size, "Ptr", 0, "Int", 0)
        return FileRead(path, "UTF-8")
    return FileRead(path, "CP0")
}

FriendlyError(raw, code := "") {
    raw := Trim(raw, " `t`r`n")
    if (raw ~= "i)No conversation found|session .*not found")
        hint := "会话已失效，无法续接上一轮对话。请关闭窗口重新开始。"
    else if (raw ~= "i)not logged in|/login|invalid api key|authentication_error|oauth token|\b401\b|credential")
        hint := "Claude Code 未登录或登录已过期。请打开终端运行 claude，输入 /login 完成登录后再试。"
    else if (raw ~= "i)ENOTFOUND|ECONNREFUSED|ECONNRESET|ETIMEDOUT|EAI_AGAIN|getaddrinfo|fetch failed|network|socket hang up|connection error|proxy")
        hint := "网络错误：无法连接到 Claude 服务。请检查网络或代理设置。"
    else if (raw ~= "i)rate.?limit|\b429\b|overloaded|\b529\b|usage limit|quota")
        hint := "服务繁忙或已达到用量上限，请稍后再试。"
    else if (raw ~= "i)is not recognized|不是内部或外部命令|系统找不到指定的|cannot find the path")
        hint := "找不到 claude 程序。请在 actions.ini 的 ClaudePath 里填写 claude.exe 的完整路径。"
    else
        hint := "调用 Claude 失败" (code != "" ? "（退出码 " code "）" : "") "。"
    if (raw != "")
        hint .= "`n`n详细信息：`n" SubStr(raw, 1, 1500)
    return hint
}

; 自动检测 claude 路径：配置优先，其次 PATH（where claude），最后常见安装位置
DetectClaude(setting) {
    return DetectCli("claude", setting, [
        EnvGet("USERPROFILE") "\.local\bin\claude.exe",            ; 官方安装脚本
        EnvGet("APPDATA") "\npm\claude.cmd",                        ; npm -g
        EnvGet("LOCALAPPDATA") "\Microsoft\WinGet\Links\claude.exe", ; winget
        EnvGet("USERPROFILE") "\scoop\shims\claude.exe"])           ; scoop
}

; 配置里的路径可写 %USERPROFILE% 之类的环境变量，也可写相对脚本目录的路径
ResolveCliPath(setting) {
    p := Trim(setting, ' "')
    if (p = "")
        return ""
    while RegExMatch(p, "%(\w+)%", &m)
        p := StrReplace(p, m[0], EnvGet(m[1]))
    if !(p ~= "^([A-Za-z]:|\\\\)")
        p := A_ScriptDir "\" p
    return p
}

; 通用 CLI 检测：setting 非空时只认它；否则 where <name>（.exe 优先），再试 candidates
DetectCli(name, setting, candidates) {
    if (setting != "") {
        p := ResolveCliPath(setting)
        return (FileExist(p) && !InStr(FileExist(p), "D")) ? p : ""
    }
    tmp := ClaudeJob.tmpDir "\where_" name ".txt"
    try RunWait(A_ComSpec ' /d /c where ' name ' > "' tmp '" 2>nul', , "Hide")
    found := []
    if FileExist(tmp) {
        for line in StrSplit(FileRead(tmp), "`n", "`r") {
            line := Trim(line)
            if (line != "" && FileExist(line) && line ~= "i)\.(exe|cmd|bat)$")
                found.Push(line)
        }
        try FileDelete(tmp)
    }
    for f in found
        if (f ~= "i)\.exe$")
            return f
    if found.Length
        return found[1]
    for f in candidates
        if FileExist(f)
            return f
    return ""
}
