; 备忘录的存储格式：只管读写文件，不管查找和 AI。
;
; 一条知识一个 Markdown 文件（可以直接用 Obsidian 打开看图谱，换别的工具也能读）。
;
;   ---
;   id / tags / keywords / created / updated
;   ---
;   # 标题
;   一两句结论（提问时主要查这里）
;   ## 来源        每次收到的原文、日期、出处；重复收到的只在这里添一条
;   ## 以前的说法  被更新替换掉的结论
;   ## 相关        [[其它条目]]

class Library {
    static dir := ""          ; 空 = 不启用
    static enabled := true
    static imageDir := ""     ; 空 = 不留图片，只记文字；相对路径按备忘录文件夹算

    static On() => Library.dir != "" && Library.enabled

    ; ---------- 读写 ----------
    static All() {
        out := []
        if (Library.dir = "")
            return out
        loop files Library.dir "\*.md" {
            try out.Push(Library.Load(A_LoopFileFullPath))
        }
        return out
    }

    static Load(path) {
        text := StrReplace(FileRead(path, "UTF-8"), "`r")
        SplitPath(path, , , , &stem)
        note := {path: path, id: stem, title: stem, tags: [], keywords: [], created: "", updated: ""
            , summary: "", sources: "", history: "", related: [], extra: "", due: "", done: "", reminded: "", comments: ""}
        if RegExMatch(text, "s)^---\n(.*?)\n---\n?", &front) {
            for line in StrSplit(front[1], "`n") {
                if !RegExMatch(line, "^(\w+):\s*(.*)$", &kv)
                    continue
                if (kv[1] = "tags" || kv[1] = "keywords")
                    note.%kv[1]% := Library.SplitList(kv[2])
                else if (kv[1] = "id" || kv[1] = "created" || kv[1] = "updated" || kv[1] = "due" || kv[1] = "done" || kv[1] = "reminded")
                    note.%kv[1]% := Trim(kv[2])
            }
            text := SubStr(text, front.Len + 1)
        }
        section := "summary", summary := ""
        for line in StrSplit(text, "`n") {
            if (section = "summary" && RegExMatch(line, "^#\s+(.+)$", &h)) {
                note.title := Trim(h[1])
                continue
            }
            if RegExMatch(line, "^##\s+(.+?)\s*$", &h) {
                section := h[1] = "来源" ? "sources" : h[1] = "以前的说法" ? "history" : h[1] = "备注" ? "comments" : h[1] = "相关" ? "related" : "extra"
                if (section = "extra")
                    note.extra .= line "`n"
                continue
            }
            if (section = "summary")
                summary .= line "`n"
            else if (section = "related") {
                if RegExMatch(line, "\[\[([^\]|]+)", &link)
                    note.related.Push(link[1])
            } else
                note.%section% .= line "`n"
        }
        note.summary := Trim(summary, " `t`n")
        for key in ["sources", "history", "comments", "extra"]
            note.%key% := Trim(note.%key%, "`n")
        return note
    }

