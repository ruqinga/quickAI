; 框选截图：全屏半透明遮罩，按住左键拖出矩形（选区内透亮），松开即截取；Esc / 右键取消
; ScreenSnip.Capture() → { b64, w, h }（PNG 的 base64），取消或失败返回 ""
class ScreenSnip {
    static tmpDir := A_Temp

    static Capture() {
        vx := SysGet(76), vy := SysGet(77), vw := SysGet(78), vh := SysGet(79)   ; 虚拟屏幕（所有显示器）
        g := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale")
        g.BackColor := "000000"
        g.Show("x" vx " y" vy " w" vw " h" vh)
        try WinActivate(g)   ; 抢到焦点，Esc 才不会落到别的程序里
        WinSetTransparent(110, g)
        hwnd := g.Hwnd
        cross := DllCall("LoadCursor", "Ptr", 0, "Ptr", 32515, "Ptr")   ; IDC_CROSS
        onCur := (wp, lp, msg, h) => (h = hwnd ? (DllCall("SetCursor", "Ptr", cross), 1) : "")
        OnMessage(0x20, onCur)   ; WM_SETCURSOR
        DllCall("SetCursor", "Ptr", cross)
        tip := "拖动鼠标框选要翻译的区域 · Esc 取消"
        ToolTip(tip)

        x1 := y1 := x2 := y2 := 0, ok := false
        ; 等待按下左键
        loop {
            if (GetKeyState("Escape", "P") || GetKeyState("RButton", "P"))
                break
            if GetKeyState("LButton", "P") {
                MouseGetPos(&x1, &y1)
                ok := true
                break
            }
            MouseGetPos(&mx, &my)
            ToolTip(tip, mx + 18, my + 18)
            Sleep(10)
        }
        ; 拖动：选区挖空（看得到真实屏幕）
        if ok {
            ToolTip()
            loop {
                if (GetKeyState("Escape", "P") || GetKeyState("RButton", "P")) {
                    ok := false
                    break
                }
                MouseGetPos(&x2, &y2)
                l := Min(x1, x2) - vx, t := Min(y1, y2) - vy, r := Max(x1, x2) - vx + 1, b := Max(y1, y2) - vy + 1
                try WinSetRegion("0-0 " vw "-0 " vw "-" vh " 0-" vh " 0-0 " l "-" t " " r "-" t " " r "-" b " " l "-" b " " l "-" t, g)
                if !GetKeyState("LButton", "P")
                    break
                Sleep(10)
            }
        }
        OnMessage(0x20, onCur, 0)
        ToolTip()
        g.Destroy()
        KeyWait("Escape"), KeyWait("RButton")
        if !ok
            return ""
        l := Min(x1, x2), t := Min(y1, y2), w := Abs(x2 - x1) + 1, h := Abs(y2 - y1) + 1
        if (w < 6 || h < 6)
            return ""
        Sleep(80)   ; 等遮罩从屏幕上消失
        return ScreenSnip._Grab(l, t, w, h)
    }

    ; 截取屏幕区域 → PNG → base64
    static _Grab(x, y, w, h) {
        hdcScr := DllCall("GetDC", "Ptr", 0, "Ptr")
        hdc := DllCall("CreateCompatibleDC", "Ptr", hdcScr, "Ptr")
        hbm := DllCall("CreateCompatibleBitmap", "Ptr", hdcScr, "Int", w, "Int", h, "Ptr")
        old := DllCall("SelectObject", "Ptr", hdc, "Ptr", hbm, "Ptr")
        DllCall("BitBlt", "Ptr", hdc, "Int", 0, "Int", 0, "Int", w, "Int", h, "Ptr", hdcScr, "Int", x, "Int", y, "UInt", 0x40CC0020)   ; SRCCOPY|CAPTUREBLT
        DllCall("SelectObject", "Ptr", hdc, "Ptr", old)
        DllCall("DeleteDC", "Ptr", hdc)
        DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdcScr)

        file := ScreenSnip.tmpDir "\snip_" A_TickCount ".png"
        saved := false
        DllCall("LoadLibrary", "Str", "gdiplus", "Ptr")
        si := Buffer(24, 0), NumPut("UInt", 1, si)
        if (DllCall("gdiplus\GdiplusStartup", "UPtr*", &token := 0, "Ptr", si, "Ptr", 0) = 0) {
            if (DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "Ptr", hbm, "Ptr", 0, "Ptr*", &bmp := 0) = 0) {
                clsid := Buffer(16)
                DllCall("ole32\CLSIDFromString", "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", clsid)   ; PNG 编码器
                saved := DllCall("gdiplus\GdipSaveImageToFile", "Ptr", bmp, "WStr", file, "Ptr", clsid, "Ptr", 0) = 0
                DllCall("gdiplus\GdipDisposeImage", "Ptr", bmp)
            }
            DllCall("gdiplus\GdiplusShutdown", "UPtr", token)
        }
        DllCall("DeleteObject", "Ptr", hbm)
        if !saved
            return ""
        data := FileRead(file, "RAW")
        try FileDelete(file)
        return { b64: ScreenSnip.Base64(data), w: w, h: h, bytes: data.Size }
    }

    static Base64(buf) {
        flags := 0x40000001   ; CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF
        DllCall("crypt32\CryptBinaryToStringW", "Ptr", buf, "UInt", buf.Size, "UInt", flags, "Ptr", 0, "UInt*", &n := 0)
        out := Buffer(n * 2)
        DllCall("crypt32\CryptBinaryToStringW", "Ptr", buf, "UInt", buf.Size, "UInt", flags, "Ptr", out, "UInt*", &n)
        return StrGet(out, n, "UTF-16")
    }
}
