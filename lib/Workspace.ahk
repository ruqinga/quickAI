; 工作窗口：聊天窗口 + 历史记录（自动分类、搜索、回收站）+ 可收起的资料面板。
; 页面就是 ui\chat.html（#workspace 时显示两侧栏，逻辑在 ui\workspace.js）。
#Include Panels.ahk

class WorkspaceWindow extends WebChatWindow {
    static current := ""

    static Open(app, id := "", page := "") {
        w := WorkspaceWindow.current
        if (w && w.gui) {
            try WinActivate("ahk_id " w.gui.Hwnd)
            if (id != "")
                w.Load(id)
            if (page != "")
                w.ShowPage(page)
            return w
        }
        MouseGetPos(&mx, &my)
        w := WorkspaceWindow.current := WorkspaceWindow(app, WorkspaceWindow.ChatAction(app), "", mx, my)
        History.Purge()
        History.onChange := ObjBindMethod(w, "QueueList")
        w.PostList()
        if (id != "")
            w.Load(id)
        if (page != "")
            w.ShowPage(page)
        return w
    }

    ShowPage(page) => this.Post(Map("type", "page", "page", page))

    static ChatAction(app, kind := "chat") {
        for a in app.cfg.actions
            if (a.type = kind)
                return a
        return kind = "work" ? {title: "Work with AI", busyText: "处理中…", prompt: "", args: "", type: "work"}
            : {title: "quickAI", busyText: "思考中…", prompt: "", args: "", type: "chat"}
    }

    ; 对话 / 工作模式切换：换动作、换会话，开一个新对话
    SetMode(kind) {
        kind := kind = "work" ? "work" : "chat"
        if (this.busy || this.action.type = kind)
            return
        this.action := WorkspaceWindow.ChatAction(this.app, kind)
        if this.sess
            this.sess.Close()
        this.sess := ""
        this.sessionId := ""
        this.New()
        this.Post(Map("type", "mode", "kind", kind, "title", this.action.title))
    }

    OpenPage(mx, my) => this.CreatePage("chat.html#workspace", 1100, 720, mx, my, "quickAI 工作窗口")

