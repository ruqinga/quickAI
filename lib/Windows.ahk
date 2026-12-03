; 结果窗口与聊天窗口

NormalizeNL(s) => StrReplace(StrReplace(s, "`r`n", "`n"), "`n", "`r`n")

; 把窗口放到鼠标附近，并保证不超出鼠标所在显示器的工作区
PlaceNearMouse(g, mx, my) {
    hwnd := g.Hwnd
    prevDHW := DetectHiddenWindows(true)   ; 此时窗口仍是隐藏的
    WinGetPos(, , &w, &h, "ahk_id " hwnd)
    l := 0, t := 0, r := A_ScreenWidth, b := A_ScreenHeight
    loop MonitorGetCount() {
        MonitorGet(A_Index, &ml, &mt, &mr, &mb)
        if (mx >= ml && mx < mr && my >= mt && my < mb) {
            MonitorGetWorkArea(A_Index, &l, &t, &r, &b)
            break
        }
    }
    x := mx + 16, y := my + 16
    if (x + w > r)
        x := Max(l, mx - w - 16 >= l ? mx - w - 16 : r - w)
    if (y + h > b)
        y := Max(t, my - h - 16 >= t ? my - h - 16 : b - h)
    x := Max(l, Min(x, r - w)), y := Max(t, Min(y, b - h))
    WinMove(x, y, , , "ahk_id " hwnd)
    DetectHiddenWindows(prevDHW)
}

ScrollToBottom(ctrl) {
    SendMessage(0x115, 7, 0, ctrl)   ; WM_VSCROLL, SB_BOTTOM
}

class ResultWindow {
    static open := Map()

    __New(title, busyText, fontSize, mx, my) {
        this.busyText := busyText
        this.job := ""
        this.startTick := A_TickCount
        g := Gui("+AlwaysOnTop +Resize +MinSize360x200", title)
        g.SetFont("s" fontSize, "Microsoft YaHei UI")
        g.MarginX := 10, g.MarginY := 10
        this.edit := g.AddEdit("ReadOnly Multi VScroll w560 h320", busyText)
        this.status := g.AddText("xm w360", busyText)
        this.btnCopy := g.AddButton("w80 Disabled", "复制")
        this.btnClose := g.AddButton("w80", "关闭")
        this.btnCopy.OnEvent("Click", (*) => this.Copy())
        this.btnClose.OnEvent("Click", (*) => this.Close())
        g.OnEvent("Close", (*) => this.Close())
        g.OnEvent("Escape", (*) => this.Close())
        g.OnEvent("Size", (gui, mm, w, h) => this._Layout(w, h))
        this.gui := g
        ResultWindow.open[g.Hwnd] := this
        g.Show("Hide w580 h380")
        PlaceNearMouse(g, mx, my)
        g.Show()
        this.btnClose.Focus()
        this.tick := ObjBindMethod(this, "_Tick")
        SetTimer(this.tick, 1000)
    }

    _Layout(w, h) {
        this.edit.Move(10, 10, w - 20, h - 60)
        this.status.Move(10, h - 36, w - 200)
        this.btnCopy.Move(w - 180, h - 42, 80, 30)
        this.btnClose.Move(w - 90, h - 42, 80, 30)
    }

    _Tick() {
        s := (A_TickCount - this.startTick) // 1000
        this.status.Text := this.busyText " 已用 " s " 秒"
    }

    SetResult(res) {
        if !this.gui
            return
        SetTimer(this.tick, 0)
        this.job := ""
        sec := Round((A_TickCount - this.startTick) / 1000, 1)
        if res.ok {
            this.edit.Value := NormalizeNL(Trim(res.text, "`r`n"))
            this.status.Text := "完成（" sec " 秒）"
        } else {
            this.edit.Value := NormalizeNL("⚠ " res.error)
            this.status.Text := "出错了"
        }
        this.btnCopy.Enabled := true
        SendMessage(0xB1, 0, 0, this.edit)   ; EM_SETSEL：取消全选
        this.btnCopy.Focus()
    }

    Copy() {
        A_Clipboard := this.edit.Value
        this.btnCopy.Text := "已复制"
        SetTimer(() => (this.gui ? this.btnCopy.Text := "复制" : 0), -1200)
    }

    Close() {
        if !this.gui
            return
        SetTimer(this.tick, 0)
        if this.job
            this.job.Cancel()
        this.job := ""
        ResultWindow.open.Delete(this.gui.Hwnd)
        g := this.gui
        this.gui := ""
        g.Destroy()
    }
}

