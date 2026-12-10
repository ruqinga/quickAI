; 常驻 claude 进程（stream-json 输入/输出）：边生成边显示；可提前启动待命，省掉 3~4 秒启动时间
;   claude -p --input-format stream-json --output-format stream-json --verbose --include-partial-messages ...
; 通过匿名管道写入 {"type":"user",...} 一行，逐行读取事件：
;   stream_event / content_block_delta / text_delta → 增量文字
;   result → 本轮结束（result、is_error、session_id）

class ClaudeSession {
    static all := Map()          ; pid → session，退出时统一清理
    static workDir := A_Temp

    __New(claudePath, args, codex := false, cwd := "") {
        this.args := args
        this.cwd := cwd          ; 工作目录（空 = 临时目录）；Work with AI 用用户指定的文件夹
        this.onPermission := ""  ; fn(req) → 需要用户决定时调用；req 见 _OnLine
        this.onTool := ""        ; fn(name, input) → 模型开始使用某个工具
        this.waiting := 0        ; 正在等用户决定的授权请求数（期间不算超时）
        this.pid := 0, this.hProc := 0, this.hIn := 0, this.hOut := 0
        this.busy := false, this.closed := false
        this.failed := ""
        this.errText := ""
        this.sid := ""           ; claude 报上来的会话 id（超时、出错后可以 --resume 接着做）
        this.pend := Buffer(65536), this.pendLen := 0
        this.born := A_TickCount
        if (codex && (claudePath = "" || !FileExist(claudePath))) {
            this.failed := "Codex CLI not found. Set CodexPath in actions.ini."
            return
        }
        if (claudePath = "" || !FileExist(claudePath)) {
            this.failed := "找不到 claude 程序。`n请确认已安装 Claude Code（在终端运行 claude --version 检查），"
                . "或在 actions.ini 的 [General] 里把 ClaudePath 填成 claude.exe 的完整路径。"
            return
        }
        base := '-p --input-format stream-json --output-format stream-json --verbose --include-partial-messages ' args
        ; 没给工具时先告诉模型，免得它尝试调用后把调用格式当文字输出
        if (!codex && args ~= '--tools\s+""')
            base .= ' --append-system-prompt "You have no tools in this chat: you cannot read files, open programs or run commands. Never write tool-call markup. If the request needs that, say so briefly and ask the user to paste the content or drop the file into the window."'
        if codex
            base := "app-server --stdio"
        cmd := (claudePath ~= "i)\.(cmd|bat)$")
            ? A_ComSpec ' /d /s /c ""' claudePath '" ' base '"'
            : '"' claudePath '" ' base
        try this._Spawn(cmd)
        catch as e {
            this.failed := "无法启动 claude：" e.Message
            return
        }
        ClaudeSession.all[this.pid] := this
        this.pump := ObjBindMethod(this, "_Pump")
        SetTimer(this.pump, 50)   ; 待命时也要读走输出，避免管道写满卡住 claude 的启动
    }

    ; 启动子进程：stdout（及 stderr）接到管道；stdinFile / stderrFile 给出时改为读写这些文件。
    ; 子进程放进一个作业对象（Job）：结束时连同它启动的子进程一起结束，quickAI 退出时也会自动结束，不需要 taskkill
    _Spawn(cmd, stdinFile := "", stderrFile := "") {
        sa := Buffer(24, 0)
        NumPut("UInt", 24, sa, 0), NumPut("Int", 1, sa, 16)          ; bInheritHandle
        inR := inW := hErr := 0
        if (stdinFile != "") {
            inR := DllCall("CreateFileW", "WStr", stdinFile, "UInt", 0x80000000, "UInt", 1, "Ptr", sa, "UInt", 3, "UInt", 0x80, "Ptr", 0, "Ptr")
            if (inR = -1)
                throw OSError()
        } else if !DllCall("CreatePipe", "Ptr*", &inR, "Ptr*", &inW, "Ptr", sa, "UInt", 1048576)
            throw OSError()
        if !DllCall("CreatePipe", "Ptr*", &outR := 0, "Ptr*", &outW := 0, "Ptr", sa, "UInt", 1048576)
            throw OSError()
        if (stderrFile != "") {
            hErr := DllCall("CreateFileW", "WStr", stderrFile, "UInt", 0x40000000, "UInt", 1, "Ptr", sa, "UInt", 2, "UInt", 0x80, "Ptr", 0, "Ptr")
            if (hErr = -1)
                hErr := 0
        }
        if inW
            DllCall("SetHandleInformation", "Ptr", inW, "UInt", 1, "UInt", 0)    ; 本端句柄不继承
        DllCall("SetHandleInformation", "Ptr", outR, "UInt", 1, "UInt", 0)
        si := Buffer(104, 0)
        NumPut("UInt", 104, si, 0)
        NumPut("UInt", 0x100, si, 60)                                 ; STARTF_USESTDHANDLES
        NumPut("Ptr", inR, si, 80), NumPut("Ptr", outW, si, 88), NumPut("Ptr", hErr ? hErr : outW, si, 96)
        pi := Buffer(24, 0)
        cl := Buffer(StrLen(cmd) * 2 + 2), StrPut(cmd, cl, "UTF-16")
        ok := DllCall("CreateProcessW", "Ptr", 0, "Ptr", cl, "Ptr", 0, "Ptr", 0, "Int", 1
            , "UInt", 0x08000004, "Ptr", 0, "WStr", (this.HasOwnProp("cwd") && this.cwd != "") ? this.cwd : ClaudeSession.workDir, "Ptr", si, "Ptr", pi)   ; CREATE_NO_WINDOW | CREATE_SUSPENDED
        for h in [inR, outW, hErr]
            if h
                DllCall("CloseHandle", "Ptr", h)
        if !ok {
            if inW
                DllCall("CloseHandle", "Ptr", inW)
            DllCall("CloseHandle", "Ptr", outR)
            throw OSError()
        }
        this.hProc := NumGet(pi, 0, "Ptr")
        hThread := NumGet(pi, 8, "Ptr")
        this.hJob := ProcessJob.Create(this.hProc)
        DllCall("ResumeThread", "Ptr", hThread)
        DllCall("CloseHandle", "Ptr", hThread)
        this.pid := NumGet(pi, 16, "UInt")
        this.hIn := inW, this.hOut := outR
    }

