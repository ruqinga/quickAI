; Apple 风格快捷菜单：按住右键出现，滑到某项松开即执行；不抢焦点（原程序保持激活）
; 依赖 WebWindows.ahk 中的 Frameless（圆角 + 系统阴影）
class SlideMenu {
    static C_PANEL := "FBFBFD", C_HOT := "EEF0F3", C_INK := "24252A", C_SUB := "8A8D95"
         , C_ACCENT := "007AFF", C_LINE := "E6E7EB", C_DIM := "BCC0C7"

    ; actions: [{name, icon, desc, needSelection}]，footer：底部提示
    __New(actions, mx, my, footerLeft, footerRight) {
        EnablePerMonitorDpi()
        s := DpiAt(mx, my) / 96
        fk := DpiAt(mx, my) / A_ScreenDPI   ; 字号补偿：AHK 按系统 DPI 换算字号
        this.s := s
        this.acts := actions
        this.hot := 0
        this.dim := []
        this.W := Round(320 * s)
        this.headH := Round(62 * s)
        this.pad := Round(6 * s)
        this.itemH := Round(52 * s)
        this.footH := Round(34 * s)
        W := this.W, n := Max(1, actions.Length)
        H := this.headH + this.pad * 2 + n * this.itemH + this.footH

        g := Gui("+AlwaysOnTop -Caption +ToolWindow +Resize -DPIScale +E0x08000000")
        g.BackColor := SlideMenu.C_PANEL
        g.MarginX := 0, g.MarginY := 0
        P := (x) => Round(x * s)

        ; 顶部：选中文字预览
        g.SetFont("s" Round(8 * fk) " c" SlideMenu.C_SUB, "Microsoft YaHei UI")
        this.ctxLabel := g.AddText("x" P(16) " y" P(12) " w" (W - P(32)) " h" P(18) " Background" SlideMenu.C_PANEL, "正在读取选中文字…")
        g.SetFont("s" Round(9 * fk) " c" SlideMenu.C_INK)
        this.ctxText := g.AddText("x" P(16) " y" P(31) " w" (W - P(32)) " h" P(20) " +0x4000 Background" SlideMenu.C_PANEL, "")   ; SS_ENDELLIPSIS
        g.AddText("x0 y" (this.headH - 1) " w" W " h1 Background" SlideMenu.C_LINE)

        ; 动作项：圆角高亮底 + 图标 + 名称 + 说明
        this.items := []
        y := this.headH + this.pad
        for a in actions {
            it := {}
            bx := this.pad, bw := W - this.pad * 2
            it.bg := g.AddText("x" bx " y" y " w" bw " h" this.itemH " Hidden +0x4000000 Background" SlideMenu.C_HOT)  ; WS_CLIPSIBLINGS
            rgn := DllCall("CreateRoundRectRgn", "Int", 0, "Int", 0, "Int", bw + 1, "Int", this.itemH + 1, "Int", P(16), "Int", P(16), "Ptr")
            DllCall("SetWindowRgn", "Ptr", it.bg.Hwnd, "Ptr", rgn, "Int", 1)
            glyph := a.icon = "chat" ? Chr(0xE8BD) : a.icon = "work" ? Chr(0xE756) : a.icon
            g.SetFont("s" Round(13 * fk) " c" SlideMenu.C_ACCENT, glyph != a.icon ? "Segoe MDL2 Assets" : "Segoe UI Symbol")
            it.icon := g.AddText("x" (bx + P(10)) " y" (y + P(11)) " w" P(28) " h" P(30) " Center +0x200 Background" SlideMenu.C_PANEL, glyph)
            g.SetFont("s" Round(10 * fk) " c" SlideMenu.C_INK, "Microsoft YaHei UI")
            hasDesc := a.desc != ""
            it.name := g.AddText("x" (bx + P(46)) " y" (y + (hasDesc ? P(7) : P(15))) " w" (bw - P(56)) " h" P(22) " +0x4000 Background" SlideMenu.C_PANEL, a.name)
            g.SetFont("s" Round(8 * fk) " c" SlideMenu.C_SUB)
            it.desc := g.AddText("x" (bx + P(46)) " y" (y + P(28)) " w" (bw - P(56)) " h" P(17) " +0x4000 Background" SlideMenu.C_PANEL, a.desc)
            if !hasDesc
                it.desc.Visible := false
            this.items.Push(it)
            this.dim.Push(false)
            y += this.itemH
        }
        if !actions.Length {
            g.SetFont("s" Round(9 * fk) " c" SlideMenu.C_SUB, "Microsoft YaHei UI")
            g.AddText("x" P(16) " y" (y + P(16)) " w" (W - P(32)), "actions.ini 里还没有动作")
        }

        ; 底部提示
        fy := H - this.footH
        g.AddText("x0 y" fy " w" W " h1 Background" SlideMenu.C_LINE)
        g.SetFont("s" Round(8 * fk) " c" SlideMenu.C_SUB, "Microsoft YaHei UI")
        g.AddText("x" P(16) " y" (fy + P(9)) " w" P(180) " h" P(18) " Background" SlideMenu.C_PANEL, footerLeft)
        g.AddText("x" (W - P(196)) " y" (fy + P(9)) " w" P(180) " h" P(18) " Right Background" SlideMenu.C_PANEL, footerRight)

        ; 位置：光标右侧，第一项与光标同高；光标初始不在任何一项上（原地松开 = 取消）
        l := 0, t := 0, r := A_ScreenWidth, b := A_ScreenHeight
        loop MonitorGetCount() {
            MonitorGet(A_Index, &ml, &mt, &mr, &mb)
            if (mx >= ml && mx < mr && my >= mt && my < mb) {
                MonitorGetWorkArea(A_Index, &l, &t, &r, &b)
                break
            }
        }
        x := mx + P(16), y := my - this.headH - this.pad - this.itemH // 2
        if (x + W > r)
            x := mx - P(16) - W
        x := Max(l, Min(x, r - W)), y := Max(t, Min(y, b - H))
        this.gui := g
        Frameless.Apply(g.Hwnd)
        g.Show("NoActivate x" x " y" y " w" W " h" H)
        this.x := x, this.y := y
    }

