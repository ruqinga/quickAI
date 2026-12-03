; 按“轮”工作的会话（接口与 ClaudeSession 相同：Ask(content, timeoutSec, onDelta, onDone)、Alive()、Close()）：
;   ApiSession       任何 OpenAI 兼容接口（DeepSeek、通义千问、Kimi、智谱、OpenAI、OpenRouter、Ollama…），
;                    通过 NetClient（隐藏的 WebView2 页面）流式请求，不启动外部程序
;   CliAgentSession  任何本地命令行 agent（gemini、qwen、opencode、ollama run …）：每轮启动一次命令，
;                    提示词从标准输入（或命令里的 {file}）传入，回答从标准输出读取
; content 是字符串，或 [{type:"text",text}, {type:"image",source:{data:<PNG base64>}}]；
; 引擎不能看图时，先用 Windows 自带 OCR（WinOcr，进程内调用）把截图转成文字。

class TurnSession extends ClaudeSession {
    static tmpDir := A_Temp
    static seq := 0

    __New(failed := "") {
        this.pid := 0, this.hProc := 0, this.hIn := 0, this.hOut := 0, this.hJob := 0
        this.busy := false, this.closed := false
        this.failed := failed, this.errText := ""
        this.pend := Buffer(65536), this.pendLen := 0
        this.born := A_TickCount
        this.files := []
        this.vision := false
    }

    ; 两轮之间没有常驻进程：只要没关闭、没有配置错误就算可用
    Alive() => !this.closed && !this.failed

    Label() => this.HasOwnProp("name") ? this.name : "当前引擎"

    Ask(content, timeoutSec, onDelta, onDone) {
        this.onDelta := onDelta, this.onDone := onDone
        if (this.failed || this.closed) {
            msg := this.failed ? this.failed : "会话已关闭，请重新打开窗口。"
            SetTimer(() => onDone({ok: false, text: "", sessionId: "", error: msg}), -10)
            return
        }
        this.busy := true, this.acc := "", this.deltaBuf := "", this.errText := ""
        this.timeoutSec := timeoutSec, this.deadline := A_TickCount + timeoutSec * 1000
        parts := TurnSession.Parts(content)
        SetTimer(() => this._Prepare(parts), -1)   ; 让窗口先显示“思考中”
    }

    ; 统一成 [{type:"text",text} | {type:"image",b64}]
    static Parts(content) {
        if !(content is Array)
            return [Map("type", "text", "text", content)]
        out := []
        for p in content {
            t := p.Get("type", "")
            if (t = "text")
                out.Push(Map("type", "text", "text", p["text"]))
            else if (t = "image")
                out.Push(Map("type", "image", "b64", p["source"]["data"]))
        }
        return out
    }

    static TextOf(parts) {
        out := ""
        for p in parts
            if (p["type"] = "text" && p["text"] != "")
                out .= (out = "" ? "" : "`n`n") p["text"]
        return out
    }

    ; 引擎不能看图时把截图转成文字，然后开始本轮
    _Prepare(parts) {
        if !this.busy
            return
        for i, p in parts {
            if (p["type"] != "image" || this.vision)
                continue
            try txt := Trim(WinOcr.FromBase64(p["b64"]), " `t`r`n")
            catch as e
                return this._Fail(e.Message)
            if !this.busy
                return
            if (txt = "")
                return this._Fail("截图里没有识别出文字。`n" this.Label() " 不能直接看图；需要分析图片内容时，请换用支持图片的引擎。")
            parts[i] := Map("type", "text", "text", "【截图中识别出的文字（OCR，可能有个别错字）】`n" txt)
        }
        try this._Begin(parts)
        catch as e
            this._Fail("无法开始：" e.Message)
    }

