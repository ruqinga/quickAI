; 窗口内切换引擎：只改本窗口（app 是开窗时的快照），全局默认引擎不变。
; 新引擎没有之前的会话，所以本窗口记下问答，切换后的第一次提问把记录一起发过去。
#Include WinOcr.ahk
#Include History.ahk

class ChatMemory {
    turns := []        ; [{ask: 发出的内容（字符串或 content 数组）, reply: 回答}]
    replay := false    ; 当前会话还不知道之前的对话

    Add(ask, reply) {
        this.turns.Push({ask: ask, reply: reply})
        this.replay := false   ; 回答成功：当前会话已经有完整上下文
    }

    Switched() => this.replay := this.turns.Length > 0

    ; 需要补上下文时，返回“之前的对话 + 新消息”；否则原样返回
    Wrap(content, vision) {
        if !this.replay
            return content
        out := [], buf := "以下是我们之前的对话记录。请接着这段对话，只回答最后的新消息。`n`n"
        for t in this.turns {
            buf .= "【用户】`n"
            add(t.ask, true)
            buf .= "`n`n【助手】`n" t.reply "`n`n"
        }
        buf .= "【用户的新消息】`n"
        add(content, false)
        flush()
        return (out.Length = 1 && out[1]["type"] = "text") ? out[1]["text"] : out

        ; 历史里的截图：能看图的引擎收原图；不能看图的换成识别出的文字
        add(c, past) {
            if !(c is Array) {
                buf .= c
                return
            }
            for p in c {
                if (p["type"] = "text")
                    buf .= p["text"]
                else if (past && !vision)
                    buf .= ChatMemory.ImageText(p["source"]["data"])
                else
                    flush(), out.Push(p)
            }
        }
        flush() {
            if (buf != "")
                out.Push(Map("type", "text", "text", buf)), buf := ""
        }
    }

    static Unfinished(part) => (part != "" ? part "`n" : "") "（这一问没有做完）"

    static ImageText(b64) {
        txt := ""
        try txt := Trim(WinOcr.FromBase64(b64), " `t`r`n")
        return txt != "" ? "【截图中识别出的文字】`n" txt "`n" : "【此处有一张截图，当前引擎无法查看】`n"
    }
}

; 带引擎下拉菜单的窗口。子类实现 CanSwitch() 与 OnSwitched()；
; 多轮窗口另外实现 Send(content)，并在收到回答时调用 Record(r)
class WebAiWindow extends WebWindow {
    answered := false   ; memory 的最后一轮是否就是最近发出的 asked
    dropped := ""       ; 重新生成时暂时撤下的上一次回答
    convId := ""        ; 本窗口对话在历史记录里的 id
    shown := ""         ; 最近一问在界面上显示的文字（历史记录用它，而不是拼好提示词的内容）
    shownContext := ""
    regenerating := false
    failedLast := false ; memory 的最后一轮没有做完（超时或出错）

    HistoryType() => "chat"

    ; fail 非空 = 这一轮超时或出错（见 Failure），reply 是中断前已经生成的部分
    SaveTurn(sent, reply, fail := "") {
        if (!History.On() || !this.app.cfg.saveHistory)
            return
        turn := Map("user", this.shown, "context", this.shownContext, "sent", ChatPlugins.ForHistory(WebAiWindow.PlainText(sent))
            , "reply", reply, "engine", this.EngineName())
        if fail {
            turn["error"] := fail.text, turn["resume"] := fail.command
            turn["session"] := fail.session, turn["provider"] := this.app.cfg.provider
        }
        this.convId := History.Append(this.convId, this.HistoryType(), turn, this.regenerating)
        if (!fail && this.HistoryType() != "translate" && this.app.cfg.autoClassify && this._FirstAnswer())
            Classifier.Run(this.app, this.convId)
    }

    _FirstAnswer() {
        rec := History.Load(this.convId), n := 0
        if !rec
            return false
        for t in rec["turns"]
            n += !t.Has("error")
        return n = 1
    }

    ; 超时或出错时给用户的说明和续接办法。chat = 窗口里能继续输入
    Failure(r, chat := true) {
        p := this.app.cfg.provider, id := r.sessionId, command := ""
        if (id != "" && p = "codex")
            command := "codex resume " id
        else if (id != "" && p = "claude")
            command := 'cd "' r.cwd '"; claude --resume ' id
        if command
            tip := (chat ? "接着做：直接在这里发“继续”，会接上原来的会话。或者" : "接着做：")
                . "在终端运行下面的命令（不受超时限制）：`n" command
        else
            tip := chat ? "这一问已记入历史。可以点“重新生成”再试，或直接接着问。" : "这一次已记入历史，可以点“重新生成”再试。"
        if (!History.On() || !this.app.cfg.saveHistory)
            tip := StrReplace(StrReplace(tip, "这一问已记入历史。"), "这一次已记入历史，")
        return {text: r.error "`n`n" tip, command: command, session: id}
    }