    ; 返回鼠标所在项（0 = 无），并更新高亮
    Track(mx, my) {
        idx := 0
        rx := mx - this.x, ry := my - this.y - this.headH - this.pad
        if (rx >= this.pad && rx < this.W - this.pad && ry >= 0) {
            i := ry // this.itemH + 1
            if (i <= this.items.Length)
                idx := i
        }
        return this.SetHot(idx)
    }

    SetHot(idx) {
        if (idx != this.hot) {
            if this.hot
                this._Paint(this.hot, false)
            if idx
                this._Paint(idx, true)
            this.hot := idx
        }
        return idx
    }

    ; 键盘：上下方向键 / Tab 切换
    MoveHot(key) {
        n := this.items.Length
        if !n
            return 0
        if (key = "Down" || key = "Tab")
            return this.SetHot(Mod(this.hot, n) + 1)
        if (key = "Up" || key = "+Tab")
            return this.SetHot(this.hot <= 1 ? n : this.hot - 1)
        return this.hot
    }

    ; 选中文字的状态：n = 字数（-1 = 读取中）
    SetContext(n, preview := "", paths := "") {
        if (n < 0)
            return
        if paths {
            this.ctxLabel.Text := "已选中 " Files.Describe(paths)
            names := ""
            for p in paths
                names .= (names = "" ? "" : "、") Files.Name(p)
            this.ctxText.Text := SubStr(names, 1, 300)
            for i, a in this.acts
                if !Files.Accepts(a, paths) {
                    this.dim[i] := true
                    this._Paint(i, i = this.hot)
                }
        } else if (n > 0) {
            this.ctxLabel.Text := "已选中 " n " 字"
            this.ctxText.Text := RegExReplace(SubStr(preview, 1, 300), "\s+", " ")
        } else {
            this.ctxLabel.Text := "未检测到选中文字"
            this.ctxText.Text := "可以直接打开对话提问"
            for i, a in this.acts
                if a.needSelection {
                    this.dim[i] := true
                    this._Paint(i, i = this.hot)
                }
        }
    }

    _Paint(i, on) {
        it := this.items[i]
        bg := on ? SlideMenu.C_HOT : SlideMenu.C_PANEL
        it.bg.Visible := on
        it.icon.Opt("+Background" bg " c" (this.dim[i] ? SlideMenu.C_DIM : SlideMenu.C_ACCENT))
        it.name.Opt("+Background" bg " c" (this.dim[i] ? SlideMenu.C_DIM : SlideMenu.C_INK))
        it.desc.Opt("+Background" bg)
        for c in [it.icon, it.name, it.desc]
            c.Redraw()
    }

    Destroy() {
        if this.gui {
            Frameless.Remove(this.gui.Hwnd)
            this.gui.Destroy()
        }
        this.gui := ""
    }
}
