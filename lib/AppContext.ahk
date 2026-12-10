; Work with AI 的默认上下文：识别触发时正在用的软件，以及它打开的文件 / 页面，告诉 AI“这个”指什么。
; 只用窗口标题、进程名和 Office / 资源管理器的对象接口；读不到就只给软件名和标题。
class AppContext {
    ; 返回一段描述（没有可用信息时返回空串）
    static probe := ""   ; 测试用：替换读取窗口信息的函数，返回 [进程名, 标题]

    static Describe(hwnd) {
        if !hwnd
            return ""
        exe := "", title := ""
        if AppContext.probe {
            info := (AppContext.probe)(hwnd)
            exe := info[1], title := info[2]
        } else {
            try exe := StrLower(WinGetProcessName("ahk_id " hwnd))
            try title := WinGetTitle("ahk_id " hwnd)
        }
        if (exe = "")
            return ""
        title := Trim(title)
        switch exe {
            case "powerpnt.exe":
                return AppContext._Office("PowerPoint", "PowerPoint.Application", title
                    , app => app.ActivePresentation.FullName
                    , app => "当前在第 " app.ActiveWindow.View.Slide.SlideIndex " 页"
                    , "这份演示文稿")
            case "winword.exe":
                return AppContext._Office("Word", "Word.Application", title
                    , app => app.ActiveDocument.FullName, 0, "这份文档")
            case "excel.exe":
                return AppContext._Office("Excel", "Excel.Application", title
                    , app => app.ActiveWorkbook.FullName
                    , app => "当前工作表：" app.ActiveSheet.Name
                    , "这个工作簿")
            case "zotero.exe":
                return "所在软件：Zotero（文献管理）`n窗口标题：" title "`n"
                    . "默认讨论我在 Zotero 里正在看的论文 / 条目；标题就是它的题目。需要原文时，在 Zotero 的附件目录里按题目找 PDF 再读。"
                    . (title = "" || title = "Zotero" ? "（标题里没有题目，请先问我是哪一篇。）" : "")
            case "chrome.exe", "msedge.exe", "firefox.exe", "brave.exe", "vivaldi.exe", "opera.exe":
                return "所在软件：浏览器（" RegExReplace(exe, "\.exe$") "）`n页面标题：" RegExReplace(title, " [-–—] [^-–—]*$") "`n"
                    . "默认讨论我正在看的这个页面。"
            case "explorer.exe":
                path := AppContext._ExplorerPath(hwnd)
                return "所在软件：资源管理器`n" (path != "" ? "当前文件夹：" path "`n默认讨论这个文件夹里的内容。" : "窗口标题：" title)
            case "acrobat.exe", "acrord32.exe", "sumatrapdf.exe", "foxitpdfreader.exe", "foxitreader.exe":
                return "所在软件：PDF 阅读器`n窗口标题：" title "`n默认讨论我正在看的这份 PDF（标题通常是文件名）。"
            case "code.exe", "cursor.exe", "notepad++.exe", "notepad.exe":
                return "所在软件：" RegExReplace(exe, "\.exe$") "`n窗口标题：" title "`n默认讨论我正在编辑的这个文件 / 项目。"
        }
        return "所在软件：" RegExReplace(exe, "\.exe$") (title != "" ? "`n窗口标题：" title : "")
    }

    static _Office(name, progId, title, pathFn, extraFn, what) {
        path := "", extra := ""
        try {
            app := ComObjActive(progId)
            path := pathFn(app)
            if extraFn
                extra := extraFn(app)
        }
        s := "所在软件：" name "`n"
        if (path != "")
            s .= "打开的文件：" path "`n"
        else
            s .= "窗口标题：" title "`n"
        if (extra != "")
            s .= extra "`n"
        return s "默认讨论" what "（我说的“这个”“这页”都指它）；需要内容时先读取该文件再回答。"
    }

    static _ExplorerPath(hwnd) {
        try {
            for w in ComObject("Shell.Application").Windows
                if (w.HWND = hwnd)
                    return w.Document.Folder.Self.Path
        }
        return ""
    }
}
