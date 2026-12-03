; DeepSeek（或任何 OpenAI 兼容接口）适配器：用 Windows 自带的 curl.exe 发起流式请求（SSE），
; 复用 ClaudeSession 的管道读取。对话历史保存在会话对象里，窗口关闭即丢弃。
; 接口与 ClaudeSession / CodexSession 相同：Ask(text, timeoutSec, onDelta, onDone)、Alive()、Close()
class DeepSeekSession extends ClaudeSession {
    static tmpDir := A_Temp
    static seq := 0
    static SYSTEM := "You are quickAI, a translation and chat assistant. Answer the user's request directly."

    __New(apiKey, model := "", baseUrl := "") {
        this.apiKey := apiKey
        this.model := model != "" ? model : "deepseek-chat"
        this.baseUrl := RTrim(baseUrl != "" ? baseUrl : "https://api.deepseek.com", "/")
        this.history := [Map("role", "system", "content", DeepSeekSession.SYSTEM)]
        this.pid := 0, this.hProc := 0, this.hIn := 0, this.hOut := 0
        this.busy := false, this.closed := false
        this.failed := "", this.errText := ""
        this.pend := Buffer(65536), this.pendLen := 0
        this.born := A_TickCount
        this.files := []
        this.curl := A_WinDir "\System32\curl.exe"
        if (apiKey = "")
            this.failed := "未设置 DeepSeek API Key。`n托盘图标右键 →“设置…”，在 DeepSeek 一栏填写；或设置环境变量 DEEPSEEK_API_KEY。"
        else if !FileExist(this.curl)
            this.failed := "找不到 " this.curl "（Windows 10 1803 及以上自带）。"
    }

    ; 会话在两轮之间没有常驻进程：只要没关闭、没配置错误就算可用
    Alive() => !this.closed && !this.failed

    Ask(text, timeoutSec, onDelta, onDone) {
        this.onDelta := onDelta, this.onDone := onDone
        if (this.failed || this.closed) {
            msg := this.failed ? this.failed : "会话已关闭，请重新打开窗口。"
            SetTimer(() => onDone({ok: false, text: "", sessionId: "", error: msg}), -10)
            return
        }
        content := DeepSeekSession._TextOf(text, &hasImage)
        if hasImage {
            SetTimer(() => onDone({ok: false, text: "", sessionId: "",
                error: "DeepSeek 接口不支持图片。截图功能请切换到 Claude 或 Codex。"}), -10)
            return
        }
        this.history.Push(Map("role", "user", "content", content))
        this.busy := true, this.acc := "", this.deltaBuf := "", this.errText := ""
        this.pendLen := 0, this.sawData := false, this.apiError := ""
        this.timeoutSec := timeoutSec, this.deadline := A_TickCount + timeoutSec * 1000
        try this._Start(timeoutSec)
        catch as e {
            this.history.Pop()
            this._CleanupFiles()
            this.busy := false
            SetTimer(() => onDone({ok: false, text: "", sessionId: "", error: "无法发起请求：" e.Message}), -10)
        }
    }

    ; 一次性测试连接：发一句很短的话，回调 onDone(res)
    static Test(apiKey, model, baseUrl, onDone) {
        s := DeepSeekSession(apiKey, model, baseUrl)
        s.Ask("Reply with the single word: OK", 30, (*) => 0, r => (s.Close(), onDone(r)))
    }

    static _TextOf(text, &hasImage) {
        hasImage := false
        if !(text is Array)
            return text
        out := ""
        for part in text {
            t := part.Get("type", "")
            if (t = "image")
                hasImage := true
            else if (t = "text")
                out .= (out = "" ? "" : "`n`n") part["text"]
        }
        return out
    }

    _Start(timeoutSec) {
        DeepSeekSession.seq++
        base := DeepSeekSession.tmpDir "\ds_" A_TickCount "_" DeepSeekSession.seq
        body := '{"model":' Json._Q(this.model) ',"stream":true,"messages":' Json.Stringify(this.history) '}'
        ; 密钥放进临时文件再用 -H @file 读入，不出现在命令行（任务管理器看不到）
        hdr := "Authorization: Bearer " this.apiKey "`nContent-Type: application/json`nAccept: text/event-stream`n"
        this._WriteFile(base ".json", body)
        this._WriteFile(base ".hdr", hdr)
        cmd := '"' this.curl '" -sS -N --fail-with-body --connect-timeout 15 --max-time ' timeoutSec
            . ' -H @"' base '.hdr" --data-binary @"' base '.json" "' this.baseUrl '/chat/completions"'
        this._Spawn(cmd)
        DllCall("CloseHandle", "Ptr", this.hIn), this.hIn := 0   ; curl 不读 stdin
        ClaudeSession.all[this.pid] := this
        if !this.HasOwnProp("pump")
            this.pump := ObjBindMethod(this, "_Pump")
        SetTimer(this.pump, 50)
    }

    _WriteFile(path, s) {
        f := FileOpen(path, "w", "UTF-8-RAW")
        f.Write(s), f.Close()
        this.files.Push(path)
    }

    _CleanupFiles() {
        for p in this.files
            try FileDelete(p)
        this.files := []
    }

    _ProcRunning() => this.hProc && DllCall("WaitForSingleObject", "Ptr", this.hProc, "UInt", 0, "UInt") != 0