    _TmpBase() {
        TurnSession.seq++
        return TurnSession.tmpDir "\turn_" A_TickCount "_" TurnSession.seq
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

    ; 子类实现：_Begin(parts) 开始本轮；_Abort() 本轮作废（例如撤回已写入历史的提问）
    _Abort() {
    }

    _Fail(msg) {
        if !this.busy
            return
        this._EndTurn()
        this._Abort()
        this._Finish({ok: false, text: this.acc, sessionId: "", error: msg})
    }

    _EndTurn() {
        this._CleanupFiles()
    }

    Close() {
        if this.closed
            return
        this._EndTurn()
        this.closed := true
        this.busy := false
        this.onDone := "", this.onDelta := ""
    }
}

; ---------- OpenAI 兼容接口 ----------
; e：{name, baseUrl, apiKey, model, vision}
class ApiSession extends TurnSession {
    static SYSTEM := "You are quickAI, a translation and chat assistant. Answer the user's request directly."

    __New(e) {
        super.__New()
        this.name := e.name
        this.vision := !!e.vision
        this.key := ApiKeyFor(e)
        this.baseUrl := RTrim(e.baseUrl, "/")
        this.model := e.model
        this.history := [Map("role", "system", "content", ApiSession.SYSTEM)]
        this.pushed := false, this.reqId := 0
        if (this.baseUrl = "")
            this.failed := "API「" e.name "」没有填写接口地址。请在托盘 →“设置…”里补上。"
        else if (this.model = "")
            this.failed := "API「" e.name "」没有填写模型名。请在托盘 →“设置…”里补上。"
    }

    static Headers(key, stream := false) {
        h := Map("Content-Type", "application/json")
        if stream
            h["Accept"] := "text/event-stream"
        if (key != "")
            h["Authorization"] := "Bearer " key
        return h
    }

    _Begin(parts) {
        this.history.Push(Map("role", "user", "content", this._Content(parts)))
        this.pushed := true, this.sawData := false, this.apiError := "", this.lineBuf := ""
        body := '{"model":' Json._Q(this.model) ',"stream":true,"messages":' Json.Stringify(this.history) '}'
        this.reqId := NetClient.Fetch("POST", this.baseUrl "/chat/completions", ApiSession.Headers(this.key, true), body
            , this.timeoutSec, t => this._OnChunk(t), (st, err) => this._OnNetDone(st, err))
    }

    _Content(parts) {
        hasImage := false
        for p in parts
            if (p["type"] = "image")
                hasImage := true
        if !hasImage
            return TurnSession.TextOf(parts)
        out := []
        for p in parts {
            if (p["type"] = "text")
                out.Push(Map("type", "text", "text", p["text"]))
            else
                out.Push(Map("type", "image_url", "image_url", Map("url", "data:image/png;base64," p["b64"])))
        }
        return out
    }

