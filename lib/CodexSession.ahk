; Codex app-server adapter. Shares the existing pipe pump and window callbacks.
class CodexSession extends ClaudeSession {
    ; work = true：Work with AI。允许在工作文件夹里改文件、执行命令，但每次都经 onPermission 问用户（approvalPolicy untrusted）
    __New(path, model := "", threadId := "", work := false, cwd := "") {
        this.model := model, this.threadId := threadId, this.work := work
        this.ready := false, this.pendingInput := "", this.nextId := 10
        this.finalText := ""
        super.__New(path, "", true, cwd)
        if this.Alive()
            this._Send(Map("id", 1, "method", "initialize", "params",
                Map("clientInfo", Map("name", "quickAI", "version", "1.0"))))
    }

    CurrentSession() => this.ready ? this.threadId : ""

    ; 回应授权请求：允许 / 拒绝（拒绝后 Codex 会继续这一轮，不会中断）
    RespondPermission(id, allow, input := "", message := "") {
        if (this.waiting > 0)
            this.waiting--
        this.deadline := A_TickCount + (this.HasOwnProp("timeoutSec") ? this.timeoutSec : 1200) * 1000
        this._Send(Map("id", id, "result", Map("decision", allow ? "accept" : "decline")))
    }

    _Send(message) {
        line := Json.Stringify(message) Chr(10)
        n := StrPut(line, "UTF-8") - 1
        buf := Buffer(n + 1)
        StrPut(line, buf, "UTF-8")
        if !DllCall("WriteFile", "Ptr", this.hIn, "Ptr", buf, "UInt", n, "UInt*", &written := 0, "Ptr", 0)
            throw Error("Cannot write to Codex app-server")
    }

    Ask(text, timeoutSec, onDelta, onDone) {
        this.onDelta := onDelta, this.onDone := onDone
        if !this.Alive() {
            SetTimer(() => onDone({ok: false, text: "", sessionId: this.threadId,
                error: this.failed != "" ? this.failed : "Codex connection closed. Reopen this window."}), -10)
            return
        }
        this.busy := true, this.acc := "", this.deltaBuf := "", this.finalText := ""
        this.timeoutSec := timeoutSec, this.deadline := A_TickCount + timeoutSec * 1000
        input := []
        if (text is Array) {
            for part in text {
                if (part.Get("type", "") = "text")
                    input.Push(Map("type", "text", "text", part["text"], "text_elements", []))
                else if (part.Get("type", "") = "image") {
                    source := part["source"]
                    input.Push(Map("type", "image", "url", "data:" source["media_type"] ";base64," source["data"]))
                }
            }
        } else
            input.Push(Map("type", "text", "text", text, "text_elements", []))
        this.pendingInput := input
        if this.ready
            this._StartTurn()
    }

    _StartTurn() {
        if !this.busy || !(this.pendingInput is Array)
            return
        this.nextId++
        this._Send(Map("id", this.nextId, "method", "turn/start",
            "params", Map("threadId", this.threadId, "input", this.pendingInput)))
        this.pendingInput := ""
    }