    Alive() => !this.closed && !this.failed && this.hProc
        && DllCall("WaitForSingleObject", "Ptr", this.hProc, "UInt", 0, "UInt") != 0

    AgeMin() => (A_TickCount - this.born) / 60000

    ; 发送一轮消息。onDelta(text) 增量文字（每 50ms 合并一次）；onDone(res) 结束：res.ok/text/sessionId/error
    Ask(text, timeoutSec, onDelta, onDone) {
        this.onDelta := onDelta, this.onDone := onDone
        if this.failed || !this.Alive() {
            msg := this.failed ? this.failed : FriendlyError(this.errText, "")
            SetTimer(() => onDone({ ok: false, text: "", sessionId: "", error: msg }), -10)
            return
        }
        this.busy := true
        this.acc := ""
        this.deltaBuf := ""
        this.deadline := A_TickCount + timeoutSec * 1000
        this.timeoutSec := timeoutSec
        line := Json.Stringify(Map("type", "user", "message", Map("role", "user", "content", text))) "`n"
        n := StrPut(line, "UTF-8") - 1
        buf := Buffer(n + 1)
        StrPut(line, buf, "UTF-8")
        if !DllCall("WriteFile", "Ptr", this.hIn, "Ptr", buf, "UInt", n, "UInt*", &written := 0, "Ptr", 0) {
            this._Finish({ ok: false, text: "", sessionId: "", error: FriendlyError("写入 claude 失败（进程可能已退出）`n" this.errText, "") })
        }
    }

    _Pump() {
        if this.closed
            return
        loop 8 {   ; 一次最多读几块，避免长时间占用界面线程
            avail := 0
            if !DllCall("PeekNamedPipe", "Ptr", this.hOut, "Ptr", 0, "UInt", 0, "Ptr", 0, "UInt*", &avail, "Ptr", 0)
                break   ; 管道已断开：进程结束且输出读完
            if !avail
                break
            if (this.pendLen + avail > this.pend.Size)
                this.pend.Size := Max(this.pend.Size * 2, this.pendLen + avail)
            DllCall("ReadFile", "Ptr", this.hOut, "Ptr", this.pend.Ptr + this.pendLen, "UInt", avail, "UInt*", &got := 0, "Ptr", 0)
            this.pendLen += got
            this._SplitLines()
        }
        if this.busy {
            if (this.deltaBuf != "") {
                d := this.deltaBuf, this.deltaBuf := ""
                try (fn := this.onDelta) && fn(d)
            }
            if !this.Alive() {
                this._Finish({ ok: false, text: this.acc, sessionId: "", error: FriendlyError(this.errText, this._ExitCode()) })
            } else if (A_TickCount > this.deadline && !this.waiting) {
                this.Close()
                this._Finish({ ok: false, text: this.acc, sessionId: ""
                    , error: "调用超时：超过 " this.timeoutSec " 秒仍未完成，已终止。`n可在设置里调大超时时间。" })
            }
        } else if !this.Alive() && this.hProc && !this.closed {
            this.Close()   ; 待命进程自己退出了（例如未登录），清理掉
        }
    }