class ChatWindow {
    static byInput := Map()

    __New(app, action, selText, mx, my) {
        app := app.Snapshot()
        this.app := app
        this.action := action
        this.selText := selText
        this.contextPending := Trim(selText, " `t`r`n") != ""
        this.sessionId := ""
        this.job := ""
        this.busy := false
        fs := app.cfg.fontSize
        g := Gui("+AlwaysOnTop +Resize +MinSize420x320", action.title)
        g.SetFont("s" fs, "Microsoft YaHei UI")
        g.MarginX := 10, g.MarginY := 10
        this.hist := g.AddEdit("ReadOnly Multi VScroll w620 h380")
        this.input := g.AddEdit("Multi -WantReturn VScroll w530 h72")
        SendMessage(0xC5, 0, 0, this.input)   ; EM_SETLIMITTEXT：取消 3 万字限制
        this.btnSend := g.AddButton("Default w80 h72", "发送")
        this.status := g.AddText("xm w620", "Enter 发送 · Shift+Enter 换行 · Esc 关闭")
        this.btnSend.OnEvent("Click", (*) => this.Send())
        g.OnEvent("Close", (*) => this.Close())
        g.OnEvent("Escape", (*) => this.Close())
        g.OnEvent("Size", (gui, mm, w, h) => this._Layout(w, h))
        this.gui := g
        ChatWindow.byInput[this.input.Hwnd] := this

        if this.contextPending
            this._Append("选中的内容（会作为第一条消息的上下文发送）", selText)
        else
            this.hist.Value := "（没有选中文字，直接输入问题即可）"
        g.Show("Hide w640 h500")
        PlaceNearMouse(g, mx, my)
        g.Show()
        this.input.Focus()
    }

    _Layout(w, h) {
        this.hist.Move(10, 10, w - 20, h - 130)
        this.input.Move(10, h - 112, w - 110, 72)
        this.btnSend.Move(w - 90, h - 112, 80, 72)
        this.status.Move(10, h - 30, w - 20)
    }

    _Append(who, text) {
        block := "【" who "】`r`n" NormalizeNL(Trim(text, "`r`n"))
        this.hist.Value := (this.hist.Value = "" ? "" : this.hist.Value "`r`n`r`n") block
        ScrollToBottom(this.hist)
    }

    Send() {
        if (this.busy || !this.gui)
            return
        q := Trim(this.input.Value, " `t`r`n")
        if (q = "")
            return
        if this.contextPending
            msg := FillTemplate(this.action.prompt != "" ? this.action.prompt : "{text}`n`n{input}"
                , Map("text", this.selText, "input", q))
        else
            msg := q
        this._Append("你", q)
        this.input.Value := ""
        this.busy := true
        this.btnSend.Enabled := false
        this.startTick := A_TickCount
        this.status.Text := this.action.busyText
        this.tick := ObjBindMethod(this, "_Tick")
        SetTimer(this.tick, 1000)
        args := this.app.ArgsFor(this.action)
        if (this.sessionId != "")
            args .= " --resume " this.sessionId
        this.job := this.app.CreateJob(this.action, msg, (r) => this._OnReply(r), this.sessionId)
    }

    _Tick() {
        this.status.Text := this.action.busyText " 已用 " ((A_TickCount - this.startTick) // 1000) " 秒"
    }

    _OnReply(res) {
        if !this.gui
            return
        SetTimer(this.tick, 0)
        this.job := ""
        this.busy := false
        this.btnSend.Enabled := true
        if res.ok {
            if (res.sessionId != "")
                this.sessionId := res.sessionId
            this.contextPending := false
            this._Append(EngineLabel(this.app.cfg.provider), res.text)
            this.status.Text := "Enter 发送 · Shift+Enter 换行 · Esc 关闭"
        } else {
            this._Append("出错了", res.error)
            this.status.Text := "出错了，可以重新发送"
        }
        this.input.Focus()
    }

    Close() {
        if !this.gui
            return
        if this.HasOwnProp("tick")
            SetTimer(this.tick, 0)
        if this.job
            this.job.Cancel()
        this.job := ""
        ChatWindow.byInput.Delete(this.input.Hwnd)
        g := this.gui
        this.gui := ""
        g.Destroy()
    }

    static InputFocused(*) {
        try return ChatWindow.byInput.Has(ControlGetFocus("A"))
        return false
    }

    static InsertNewline(*) {
        try EditPaste("`r`n", ControlGetFocus("A"))
    }
}
