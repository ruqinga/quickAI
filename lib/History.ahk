; 对话历史：每个对话一个 JSON 文件；删除进回收站，30 天后清除；按类型自动分类（规则在 classify.md）。
; History.dir 留空 = 不记录历史。
class History {
    static dir := ""
    static onChange := ""        ; 有变化时调用（工作窗口刷新列表）
    static keepDays := 30
    static cache := Map()        ; id → {time, rec}，避免反复读盘解析

    static On() => History.dir != ""
    static Valid(id) => id ~= "^[\w-]+$"
    static Path(id) => History.dir "\" id ".json"
    static NewId() => A_Now "-" Random(100000, 999999)

    static Load(id) {
        if (!History.On() || !History.Valid(id) || !FileExist(History.Path(id)))
            return ""
        path := History.Path(id)
        try {
            time := FileGetTime(path) "/" FileGetSize(path)
            if (History.cache.Has(id) && History.cache[id].time = time)
                return History.cache[id].rec
            rec := Json.Parse(FileRead(path, "UTF-8"))
            History.cache[id] := {time: time, rec: rec}
            return rec
        }
        return ""
    }

    static Save(rec) {
        DirCreate(History.dir)
        path := History.Path(rec["id"])
        f := FileOpen(path ".tmp", "w", "UTF-8-RAW")
        f.Write(Json.Stringify(rec)), f.Close()
        FileMove(path ".tmp", path, true)      ; 先写临时文件，中途退出不会留下半个记录
        if History.cache.Has(rec["id"])
            History.cache.Delete(rec["id"])
        History.Changed()
    }

    static Changed() {
        if History.onChange
            try (History.onChange)()
    }

    ; 追加一轮问答（replaceLast：重新生成时替换最后一轮）。返回对话 id
    ; type：chat / result / translate。翻译对话不进历史列表，直接放进回收站
    static Append(id, type, turn, replaceLast := false) {
        if !History.On()
            return ""
        rec := id != "" ? History.Load(id) : ""
        if !rec {
            id := History.NewId()
            title := RegExReplace(Trim(turn["user"] != "" ? turn["user"] : turn["context"], " `t`r`n"), "\s+", " ")
            rec := Map("id", id, "type", type, "title", SubStr(title, 1, 24), "category", "", "manual", 0
                , "created", A_Now, "updated", A_Now, "deleted", type = "translate" ? A_Now : "", "turns", [])
        }
        if (replaceLast && rec["turns"].Length)
            rec["turns"].Pop()
        rec["turns"].Push(turn)
        rec["updated"] := A_Now
        History.Save(rec)
        return id
    }

    ; 列表用的摘要，按更新时间从新到旧
    ; kind：空 = 全部；"work" = 只要 Work with AI 的记录；"chat" = 其余（对话与它分开存放、分开显示）
    static List(trash := false, kind := "") {
        out := [], keys := ""
        byKey := Map()
        if !History.On()
            return out
        loop files History.dir "\*.json" {
            rec := History.Load(SubStr(A_LoopFileName, 1, -5))
            if (!rec || (rec["deleted"] != "") != trash)
                continue
            if (kind != "" && (rec["type"] = "work") != (kind = "work"))
                continue
            text := ""
            for t in rec["turns"] {
                text .= t["user"] " " SubStr(t["reply"], 1, 200) " "
                if (StrLen(text) > 600)
                    break
            }
            key := (trash ? rec["deleted"] : rec["updated"]) " " rec["id"]
            byKey[key] := Map("id", rec["id"], "title", rec["title"], "category", rec["category"], "type", rec["type"]
                , "updated", rec["updated"], "deleted", rec["deleted"], "text", SubStr(text, 1, 600))
            keys .= (keys = "" ? "" : "`n") key
        }
        if (keys != "")
            for key in StrSplit(Sort(keys, "R"), "`n")
                out.Push(byKey[key])
        return out
    }

    static Update(id, values) {
        rec := History.Load(id)
        if !rec
            return false
        for k, v in values
            rec[k] := v
        History.Save(rec)
        return true
    }

    static Trash(id) => History.Update(id, Map("deleted", A_Now))
    static Restore(id) => History.Update(id, Map("deleted", ""))

    static Remove(id) {
        if !History.Valid(id) || !History.On()
            return
        try FileDelete(History.Path(id))
        if History.cache.Has(id)
            History.cache.Delete(id)
        History.Changed()
    }

    ; 清除回收站里超过保留天数的对话
    static Purge() {
        for item in History.List(true)
            if (DateDiff(A_Now, item["deleted"], "Days") >= History.keepDays)
                History.Remove(item["id"])
    }
}

; 自动分类与起标题：规则是一份提示词（classify.md），类别从其中的“- 名称：说明”行读取
class Classifier {
    static file := ""            ; 用户的规则文件
    static example := ""         ; 随程序发布的默认规则
    static FALLBACK := "其他"

    static Rules() {
        if (!FileExist(Classifier.file) && FileExist(Classifier.example))
            try FileCopy(Classifier.example, Classifier.file)
        for path in [Classifier.file, Classifier.example]
            try return Trim(FileRead(path, "UTF-8"), " `t`r`n")
        return ""
    }

    static SaveRules(text) {
        f := FileOpen(Classifier.file, "w", "UTF-8-RAW")
        f.Write(Trim(text, " `t`r`n") "`r`n"), f.Close()
    }

    static Categories(rules := "") {
        rules := rules != "" ? rules : Classifier.Rules()
        out := [], seen := Map()
        for line in StrSplit(rules, "`n", "`r")
            if RegExMatch(line, "^\s*[-*]\s*([^：:|｜]{1,12}?)\s*[：:]", &m) && !seen.Has(m[1])
                seen[m[1]] := true, out.Push(m[1])
        if !seen.Has(Classifier.FALLBACK)
            out.Push(Classifier.FALLBACK)
        return out
    }

    ; “类别|标题” → {category, title}；类别不在列表里时归“其他”
    static ParseReply(text, categories) {
        for line in StrSplit(text, "`n", "`r") {
            if !RegExMatch(line, "^[\s*``]*(.+?)\s*[|｜]\s*(.+?)[\s*``]*$", &m)
                continue
            category := Classifier.FALLBACK
            for c in categories
                if (c = m[1])
                    category := c
            return {category: category, title: SubStr(m[2], 1, 24)}
        }
        return ""
    }

    static Prompt(rec) {
        text := ""
        for t in rec["turns"] {
            text .= (t["context"] != "" ? "引用内容：" SubStr(t["context"], 1, 800) "`n" : "")
                . "用户：" SubStr(t["user"], 1, 800) "`n回答：" SubStr(t["reply"], 1, 800) "`n"
            break
        }
        rules := Classifier.Rules()
        return InStr(rules, "{text}") ? FillTemplate(rules, Map("text", text)) : rules "`n`n---`n" text
    }

    ; 用当前引擎做一次很小的调用，与发起它的窗口无关（窗口关了也能完成）
    static Run(app, id) {
        rec := History.Load(id)
        if !rec
            return
        s := app.NewSession({args: ""})
        s.Ask(Classifier.Prompt(rec), app.cfg.timeoutSec, (*) => 0, r => (s.Close(), Classifier.Apply(id, r)))
    }

    static Apply(id, r) {
        rec := History.Load(id)
        if (!rec || !r.ok || rec["manual"])
            return
        got := Classifier.ParseReply(r.text, Classifier.Categories())
        if got
            History.Update(id, Map("category", got.category, "title", got.title))
    }
}
