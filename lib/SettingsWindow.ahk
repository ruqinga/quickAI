; 设置窗口（WebView2，页面在 ui\settings.html）：引擎、触发方式、通用选项
class SettingsWindow extends WebWindow {
    static current := ""

    static Open(app) {
        w := SettingsWindow.current
        if (w && w.gui) {
            try WinActivate("ahk_id " w.gui.Hwnd)
            return
        }
        MouseGetPos(&mx, &my)
        SettingsWindow.current := SettingsWindow(app, mx, my)
    }

    __New(app, mx, my) {
        this.app := app
        this.centered := false
        super.__New("settings.html", 620, 640, mx, my, "quickAI 设置")
        this.Post(this._InitData())
    }

    _InitData() {
        c := this.app.cfg
        return Map("type", "init"
            , "cfg", Map("Provider", c.provider
                , "ClaudePath", c.claudePathSetting, "ExtraArgs", c.extraArgs, "Warm", c.warm
                , "CodexPath", c.codexPathSetting, "CodexModel", c.codexModel
                , "DeepSeekApiKey", c.deepSeekKeySetting, "DeepSeekModel", c.deepSeekModel, "DeepSeekBaseUrl", c.deepSeekBaseUrl
                , "LongPressMs", c.longPressMs, "EnableLongPress", c.enableLongPress, "EnableCtrlRButton", c.enableCtrlRButton
                , "KeyHotkey", c.keyHotkey, "MenuStyle", c.menuStyle, "TimeoutSec", c.timeoutSec)
            , "startup", this.app.StartupEnabled() ? 1 : 0
            , "envKey", EnvGet("DEEPSEEK_API_KEY") != "" ? 1 : 0
            , "configPath", this.app.configPath
            , "detect", this._Detect(c.claudePathSetting, c.codexPathSetting))
    }

    _Detect(claudeSetting, codexSetting) => Map(
        "claude", DetectClaude(Trim(claudeSetting, ' "')),
        "codex", DetectCodex(Trim(codexSetting, ' "')))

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
            case "browse":
                this.gui.Opt("+OwnDialogs")
                label := m.Get("engine", "") = "codex" ? "Codex" : "Claude"
                path := FileSelect(1, m.Get("current", ""), "选择 " label " CLI 程序", "CLI 程序 (*.exe; *.cmd; *.bat)")
                if (path != "")
                    this.Post(Map("type", "browsed", "engine", m["engine"], "path", path))
            case "test":
                key := DeepSeekKey(Trim(m.Get("key", "")))
                t0 := A_TickCount
                DeepSeekSession.Test(key, Trim(m.Get("model", "")), Trim(m.Get("baseUrl", ""))
                    , r => this.gui ? this.Post(Map("type", "tested", "ok", r.ok ? 1 : 0
                        , "text", r.ok ? "连接成功（" Round((A_TickCount - t0) / 1000, 1) " 秒）" : r.error)) : 0)
            case "openUrl":
                Run("https://platform.deepseek.com/api_keys")
            case "openConfig":
                Run('notepad.exe "' this.app.configPath '"')
            case "openModules":
                Run('explorer.exe "' A_ScriptDir '\modules"')
            case "save":
                this._Save(m["values"], m.Get("startup", 0))
        }
    }

    _Save(v, startup) {
        get := k => Trim(String(v.Get(k, "")), ' `t"')
        values := Map()
        for k in ["Provider", "ClaudePath", "ExtraArgs", "CodexPath", "CodexModel", "DeepSeekApiKey", "DeepSeekModel", "DeepSeekBaseUrl", "KeyHotkey", "MenuStyle"]
            values[k] := get(k)
        values["ExtraArgs"] := Trim(String(v.Get("ExtraArgs", "")))   ; 参数里可能有引号，不去掉
        for k in ["Warm", "EnableLongPress", "EnableCtrlRButton"]
            values[k] := v.Get(k, 0) ? 1 : 0
        fail := msg => this.Post(Map("type", "saveError", "text", msg))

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
        if (values["DeepSeekBaseUrl"] != "" && !(values["DeepSeekBaseUrl"] ~= "i)^https?://"))
            return fail("接口地址应以 https:// 开头。")
        provider := values["Provider"]
        if (provider = "claude" && DetectClaude(values["ClaudePath"]) = "")
            return fail("没有找到 Claude CLI。请填写程序路径，或换一个引擎。")
        if (provider = "codex" && DetectCodex(values["CodexPath"]) = "")
            return fail("没有找到 Codex CLI。请填写程序路径，或换一个引擎。")
        if (provider = "deepseek" && DeepSeekKey(values["DeepSeekApiKey"]) = "")
            return fail("请填写 DeepSeek API Key（或设置环境变量 DEEPSEEK_API_KEY）。")
        if (values["KeyHotkey"] != "" && values["KeyHotkey"] != this.app.cfg.keyHotkey) {
            try Hotkey(values["KeyHotkey"], (*) => 0, "Off")
            catch
                return fail("键盘快捷键写法无效：" values["KeyHotkey"])
        }

        try this.app.WriteConfig(values)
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
