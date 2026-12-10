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
        this.general := g   ; 各功能（features\…）自己读自己的设置
        get := (k, d) => (g.Has(k) && g[k] != "") ? g[k] : d
        this.provider := get("Provider", "claude")
        if (StrLower(this.provider) = "deepseek")   ; 旧写法
            this.provider := "api:DeepSeek"
        if (this.provider = "claude" || this.provider = "codex")
            this.provider := StrLower(this.provider)
        this.codexPathSetting := get("CodexPath", "")
        this.codexModel := get("CodexModel", "")
        this.codexWarm := Integer(get("CodexWarm", 0))

        ; 本地 agent：[Agent.名称] Command=…；API：[Api.名称] BaseUrl= ApiKey= Model= Vision=
        this.agents := [], this.apis := []
        for name in order {
            sec := data[name]
            sg := (k, d := "") => (sec.Has(k) && sec[k] != "") ? sec[k] : d
            if RegExMatch(name, "i)^Agent\.(.+)$", &m)
                this.agents.Push({id: "agent:" m[1], kind: "agent", name: m[1], command: sg("Command"), warm: Integer(sg("Warm", 0))})
            else if RegExMatch(name, "i)^Api\.(.+)$", &m)
                this.apis.Push({id: "api:" m[1], kind: "api", name: m[1], baseUrl: sg("BaseUrl"), apiKey: sg("ApiKey")
                    , model: sg("Model"), vision: Integer(sg("Vision", 0))})
        }
        if !this.apis.Length   ; 还没有任何 API：沿用旧的 DeepSeek 设置，或给一个空的 DeepSeek
            this.apis.Push({id: "api:DeepSeek", kind: "api", name: "DeepSeek", baseUrl: get("DeepSeekBaseUrl", "https://api.deepseek.com")
                , apiKey: get("DeepSeekApiKey", ""), model: get("DeepSeekModel", "deepseek-chat"), vision: 0})
        this.claudePathSetting := get("ClaudePath", "")
        this.longPressMs := Integer(get("LongPressMs", 300))
        this.enableLongPress := Integer(get("EnableLongPress", 1))
        this.enableCtrlRButton := Integer(get("EnableCtrlRButton", 1))
        this.timeoutSec := Integer(get("TimeoutSec", 1200))
        this.clipWaitSec := get("ClipWaitSec", 1) + 0
        this.extraArgs := get("ExtraArgs", '--tools "" --safe-mode --model sonnet')
        this.fontSize := Integer(get("FontSize", 10))
        this.snippets := Integer(get("Snippets", 1))   ; 缩写替换
        this.debug := Integer(get("Debug", 0))         ; 调试模式：记录排查用的日志
        this.saveHistory := Integer(get("SaveHistory", 1))
        this.autoClassify := Integer(get("AutoClassify", 1))
        this.claudeModels := get("ClaudeModels", "sonnet,opus,haiku")   ; 窗口里 Claude 可选的模型
        this.menuStyle := StrLower(get("MenuStyle", "wheel"))
        this.warm := Integer(get("Warm", 1))
        this.workDir := get("WorkDir", "")                  ; Work with AI 的工作文件夹（空 = 文档文件夹）
        this.autoUpdate := Integer(get("AutoUpdate", 1))   ; 启动时后台检查新版本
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
        off := "," StrReplace(get("DisabledPlugins", ""), " ") ","   ; 插件页里停用的
        for d in AppConfig.SortStrings(dirs) {
            SplitPath(d, &folder)
            if !InStr(off, "," StrReplace(folder, " ") ",")
                this.actions.Push(AppConfig.LoadModule(d))
        }
        ; 兼容旧写法：actions.ini 里的 [ActionN] 节
        for name in order {
            if RegExMatch(name, "i)^Action")
                this.actions.Push(AppConfig.MakeAction(data[name], name, ""))
        }
    }

    ; 按 id 找引擎配置（api:… / agent:…）；claude / codex 返回 {kind}；找不到返回 ""
    Engine(id) {
        if (id = "claude" || id = "codex")
            return {id: id, kind: id, name: id = "codex" ? "Codex" : "Claude"}
        for e in this.agents
            if (e.id = id)
                return e
        for e in this.apis
            if (e.id = id)
                return e
        return ""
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
        ; prompt.local.md / image.local.md 是个人版：不提交，有内容时优先
        own := n => read(n ".local.md") || read(n ".md")
        return AppConfig.MakeAction(s, folder, dir, own("prompt"), own("image"))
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
        a.command := sg("Command", "")
        a.accepts := sg("Accepts", "")        ; text,file,folder；空 = 按类型决定
        a.extensions := sg("Extensions", "")  ; 限定扩展名，如 pdf,docx
        a.icon := sg("Icon", a.type = "chat" ? "chat" : a.type = "work" ? "work" : "✦")   ; chat / work / translate 是内置矢量图标，其它写一个字符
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

; 引擎 id → 显示名：claude → Claude，codex → Codex，api:DeepSeek → DeepSeek，agent:Gemini → Gemini
EngineLabel(id) => id = "codex" ? "Codex" : id = "claude" ? "Claude" : RegExReplace(id, "^(api|agent):")

; 重写配置文件里所有 [Api.*] / [Agent.*] 节（以及旧的 DeepSeek* 键），其余内容和注释原样保留
RewriteEngineSections(txt, agents, apis) {
    out := "", skip := false
    for line in StrSplit(txt, "`n", "`r") {
        l := Trim(line)
        if RegExMatch(l, "^\[(.+)\]$", &m)
            skip := !!RegExMatch(m[1], "i)^(Api|Agent)\.")
        if skip || (l ~= "i)^DeepSeek(ApiKey|Model|BaseUrl)\s*=")
            continue
        out .= line "`r`n"
    }
    out := RTrim(out, "`r`n") "`r`n"
    for a in agents
        out .= "`r`n[Agent." a.name "]`r`nCommand=" a.command "`r`nWarm=" (a.HasProp("warm") && a.warm ? 1 : 0) "`r`n"
    for a in apis
        out .= "`r`n[Api." a.name "]`r`nBaseUrl=" a.baseUrl "`r`nApiKey=" a.apiKey "`r`nModel=" a.model "`r`nVision=" (a.vision ? 1 : 0) "`r`n"
    return out
}
