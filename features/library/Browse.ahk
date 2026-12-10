; 工作窗口的“备忘录”页：列表、搜索、单条详情、删除、存放位置。页面：ui\library-page.js

class LibraryPage {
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
            out.Push(Map("id", n.id, "title", n.title, "updated", n.updated, "tags", n.tags, "due", n.due, "done", n.done
                , "left", Library.DaysLeft(n), "summary", SubStr(n.summary, 1, 120), "days", LibraryPage.Days(n)))
        return out
    }

    static PostNote(win, n) {
        win.Post(Map("type", "libNote", "id", n.id, "title", n.title, "summary", n.summary, "tags", n.tags
            , "updated", n.updated, "due", n.due, "done", n.done, "left", Library.DaysLeft(n), "sources", ConfirmWindow.Sources(n.sources), "history", n.history, "comments", n.comments, "related", n.related))
    }

    ; “工作, #出差，会议” → ["工作", "出差", "会议"]（去掉 #，去重）
    static ParseTags(text) {
        out := [], seen := Map()
        for part in StrSplit(text, [",", "，", "、", " ", "`t", "`n"]) {
            part := Trim(part, " #`t`r`n")
            if (part != "" && !seen.Has(part))
                seen[part] := true, out.Push(part)
        }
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
                    LibraryPage.PostNote(win, n)
                return true
            case "libSave":   ; 页面内编辑：标题、结论、标签
                if (n := LibraryPage.Find(m.Get("id", ""))) {
                    title := Trim(m.Get("title", ""), " `t`r`n")
                    summary := Trim(m.Get("summary", ""), " `t`r`n")
                    if (title = "" || summary = "") {
                        win.Post(Map("type", "toast", "text", "标题和内容不能为空，没有保存"))
                        return true
                    }
                    due := Trim(m.Get("due", ""))
                    if !Library.ValidDue(due) {
                        win.Post(Map("type", "toast", "text", "到期时间写成 2026-12-20 或 2026-12-20 15:00，没有保存"))
                        return true
                    }
                    try {
                        LibraryPage.PostNote(win, Library.Edit(n, title, summary, LibraryPage.ParseTags(m.Get("tags", "")), due))
                        win.Post(Map("type", "toast", "text", "已保存"))
                    } catch as e
                        win.Post(Map("type", "toast", "text", "没能保存：" e.Message))
                }
                return true
            case "libDone":   ; 待办：标记完成 / 恢复
                if (n := LibraryPage.Find(m.Get("id", ""))) {
                    n.done := m.Get("done", 1) ? FormatTime(, "yyyy-MM-dd") : ""
                    Library.Write(n)
                    LibraryPage.PostNote(win, n)
                }
                return true
            case "libFolder":
                LibraryFeature.OpenFolder()
                return true
            case "libDelete":
                ; 文件进回收站，随时能找回：直接删，用轻提示告知，不弹确认
                if (n := LibraryPage.Find(m.Get("id", "")))
                    try {
                        FileRecycle(n.path)
                        win.Post(Map("type", "toast", "text", "已删除「" n.title "」，文件在回收站"))
                    }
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
