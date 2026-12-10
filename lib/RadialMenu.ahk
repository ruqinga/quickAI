; Quicker 式轮盘菜单（Apple 风格）：以光标为圆心弹出，按方向选择，中心圈 = 取消
; 用 GDI+ 画在分层窗口（per-pixel alpha）上；不抢焦点
class RadialMenu {
    static token := 0
    static INK := 0xFF24252A, SUB := 0xFF8A8D95, ACCENT := 0xFF007AFF, DIM := 0xFFBCC0C7

    static Startup() {
        if RadialMenu.token
            return
        DllCall("LoadLibrary", "Str", "gdiplus", "Ptr")
        si := Buffer(24, 0), NumPut("UInt", 1, si)
        DllCall("gdiplus\GdiplusStartup", "UPtr*", &tk := 0, "Ptr", si, "Ptr", 0)
        RadialMenu.token := tk
    }

    ; actions: [{name, icon, desc, needSelection}]（最多 8 个）
    ; mode：hold（松开执行）/ click（单击执行）/ key（键盘：数字或方向键 + 回车）
    static silent := false      ; 只画不显示（导出图片用）
    static scale := 0           ; 非 0 = 指定缩放（导出高清图用）

    __New(actions, mx, my, mode := "hold") {
        this.mode := mode
        RadialMenu.Startup()
        EnablePerMonitorDpi()
        s := RadialMenu.scale ? RadialMenu.scale : DpiAt(mx, my) / 96
        this.s := s
        this.acts := []
        for a in actions
            if (A_Index <= 8)
                this.acts.Push(a)
        this.N := this.acts.Length <= 4 ? 4 : 8
        this.step := 360 / this.N
        this.R := 128 * s          ; 外半径
        this.r0 := 44 * s          ; 中心圈半径（取消区）
        this.size := Round(2 * (this.R + 18 * s))
        this.hot := 0
        this.ctxN := -1
        this.paths := ""
        this.dim := []
        loop this.acts.Length
            this.dim.Push(false)

        ; 位置：圆心对准光标，必要时整体推回工作区内
        l := 0, t := 0, r := A_ScreenWidth, b := A_ScreenHeight
        loop MonitorGetCount() {
            MonitorGet(A_Index, &ml, &mt, &mr, &mb)
            if (mx >= ml && mx < mr && my >= mt && my < mb) {
                MonitorGetWorkArea(A_Index, &l, &t, &r, &b)
                break
            }
        }
        x := Max(l, Min(mx - this.size // 2, r - this.size))
        y := Max(t, Min(my - this.size // 2, b - this.size))
        this.x := x, this.y := y
        this.cx := x + this.size / 2, this.cy := y + this.size / 2

        ; 画布：32 位 DIB + GDI+
        sz := this.size
        this.hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
        bi := Buffer(40, 0)
        NumPut("UInt", 40, bi, 0), NumPut("Int", sz, bi, 4), NumPut("Int", -sz, bi, 8)
        NumPut("UShort", 1, bi, 12), NumPut("UShort", 32, bi, 14)
        this.hbm := DllCall("CreateDIBSection", "Ptr", this.hdc, "Ptr", bi, "UInt", 0, "Ptr*", &bits := 0, "Ptr", 0, "UInt", 0, "Ptr")
        this.obm := DllCall("SelectObject", "Ptr", this.hdc, "Ptr", this.hbm, "Ptr")
        this.bits := bits
        DllCall("gdiplus\GdipCreateFromHDC", "Ptr", this.hdc, "Ptr*", &G := 0)
        this.G := G
        DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", G, "Int", 4)        ; AntiAlias
        DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", G, "Int", 4)    ; AntiAliasGridFit（透明底不能用 ClearType）
        DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Microsoft YaHei UI", "Ptr", 0, "Ptr*", &ff := 0)
        DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI Symbol", "Ptr", 0, "Ptr*", &fs := 0)
        this.ffText := ff, this.ffSym := fs ? fs : ff
        DllCall("gdiplus\GdipCreateStringFormat", "Int", 0, "Int", 0, "Ptr*", &sf := 0)
        DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", sf, "Int", 1)
        DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", sf, "Int", 1)
        DllCall("gdiplus\GdipSetStringFormatTrimming", "Ptr", sf, "Int", 3)  ; EllipsisCharacter
        this.sf := sf

        ; WS_EX_LAYERED | WS_EX_NOACTIVATE
        if RadialMenu.silent {
            this.gui := ""
            this._Render()
            return
        }
        g := Gui("-Caption +E0x80000 +E0x08000000 +AlwaysOnTop +ToolWindow -DPIScale")
        g.Show("NA x" x " y" y " w" sz " h" sz)
        this.gui := g
        this._Render()
        for a in [70, 150, 255] {   ; 淡入
            this._Push(a)
            Sleep(10)
        }
    }

    ; 把当前画面存成带透明度的 PNG（不需要显示窗口）
    SavePng(path) {
        sz := this.size
        DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", sz, "Int", sz, "Int", sz * 4, "Int", 0xE200B, "Ptr", this.bits, "Ptr*", &bmp := 0)   ; 32bppPARGB
        clsid := Buffer(16)
        DllCall("ole32\CLSIDFromString", "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", clsid)
        ok := DllCall("gdiplus\GdipSaveImageToFile", "Ptr", bmp, "WStr", path, "Ptr", clsid, "Ptr", 0) = 0
        DllCall("gdiplus\GdipDisposeImage", "Ptr", bmp)
        return ok
    }

    ; 返回当前方向对应的动作序号（0 = 中心圈/空位），并更新高亮
    Track(mx, my) {
        dx := mx - this.cx, dy := my - this.cy
        idx := 0
        if (Sqrt(dx * dx + dy * dy) > this.r0) {
            ang := DllCall("msvcrt\atan2", "Double", dy, "Double", dx, "Double") * 57.29577951
            a := Mod(ang + 90 + this.step / 2 + 720, 360)
            i := Floor(a / this.step) + 1
            if (i <= this.acts.Length)
                idx := i
        }
        this.SetHot(idx)
        return idx
    }

    SetHot(idx) {
        if (idx != this.hot) {
            this.hot := idx
            this._Render()
            this._Push(255)
        }
        return idx
    }

    ; 键盘选择：方向键跳到对应方位的格子，Tab / Shift+Tab 依次切换
    MoveHot(key) {
        n := this.acts.Length
        if !n
            return 0
        dirs := this.N = 4 ? Map("Up", 1, "Right", 2, "Down", 3, "Left", 4) : Map("Up", 1, "Right", 3, "Down", 5, "Left", 7)
        if dirs.Has(key) {
            i := dirs[key]
            return i <= n ? this.SetHot(i) : this.hot
        }
        if (key = "Tab")
            return this.SetHot(Mod(this.hot, n) + 1)
        if (key = "+Tab")
            return this.SetHot(this.hot <= 1 ? n : this.hot - 1)
        return this.hot
    }

    ; n = 选中字数（-1 = 读取中）；paths = 选中的是文件时的路径
    SetContext(n, preview := "", paths := "") {
        this.ctxN := n
        this.paths := paths
        if paths {
            for i, a in this.acts
                this.dim[i] := !Files.Accepts(a, paths)
        } else if (n = 0)
            for i, a in this.acts
                this.dim[i] := a.needSelection
        this._Render()
        this._Push(255)
    }

    _Render() {
        G := this.G, s := this.s, c := this.size / 2, R := this.R, r0 := this.r0
        DllCall("gdiplus\GdipGraphicsClear", "Ptr", G, "UInt", 0)
        ; 柔和阴影
        loop 8 {
            rr := R + A_Index * 1.6 * s
            this._Ellipse(c, c + 3 * s, rr, (9 - A_Index) << 24)
        }
        ; 圆盘
        this._Ellipse(c, c, R, 0xFFFBFBFD)
        this._Ring(c, c, R, 0x16000000)
        ; 高亮扇区
        if this.hot {
            start := -90 + (this.hot - 1) * this.step - this.step / 2
            DllCall("gdiplus\GdipCreateSolidFill", "UInt", 0x1C007AFF, "Ptr*", &br := 0)
            DllCall("gdiplus\GdipFillPie", "Ptr", G, "Ptr", br, "Float", c - R + 3 * s, "Float", c - R + 3 * s
                , "Float", 2 * R - 6 * s, "Float", 2 * R - 6 * s, "Float", start, "Float", this.step)
            DllCall("gdiplus\GdipDeleteBrush", "Ptr", br)
        }
        ; 分隔线
        DllCall("gdiplus\GdipCreatePen1", "UInt", 0x12000000, "Float", 1 * s, "Int", 2, "Ptr*", &pen := 0)
        loop this.N {
            a := (-90 + (A_Index - 1) * this.step - this.step / 2) * 0.01745329
            DllCall("gdiplus\GdipDrawLine", "Ptr", G, "Ptr", pen
                , "Float", c + Cos(a) * (r0 + 8 * s), "Float", c + Sin(a) * (r0 + 8 * s)
                , "Float", c + Cos(a) * (R - 14 * s), "Float", c + Sin(a) * (R - 14 * s))
        }
        DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
        ; 中心圈
        this._Ellipse(c, c, r0, 0xFFFFFFFF)
        this._Ring(c, c, r0, 0x14000000)

        ; 各动作：图标 + 名称
        Lr := (R + r0) / 2 + 4 * s
        tw := Min(2 * Lr * Sin(this.step / 2 * 0.01745329) * 1.05, 104 * s)
        for i, a in this.acts {
            ang := (-90 + (i - 1) * this.step) * 0.01745329
            lx := c + Cos(ang) * Lr, ly := c + Sin(ang) * Lr
            hot := (i = this.hot)
            col := this.dim[i] ? RadialMenu.DIM : (hot ? RadialMenu.ACCENT : RadialMenu.INK)
            icol := this.dim[i] ? RadialMenu.DIM : RadialMenu.ACCENT
            fam := (Ord(a.icon) >= 0x2E80) ? this.ffText : this.ffSym
            if (a.type = "dictionary")
                this._DictionaryLogo(lx, ly - 15 * s, 24 * s, icol)
            else if (a.icon = "chat" || a.icon = "work")
                this._LineIcon(a.icon, lx, ly - 15 * s, 24 * s, icol)
            else
                this._Text(a.icon, fam, 21 * s, false, lx - 20 * s, ly - 28 * s, 40 * s, 28 * s, icol)
            if (this.mode = "key")   ; 键盘模式：显示数字键
                this._Text(String(i), this.ffText, 9.5 * s, true, lx + 13 * s, ly - 32 * s, 14 * s, 14 * s, RadialMenu.SUB)
            this._Text(a.name, this.ffText, (this.N = 8 ? 10.5 : 12) * s, hot, lx - tw / 2, ly, tw, 34 * s, col)
        }

        ; 中心文字
        w := 2 * r0 - 12 * s
        if this.hot {
            a := this.acts[this.hot]
            if this.dim[this.hot] {
                this._Text(this.paths ? "处理不了" : "需要先", this.ffText, 10 * s, false, c - w / 2, c - 17 * s, w, 16 * s, RadialMenu.SUB)
                this._Text(this.paths ? "这类内容" : "选中文字", this.ffText, 10 * s, false, c - w / 2, c + 1 * s, w, 16 * s, RadialMenu.SUB)
            } else {
                tip := this.mode = "key" ? "回车执行" : this.mode = "click" ? "单击执行" : "松开执行"
                this._Text(tip, this.ffText, 10 * s, false, c - w / 2, c - 9 * s, w, 18 * s, RadialMenu.ACCENT)
            }
        } else {
            ; 空闲：Orbit Q 标志 + 选区状态
            this._Logo(c, c - 19 * s, 26 * s)
            if (this.ctxN < 0) {
                this._Text("读取中…", this.ffText, 10 * s, false, c - w / 2, c - 2 * s, w, 18 * s, RadialMenu.SUB)
            } else if this.paths {
                this._Text(Files.Describe(this.paths), this.ffText, 10 * s, true, c - w / 2, c - 4 * s, w, 18 * s, RadialMenu.INK)
                this._Text("已选中", this.ffText, 9 * s, false, c - w / 2, c + 12 * s, w, 14 * s, RadialMenu.SUB)
            } else if (this.ctxN = 0) {
                this._Text("未选中文字", this.ffText, 9.5 * s, false, c - w / 2, c - 2 * s, w, 18 * s, RadialMenu.SUB)
            } else {
                this._Text((this.ctxN > 9999 ? "9999+" : this.ctxN) " 字", this.ffText, 11 * s, true, c - w / 2, c - 4 * s, w, 18 * s, RadialMenu.INK)
                this._Text("已选中", this.ffText, 9 * s, false, c - w / 2, c + 12 * s, w, 14 * s, RadialMenu.SUB)
            }
        }
    }

    ; quickAI 标志（viewBox 96：圆环 + 尾巴 + 中心实心点），中心 (cx, cy)，边长 size
    _DictionaryLogo(cx, cy, size, argb) {
        k := size / 24
        DllCall("gdiplus\GdipCreatePen1", "UInt", argb, "Float", 1.6 * k, "Int", 2, "Ptr*", &pen := 0)
        points := [[-10,-8,0,-6],[0,-6,10,-8],[10,-8,10,8],[10,8,0,10],[0,10,-10,8],[-10,8,-10,-8],[0,-6,0,10],[-7,-2,-3,-1],[3,-1,7,-2],[-7,3,-3,4],[3,4,7,3]]
        for v in points
            DllCall("gdiplus\GdipDrawLine", "Ptr", this.G, "Ptr", pen, "Float", cx+v[1]*k, "Float", cy+v[2]*k, "Float", cx+v[3]*k, "Float", cy+v[4]*k)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
    }

    ; 线条图标：chat = 对话气泡，work = 带提示符的终端窗口（坐标以 24 为边长的方框中心为原点）
    _LineIcon(kind, cx, cy, size, argb) {
        k := size / 24
        DllCall("gdiplus\GdipCreatePen1", "UInt", argb, "Float", 1.6 * k, "Int", 2, "Ptr*", &pen := 0)
        DllCall("gdiplus\GdipSetPenStartCap", "Ptr", pen, "Int", 2)
        DllCall("gdiplus\GdipSetPenEndCap", "Ptr", pen, "Int", 2)
        if (kind = "chat")
            lines := [[-10,-8,10,-8],[10,-8,10,4],[10,4,0,4],[0,4,-5,9],[-5,9,-5,4],[-5,4,-10,4],[-10,4,-10,-8],[-5,-3,5,-3],[-5,0,2,0]]
        else
            lines := [[-10,-7,10,-7],[10,-7,10,8],[10,8,-10,8],[-10,8,-10,-7],[-6,-2,-2,1],[-2,1,-6,4],[1,4,6,4]]
        for v in lines
            DllCall("gdiplus\GdipDrawLine", "Ptr", this.G, "Ptr", pen, "Float", cx+v[1]*k, "Float", cy+v[2]*k, "Float", cx+v[3]*k, "Float", cy+v[4]*k)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
    }

    _Logo(cx, cy, size, argb := 0xFF6955DB) {
        G := this.G, k := size / 96, ox := cx - size / 2, oy := cy - size / 2
        DllCall("gdiplus\GdipCreatePen1", "UInt", argb, "Float", 6 * k, "Int", 2, "Ptr*", &pen := 0)
        DllCall("gdiplus\GdipSetPenStartCap", "Ptr", pen, "Int", 2)
        DllCall("gdiplus\GdipSetPenEndCap", "Ptr", pen, "Int", 2)
        DllCall("gdiplus\GdipDrawEllipse", "Ptr", G, "Ptr", pen, "Float", ox + 22 * k, "Float", oy + 22 * k, "Float", 50 * k, "Float", 50 * k)
        DllCall("gdiplus\GdipDrawLine", "Ptr", G, "Ptr", pen, "Float", ox + 61 * k, "Float", oy + 65 * k, "Float", ox + 74 * k, "Float", oy + 78 * k)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
        this._Ellipse(ox + 47 * k, oy + 47 * k, 8 * k, argb)   ; 01 方案：圆点居中
    }

    _Ellipse(cx, cy, r, argb) {
        DllCall("gdiplus\GdipCreateSolidFill", "UInt", argb, "Ptr*", &br := 0)
        DllCall("gdiplus\GdipFillEllipse", "Ptr", this.G, "Ptr", br, "Float", cx - r, "Float", cy - r, "Float", 2 * r, "Float", 2 * r)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", br)
    }

    _Ring(cx, cy, r, argb) {
        DllCall("gdiplus\GdipCreatePen1", "UInt", argb, "Float", 1 * this.s, "Int", 2, "Ptr*", &pen := 0)
        DllCall("gdiplus\GdipDrawEllipse", "Ptr", this.G, "Ptr", pen, "Float", cx - r, "Float", cy - r, "Float", 2 * r, "Float", 2 * r)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
    }

    _Text(str, family, px, bold, x, y, w, h, argb) {
        DllCall("gdiplus\GdipCreateFont", "Ptr", family, "Float", px, "Int", bold ? 1 : 0, "Int", 2, "Ptr*", &font := 0)
        DllCall("gdiplus\GdipCreateSolidFill", "UInt", argb, "Ptr*", &br := 0)
        rc := Buffer(16)
        NumPut("Float", x, "Float", y, "Float", w, "Float", h, rc)
        DllCall("gdiplus\GdipDrawString", "Ptr", this.G, "WStr", str, "Int", -1, "Ptr", font, "Ptr", rc, "Ptr", this.sf, "Ptr", br)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", br)
        DllCall("gdiplus\GdipDeleteFont", "Ptr", font)
    }

    _Push(alpha) {
        if !this.gui
            return
        pt := Buffer(8), NumPut("Int", this.x, "Int", this.y, pt)
        sz := Buffer(8), NumPut("Int", this.size, "Int", this.size, sz)
        src := Buffer(8, 0)
        ; BLENDFUNCTION {AC_SRC_OVER, 0, alpha, AC_SRC_ALPHA}
        DllCall("UpdateLayeredWindow", "Ptr", this.gui.Hwnd, "Ptr", 0, "Ptr", pt, "Ptr", sz, "Ptr", this.hdc
            , "Ptr", src, "UInt", 0, "UInt*", (alpha << 16) | 0x01000000, "UInt", 2)
    }

    Destroy() {
        if !this.gui
            return
        this.gui.Destroy()
        this.gui := ""
        DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", this.sf)
        DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", this.ffText)
        if (this.ffSym != this.ffText)
            DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", this.ffSym)
        DllCall("gdiplus\GdipDeleteGraphics", "Ptr", this.G)
        DllCall("SelectObject", "Ptr", this.hdc, "Ptr", this.obm)
        DllCall("DeleteObject", "Ptr", this.hbm)
        DllCall("DeleteDC", "Ptr", this.hdc)
    }
}
