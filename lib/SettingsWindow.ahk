; 设置窗口（WebView2，页面在 ui\settings.html）：引擎（本地 agent / API）、触发方式、通用选项
#Include Update.ahk

class SettingsWindow extends WebWindow {
    static current := ""

    static Open(app) {
        w := SettingsWindow.current
        if (w && w.gui) {
            try WinActivate("ahk_id " w.gui.Hwnd)
            return w
        }
        MouseGetPos(&mx, &my)
        return SettingsWindow.current := SettingsWindow(app, mx, my)
    }

    __New(app, mx, my) {
        this.app := app
        super.__New("settings.html", 820, 680, mx, my, "quickAI 设置")
        this.Post(this._InitData())
    }

    _InitData() {
        c := this.app.cfg
        agents := [], apis := [], resolved := []
        for e in c.agents {
            agents.Push(Map("name", e.name, "command", e.command, "warm", e.warm ? 1 : 0))
            resolved.Push(CliAgentSession.Resolve(e.command, &prog, &rest))
        }
        for e in c.apis
            apis.Push(Map("name", e.name, "baseUrl", e.baseUrl, "apiKey", e.apiKey, "model", e.model, "vision", e.vision ? 1 : 0))
        return Map("type", "init"
            , "cfg", Map("Provider", c.provider
                , "ClaudePath", c.claudePathSetting, "ExtraArgs", c.extraArgs, "Warm", c.warm, "AutoUpdate", c.autoUpdate
                , "CodexPath", c.codexPathSetting, "CodexModel", c.codexModel, "CodexWarm", c.codexWarm
                , "LongPressMs", c.longPressMs, "EnableLongPress", c.enableLongPress, "EnableCtrlRButton", c.enableCtrlRButton
                , "KeyHotkey", c.keyHotkey, "MenuStyle", c.menuStyle, "TimeoutSec", c.timeoutSec, "Debug", c.debug)
            , "agents", agents, "apis", apis, "agentPaths", resolved
            , "envKeys", EnvApiKeyNames()
            , "startup", this.app.StartupEnabled() ? 1 : 0
            , "paused", this.app.HasOwnProp("paused") && this.app.paused ? 1 : 0
            , "webview", this.app.useWeb ? 1 : 0
            , "configPath", this.app.configPath
            , "version", Update.Local()
            , "detect", this._Detect(c.claudePathSetting, c.codexPathSetting))
    }

    _Detect(claudeSetting, codexSetting) => Map(
        "claude", DetectClaude(Trim(claudeSetting, ' "')),
        "codex", DetectCodex(Trim(codexSetting, ' "')))

    ; 页面传来的 API / agent（Map）→ 引擎对象
    static ApiOf(m) => {name: Trim(m.Get("name", "")), baseUrl: RTrim(Trim(m.Get("baseUrl", "")), "/")
        , apiKey: Trim(m.Get("apiKey", "")), model: Trim(m.Get("model", "")), vision: m.Get("vision", 0) ? 1 : 0}
    static AgentOf(m) => {name: Trim(m.Get("name", "")), command: Trim(m.Get("command", "")), warm: m.Get("warm", 0) ? 1 : 0}