    _OnLine(ln) {
        if (SubStr(ln, 1, 1) != "{") {
            this.errText := SubStr(this.errText Chr(10) ln, -3000)
            return
        }
        try d := Json.Parse(ln)
        catch
            return
        if !(d is Map)
            return
        if d.Has("id") && !d.Has("method") {
            id := d["id"]
            if d.Has("error") {
                detail := d["error"].Get("message", "Codex request failed")
                if (id = 1 || id = 2)
                    this.failed := detail
                if this.busy
                    this._Finish({ok: false, text: this.acc, sessionId: this.threadId, error: detail})
                return
            }
            if (id = 1) {
                this._Send(Map("method", "initialized", "params", Map()))
                p := this.work
                    ? Map("cwd", this.cwd, "approvalPolicy", "untrusted", "sandbox", "workspace-write")
                    : Map("cwd", ClaudeSession.workDir, "approvalPolicy", "never",
                        "sandbox", "read-only", "baseInstructions",
                        "You are quickAI, a translation and chat assistant. Answer the user's request directly. Do not run commands or use tools.")
                if (this.model != "")
                    p["model"] := this.model
                if (this.threadId != "")
                    p["threadId"] := this.threadId
                this._Send(Map("id", 2, "method", this.threadId = "" ? "thread/start" : "thread/resume", "params", p))
            } else if (id = 2) {
                this.threadId := d["result"]["thread"]["id"], this.ready := true
                this._StartTurn()
            }
            return
        }
        method := d.Get("method", ""), p := d.Get("params", Map())
        ; Work with AI：命令执行 / 文件修改的授权请求交给界面，由用户决定
        if (d.Has("id") && this.work && this.onPermission
            && (method = "item/commandExecution/requestApproval" || method = "item/fileChange/requestApproval")) {
            isCmd := method = "item/commandExecution/requestApproval"
            input := isCmd ? Map("command", String(p.Get("command", ""))) : Map("file_path", String(p.Get("reason", "")) != "" ? p["reason"] : "（Codex 要修改文件）")
            this.waiting++
            req := {id: d["id"], tool: isCmd ? "PowerShell" : "Edit", input: input, description: String(p.Get("reason", ""))}
            try (this.onPermission)(req)
            catch
                this.RespondPermission(d["id"], false, input)
            return
        }
        ; Never leave server requests waiting for a UI that quickAI does not expose.
        if d.Has("id") {
            this._Send(Map("id", d["id"], "error", Map("code", -32601,
                "message", "quickAI does not support tool or approval requests")))
            return
        }
        if (method = "item/started" && this.onTool) {
            item := p.Get("item", Map()), kind := item.Get("type", "")
            try {
                if (kind = "commandExecution")
                    (this.onTool)("PowerShell", Map("command", String(item.Get("command", ""))))
                else if (kind = "fileChange")
                    (this.onTool)("Edit", Map())
            }
        }
        if (method = "item/agentMessage/delta" && this.busy) {
            delta := p.Get("delta", "")
            this.acc .= delta, this.deltaBuf .= delta
        } else if (method = "item/completed" && this.busy) {
            item := p.Get("item", Map())
            if (item.Get("type", "") = "agentMessage")
                this.finalText .= item.Get("text", "")
        } else if (method = "turn/completed" && this.busy) {
            turn := p.Get("turn", Map()), ok := turn.Get("status", "") = "completed"
            err := turn.Get("error", "")
            detail := err is Map ? err.Get("message", "Codex turn failed") : "Codex turn " turn.Get("status", "failed")
            this._Finish({ok: ok, text: this.finalText != "" ? this.finalText : this.acc,
                sessionId: this.threadId, error: ok ? "" : detail})
        } else if (method = "error" && this.busy && !p.Get("willRetry", 0)) {
            err := p.Get("error", Map())
            this._Finish({ok: false, text: this.acc, sessionId: this.threadId,
                error: err.Get("message", "Codex error")})
        }
    }
}

; Native-window fallback uses the same session adapter.
class SessionJob {
    __New(session, text, timeoutSec, callback) {
        this.session := session
        session.Ask(text, timeoutSec, (*) => 0, r => this.Done(r, callback))
    }
    Done(r, callback) {
        this.session.Close()
        callback(r)
    }
    Cancel() => this.session.Close()
}

DetectCodex(setting := "") {
    return DetectCli("codex", setting, [
        EnvGet("APPDATA") "\npm\codex.cmd",
        EnvGet("USERPROFILE") "\.local\bin\codex.exe",
        EnvGet("LOCALAPPDATA") "\Microsoft\WinGet\Links\codex.exe",
        EnvGet("USERPROFILE") "\scoop\shims\codex.exe"])
}
