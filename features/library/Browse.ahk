; 在界面里查看资料库：列表、搜索、单条详情。页面：ui\library-page.js

class LibraryPage {
    static confirm := (text) => MsgBox(text, "quickAI 资料库", "YesNo Icon! Default2") = "Yes"   ; 测试时替换

    static Find(id) {
        for note in Library.All()
            if (note.id = id)
                return note
        return ""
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
            out.Push(Map("id", n.id, "title", n.title, "updated", n.updated, "tags", n.tags, "summary", SubStr(n.summary, 1, 120)))
        return out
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
                if ((n := LibraryPage.Find(m.Get("id", ""))) && ask("删除记录「" n.title "」？`n文件会移到回收站。"))
                    try FileRecycle(n.path)
            default:
                return false
        }
        query := Trim(m.Get("q", ""))
        win.Post(Map("type", "libList", "list", LibraryPage.List(query), "q", query, "on", Library.On() ? 1 : 0, "dir", Library.dir))
        return true
    }
}

SettingsPages.Add(LibraryPage)