    _OnChunk(text) {
        if !this.busy
            return
        this.lineBuf .= text
        lines := StrSplit(this.lineBuf, "`n")
        this.lineBuf := lines.Pop()   ; 最后一段可能不完整
        for ln in lines
            this._OnLine(RTrim(ln, "`r"))
        if (this.deltaBuf != "") {
            d := this.deltaBuf, this.deltaBuf := ""
            try (fn := this.onDelta) && fn(d)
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
        if (d.Has("error") && d["error"] != "") {
            e := d["error"]
            this.apiError := e is Map ? e.Get("message", "接口返回错误") : String(e)
            return
        }
        this.sawData := true
        for ch in d.Get("choices", []) {
            delta := ch is Map ? ch.Get("delta", "") : ""
            if (delta is Map) {
                piece := delta.Get("content", "")   ; 推理模型的思考过程在 reasoning_content，不显示
                if (piece != "")
                    this.acc .= piece, this.deltaBuf .= piece
            }
        }
    }

    _OnNetDone(status, err) {
        this.reqId := 0
        if !this.busy
            return
        if (this.lineBuf != "")
            this._OnLine(this.lineBuf), this.lineBuf := ""
        if (status >= 200 && status < 300 && err = "" && this.apiError = "" && this.acc != "") {
            this.history.Push(Map("role", "assistant", "content", this.acc))
            this.pushed := false
            this._Finish({ok: true, text: this.acc, sessionId: "", error: ""})
            return
        }
        this._Abort()   ; 失败的一轮不留在历史里
        this._Finish({ok: false, text: this.acc, sessionId: ""
            , error: ApiErrorText(this.name, this.baseUrl, this.errText, this.apiError, status, err, this.sawData, this.timeoutSec)})
    }

    _Abort() {
        if this.pushed
            this.history.Pop()
        this.pushed := false
    }

    _EndTurn() {
        if this.reqId
            NetClient.Abort(this.reqId), this.reqId := 0
        super._EndTurn()
    }

    ; 测试连接：发一句很短的话
    static Test(e, onDone) {
        s := ApiSession(e)
        s.Ask("Reply with the single word: OK", 40, (*) => 0, r => (s.Close(), onDone(r)))
    }

    ; 获取模型列表（GET <地址>/models）：onDone({ok, models, error})
    static ListModels(e, onDone) {
        url := RTrim(e.baseUrl, "/")
        if (url = "")
            return SetTimer(() => onDone({ok: false, models: [], error: "请先填写接口地址。"}), -10)
        acc := ""
        NetClient.Fetch("GET", url "/models", ApiSession.Headers(ApiKeyFor(e)), "", 20, t => acc .= t, done)
        done(status, err) {
            models := []
            try {
                d := Json.Parse(acc)
                for m in (d is Map ? d.Get("data", d.Get("models", [])) : d)
                    if (m is Map && (id := m.Get("id", m.Get("name", ""))) != "")
                        models.Push(id)
            }
            if (status = 200 && models.Length)
                return onDone({ok: true, models: models, error: ""})
            onDone({ok: false, models: [], error: status = 200 ? "接口没有返回模型列表，请手动填写模型名。"
                : ApiErrorText(e.name, url, acc, "", status, err, false, 20)})
        }
    }
}

ApiErrorText(name, baseUrl, body, apiError, status, netErr, sawData, timeoutSec) {
    if (apiError != "")
        return name " 返回错误：" apiError
    if (netErr = "timeout")
        return "请求超时（超过 " timeoutSec " 秒）。可在设置里调大超时时间。"
    if (status = 0)
        return "无法连接 " baseUrl "，请检查网络、代理或接口地址。" (netErr != "" ? "`n（" netErr "）" : "")
    body := Trim(body, " `r`n")
    msg := ""
    if (p := InStr(body, "{")) {
        try {
            d := Json.Parse(SubStr(body, p))
            if (d is Map && d.Has("error"))
                msg := d["error"] is Map ? d["error"].Get("message", "") : String(d["error"])
            else if (d is Map && d.Has("message"))
                msg := d["message"]
        }
    }
    more := msg != "" ? "`n" msg : ""
    switch {
        case status = 401 || status = 403:
            return "API Key 无效或没有权限（" status "）。请在设置里检查「" name "」的 API Key。" more
        case status = 402:
            return "「" name "」账户余额或额度不足（402）。" more
        case status = 404:
            return "接口地址或模型名不对（404）：" baseUrl more
        case status = 429:
            return "请求太频繁或超出限额（429），稍后再试。" more
        case status >= 500:
            return "「" name "」服务暂时不可用（" status "），稍后再试。" more
        case status >= 200 && status < 300 && !sawData:
            return "接口没有返回内容。请确认 " baseUrl " 是 OpenAI 兼容接口（会请求 /chat/completions）。"
        case status >= 200 && status < 300:
            return "接口返回了空回复。"
    }
    return "请求失败（HTTP " status "）" (msg != "" ? "：" msg : body != "" ? "：`n" SubStr(body, 1, 600) : "")
}

; ---------- 通用本地命令行 agent ----------
; e：{name, command}。命令里有 {file} 时替换成提示词文件路径；提示词同时从标准输入传入；回答取标准输出
class CliAgentSession extends TurnSession {
    ; warm：预热加速——提前把命令启动好、停在“等待读取提示词”的状态，提问时直接写入标准输入，
    ; 省掉程序启动时间；每轮结束后再提前启动下一个。命令里用了 {file} 时无法预热（文件路径要等提问时才有）
    __New(e, warm := false) {
        super.__New()
        this.name := e.name
        this.command := Trim(e.command)
        this.turns := []
        this.warm := warm && !InStr(this.command, "{file}")
        this.pre := false
        if (this.command = "")
            this.failed := "本地 agent「" e.name "」没有填写命令。请在托盘 →“设置…”里补上。"
        else if this.warm
            this._Prespawn()
    }