    static SplitList(value) {
        out := []
        for part in StrSplit(Trim(value, " []"), [",", "，"], " `t`"'")
            if (part != "")
                out.Push(part)
        return out
    }

    static Write(note) {
        join := list => Library.Join(list, ", ")
        text := "---`nid: " note.id "`ntags: [" join(note.tags) "]`nkeywords: [" join(note.keywords) "]`ncreated: " note.created
            . "`nupdated: " note.updated
        for key in ["due", "done", "reminded"]   ; 待办：到期时间、完成日、已提醒过的时间（没有就不写）
            if (note.%key% != "")
                text .= "`n" key ": " note.%key%
        text .= "`n---`n# " note.title "`n`n" note.summary "`n"
        if (note.sources != "")
            text .= "`n## 来源`n" note.sources "`n"
        if (note.comments != "")
            text .= "`n## 备注`n" note.comments "`n"
        if (note.history != "")
            text .= "`n## 以前的说法`n" note.history "`n"
        if note.related.Length {
            text .= "`n## 相关`n"
            for title in note.related
                text .= "- [[" title "]]`n"
        }
        if (note.extra != "")
            text .= "`n" note.extra "`n"
        tmp := note.path ".tmp"
        try FileDelete(tmp)
        FileAppend(text, tmp, "UTF-8-RAW")
        FileMove(tmp, note.path, true)
    }

    static Join(list, sep) {
        out := ""
        for item in list
            out .= (A_Index = 1 ? "" : sep) item
        return out
    }

    ; 标题 → 可用的文件名（也是 [[链接]] 的名字）
    static SafeName(title) {
        name := Trim(RegExReplace(title, "[\\/:*?`"<>|\[\]#^`r`n`t]+", " "), " .")
        return name = "" ? "记录" : SubStr(name, 1, 40)
    }

    ; info: {title, summary, tags, keywords, related(条目标题)}
    static Create(info) {
        DirCreate(Library.dir)
        title := Library.SafeName(info.title), name := title, n := 1
        while FileExist(Library.dir "\" name ".md")
            name := title " " (++n)
        today := FormatTime(, "yyyy-MM-dd")
        note := {path: Library.dir "\" name ".md", id: A_Now "-" A_MSec, title: name, tags: info.tags, keywords: info.keywords
            , created: today, updated: today, summary: info.summary, sources: "", history: "", related: info.related, extra: "", comments: ""
            , due: info.HasOwnProp("due") ? info.due : "", done: "", reminded: ""}
        Library.Write(note)
        return note
    }

    ; entry: {text, source, b64}
    static AddSource(note, entry) {
        lines := "- " Library.Today() (entry.source = "" ? "" : " · " entry.source) "`n"
        for line in StrSplit(StrReplace(entry.text, "`r"), "`n")
            lines .= "  > " line "`n"
        if (entry.b64 != "" && Library.imageDir != "") {
            dir := Library.ImageFolder()
            DirCreate(dir)
            file := dir "\" A_Now "-" A_MSec ".png"
            Library.WritePng(file, entry.b64)
            lines .= "  [图片](<file:///" StrReplace(file, "\", "/") ">)`n"
        }
        note.sources .= (note.sources = "" ? "" : "`n") RTrim(lines, "`n")
        note.updated := FormatTime(, "yyyy-MM-dd")
        Library.Write(note)
    }

    ; 记录时或之后加的一句备注（自己的想法、提醒），带时间
    static AddComment(path, text) {
        note := Library.Load(path)
        note.comments .= (note.comments = "" ? "" : "`n") "- " Library.Today() "：" StrReplace(Trim(text, " `t`r`n"), "`n", " ")
        note.updated := FormatTime(, "yyyy-MM-dd")
        Library.Write(note)
    }

    ; 用新结论替换旧的，旧的留在“以前的说法”
    static Replace(note, summary) {
        old := StrReplace(note.summary, "`n", " ")
        note.history .= (note.history = "" ? "" : "`n") "- " Library.Today() " 起改为新说法，原来是：" old
        note.summary := summary
        note.updated := FormatTime(, "yyyy-MM-dd")
        Library.Write(note)
    }

    ; 用户在页面里改了标题、结论、标签。标题就是文件名和 [[链接]] 的名字：改名时文件跟着改，
    ; 别的记录里指向旧名字的链接一并改掉。返回改完的记录
    static Edit(note, title, summary, tags, due := "") {
        old := note.title
        name := Library.SafeName(title)
        if (name != old) {
            base := name, n := 1
            while FileExist(Library.dir "\" name ".md")
                name := base " " (++n)
        }   ; 只差大小写时不算撞名，照用户写的改
        if (name !== old) {
            target := Library.dir "\" name ".md"
            FileMove(note.path, target)
            note.path := target
            note.title := name
            for other in Library.All() {
                changed := false
                for i, link in other.related
                    if (link = old)
                        other.related[i] := name, changed := true
                if changed
                    Library.Write(other)
            }
        }
        note.summary := summary
        note.tags := tags
        Library.SetDue(note, due)
        note.updated := FormatTime(, "yyyy-MM-dd")
        Library.Write(note)
        return note
    }

    ; 改到期时间：换了时间就算新的待办，重新提醒
    static SetDue(note, due) {
        if (due = note.due)
            return
        note.due := due, note.done := "", note.reminded := ""
    }

    ; 到期时间只认 2026-12-20 或 2026-12-20 15:00
    static ValidDue(text) => text = "" || RegExMatch(text, "^\d{4}-\d{2}-\d{2}( \d{1,2}:\d{2})?$")

    ; 到期时刻（A_Now 格式）；只写了日期按当天 09:00。没有到期时间返回 ""
    static DueAt(note) {
        if !RegExMatch(note.due, "^(\d{4})-(\d{2})-(\d{2})(?: (\d{1,2}):(\d{2}))?$", &m)
            return ""
        return m[1] m[2] m[3] Format("{:02}{:02}00", m[4] = "" ? 9 : Integer(m[4]), m[5] = "" ? 0 : Integer(m[5]))
    }

    ; 离到期还有几天（今天 0，过期为负）；没有到期时间返回 ""
    static DaysLeft(note) {
        at := Library.DueAt(note)
        return at = "" ? "" : DateDiff(SubStr(at, 1, 8) "000000", SubStr(A_Now, 1, 8) "000000", "Days")
    }

    static ImageFolder() {
        dir := RTrim(Library.imageDir, "\/")
        return dir ~= "^([A-Za-z]:|\\\\)" ? dir : Library.dir "\" dir
    }

    static Today() {
        weekday := ["日", "一", "二", "三", "四", "五", "六"][Integer(FormatTime(, "WDay"))]
        return FormatTime(, "yyyy-MM-dd") " 周" weekday FormatTime(, " HH:mm")
    }

    static WritePng(path, b64) {
        DllCall("crypt32\CryptStringToBinaryW", "Str", b64, "UInt", 0, "UInt", 1, "Ptr", 0, "UInt*", &n := 0, "Ptr", 0, "Ptr", 0)
        if !n
            return
        bin := Buffer(n)
        DllCall("crypt32\CryptStringToBinaryW", "Str", b64, "UInt", 0, "UInt", 1, "Ptr", bin, "UInt*", &n, "Ptr", 0, "Ptr", 0)
        f := FileOpen(path, "w"), f.RawWrite(bin), f.Close()
    }
}
