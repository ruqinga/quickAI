; 工作窗口的“备忘录”页：列表、搜索、单条详情、删除、存放位置。页面：ui\library-page.js

class LibraryPage {
    static confirm := (text) => MsgBox(text, "quickAI 备忘录", "YesNo Icon! Default2") = "Yes"   ; 测试时替换
    static pickDir := (start, title) => DirSelect("*" start, 3, title)                         ; 测试时替换

    static Find(id) {
        for note in Library.All()
            if (note.id = id)
                return note
        return ""
    }

    ; 有记录进来的日子（日历按它筛）：建立、更新，以及每条来源的日期
    static Days(note) {
        seen := Map(), days := []
        add := d => (d != "" && !seen.Has(d)) ? (seen[d] := true, days.Push(d)) : 0
        add(note.created), add(note.updated)
        pos := 1
        while (pos := RegExMatch(note.sources, "m)^- (\d{4}-\d{2}-\d{2})", &found, pos)) {
            add(found[1])
            pos += found.Len
        }
        return days
    }

    ; 有搜索词按相关度，否则最近更新的在前
    static List(query) {
        notes := []
        if (query != "")
            notes := LibrarySearch.Search(query, 200, 1)
        else
            for note in Library.All() {
                at := notes.Length + 1
                for i, other in notes
                    if (StrCompare(note.updated "|" note.id, other.updated "|" other.id) > 0) {
                        at := i
                        break
                    }
                notes.InsertAt(at, note)
            }
        out := []
        for n in notes
            out.Push(Map("id", n.id, "title", n.title, "updated", n.updated, "tags", n.tags
                , "summary", SubStr(n.summary, 1, 120), "days", LibraryPage.Days(n)))
        return out
    }

    ; 改存放位置：写进 actions.ini 后立即生效。已有的记录和图片不搬动
    static SetDir(win, key, value) {
        app := win.app.HasOwnProp("root") ? win.app.root : win.app
        try app.WriteConfig(Map(key, value))
        catch as e {
            MsgBox("无法保存设置：" e.Message, "quickAI 备忘录")
            return
        }
        app.LoadConfig(false)
    }

    static OnMessage(win, m) {
        switch m["type"] {
            case "libList":
            case "libGet":
                if (n := LibraryPage.Find(m.Get("id", "")))
                    win.Post(Map("type", "libNote", "id", n.id, "title", n.title, "summary", n.summary, "tags", n.tags
                        , "updated", n.updated, "sources", ConfirmWindow.Sources(n.sources), "history", n.history, "related", n.related))
                return true
            case "libFile":
                if (n := LibraryPage.Find(m.Get("id", "")))
                    Run('notepad.exe "' n.path '"')
                return true
            case "libFolder":
                LibraryFeature.OpenFolder()
                return true
            case "libDelete":
                ask := LibraryPage.confirm
                win.gui.Opt("+OwnDialogs")
                if ((n := LibraryPage.Find(m.Get("id", ""))) && ask("删除记录「" n.title "」？`n文件会移到回收站。"))
                    try FileRecycle(n.path)
            case "libPickDir":
                images := m.Get("which", "") = "images"
                pick := LibraryPage.pickDir
                win.gui.Opt("+OwnDialogs")
                chosen := pick(images && Library.imageDir != "" ? Library.ImageFolder() : Library.dir
                    , images ? "选择图片存放的文件夹" : "选择备忘录记录的文件夹")
                if (chosen != "")
                    LibraryPage.SetDir(win, images ? "LibraryImageDir" : "LibraryDir", chosen)
            case "libResetDir":   ; 记录：回到默认位置；图片：不再留图
                LibraryPage.SetDir(win, m.Get("which", "") = "images" ? "LibraryImageDir" : "LibraryDir", "")
            default:
                return false
        }
        query := Trim(m.Get("q", ""))
        win.Post(Map("type", "libList", "list", LibraryPage.List(query), "q", query, "on", Library.On() ? 1 : 0, "dir", Library.dir
            , "imageDir", Library.imageDir = "" ? "" : Library.ImageFolder()))
        return true
    }
}

Panels.Add(LibraryPage)