    static CmdLine(path, rest) => (path ~= "i)\.(cmd|bat)$")
        ? A_ComSpec ' /d /s /c ""' path '"' (rest != "" ? " " rest : "") '"'
        : '"' path '"' (rest != "" ? " " rest : "")

    ; 预热：标准输入接管道，先不写；输出先留在管道里，提问时丢弃
    _Prespawn() {
        if (this.closed || this.pre || this.busy || this.failed)
            return
        path := CliAgentSession.Resolve(this.command, &prog, &rest)
        if (path = "")
            return
        this.errFile := this._TmpBase() ".err.txt"
        this.files.Push(this.errFile)
        try this._Spawn(CliAgentSession.CmdLine(path, rest), "", this.errFile)
        catch
            return
        ClaudeSession.all[this.pid] := this
        this.pre := true
    }

    ; 把提示词写进预热进程的标准输入并关闭（程序读到结尾就开始回答）
    _WritePrompt(text) {
        n := StrPut(text, "UTF-8") - 1
        if (n > 900000)   ; 超过管道缓冲区可能阻塞界面：改用文件
            return false
        buf := Buffer(n + 1)
        StrPut(text, buf, "UTF-8")
        ok := DllCall("WriteFile", "Ptr", this.hIn, "Ptr", buf, "UInt", n, "UInt*", &written := 0, "Ptr", 0) && written = n
        DllCall("CloseHandle", "Ptr", this.hIn)
        this.hIn := 0
        return ok
    }

    ; 拆出程序与参数：程序按 PATH 查找（.exe 直接启动；npm 安装的 .cmd 需要经由 cmd.exe）
    static Resolve(command, &prog, &rest) {
        command := Trim(command)
        if RegExMatch(command, '^"([^"]+)"\s*(.*)$', &m) || RegExMatch(command, '^(\S+)\s*(.*)$', &m)
            prog := m[1], rest := m[2]
        else
            prog := command, rest := ""
        p := (prog ~= "[\\/:]") ? ResolveCliPath(prog) : prog
        return FindOnPath(p)
    }

    _Begin(parts) {
        this.current := TurnSession.TextOf(parts)
        if !this.HasOwnProp("pump")
            this.pump := ObjBindMethod(this, "_Pump")
        if this.pre {
            this.pre := false
            if (this._ProcRunning() && this._WritePrompt(this._Prompt(this.current))) {
                this._Drain()   ; 丢掉提问前程序打印的内容（启动横幅等）
                this.acc := "", this.deltaBuf := "", this.pendLen := 0
                SetTimer(this.pump, 50)
                return
            }
            this._KillProc()   ; 预热的进程不可用：照常现启动
        }
        path := CliAgentSession.Resolve(this.command, &prog, &rest)
        if (path = "")
            return this._Fail("找不到命令「" prog "」。请确认已安装并能在终端运行，或在设置里填写程序的完整路径。")
        base := this._TmpBase()
        promptFile := base ".prompt.txt"
        this._WriteFile(promptFile, this._Prompt(this.current))
        this.errFile := base ".err.txt"
        this.files.Push(this.errFile)
        rest := StrReplace(rest, "{file}", '"' promptFile '"')
        this.pendLen := 0
        this._Spawn(CliAgentSession.CmdLine(path, rest), promptFile, this.errFile)
        ClaudeSession.all[this.pid] := this
        SetTimer(this.pump, 50)
    }

    ; 命令行 agent 没有会话：把之前的对话一起发过去
    _Prompt(text) {
        if !this.turns.Length
            return text
        s := "以下是我们之前的对话记录，请接着回答最后的新问题。`n`n"
        for t in this.turns
            s .= "【用户】`n" t[1] "`n`n【你的回答】`n" t[2] "`n`n"
        return s "【用户的新问题】`n" text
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
            if this.pendLen {   ; 最后一段可能没有换行符
                rest := StrGet(this.pend.Ptr, this.pendLen, "UTF-8"), this.pendLen := 0
                this._Append(rest)
            }
            DllCall("GetExitCodeProcess", "Ptr", this.hProc, "UInt*", &code := 0)
            r := this._Result(code)
            this._EndTurn()
            this._Finish(r)
        } else if (A_TickCount > this.deadline) {
            this._Fail("调用超时：超过 " this.timeoutSec " 秒仍未完成，已终止。可在设置里调大超时时间。")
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
            ; 只转发到最后一个换行符为止，避免把多字节字符截断
            p := this.pend.Ptr, i := this.pendLen - 1
            while (i >= 0 && NumGet(p, i, "UChar") != 10)
                i--
            if (i < 0)
                continue
            str := StrGet(p, i + 1, "UTF-8")
            rem := this.pendLen - (i + 1)
            if rem
                DllCall("RtlMoveMemory", "Ptr", p, "Ptr", p + i + 1, "UPtr", rem)
            this.pendLen := rem
            this._Append(str)
        }
    }

