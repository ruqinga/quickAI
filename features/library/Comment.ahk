; 记下一条后的提示：小窗在鼠标旁，点一下就能给这条加备注。
; 不抢焦点、不点就自己消失；点开后输入备注，Enter 保存，Esc 或点别处取消。

class CommentToast {
    static gui := ""
    static closer := (*) => CommentToast.Close()    ; 定时器不能直接用类方法（缺 this 参数）
    static watcher := (*) => CommentToast.Watch()

    static Close(*) {
        SetTimer(CommentToast.closer, 0)
        SetTimer(CommentToast.watcher, 0)
        if CommentToast.gui
            try CommentToast.gui.Destroy()
        CommentToast.gui := ""
    }

    ; 点开输入框后，点了别处（窗口失去焦点）就收起
    static Watch(*) {
        g := CommentToast.gui
        if (!g || !WinExist("ahk_id " g.Hwnd))
            return CommentToast.Close()
        if !WinActive("ahk_id " g.Hwnd)
            CommentToast.Close()
    }

    static Show(text, path, ms := 8000) {
        CommentToast.Close()
        g := Gui("+AlwaysOnTop -Caption +ToolWindow +Border")
        g.BackColor := "FFFFFF"
        g.MarginX := 14, g.MarginY := 10
        g.SetFont("s10 c1D1D1F", "Microsoft YaHei UI")
        label := g.Add("Text", "w300", text)
        hint := g.Add("Text", "w300 c007AFF", "点这里加备注")
        MouseGetPos(&mx, &my)
        g.Show("NoActivate AutoSize x" (mx + 16) " y" (my + 16))
        CommentToast.Clamp(g)
        CommentToast.gui := g
        expand := (*) => CommentToast.Expand(g, hint, path)
        label.OnEvent("Click", expand), hint.OnEvent("Click", expand)
        g.OnEvent("Escape", CommentToast.closer)
        SetTimer(CommentToast.closer, -ms)
    }

    static Expand(g, hint, path) {
        SetTimer(CommentToast.closer, 0)
        hint.Visible := false
        box := g.Add("Edit", "w300 r1 y+8", "")
        save := g.Add("Button", "Default w300 y+6", "保存备注（Enter）")
        save.OnEvent("Click", (*) => CommentToast.Save(g, box, path))
        g.Show("AutoSize")
        CommentToast.Clamp(g)
        WinActivate("ahk_id " g.Hwnd)
        box.Focus()
        SetTimer(CommentToast.watcher, 500)
    }

    static Save(g, box, path) {
        text := Trim(box.Value, " `t`r`n")
        CommentToast.Close()
        if (text = "")
            return
        try {
            Library.AddComment(path, text)
            Keeper.Say("✓ 备注已加")
        } catch as e
            Keeper.Say("没能加备注：" e.Message)
    }

    ; 别超出屏幕
    static Clamp(g) {
        WinGetPos(&x, &y, &w, &h, "ahk_id " g.Hwnd)
        MonitorGetWorkArea(MonitorGetPrimary(), &l, &t, &r, &b)
        nx := Min(Max(x, l), r - w), ny := Min(Max(y, t), b - h)
        if (nx != x || ny != y)
            g.Move(nx, ny)
    }
}