    ; 居中显示；高度随内容变化时保持居中
    _Place() {
        prev := DetectHiddenWindows(true)
        WinGetPos(, , &w, &h, "ahk_id " this.gui.Hwnd)
        this._WorkArea(&l, &t, &r, &b)
        WinMove(l + (r - l - w) // 2, t + Max(0, (b - t - h) // 2), , , "ahk_id " this.gui.Hwnd)
        DetectHiddenWindows(prev)
    }

    _FitHeight(hCss) {
        if this.manualSize
            return
        this._WorkArea(&l, &t, &r, &b)
        h := Min(Round(hCss * this.scale), Round((b - t) * 0.9))
        WinGetPos(&x, &y, &w, &oh, "ahk_id " this.gui.Hwnd)
        if (Abs(h - oh) < 2)
            return
        WinMove(x, t + Max(0, (b - t - h) // 2), w, h, "ahk_id " this.gui.Hwnd)
    }

    OnMessage(m) {
        switch m["type"] {
            case "detect":
                this.Post(Map("type", "detect", "detect", this._Detect(m.Get("claude", ""), m.Get("codex", ""))))
            case "detectAgent":
                this.Post(Map("type", "agentPath", "idx", m.Get("idx", 0)
                    , "path", CliAgentSession.Resolve(m.Get("command", ""), &prog, &rest)))
            case "browse":
                this.gui.Opt("+OwnDialogs")
                path := FileSelect(1, m.Get("current", ""), "选择程序", "程序 (*.exe; *.cmd; *.bat)")
                if (path != "")
                    this.Post(Map("type", "browsed", "target", m.Get("target", ""), "path", path))
            case "testApi":
                e := SettingsWindow.ApiOf(m["api"]), key := m.Get("key", "")
                t0 := A_TickCount
                ApiSession.Test(e, r => this._Tested(key, r, t0))
            case "testAgent":
                e := SettingsWindow.AgentOf(m["agent"]), key := m.Get("key", "")
                t0 := A_TickCount
                CliAgentSession.Test(e, r => this._Tested(key, r, t0))
            case "models":
                e := SettingsWindow.ApiOf(m["api"]), key := m.Get("key", "")
                ApiSession.ListModels(e, r => this.gui ? this.Post(Map("type", "models", "key", key
                    , "ok", r.ok ? 1 : 0, "models", r.models, "error", r.error)) : 0)
            case "openUrl":
                url := m.Get("url", "")
                if (url ~= "i)^https://[\w.-]+(/[\w./?=&%#-]*)?$")
                    Run(url)
            case "openConfig":
                Run('notepad.exe "' this.app.configPath '"')
            case "debug":
                this.app.ToggleDebug()
            case "reload":
                this.app.LoadConfig(true)
            case "readme":
                Run('notepad.exe "' A_ScriptDir '\docs\详细说明.md"')
            case "dictState":
                this._PostDict()
            case "dictDownload":
                DictData.Download((ok, text) => this.gui ? this._PostDict(ok ? "" : text) : 0)
                this._PostDict()
            case "dictRemove":
                DictData.Remove()
                this._PostDict()
            case "checkUpdate":
                Update.Check(r => this.gui ? this.Post(Map("type", "update", "state", r.state, "text", r.text)) : 0)
            case "openUpdatePage":
                Run(Update.pageUrl)
            case "applyUpdate":
                this.app.ApplyUpdate()
            case "save":
                this._Save(m["values"], m["agents"], m["apis"], m.Get("startup", 0))
            case "pause":
                this.app.TogglePause()
        }
    }

    _PostDict(err := "") {
        this.Post(Map("type", "dict", "state", DictData.State(), "size", DictData.sizeText, "error", err))
    }

    _Tested(key, r, t0) {
        if !this.gui
            return
        reply := Trim(r.text, " `t`r`n")
        this.Post(Map("type", "tested", "key", key, "ok", r.ok ? 1 : 0
            , "text", r.ok ? "连接成功（" Round((A_TickCount - t0) / 1000, 1) " 秒）：" SubStr(reply, 1, 60) : r.error))
    }

    _Save(v, agentList, apiList, startup) {
        get := k => Trim(String(v.Get(k, "")), ' `t"')
        fail := msg => this.Post(Map("type", "saveError", "text", msg))
        values := Map()
        for k in ["Provider", "ClaudePath", "CodexPath", "CodexModel", "KeyHotkey", "MenuStyle"]
            values[k] := get(k)
        values["ExtraArgs"] := Trim(String(v.Get("ExtraArgs", "")))   ; 参数里可能有引号，不去掉
        for k in ["Warm", "AutoUpdate", "CodexWarm", "EnableLongPress", "EnableCtrlRButton"]
            values[k] := v.Get(k, 0) ? 1 : 0

        for k in ["LongPressMs", "TimeoutSec"] {
            n := get(k)
            if !IsInteger(n)
                return fail((k = "LongPressMs" ? "长按时长" : "超时时间") "必须是整数。")
            values[k] := Integer(n)
        }
        if (values["LongPressMs"] < 100 || values["LongPressMs"] > 2000)
            return fail("长按时长应在 100 ~ 2000 毫秒之间。")
        if (values["TimeoutSec"] < 10 || values["TimeoutSec"] > 1800)
            return fail("超时时间应在 10 ~ 1800 秒之间。")
        for k in ["ClaudePath", "CodexPath"] {
            p := ResolveCliPath(values[k])
            if (p != "" && (!FileExist(p) || InStr(FileExist(p), "D") || !(p ~= "i)\.(exe|cmd|bat)$")))
                return fail((k = "ClaudePath" ? "Claude" : "Codex") " 程序路径无效：请指向存在的 .exe / .cmd / .bat 文件，或留空自动检测。")
        }

        ; 本地 agent 与 API：名称不能为空、不能重复、不能含 [ ] =
        agents := [], apis := [], seen := Map()
        seen.CaseSense := "Off"
        check(name, kind) {
            if (name = "")
                return kind "的名称不能为空。"
            if (name ~= "[\[\]=;\r\n]")
                return kind "「" name "」的名称不能包含 [ ] = 或分号"
            if seen.Has(kind name)
                return kind "名称「" name "」重复了。"
            seen[kind name] := 1
            return ""
        }
        for m in agentList {
            a := SettingsWindow.AgentOf(m)
            if (err := check(a.name, "本地 agent"))
                return fail(err)
            if (a.command = "")
                return fail("本地 agent「" a.name "」需要填写命令。")
            if (a.name = "claude" || a.name = "codex")
                return fail("本地 agent 不能叫 " a.name "（与内置引擎重名）。")
            agents.Push(a)
        }
        for m in apiList {
            a := SettingsWindow.ApiOf(m)
            if (err := check(a.name, "API"))
                return fail(err)
            if !(a.baseUrl ~= "i)^https?://")
                return fail("API「" a.name "」的接口地址应以 https:// 开头。")
            if (a.model = "")
                return fail("API「" a.name "」需要填写模型名。")
            apis.Push(a)
        }

        ; 选中的引擎必须能用
        provider := values["Provider"]
        problem := ""
        if (provider = "claude")
            problem := DetectClaude(values["ClaudePath"]) = "" ? "没有找到 Claude CLI。请填写程序路径，或换一个引擎。" : ""
        else if (provider = "codex")
            problem := DetectCodex(values["CodexPath"]) = "" ? "没有找到 Codex CLI。请填写程序路径，或换一个引擎。" : ""
        else {
            found := ""
            for e in (SubStr(provider, 1, 4) = "api:" ? apis : agents)
                if (RegExReplace(provider, "^(api|agent):") = e.name)
                    found := e
            if !found
                problem := "当前引擎不存在，请重新选择。"
            else if (SubStr(provider, 1, 6) = "agent:")
                problem := CliAgentSession.Resolve(found.command, &prog, &rest) = "" ? "找不到「" found.name "」的命令 " prog "。" : ""
            else if (ApiKeyFor(found) = "" && !IsLocalUrl(found.baseUrl))
                problem := "当前引擎「" found.name "」还没有 API Key。请填写，或设置环境变量 " EnvKeyName(found.name) "。"
        }
        if (problem != "")
            return fail(problem)
        if (values["KeyHotkey"] != "" && values["KeyHotkey"] != this.app.cfg.keyHotkey) {
            try Hotkey(values["KeyHotkey"], (*) => 0, "Off")
            catch
                return fail("键盘快捷键写法无效：" values["KeyHotkey"])
        }

        try this.app.WriteConfig(values, agents, apis)
        catch as e
            return fail("保存失败：" e.Message)
        if ((startup ? true : false) != (this.app.StartupEnabled() ? true : false))
            try this.app.ToggleStartup()
        this.app.LoadConfig(false)
        this.Close()
        TrayTip("设置已保存。新打开的窗口使用 " EngineLabel(provider) "。", APP_NAME)
    }

    OnClose() {
        SettingsWindow.current := ""
    }
}