    ; 原样转发标准输出（保留空行，去掉终端颜色码）
    _Append(str) {
        str := RegExReplace(StrReplace(str, "`r"), "\x1B\[[0-9;?]*[ -/]*[@-~]")
        if (this.acc = "")
            str := LTrim(str, "`n")
        this.acc .= str, this.deltaBuf .= str
    }

    _Result(code) {
        text := Trim(this.acc, " `t`r`n")
        err := Trim(RegExReplace(ReadTextSmart(this.errFile), "\x1B\[[0-9;?]*[ -/]*[@-~]"), " `t`r`n")
        if (code = 0 && text != "") {
            this.turns.Push([this.current, text])
            return {ok: true, text: text, sessionId: "", error: ""}
        }
        if (code = 0)
            return {ok: false, text: "", sessionId: "", error: "「" this.name "」没有输出内容。请确认这个命令能从标准输入读取提示词（或在命令里用 {file}），并把回答打印到标准输出。" (err != "" ? "`n`n" SubStr(err, 1, 800) : "")}
        return {ok: false, text: text, sessionId: "", error: "「" this.name "」运行出错（退出码 " code "）" (err != "" ? "：`n" SubStr(err, 1, 1200) : "。")}
    }

    _KillProc() {
        if this.pid
            ClaudeSession.all.Delete(this.pid)
        ProcessJob.Kill(this)
        for h in [this.hIn, this.hOut, this.hProc]
            if h
                DllCall("CloseHandle", "Ptr", h)
        this.hIn := this.hOut := this.hProc := 0, this.pid := 0
        this.pre := false
    }

    _EndTurn() {
        if this.HasOwnProp("pump")
            SetTimer(this.pump, 0)
        this._KillProc()
        super._EndTurn()
        if (this.warm && !this.closed)   ; 提前启动下一轮要用的进程（Close 时 closed 随后置位，计时器里再判断）
            SetTimer(() => (this.closed ? 0 : this._Prespawn()), -300)
    }

    static Test(e, onDone) {
        s := CliAgentSession(e)
        s.Ask("Reply with the single word: OK", 120, (*) => 0, r => (s.Close(), onDone(r)))
    }
}

; API Key：设置里填写的优先，其次环境变量 <名称>_API_KEY（例如 DeepSeek → DEEPSEEK_API_KEY）
ApiKeyFor(e) => e.apiKey != "" ? e.apiKey : (EnvKeyName(e.name) != "" ? EnvGet(EnvKeyName(e.name)) : "")
EnvKeyName(name) {
    s := Trim(RegExReplace(StrUpper(name), "[^A-Z0-9]+", "_"), "_")
    return s != "" ? s "_API_KEY" : ""
}

IsLocalUrl(url) => url ~= "i)^https?://(localhost|127\.|\[::1\])"

; 当前进程环境变量里所有以 _API_KEY 结尾的名字（设置页用来提示“已检测到环境变量”）
EnvApiKeyNames() {
    names := []
    p := DllCall("GetEnvironmentStringsW", "Ptr")
    q := p
    while (s := StrGet(q, "UTF-16")) != "" {
        if RegExMatch(s, "i)^([A-Za-z0-9_]+_API_KEY)=.+", &m)
            names.Push(StrUpper(m[1]))
        q += (StrLen(s) + 1) * 2
    }
    DllCall("FreeEnvironmentStringsW", "Ptr", p)
    return names
}
