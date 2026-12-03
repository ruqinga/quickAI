; 读取 UTF-8 编码的 actions.ini（不用 IniRead，因为它不认 UTF-8 中文）
class AppConfig {
    __New(path) {
        this.path := path
        data := Map(), data.CaseSense := "Off"
        order := []
        cur := ""
        txt := FileRead(path, "UTF-8")
        for line in StrSplit(txt, "`n", "`r") {
            l := Trim(line)
            if (l = "" || SubStr(l, 1, 1) = ";" || SubStr(l, 1, 1) = "#")
                continue
            if RegExMatch(l, "^\[(.+)\]$", &m) {
                cur := Trim(m[1])
                if !data.Has(cur) {
                    sec := Map(), sec.CaseSense := "Off"
                    data[cur] := sec
                    order.Push(cur)
                }
                continue
            }
            p := InStr(l, "=")
            if (cur = "" || !p)
                continue
            data[cur][Trim(SubStr(l, 1, p - 1))] := Trim(SubStr(l, p + 1))
        }

        g := data.Has("General") ? data["General"] : Map()
        get := (k, d) => (g.Has(k) && g[k] != "") ? g[k] : d
        this.provider := StrLower(get("Provider", "claude"))
        if !(this.provider ~= "^(claude|codex|deepseek)$")
            throw Error("Provider 只能是 claude、codex 或 deepseek")
        this.codexPathSetting := get("CodexPath", "")
        this.codexModel := get("CodexModel", "")
        this.deepSeekKeySetting := get("DeepSeekApiKey", "")
        this.deepSeekModel := get("DeepSeekModel", "deepseek-chat")
        this.deepSeekBaseUrl := get("DeepSeekBaseUrl", "https://api.deepseek.com")
        this.claudePathSetting := get("ClaudePath", "")
        this.longPressMs := Integer(get("LongPressMs", 300))
        this.enableLongPress := Integer(get("EnableLongPress", 1))
        this.enableCtrlRButton := Integer(get("EnableCtrlRButton", 1))
        this.timeoutSec := Integer(get("TimeoutSec", 120))
        this.clipWaitSec := get("ClipWaitSec", 1) + 0
        this.extraArgs := get("ExtraArgs", '--tools "" --safe-mode --model sonnet')
        this.fontSize := Integer(get("FontSize", 10))
        this.menuStyle := StrLower(get("MenuStyle", "wheel"))
        this.warm := Integer(get("Warm", 1))
        this.warmRecycleMin := Integer(get("WarmRecycleMin", 30))
        this.keyHotkey := g.Has("KeyHotkey") ? g["KeyHotkey"] : "^!q"   ; 留空 = 不启用
        this.excludeExe := []
        for e in StrSplit(get("ExcludeExe", ""), ",")
            if (Trim(e) != "")
                this.excludeExe.Push(StrLower(Trim(e)))

        ; 功能模块：modules\<编号-名字>\module.ini + prompt.md（+ image.md），按文件夹名排序
        this.actions := []
        SplitPath(path, , &cfgDir)
        dirs := []
        loop files cfgDir "\modules\*", "D"
            if FileExist(A_LoopFileFullPath "\module.ini")
                dirs.Push(A_LoopFileFullPath)
        for d in AppConfig.SortStrings(dirs)
            this.actions.Push(AppConfig.LoadModule(d))
        ; 兼容旧写法：actions.ini 里的 [ActionN] 节
        for name in order {
            if RegExMatch(name, "i)^Action")
                this.actions.Push(AppConfig.MakeAction(data[name], name, ""))
        }
    }

    static LoadModule(dir) {
        s := Map(), s.CaseSense := "Off"
        for line in StrSplit(FileRead(dir "\module.ini", "UTF-8"), "`n", "`r") {
            l := Trim(line)
            if (l = "" || SubStr(l, 1, 1) ~= "[;#\[]" || !(p := InStr(l, "=")))
                continue
            s[Trim(SubStr(l, 1, p - 1))] := Trim(SubStr(l, p + 1))
        }
        read := f => FileExist(dir "\" f) ? Trim(FileRead(dir "\" f, "UTF-8"), " `t`r`n") : ""
        SplitPath(dir, &folder)
        return AppConfig.MakeAction(s, folder, dir, read("prompt.md"), read("image.md"))
    }

    static SortStrings(arr) {
        if !arr.Length
            return arr
        joined := ""
        for x in arr
            joined .= (joined = "" ? "" : "`n") x
        return StrSplit(Sort(joined), "`n")
    }

    ; s：键值表；filePrompt / fileImage：来自 prompt.md / image.md 的内容（优先于 Prompt= / ImagePrompt=）
    static MakeAction(s, name, dir, filePrompt := "", fileImage := "") {
        sg := (k, d) => (s.Has(k) && s[k] != "") ? s[k] : d
        a := {}
        a.dir := dir
        a.name := sg("Name", name)
        a.type := StrLower(sg("Type", "oneshot"))
        a.prompt := filePrompt != "" ? filePrompt : AppConfig.Unescape(sg("Prompt", ""))
        a.imagePrompt := fileImage != "" ? fileImage : AppConfig.Unescape(sg("ImagePrompt", "识别图片中的文字，放在最前面，每行以 > 开头；空一行后再翻译。"))
        a.needSelection := Integer(sg("NeedSelection", a.type = "oneshot" ? 1 : 0))
        a.busyText := sg("BusyText", a.type = "chat" ? "思考中…" : "处理中…")
        a.title := sg("Title", a.name)
        a.args := sg("Args", "")
        a.icon := sg("Icon", a.type = "chat" ? "◌" : "✦")
        a.desc := sg("Desc", "")
        a.sourceLabel := sg("SourceLabel", "原文")
        a.resultLabel := sg("ResultLabel", "结果")
        a.copyLabel := sg("CopyLabel", "复制结果")
        return a
    }

    ; 支持在 ini 的一行里写 \n（换行）、\t、\\
    static Unescape(s) {
        s := StrReplace(s, "\\", Chr(1))
        s := StrReplace(s, "\n", "`n")
        s := StrReplace(s, "\t", "`t")
        return StrReplace(s, Chr(1), "\")
    }
}

; 用 vars 里的值替换模板中的 {name} 占位符（单遍扫描，替换进来的文字不会被再次替换）
FillTemplate(tpl, vars) {
    out := "", pos := 1
    while RegExMatch(tpl, "\{(\w+)\}", &m, pos) {
        out .= SubStr(tpl, pos, m.Pos - pos)
        out .= vars.Has(m[1]) ? vars[m[1]] : m[0]
        pos := m.Pos + m.Len
    }
    return out . SubStr(tpl, pos)
}
