; 打码窗口和资料篮窗口（页面 ui\mosaic.html、ui\candidates.html）

; 截图发出去之前涂掉不想给 AI 看的地方。确认后调用 done(b64)；直接关掉 = 放弃这张图
class MosaicWindow extends WebWindow {
    __New(shot, mx, my, done, okLabel := "加入资料篮", discarded := "") {
        this.done := done, this.discarded := discarded
        scale := DpiAt(mx, my) / 96
        width := Max(480, Min(Round(shot.w / scale) + 36, 1100))
        height := Max(300, Min(Round(shot.h / scale) + 140, 760))
        super.__New("mosaic.html", width, height, mx, my, "quickAI 打码")
        this.Post(Map("type", "init", "src", "data:image/png;base64," shot.b64, "ok", okLabel))
    }

    OnMessage(m) {
        if (m["type"] != "done")
            return
        done := this.done, b64 := m.Get("b64", "")
        this.discarded := ""
        this.Close()
        if (b64 != "")
            done(b64)
    }

    OnClose() {
        if (f := this.discarded)
            SetTimer(f, -1)
    }
}

; 快捷键：选中了文字就收进资料篮；没有就框选截图（打码后收入）。之后打开资料篮。
; 截图时按 Esc 或放弃打码 = 什么都不收，只打开资料篮
BasketCapture(app, target, selected, source, mx, my, snip := "") {
    if CandidateWindow.current
        CandidateWindow.current.Close()   ; 别让上一个窗口挡在截图里
    show := () => CandidateWindow.Open(app, target, "", mx, my)
    if (selected != "") {
        BasketNotice(Basket.AddText(selected, source), mx, my)
        show()
        return
    }
    shot := snip ? snip() : ScreenSnip.Capture()
    if !shot {
        show()
        return
    }
    MosaicWindow(shot, mx, my, b64 => (BasketNotice(Basket.AddImage(b64, source), mx, my), show()), , show)
}

; 轮盘“加入资料篮”：选中了文字就收文字，否则框选截图并打码
BasketAdd(text, mx, my) {
    source := ""
    try source := RegExReplace(WinGetProcessName("A"), "i)\.exe$")
    if (Trim(text, " `t`r`n") != "") {
        BasketNotice(Basket.AddText(Trim(text, " `t`r`n"), source), mx, my)
        return
    }
    shot := ScreenSnip.Capture()
    if shot
        MosaicWindow(shot, mx, my, b64 => BasketNotice(Basket.AddImage(b64, source), mx, my))
}

BasketNotice(added, mx, my) {
    ToolTip(added ? "已加入资料篮（共 " Basket.items.Length " 条）" : "资料篮满了（" Basket.MAX " 条），请先清掉一些", mx + 16, my + 16)
    SetTimer(() => ToolTip(), -2000)
    if CandidateWindow.current
        CandidateWindow.current.Refresh()
}

class CandidateWindow extends WebAiWindow {
    static current := ""

    ; target = 按快捷键时的窗口（贴回用），draft = 当时选中的文字
    static Open(app, target, draft, mx, my) {
        if CandidateWindow.current
            CandidateWindow.current.Close()
        return CandidateWindow.current := CandidateWindow(app, target, draft, mx, my)
    }

    __New(app, target, draft, mx, my) {
        this.app := app.Snapshot()
        this.action := {title: "资料篮", args: "", prompt: "", type: "basket"}
        this.target := target
        this.busy := false
        this.sess := ""
        this.list := []
        super.__New("candidates.html", WebWindow.WIDTH, 560, mx, my, "资料篮")
        this.Post(Map("type", "init", "provider", this.Current(), "engines", this.EngineChoices(), "draft", draft
            , "items", Basket.View(), "canPaste", target ? 1 : 0))
        this.LoadApiModels()
    }

    Refresh() => this.Post(Map("type", "items", "items", Basket.View()))

    CanSwitch() => !this.busy

    OnMessage(m) {
        switch m["type"] {
            case "engine":
                this.SwitchEngine(m.Get("id", ""))
            case "remove":
                Basket.Remove(m.Get("i", 0))
                this.Refresh()
            case "clear":
                Basket.Clear()
                this.Refresh()
            case "snip":
                this._Snip()
            case "generate":
                this.Generate(m.Get("mode", "reply"), Trim(m.Get("draft", ""), " `t`r`n"))
            case "paste":
                i := m.Get("i", 0)
                if (i >= 1 && i <= this.list.Length)
                    this._Paste(this.list[i].text)
        }
    }

    Generate(mode, draft) {
        if this.busy
            return
        problem := ""
        if (!Basket.items.Length && draft = "")
            problem := "资料篮和输入框都是空的。先加入聊天截图或写点内容。"
        else if (Basket.HasImage() && !this.Vision())
            problem := "资料里有截图，当前模型看不了图。请在下面换成 Claude、Codex 或能看图的模型。"
        if (problem != "") {
            this.Post(Map("type", "result", "error", problem, "list", [], "notFound", ""))
            return
        }
        this.busy := true, this.list := [], this.mode := mode
        this.Post(Map("type", "busy"))
        this.sess := this.app.NewSession(this.action)
        this.sess.Ask(Candidates.Request(mode, draft), this.app.cfg.timeoutSec, (*) => 0, (r) => this._Done(r))
    }

    _Done(r) {
        this.busy := false
        this._DropSession()
        if !this.gui
            return
        summary := this.mode = "summary"
        if (r.ok && summary && Trim(r.text, " `t`r`n") != "")
            parsed := {notFound: "", list: [{text: Trim(r.text, " `t`r`n"), basis: ""}]}
        else
            parsed := r.ok && !summary ? Candidates.Parse(r.text) : {notFound: "", list: []}
        this.list := parsed.list
        view := []
        for c in parsed.list
            view.Push(Map("text", c.text, "basis", c.basis))
        error := r.ok ? (view.Length || parsed.notFound != "" ? "" : "AI 没有给出内容，请再试一次。") : r.error
        this.Post(Map("type", "result", "error", error, "list", view, "notFound", parsed.notFound, "markdown", summary ? 1 : 0))
    }

    _Paste(text) {
        target := this.target
        this.Close()   ; 先关掉自己，焦点才能回到原窗口
        note := Candidates.Paste(target, text)
        if (note != "")
            TrayTip(note, "quickAI")
    }

    _Snip() {
        g := this.gui
        g.Hide()
        shot := ""
        try shot := ScreenSnip.Capture()
        if !this.gui
            return
        g.Show()
        try WinActivate(g)
        if shot
            MosaicWindow(shot, this.mx, this.my, b64 => BasketNotice(Basket.AddImage(b64), this.mx, this.my))
    }

    _DropSession() {
        if this.sess
            this.sess.Close()
        this.sess := ""
    }

    OnClose() {
        this._DropSession()
        if (CandidateWindow.current = this)
            CandidateWindow.current := ""
    }
}
