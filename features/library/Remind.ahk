; 待办到点提醒：每分钟看一次，到了时间的待办在屏幕角落弹一条 Windows 通知（不抢焦点、自己消失）。
; 提醒过的写进记录的 reminded，重启后不会重复提醒；错过的（电脑关着）下次启动时补一条。
; 待办 = 有 due（到期时间）且没有 done（完成日）的记录。

class LibraryRemind {
    static started := false
    static notify := ""        ; 测试时替换：收到 (标题, 正文)
    ; 定时器不能直接用类方法（缺 this 参数）；两个定时器要用两个对象，否则后一个会覆盖前一个
    static every := (*) => LibraryRemind.Tick()
    static first := (*) => LibraryRemind.Tick()

    static Start() {
        if LibraryRemind.started
            return
        LibraryRemind.started := true
        SetTimer(LibraryRemind.every, 60000)
        SetTimer(LibraryRemind.first, -3000)   ; 启动后马上看一次
    }

    static Tick(*) {
        if !Library.On()
            return
        due := []
        for note in Library.All() {
            if (note.due = "" || note.done != "" || note.reminded != "")
                continue
            at := Library.DueAt(note)
            if (at != "" && at <= A_Now)
                due.Push(note)
        }
        if !due.Length
            return
        lines := ""
        for note in due {
            note.reminded := FormatTime(, "yyyy-MM-dd HH:mm")
            try Library.Write(note)
            lines .= (lines = "" ? "" : "`n") note.title "（" note.due "）"
        }
        LibraryRemind.Show(due.Length = 1 ? "quickAI 提醒" : "quickAI 提醒：" due.Length " 件事到点了", lines)
    }

    static Show(title, text) {
        if LibraryRemind.notify {
            fn := LibraryRemind.notify
            fn(title, text)
            return
        }
        TrayTip(text, title)
    }
}