    _SplitLines() {
        p := this.pend.Ptr, i := this.pendLen - 1
        while (i >= 0 && NumGet(p, i, "UChar") != 10)
            i--
        if (i < 0) {
            return
        }
        str := StrGet(p, i + 1, "UTF-8")
        rem := this.pendLen - (i + 1)
        if rem
            DllCall("RtlMoveMemory", "Ptr", p, "Ptr", p + i + 1, "UPtr", rem)
        this.pendLen := rem
        for oneLine in StrSplit(str, "`n", "`r")
            if (oneLine != "")
                this._OnLine(oneLine)
    }

    _OnLine(ln) {
        if (SubStr(ln, 1, 1) != "{") {
            this.errText := SubStr(this.errText "`n" ln, -3000)   ; 非 JSON 行一般是 stderr 的报错
            return
        }
        try d := Json.Parse(ln)
        catch
            return
        t := d.Get("type", "")
        if (t = "system" && d.Get("subtype", "") = "init")
            this.sid := d.Get("session_id", "")
        if (t = "stream_event") {
            ev := d.Get("event", Map())
            if (ev is Map && ev.Get("type", "") = "content_block_delta") {
                dl := ev.Get("delta", Map())
                if (dl is Map && dl.Get("type", "") = "text_delta") {
                    this.acc .= dl.Get("text", "")
                    this.deltaBuf .= dl.Get("text", "")
                }
            }
        } else if (t = "control_request") {
            this._OnControl(d)
        } else if (t = "assistant" && this.onTool) {
            msg := d.Get("message", Map())
            for blk in (msg is Map ? msg.Get("content", []) : [])
                if (blk is Map && blk.Get("type", "") = "tool_use")
                    try (fn := this.onTool) && fn(blk.Get("name", ""), blk.Get("input", Map()))
        } else if (t = "result" && this.busy) {
            ok := !d.Get("is_error", false) && d.Get("subtype", "success") = "success"
            txt := d.Get("result", "")
            if (txt = "")
                txt := this.acc
            this._Finish({ ok: ok, text: txt, sessionId: d.Get("session_id", "")
                , error: ok ? "" : FriendlyError(Trim(txt "`n" this.errText, "`r`n "), "") })
        }
    }

    ; 模型要使用一个没有预先放行的工具：交给界面问用户；没有界面处理就拒绝
    _OnControl(d) {
        r := d.Get("request", Map())
        id := d.Get("request_id", "")
        if (!(r is Map) || r.Get("subtype", "") != "can_use_tool") {
            this._Send(Map("type", "control_response", "response", Map("subtype", "error", "request_id", id, "error", "unsupported")))
            return
        }
        input := r.Get("input", Map())
        if !this.onPermission {
            this.RespondPermission(id, false, input, "这里没有开放这个工具。")
            return
        }
        this.waiting++
        req := {id: id, tool: r.Get("tool_name", ""), input: input, description: r.Get("description", "")}
        try (this.onPermission)(req)
        catch
            this.RespondPermission(id, false, input, "无法询问用户。")
    }

    ; 回应授权请求：allow = true 放行（可改写参数），否则拒绝并给出原因
    RespondPermission(id, allow, input, message := "") {
        if (this.waiting > 0)
            this.waiting--
        this.deadline := A_TickCount + (this.HasOwnProp("timeoutSec") ? this.timeoutSec : 1200) * 1000
        res := allow ? Map("behavior", "allow", "updatedInput", input) : Map("behavior", "deny", "message", message != "" ? message : "用户拒绝了这次操作。")
        this._Send(Map("type", "control_response", "response", Map("subtype", "success", "request_id", id, "response", res)))
    }

    _Send(obj) {
        line := Json.Stringify(obj) "`n"
        n := StrPut(line, "UTF-8") - 1
        buf := Buffer(n + 1)
        StrPut(line, buf, "UTF-8")
        if this.hIn
            DllCall("WriteFile", "Ptr", this.hIn, "Ptr", buf, "UInt", n, "UInt*", &written := 0, "Ptr", 0)
    }

    _ExitCode() {
        if !this.hProc
            return ""
        DllCall("GetExitCodeProcess", "Ptr", this.hProc, "UInt*", &c := 0)
        return c
    }

    ; 可以续接的会话 id；会话没有真正建立时为空
    CurrentSession() => this.HasOwnProp("sid") ? this.sid : ""   ; API、命令行 agent 没有可续接的会话

