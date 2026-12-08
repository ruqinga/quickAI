; 随手存进资料库：选中的文字或打过码的截图 → AI 整理（新的 / 重复 / 有更新）→ 写进 Library。
; 有更新时弹窗问用户。页面：ui\mosaic.html、ui\merge.html

; 截图发出去之前涂掉不想给 AI 看的地方。确认后调用 done(b64)；直接关掉 = 放弃这张图
class MosaicWindow extends WebWindow {
    __New(shot, mx, my, done, okLabel := "存入资料库") {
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

; 收取：选中了文字就收文字，否则框选截图并打码
KeepCapture(app, selected, source, mx, my, snip := "") {
    if (Trim(selected, " `t`r`n") != "") {
        Keeper.Add(app, {text: Trim(selected, " `t`r`n"), b64: "", source: source})
        return
    }
    shot := snip ? snip() : ScreenSnip.Capture()
    if shot
        MosaicWindow(shot, mx, my, b64 => Keeper.Add(app, {text: "", b64: b64, source: source}))
}

class Keeper {
    static queue := []
    static busy := false
    static sess := ""
    static notify := ""        ; 测试时替换；默认在鼠标旁提示

    static Say(text) {
        if Keeper.notify {
            fn := Keeper.notify
            fn(text)
            return
        }
        ToolTip(text)
        SetTimer(() => ToolTip(), -3500)
    }

    ; 一条一条处理，避免两条相近的内容同时进来时各建一份
    static Add(app, entry) {
        if !Library.On() {
            Keeper.Say("资料库没有启用（actions.ini 的 Library=0）")
            return
        }
        Keeper.queue.Push({app: app.Snapshot(), entry: entry})
        Keeper.Say("收到，正在整理…")
        Keeper.Next()
    }

    static Next() {
        if (Keeper.busy || !Keeper.queue.Length)
            return
        Keeper.busy := true
        job := Keeper.queue.RemoveAt(1)
        app := job.app, entry := job.entry
        ocr := ""
        if (entry.b64 != "")
            try ocr := Trim(WinOcr.FromBase64(entry.b64), " `t`r`n")
        candidates := Library.Search(entry.text != "" ? entry.text : ocr, 6, 2)

        p := app.cfg.provider
        engine := app.cfg.Engine(p)
        sees := p = "claude" || p = "codex" || (engine && engine.kind = "api" && engine.vision)
        if (entry.b64 != "" && sees)
            content := [Map("type", "image", "source", Map("type", "base64", "media_type", "image/png", "data", entry.b64))
                , Map("type", "text", "text", Library.Prompt("", candidates, true))]
        else
            content := Library.Prompt(entry.b64 != "" ? ocr : entry.text, candidates, false)
        Keeper.sess := app.NewSession({args: ""})
        Keeper.sess.Ask(content, app.cfg.timeoutSec, (*) => 0, (r) => Keeper.Done(entry, ocr, candidates, r))
    }

    static Done(entry, ocr, candidates, r) {
        if Keeper.sess
            Keeper.sess.Close()
        Keeper.sess := ""
        try Keeper.Apply(entry, ocr, candidates, r)
        catch as e {
            try %"LogError"%(e, "keep")
            Keeper.Say("没能记下：" e.Message)
        }
        Keeper.busy := false
        SetTimer(() => Keeper.Next(), -50)
    }

    static Apply(entry, ocr, candidates, r) {
        info := r.ok ? Library.ParseReply(r.text) : ""
        original := entry.text != "" ? entry.text : (info && info.original != "") ? info.original : ocr != "" ? ocr : "（截图）"
        record := {text: original, source: entry.source, b64: entry.b64}
        if !info {   ; AI 没整理成：原文照样记下，不丢
            note := Library.Create({title: SubStr(original, 1, 20), summary: SubStr(original, 1, 200), tags: ["待整理"], keywords: [], related: []})
            Library.AddSource(note, record)
            Keeper.Say("AI 没整理成，原文已记下：" note.title)
            return
        }
        target := "", links := []
        for n in candidates {
            if (n.id = info.target)
                target := n
            for id in info.related
                if (n.id = id && n.id != info.target)
                    links.Push(n.title)
        }
        if (info.action = "duplicate" && target) {
            Library.AddSource(Library.Load(target.path), record)
            Keeper.Say("记过了，已在“" target.title "”下添了一条来源")
            return
        }
        fresh := {title: info.title != "" ? info.title : SubStr(original, 1, 20), summary: info.summary != "" ? info.summary : original
            , tags: info.tags, keywords: info.keywords, related: links}
        if (info.action = "update" && target) {
            MergeWindow(target, fresh, record)
            return
        }
        note := Library.Create(fresh)
        Library.AddSource(note, record)
        Keeper.Say("已记下：" note.title)
    }

    ; 用户对“有更新”的决定
    static Resolve(how, target, fresh, record, summary) {
        if (how = "skip") {
            Keeper.Say("没有记录")
            return
        }
        if (summary = "")
            summary := fresh.summary
        if (how = "replace" && FileExist(target.path)) {
            note := Library.Load(target.path)
            Library.Replace(note, summary)
            for key in ["tags", "keywords", "related"] {
                have := Map()
                for item in note.%key%
                    have[item] := true
                for item in fresh.%key%
                    if (!have.Has(item) && item != note.title)
                        note.%key%.Push(item)
            }
            Library.AddSource(note, record)
            Keeper.Say("已更新：" note.title)
            return
        }
        ; 另存一条，和原来的互相能找到
        fresh.summary := summary
        fresh.related.Push(target.title)
        note := Library.Create(fresh)
        Library.AddSource(note, record)
        Keeper.Say("另存为：" note.title)
    }
}

class MergeWindow extends WebWindow {
    __New(target, fresh, record) {
        this.target := target, this.fresh := fresh, this.record := record, this.decided := false
        MouseGetPos(&mx, &my)
        super.__New("merge.html", WebWindow.WIDTH, 480, mx, my, "资料库有更新")
        this.Post(Map("type", "init", "title", target.title, "old", target.summary, "updated", target.updated
            , "incoming", SubStr(record.text, 1, 2000), "summary", fresh.summary))
    }

    OnMessage(m) {
        if (m["type"] != "choose")
            return
        this.decided := true
        this.Close()
        Keeper.Resolve(m.Get("how", "separate"), this.target, this.fresh, this.record, Trim(m.Get("summary", ""), " `t`r`n"))
    }

    ; 没做选择就关掉：另存一条，原记录不动，内容也不丢
    OnClose() {
        if !this.decided
            Keeper.Resolve("separate", this.target, this.fresh, this.record, this.fresh.summary)
    }
}