    static PlainText(content) {
        if !(content is Array)
            return content
        out := ""
        for p in content
            out .= (p["type"] = "text") ? p["text"] : "【截图】`n"
        return out
    }

    ; 换一个不带历史的新会话，下一次发送时补上对话记录
    Fresh() {
        this._Forget()
        this.sess := this.app.NewSession(this.action)
    }

    _Forget() {
        if this.sess
            this.sess.Close()
        this.sess := "", this.sessionId := ""
        this.memory.Switched()
    }

    ; 重答最近一问（用当前选中的引擎）
    Regenerate() {
        if (!this.CanSwitch() || !this.HasOwnProp("asked"))
            return
        if this.answered
            this.dropped := this.memory.turns.Pop(), this.answered := false, this.regenerating := true
        else if this.failedLast   ; 重试没做完的那一问：历史里替换掉它
            this.memory.turns.Pop(), this.failedLast := false, this.regenerating := true
        this.Fresh()
        this.Send(this.asked)
    }

    Record(r) {
        if r.ok {
            this.memory.Add(this.asked, r.text)
            this.answered := true, this.failedLast := false
            this.SaveTurn(this.asked, r.text)
        } else if this.dropped {   ; 重新生成失败：保留原来的回答
            this.memory.turns.Push(this.dropped)
            this.answered := true
            this._Forget()         ; 当前会话不知道原回答
        } else {   ; 超时或出错：问题和已生成的部分也要留下
            fail := this.Failure(r), part := Trim(r.text, " `t`r`n")
            this.SaveTurn(this.asked, part, fail)
            this.memory.turns.Push({ask: this.asked, reply: ChatMemory.Unfinished(part)})
            this.answered := false, this.failedLast := true
            if (fail.session != "")   ; 下一条消息 resume 原会话，它已经有上下文
                this.sessionId := fail.session, this.memory.replay := false
            else
                this._Forget()
            r.error := fail.text, r.resume := fail.command
        }
        this.dropped := "", this.regenerating := false
    }

    ; ---- 下拉菜单：按提供商分组，组内是模型。选项值是“引擎id|模型” ----
    static apiModels := Map()    ; 从接口查到的模型列表（程序运行期间缓存）
    static codexCache := {time: "", list: []}

    EngineChoices() {
        groups := []
        for id in this.app.AllEngines() {
            if (id != this.app.cfg.provider && this.app.EngineProblem(id) != "")
                continue
            name := EngineLabel(id), models := []
            for m in this.ModelsOf(id)
                models.Push(Map("id", id "|" m[1], "label", m[2] = "" ? name : name " · " m[2]))
            groups.Push(Map("label", name, "models", models))
        }
        return groups
    }

    ; [[模型值, 显示名]]；本窗口正在用的模型一定在列表里
    ModelsOf(id) {
        list := [], seen := Map()
        add(value, label) {
            if !seen.Has(value)
                seen[value] := true, list.Push([value, label])
        }
        current := this.ModelOf(id)
        if (id = "claude") {
            for m in StrSplit(this.app.cfg.claudeModels, ",", " `t")
                if (m ~= "^[\w.\-\[\]]+$")
                    add(m, StrTitle(m))
            add(current, current = "" ? "默认" : current)
        } else if (id = "codex") {
            if (current = "")
                add("", "默认")
            for m in WebAiWindow.CodexModels()
                add(m[1], m[2])
            add(current, current)
        } else if (SubStr(id, 1, 4) = "api:") {
            add(current, current)
            for m in WebAiWindow.apiModels.Get(this._ApiKeyOf(id), [])
                if (list.Length < 40)
                    add(m, m)
        } else
            add("", "")
        return list
    }