    _Finish(res) {
        if !this.busy
            return
        this.busy := false
        if !res.ok {   ; 没做完：带上续接原会话需要的信息
            res.sessionId := this.CurrentSession()
            res.cwd := this.HasOwnProp("cwd") && this.cwd != "" ? this.cwd : ClaudeSession.workDir
        }
        if (this.deltaBuf != "") {
            d := this.deltaBuf, this.deltaBuf := ""
            try (fn := this.onDelta) && fn(d)
        }
        cb := this.onDone
        this.onDone := "", this.onDelta := ""
        if cb
            try cb(res)
    }

    Close() {
        if this.closed
            return
        this.closed := true
        if this.HasOwnProp("pump")
            SetTimer(this.pump, 0)
        if this.pid
            ClaudeSession.all.Delete(this.pid)
        ProcessJob.Kill(this)   ; 连同子进程一起结束
        for h in [this.hIn, this.hOut, this.hProc]
            if h
                DllCall("CloseHandle", "Ptr", h)
        this.hIn := this.hOut := this.hProc := 0
    }


    static CloseAll() {
        for pid, s in ClaudeSession.all.Clone()
            s.Close()
    }
}

; 预热待命池（所有本地 agent 通用）：保持一个已启动好的会话（claude / codex / 命令行 agent），
; 用掉后自动补一个，每 RecycleMin 分钟换新。key 标识“同一种”会话（程序路径 + 参数），factory 负责新建
class WarmPool {
    static enabled := false
    static standby := ""
    static key := ""
    static factory := ""
    static recycleMin := 30
    static timer := ""

    static Configure(enabled, key := "", factory := "", recycleMin := 30) {
        changed := (key != WarmPool.key)
        WarmPool.enabled := enabled && factory, WarmPool.key := key
        WarmPool.factory := factory, WarmPool.recycleMin := recycleMin
        if (changed || !WarmPool.enabled)
            WarmPool._Drop()
        if !WarmPool.timer {
            WarmPool.timer := (*) => WarmPool._Check()
            SetTimer(WarmPool.timer, 60000)
        }
        if WarmPool.enabled
            WarmPool._Spawn()
    }

    ; 取一个会话：与待命的是同一种就直接用（已启动好），否则用 factory 现开一个
    static Take(key, factory) {
        s := ""
        if (WarmPool.enabled && WarmPool.standby && key == WarmPool.key && WarmPool.standby.Alive())
            s := WarmPool.standby, WarmPool.standby := ""
        if !s
            s := factory()
        if WarmPool.enabled
            SetTimer(() => WarmPool._Spawn(), -1500)   ; 稍后补一个，不和当前请求抢资源
        return s
    }

    static _Spawn() {
        if !WarmPool.enabled
            return
        if (WarmPool.standby && WarmPool.standby.Alive())
            return
        WarmPool._Drop()
        try WarmPool.standby := (WarmPool.factory)()
    }

    static _Check() {
        s := WarmPool.standby
        if !WarmPool.enabled
            return
        if (!s || !s.Alive() || s.AgeMin() >= WarmPool.recycleMin) {
            WarmPool._Drop()
            WarmPool._Spawn()
        }
    }

    static _Drop() {
        if WarmPool.standby
            WarmPool.standby.Close()
        WarmPool.standby := ""
    }

    static Shutdown() {
        WarmPool.enabled := false
        WarmPool._Drop()
        ClaudeSession.CloseAll()
    }
}

; 作业对象：一个子进程（及其子进程）一个 Job；关闭 Job 句柄即全部结束
class ProcessJob {
    static Create(hProc) {
        hJob := DllCall("CreateJobObjectW", "Ptr", 0, "Ptr", 0, "Ptr")
        if !hJob
            return 0
        info := Buffer(A_PtrSize = 8 ? 144 : 112, 0)          ; JOBOBJECT_EXTENDED_LIMIT_INFORMATION
        NumPut("UInt", 0x2000, info, 16)                      ; LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        DllCall("SetInformationJobObject", "Ptr", hJob, "Int", 9, "Ptr", info, "UInt", info.Size)
        if !DllCall("AssignProcessToJobObject", "Ptr", hJob, "Ptr", hProc) {
            DllCall("CloseHandle", "Ptr", hJob)
            return 0
        }
        return hJob
    }

    static Kill(s) {
        if (s.HasOwnProp("hJob") && s.hJob) {
            DllCall("TerminateJobObject", "Ptr", s.hJob, "UInt", 1)
            DllCall("CloseHandle", "Ptr", s.hJob)
            s.hJob := 0
        } else if (s.hProc && DllCall("WaitForSingleObject", "Ptr", s.hProc, "UInt", 0, "UInt") != 0) {
            DllCall("TerminateProcess", "Ptr", s.hProc, "UInt", 1)
        }
    }
}