    _Pump() {
        if (this.closed || !this.hOut)
            return
        running := this._ProcRunning()
        this._Drain()
        if (this.deltaBuf != "") {
            d := this.deltaBuf, this.deltaBuf := ""
            try (fn := this.onDelta) && fn(d)
        }
        if !this.busy
            return
        if !running {
            this._Drain()
            if this.pendLen {   ; 最后一行可能没有换行符
                rest := StrGet(this.pend.Ptr, this.pendLen, "UTF-8"), this.pendLen := 0
                for ln in StrSplit(rest, "`n", "`r")
                    if (ln != "")
                        this._OnLine(ln)
            }
            this._OnExit()
        } else if (A_TickCount > this.deadline + 3000) {
            this._EndProcess()
            this.history.Pop()
            this._Finish({ok: false, text: this.acc, sessionId: "",
                error: "调用超时：超过 " this.timeoutSec " 秒仍未完成，已终止。可在设置里调大超时时间。"})
        }
    }

    _Drain() {
        loop 16 {
            avail := 0
            if !DllCall("PeekNamedPipe", "Ptr", this.hOut, "Ptr", 0, "UInt", 0, "Ptr", 0, "UInt*", &avail, "Ptr", 0)
                break
            if !avail
                break
            if (this.pendLen + avail > this.pend.Size)
                this.pend.Size := Max(this.pend.Size * 2, this.pendLen + avail)
            DllCall("ReadFile", "Ptr", this.hOut, "Ptr", this.pend.Ptr + this.pendLen, "UInt", avail, "UInt*", &got := 0, "Ptr", 0)
            this.pendLen += got
            this._SplitLines()
        }
    }

    _OnLine(ln) {
        if (SubStr(ln, 1, 5) != "data:") {
            if (ln ~= "^\s*$" || SubStr(ln, 1, 1) = ":")   ; SSE 注释 / keep-alive
                return
            this.errText := SubStr(this.errText "`n" ln, -4000)
            return
        }
        payload := Trim(SubStr(ln, 6))
        if (payload = "[DONE]")
            return
        try d := Json.Parse(payload)
        catch
            return
        if !(d is Map)
            return
        if d.Has("error") {
            e := d["error"]
            this.apiError := e is Map ? e.Get("message", "接口返回错误") : String(e)
            return
        }
        this.sawData := true
        for ch in d.Get("choices", []) {
            delta := ch.Get("delta", Map())
            if (delta is Map) {
                piece := delta.Get("content", "")   ; deepseek-reasoner 的思考过程在 reasoning_content，不显示
                if (piece != "")
                    this.acc .= piece, this.deltaBuf .= piece
            }
        }
    }

    _OnExit() {
        DllCall("GetExitCodeProcess", "Ptr", this.hProc, "UInt*", &code := 0)
        this._EndProcess()
        ok := (code = 0 && this.apiError = "" && this.acc != "")
        if ok {
            this.history.Push(Map("role", "assistant", "content", this.acc))
            this._Finish({ok: true, text: this.acc, sessionId: "", error: ""})
            return
        }
        this.history.Pop()   ; 失败的一轮不留在历史里，下次重发
        this._Finish({ok: false, text: this.acc, sessionId: "", error: this._ErrorText(code)})
    }

    _ErrorText(code) {
        if (this.apiError != "")
            return "DeepSeek 返回错误：" this.apiError
        raw := Trim(this.errText, " `r`n")
        msg := ""
        if (p := InStr(raw, "{")) {
            try {
                d := Json.Parse(SubStr(raw, p))
                if (d is Map && d.Has("error"))
                    msg := d["error"] is Map ? d["error"].Get("message", "") : String(d["error"])
            }
        }
        if InStr(raw, "401") || (msg ~= "i)auth|api key")
            return "API Key 无效或已过期（401）。请在设置里检查 DeepSeek API Key。" (msg != "" ? "`n" msg : "")
        if InStr(raw, "402") || (msg ~= "i)balance")
            return "DeepSeek 账户余额不足（402）。" (msg != "" ? "`n" msg : "")
        if InStr(raw, "429")
            return "请求太频繁（429），稍后再试。" (msg != "" ? "`n" msg : "")
        if (code = 6 || code = 7)
            return "无法连接 " this.baseUrl "，请检查网络或代理。"
        if (code = 28)
            return "请求超时（超过 " this.timeoutSec " 秒）。"
        if (msg != "")
            return "DeepSeek 返回错误：" msg
        if (code = 0 && !this.sawData)
            return "接口没有返回内容。请确认地址 " this.baseUrl " 是 OpenAI 兼容接口。"
        return "请求失败（curl 退出码 " code "）" (raw != "" ? "：`n" SubStr(raw, 1, 600) : "")
    }

    _EndProcess() {
        if this.HasOwnProp("pump")
            SetTimer(this.pump, 0)
        if this.pid {
            ClaudeSession.all.Delete(this.pid)
            if this._ProcRunning()
                DllCall("TerminateProcess", "Ptr", this.hProc, "UInt", 1)
        }
        for h in [this.hIn, this.hOut, this.hProc]
            if h
                DllCall("CloseHandle", "Ptr", h)
        this.hIn := this.hOut := this.hProc := 0, this.pid := 0
        this._CleanupFiles()
    }

    Close() {
        if this.closed
            return
        this._EndProcess()
        this.closed := true
        this.busy := false
        this.onDone := "", this.onDelta := ""
    }
}

; DeepSeek API Key：设置里填写的优先，其次环境变量 DEEPSEEK_API_KEY
DeepSeekKey(setting) => setting != "" ? setting : EnvGet("DEEPSEEK_API_KEY")
