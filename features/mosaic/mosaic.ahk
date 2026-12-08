; 打码功能：打码窗口（ui\mosaic.html），以及聊天窗口里“打码”按钮的接入。

; 截图发出去之前涂掉不想给 AI 看的地方。确认后调用 done(b64)；直接关掉 = 放弃这张图
class MosaicWindow extends WebWindow {
    __New(shot, mx, my, done, okLabel := "完成") {
        this.done := done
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
        this.Close()
        if (b64 != "")
            done(b64)
    }
}

class MosaicChat {
    static OnMessage(win, m) {
        if (m["type"] != "mosaic")
            return false
        if win.pendingShot {
            b := win.pendingShot.b64
            size := MosaicChat.PngSize(b)
            MosaicWindow({b64: b, w: size.w, h: size.h}, win.mx, win.my
                , (out) => win.SetShot({b64: out, bytes: StrLen(out) * 3 // 4}), "用这张")
        }
        return true
    }

    ; 宽高在 PNG 文件头里
    static PngSize(b64) {
        DllCall("crypt32\CryptStringToBinaryW", "Str", b64, "UInt", 0, "UInt", 1, "Ptr", 0, "UInt*", &n := 0, "Ptr", 0, "Ptr", 0)
        head := Buffer(Max(n, 24), 0)
        DllCall("crypt32\CryptStringToBinaryW", "Str", b64, "UInt", 0, "UInt", 1, "Ptr", head, "UInt*", &n, "Ptr", 0, "Ptr", 0)
        big := (off) => (NumGet(head, off, "UChar") << 24) | (NumGet(head, off + 1, "UChar") << 16)
            | (NumGet(head, off + 2, "UChar") << 8) | NumGet(head, off + 3, "UChar")
        return {w: big(16), h: big(20)}
    }
}

ChatPlugins.Add(MosaicChat)