    _Place() {
        prev := DetectHiddenWindows(true)
        WinGetPos(, , &w, &h, "ahk_id " this.gui.Hwnd)
        this._WorkArea(&l, &t, &r, &b)
        w := Min(w, r - l), h := Min(h, b - t)
        WinMove(l + (r - l - w) // 2, t + (b - t - h) // 2, w, h, "ahk_id " this.gui.Hwnd)
        DetectHiddenWindows(prev)
    }

    _FitHeight(hCss) {   ; 工作窗口大小固定，不随内容伸缩
    }

    ; 短时间内多次变化只刷新一次列表
    QueueList() {
        if !this.HasOwnProp("listTimer")
            this.listTimer := ObjBindMethod(this, "PostList")
        SetTimer(this.listTimer, -100)
    }

    PostList() {
        if !this.gui
            return
        kind := this.action.type = "work" ? "work" : "chat"   ; 工作和对话的记录分开
        this.Post(Map("type", "list", "items", History.List(false, kind), "trash", History.List(true, kind)
            , "categories", Classifier.Categories(), "current", this.convId
            , "enabled", History.On() && this.app.cfg.saveHistory ? 1 : 0))
    }

    ; 换到另一个对话前清空本窗口状态
    _Reset() {
        this.memory := ChatMemory()
        this.convId := "", this.selText := "", this.contextPending := false, this.pendingShot := ""
        this.answered := false, this.dropped := "", this.regenerating := false, this.failedLast := false
        this.shown := "", this.shownContext := ""
        if this.HasOwnProp("asked")
            this.DeleteProp("asked")
    }

    New() {
        if this.busy
            return
        this._Reset()
        this.Fresh()
        this.Post(Map("type", "load", "id", "", "title", "", "turns", []))
        this.PostList()
    }

    ; 打开历史对话：之后的提问会带上之前的问答（任何引擎都能接着聊）
    Load(id) {
        rec := History.Load(id)
        if (this.busy || !rec)
            return
        kind := rec["type"] = "work" ? "work" : "chat"
        if (this.action.type != kind) {   ; 记录属于另一种模式：先切过去
            this.action := WorkspaceWindow.ChatAction(this.app, kind)
            this.Post(Map("type", "mode", "kind", kind, "title", this.action.title))
        }
        this._Reset()
        this.convId := id
        for t in rec["turns"]
            this.memory.turns.Push({ask: t["sent"], reply: t.Has("error") ? ChatMemory.Unfinished(t["reply"]) : t["reply"]})
        resume := ""
        if rec["turns"].Length {
            last := rec["turns"][-1]
            this.asked := last["sent"], this.shown := last["user"], this.shownContext := last["context"]
            this.answered := !last.Has("error"), this.failedLast := last.Has("error")
            if (this.failedLast && last["provider"] = this.app.cfg.provider)
                resume := last["session"]
        }
        this.Fresh()
        if (resume != "") {   ; 上次没做完、引擎没换：下一条消息 resume 原会话
            if this.sess
                this.sess.Close()
            this.sess := "", this.sessionId := resume, this.memory.replay := false
        }
        this.Post(Map("type", "load", "id", id, "title", rec["title"], "turns", rec["turns"]))
        this.PostList()
    }

    OnMessage(m) {
        id := m.Get("id", "")
        switch m["type"] {
            case "open":
                this.Load(id)
            case "new":
                this.New()
            case "mode":
                this.SetMode(m.Get("kind", "chat"))
            case "list":
                this.PostList()
            case "trash":
                if (!(id = this.convId && this.busy) && History.Trash(id) && id = this.convId)
                    this.New()
            case "restore":
                History.Restore(id)
            case "remove":
                History.Remove(id)
            case "category":   ; 手动改过的分类不再自动变动
                History.Update(id, Map("category", m.Get("category", ""), "manual", 1))
            case "reclassify":
                if History.Update(id, Map("manual", 0))
                    Classifier.Run(this.app, id)
            case "rules":
                this.Post(Map("type", "rules", "text", Classifier.Rules()))
            case "rulesDraft":
                this._DraftRules(m.Get("instruction", ""), m.Get("text", ""))
            case "rulesSave":
                try {
                    Classifier.SaveRules(m.Get("text", ""))
                    this.Post(Map("type", "rulesSaved", "ok", 1, "error", ""))
                    this.PostList()
                } catch as e
                    this.Post(Map("type", "rulesSaved", "ok", 0, "error", e.Message))
            case "openSettings":
                (this.app.HasOwnProp("root") ? this.app.root : this.app).ShowSettings()
            default:
                if !Panels.OnMessage(this, m)
                    super.OnMessage(m)
                else if (m["type"] = "pluginToggle")
                    ChatPlugins.Init(this)   ; 开关了功能：对话页上的对应控件跟着变
        }
    }

    ; 让 AI 按要求改分类规则；只给出草稿，用户点保存才写入
    _DraftRules(instruction, current) {
        prompt := "下面是一份对话分类规则（提示词）。按我的要求修改它，保持原有格式：类别每行写成“- 名称：说明”（名称不超过 12 字），"
            . "保留 {text} 占位符和“类别|标题”的输出格式要求。只输出修改后的完整规则，不要解释，不要用代码块包裹。`n`n我的要求："
            . instruction "`n`n当前规则：`n" current
        s := this.app.NewSession({args: ""})
        s.Ask(prompt, this.app.cfg.timeoutSec, (*) => 0, done)
        done(r) {
            s.Close()
            if !this.gui
                return
            text := Trim(RegExReplace(r.text, "m)^``````.*$"), " `t`r`n")
            ok := r.ok && InStr(text, "{text}") && Classifier.Categories(text).Length > 1
            this.Post(Map("type", "rulesDraft", "ok", ok ? 1 : 0, "text", text
                , "error", ok ? "" : r.ok ? "AI 返回的内容不像一份分类规则，请换个说法再试。" : r.error))
        }
    }

    OnClose() {
        History.onChange := ""
        WorkspaceWindow.current := ""
        super.OnClose()
    }
}
