; 常驻 claude 进程（stream-json 输入/输出）：边生成边显示；可提前启动待命，省掉 3~4 秒启动时间
;   claude -p --input-format stream-json --output-format stream-json --verbose --include-partial-messages ...
; 通过匿名管道写入 {"type":"user",...} 一行，逐行读取事件：
;   stream_event / content_block_delta / text_delta → 增量文字
;   result → 本轮结束（result、is_error、session_id）

class ClaudeSession {
    static all := Map()          ; pid → session，退出时统一清理
    static workDir := A_Temp

    __New(claudePath, args, codex := false) {
        this.args := args
        this.pid := 0, this.hProc := 0, this.hIn := 0, this.hOut := 0
        this.busy := false, this.closed := false
        this.failed := ""
        this.errText := ""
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

    _Spawn(cmd) {
        sa := Buffer(24, 0)
        NumPut("UInt", 24, sa, 0), NumPut("Int", 1, sa, 16)          ; bInheritHandle
        if !DllCall("CreatePipe", "Ptr*", &inR := 0, "Ptr*", &inW := 0, "Ptr", sa, "UInt", 1048576)
            throw OSError()
        if !DllCall("CreatePipe", "Ptr*", &outR := 0, "Ptr*", &outW := 0, "Ptr", sa, "UInt", 1048576)
            throw OSError()
        DllCall("SetHandleInformation", "Ptr", inW, "UInt", 1, "UInt", 0)    ; 本端句柄不继承
        DllCall("SetHandleInformation", "Ptr", outR, "UInt", 1, "UInt", 0)
        si := Buffer(104, 0)
        NumPut("UInt", 104, si, 0)
        NumPut("UInt", 0x100, si, 60)                                 ; STARTF_USESTDHANDLES
        NumPut("Ptr", inR, si, 80), NumPut("Ptr", outW, si, 88), NumPut("Ptr", outW, si, 96)   ; stderr 并入 stdout
        pi := Buffer(24, 0)
        cl := Buffer(StrLen(cmd) * 2 + 2), StrPut(cmd, cl, "UTF-16")
        ok := DllCall("CreateProcessW", "Ptr", 0, "Ptr", cl, "Ptr", 0, "Ptr", 0, "Int", 1
            , "UInt", 0x08000000, "Ptr", 0, "WStr", ClaudeSession.workDir, "Ptr", si, "Ptr", pi)   ; CREATE_NO_WINDOW
        DllCall("CloseHandle", "Ptr", inR), DllCall("CloseHandle", "Ptr", outW)
        if !ok {
            DllCall("CloseHandle", "Ptr", inW), DllCall("CloseHandle", "Ptr", outR)
            throw OSError()
        }
        this.hProc := NumGet(pi, 0, "Ptr")
        DllCall("CloseHandle", "Ptr", NumGet(pi, 8, "Ptr"))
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
            } else if (A_TickCount > this.deadline) {
                this.Close()
                this._Finish({ ok: false, text: this.acc, sessionId: ""
                    , error: "调用超时：超过 " this.timeoutSec " 秒仍未完成，已终止。`n可在 actions.ini 里调大 TimeoutSec。" })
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
        if (t = "stream_event") {
            ev := d.Get("event", Map())
            if (ev is Map && ev.Get("type", "") = "content_block_delta") {
                dl := ev.Get("delta", Map())
                if (dl is Map && dl.Get("type", "") = "text_delta") {
                    this.acc .= dl.Get("text", "")
                    this.deltaBuf .= dl.Get("text", "")
                }
            }
        } else if (t = "result" && this.busy) {
            ok := !d.Get("is_error", false) && d.Get("subtype", "success") = "success"
            txt := d.Get("result", "")
            if (txt = "")
                txt := this.acc
            this._Finish({ ok: ok, text: txt, sessionId: d.Get("session_id", "")
                , error: ok ? "" : FriendlyError(Trim(txt "`n" this.errText, "`r`n "), "") })
        }
    }

    _ExitCode() {
        if !this.hProc
            return ""
        DllCall("GetExitCodeProcess", "Ptr", this.hProc, "UInt*", &c := 0)
        return c
    }

    _Finish(res) {
        if !this.busy
            return
        this.busy := false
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
        if this.pid {
            ClaudeSession.all.Delete(this.pid)
            if this.Alive_Raw()
                try Run(A_ComSpec ' /c taskkill /T /F /PID ' this.pid ' >nul 2>&1', , "Hide")
        }
        for h in [this.hIn, this.hOut, this.hProc]
            if h
                DllCall("CloseHandle", "Ptr", h)
        this.hIn := this.hOut := this.hProc := 0
    }

    Alive_Raw() => this.hProc && DllCall("WaitForSingleObject", "Ptr", this.hProc, "UInt", 0, "UInt") != 0

    static CloseAll() {
        for pid, s in ClaudeSession.all.Clone()
            s.Close()
    }
}

; 待命池：保持一个已启动好的 claude 进程；用掉后自动补一个；每 RecycleMin 分钟换新
class ClaudePool {
    static enabled := false
    static standby := ""
    static claudePath := ""
    static args := ""
    static recycleMin := 30
    static timer := ""

    static Configure(enabled, claudePath, args, recycleMin := 30) {
        changed := (claudePath != ClaudePool.claudePath || args != ClaudePool.args)
        ClaudePool.enabled := enabled, ClaudePool.claudePath := claudePath
        ClaudePool.args := args, ClaudePool.recycleMin := recycleMin
        if (changed || !enabled)
            ClaudePool._Drop()
        if !ClaudePool.timer {
            ClaudePool.timer := (*) => ClaudePool._Check()
            SetTimer(ClaudePool.timer, 60000)
        }
        if enabled
            ClaudePool._Spawn()
    }

    ; 取一个会话：参数与待命进程相同就直接用（已启动好），否则现开一个
    static Take(args) {
        s := ""
        if (ClaudePool.enabled && ClaudePool.standby && args == ClaudePool.args && ClaudePool.standby.Alive())
            s := ClaudePool.standby, ClaudePool.standby := ""
        if !s
            s := ClaudeSession(ClaudePool.claudePath, args)
        if ClaudePool.enabled
            SetTimer(() => ClaudePool._Spawn(), -1500)   ; 稍后补一个，不和当前请求抢资源
        return s
    }

    static _Spawn() {
        if !ClaudePool.enabled || ClaudePool.claudePath = ""
            return
        if (ClaudePool.standby && ClaudePool.standby.Alive())
            return
        ClaudePool._Drop()
        ClaudePool.standby := ClaudeSession(ClaudePool.claudePath, ClaudePool.args)
    }

    static _Check() {
        s := ClaudePool.standby
        if !ClaudePool.enabled
            return
        if (!s || !s.Alive() || s.AgeMin() >= ClaudePool.recycleMin) {
            ClaudePool._Drop()
            ClaudePool._Spawn()
        }
    }

    static _Drop() {
        if ClaudePool.standby
            ClaudePool.standby.Close()
        ClaudePool.standby := ""
    }

    static Shutdown() {
        ClaudePool.enabled := false
        ClaudePool._Drop()
        ClaudeSession.CloseAll()
    }
}