    ; Codex CLI 缓存在本机的模型清单
    static CodexModels() {
        home := EnvGet("CODEX_HOME")
        path := (home != "" ? home : EnvGet("USERPROFILE") "\.codex") "\models_cache.json"
        try {
            time := FileGetTime(path)
            if (time != WebAiWindow.codexCache.time) {
                ; 文件有几百 KB（含长提示词），完整解析要几秒：只按字段名提取。
                ; 字符串内部的引号都是转义的，不会被下面的模式匹配到
                text := FileRead(path, "UTF-8"), found := [], pos := 1
                while RegExMatch(text, '"slug"\s*:\s*"([\w.\-]+)"', &m, pos) {
                    pos := m.Pos + m.Len
                    next := RegExMatch(text, '"slug"\s*:', , pos)
                    part := SubStr(text, pos, next ? next - pos : StrLen(text))
                    if RegExMatch(part, '"visibility"\s*:\s*"list"')
                        found.Push([m[1], RegExMatch(part, '"display_name"\s*:\s*"([^"]+)"', &d) ? d[1] : m[1]])
                }
                WebAiWindow.codexCache := {time: time, list: found}
            }
        } catch
            return []
        return WebAiWindow.codexCache.list
    }

    _ApiKeyOf(id) {
        e := this.app.cfg.Engine(id)
        return e ? id "|" e.baseUrl : id
    }

    ; 向各 API 查询可用模型，查到后刷新菜单
    LoadApiModels() {
        for id in this.app.AllEngines() {
            if (SubStr(id, 1, 4) != "api:" || this.app.EngineProblem(id) != "")
                continue
            key := this._ApiKeyOf(id)
            if !WebAiWindow.apiModels.Has(key)
                this.app.ListModels(this.app.cfg.Engine(id), ObjBindMethod(this, "_GotModels", key))
        }
    }

    _GotModels(key, r) {
        if !r.ok
            return
        WebAiWindow.apiModels[key] := r.models
        if this.gui
            this.Post(Map("type", "engines", "engines", this.EngineChoices(), "current", this.Current()))
    }

    ; 本窗口里某个引擎使用的模型（"" = 引擎默认 / 不适用）
    ModelOf(id) {
        if (id = "claude") {
            args := this.app.ArgsFor(this.action), model := "", pos := 1
            while RegExMatch(args, "--model[ =]+(\S+)", &m, pos)   ; 写了多次时以最后一个为准
                model := m[1], pos := m.Pos + m.Len
            return model
        }
        if (id = "codex")
            return this.app.cfg.codexModel
        e := this.app.cfg.Engine(id)
        return (e && e.kind = "api") ? e.model : ""
    }

    Current() => this.app.cfg.provider "|" this.ModelOf(this.app.cfg.provider)

    ; 菜单里的当前项文字，例如 “Claude · Opus”
    EngineName() {
        id := this.app.cfg.provider, current := this.ModelOf(id), name := EngineLabel(id)
        for m in this.ModelsOf(id)
            if (m[1] = current && m[2] != "")
                return name " · " m[2]
        return name
    }

    ; 只改本窗口的副本：cfg、action、API 引擎对象都先复制，避免影响默认设置
    SetModel(id, model) {
        if (model = "")
            return
        if (id = "claude") {
            strip := s => Trim(RegExReplace(s, "\s*--model[ =]+\S+"))
            this.app.cfg.extraArgs := strip(this.app.cfg.extraArgs) " --model " model
            this.action := this.action.Clone()
            this.action.args := strip(this.action.args)
        } else if (id = "codex") {
            this.app.cfg.codexModel := model
        } else if (SubStr(id, 1, 4) = "api:") {
            apis := []
            for e in this.app.cfg.apis {
                if (e.id = id)
                    e := e.Clone(), e.model := model
                apis.Push(e)
            }
            this.app.cfg.apis := apis
        }
    }

    Vision() {
        p := this.app.cfg.provider
        if (p = "claude" || p = "codex")
            return true
        e := this.app.cfg.Engine(p)
        return !!(e && e.kind = "api" && e.vision)
    }

    SwitchEngine(choice) {
        parts := StrSplit(choice, "|", , 2)
        id := parts.Length ? parts[1] : "", model := parts.Length > 1 ? parts[2] : ""
        changed := false
        if (choice != this.Current() && this.CanSwitch() && this.app.EngineProblem(id) = "") {
            this.app.cfg.provider := id
            this.SetModel(id, model)
            changed := true
        }
        ; 没换成也要回报，让下拉菜单回到实际使用的引擎和模型
        this.Post(Map("type", "engine", "id", this.Current(), "engine", this.EngineName(), "changed", changed ? 1 : 0))
        if changed
            this.OnSwitched()
    }

    CanSwitch() => true

    OnSwitched() {
    }
}
