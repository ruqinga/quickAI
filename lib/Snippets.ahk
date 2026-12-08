; 缩写替换：打出缩写立即换成预设文字，全部在本机完成，不经过 AI。
; 规则文件是纯文本：一行 [;缩写] 开头，下面直到下一个缩写之前都是替换内容。
; 缩写必须以标点开头（; : / , .），避免正常打字时误触发。

class Snippets {
    static file := "", example := ""
    static enabled := true
    static excludeExe := []
    static items := Map()      ; 缩写 → 内容
    static stamp := ""
    static watcher := ""
    static condition := ""

    static Parse(text) {
        items := Map(), items.CaseSense := "On"
        cur := "", body := ""
        keep := () => (cur != "" ? items[cur] := RTrim(body, "`r`n") : 0)
        for line in StrSplit(text, "`n", "`r") {
            if RegExMatch(line, "^\[([;:/,.]\S{0,38})\]\s*$", &m) {
                keep()
                cur := m[1], body := ""
            } else if (cur != "")
                body .= line "`n"
        }
        keep()
        return items
    }

    ; 占位符：{date} {time} {datetime} {clipboard}
    static Expand(body) => FillTemplate(body, Map("date", FormatTime(, "yyyy-MM-dd"), "time", FormatTime(, "HH:mm")
        , "datetime", FormatTime(, "yyyy-MM-dd HH:mm"), "clipboard", InStr(body, "{clipboard}") ? A_Clipboard : ""))

    ; 启动或配置变化时调用；规则文件改动后几秒内自动重新读取
    static Start(enabled := true, excludeExe := []) {
        Snippets.enabled := enabled, Snippets.excludeExe := excludeExe
        if !Snippets.condition
            Snippets.condition := (*) => Snippets.Allowed()
        Snippets.Load()
        if !Snippets.watcher {
            Snippets.watcher := () => Snippets.Reload()
            SetTimer(Snippets.watcher, 3000)
        }
    }

    static EnsureFile() {
        if !FileExist(Snippets.file) && FileExist(Snippets.example)
            try FileCopy(Snippets.example, Snippets.file)
    }

    static Reload() {
        stamp := ""
        try stamp := FileGetTime(Snippets.file)
        if (stamp != Snippets.stamp)
            Snippets.Load()
    }

    static Load() {
        Snippets.EnsureFile()
        text := "", Snippets.stamp := ""
        try text := FileRead(Snippets.file, "UTF-8"), Snippets.stamp := FileGetTime(Snippets.file)
        next := Snippets.enabled ? Snippets.Parse(text) : Map()
        HotIf(Snippets.condition)
        for trigger in Snippets.items
            if !next.Has(trigger)
                try Hotstring(":*?C:" trigger, , "Off")
        for trigger, body in next
            try Hotstring(":*?C:" trigger, Snippets.Handler(body), "On")
        HotIf()
        Snippets.items := next
    }

    static Handler(body) => (*) => Snippets.Insert(Snippets.Expand(body))

    ; 单行短文字直接打出；多行或很长的用粘贴——逐键打换行在聊天软件里会变成“发送”
    static Insert(text) {
        if (!InStr(text, "`n") && StrLen(text) <= 60) {
            SendText(text)
            return
        }
        saved := ClipSave()
        if !IsObject(saved) || !ClipSet(text)
            return
        Send("^v")
        Sleep(300)   ; 等目标程序读完剪贴板再还原
        ClipSet(saved)
    }

    static Allowed() {
        if Snippets.excludeExe.Length {
            try {
                exe := StrLower(WinGetProcessName("A"))
                for e in Snippets.excludeExe
                    if (e = exe)
                        return false
            }
        }
        return !Snippets.ImeComposing()
    }

    ; 中文 / 日文 / 韩文输入法处于母语输入状态时不触发（按键还在输入法的候选框里）
    static ImeComposing() {
        hwnd := WinExist("A")
        if !hwnd
            return false
        ime := DllCall("imm32\ImmGetDefaultIMEWnd", "Ptr", hwnd, "Ptr")
        if !ime
            return false
        ask := cmd => DllCall("SendMessageTimeoutW", "Ptr", ime, "UInt", 0x283, "Ptr", cmd, "Ptr", 0   ; WM_IME_CONTROL
            , "UInt", 2, "UInt", 50, "UPtr*", &r := 0) ? r : 0
        return ask(0x005) && (ask(0x001) & 1)   ; 输入法开启，且是母语模式
    }
}
