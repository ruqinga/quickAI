; quickAI —— 长按右键（或 Ctrl+右键）对选中文字调用 AI：本地 agent（Claude / Codex / 任意命令行）或 OpenAI 兼容 API
#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent
CoordMode "Mouse", "Screen"

#Include lib\Json.ahk
#Include lib\Config.ahk
#Include lib\ClaudeRunner.ahk
#Include lib\Windows.ahk
#Include lib\WebWindows.ahk
#Include lib\CodexSession.ahk
#Include lib\WinOcr.ahk
#Include lib\NetClient.ahk
#Include lib\TurnSession.ahk
#Include lib\SettingsWindow.ahk
#Include lib\Workspace.ahk
#Include lib\Plugins.ahk
#Include lib\ScreenSnip.ahk
#Include lib\FileActions.ahk
#Include lib\Snippets.ahk
#Include lib\Basket.ahk
#Include lib\BasketWindows.ahk
#Include lib\SlideMenu.ahk
#Include lib\RadialMenu.ahk

global APP_NAME := "quickAI"
global DEBUG_ITEM := "调试模式（记录轮盘读到了什么）"
global WARM_ITEM := "预热加速（当前本地 agent 常驻后台，更快）"
global DATA_DIR := EnvGet("LOCALAPPDATA") "\quickAI"
EnablePerMonitorDpi()   ; 必须在创建任何窗口之前
; 独立的任务栏分组（不和其它 AutoHotkey 脚本合在一起，任务栏显示 quickAI 图标）
DllCall("shell32\SetCurrentProcessExplicitAppUserModelID", "WStr", "quickAI.App")
OnError(LogError)
global App := QuickAIApp()
App.Init()

; 未处理的错误写入 %LOCALAPPDATA%\quickAI\error.log（仍会弹出 AHK 的错误框）
LogError(e, mode) {
    try FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") "  " e.Message "  " (e.HasProp("What") ? e.What : "")
        . "  line " (e.HasProp("Line") ? e.Line : "") "`n", DATA_DIR "\error.log", "UTF-8")
    return 0
}

; 配置文件：优先用环境变量 QUICKAI_CONFIG 指定的文件，其次脚本旁的 actions.ini。
; actions.ini 不存在时（例如刚从仓库下载），从 actions.example.ini 复制一份。
EnsureConfig(dir) {
    p := EnvGet("QUICKAI_CONFIG")
    if (p != "")
        return p
    p := dir "\actions.ini"
    if !FileExist(p) && FileExist(dir "\actions.example.ini")
        FileCopy(dir "\actions.example.ini", p)
    return p
}

; 当前剪贴板里有哪些格式（只取名称）
ClipFormats() {
    out := "", f := 0
    if !DllCall("OpenClipboard", "Ptr", A_ScriptHwnd)
        return "打不开剪贴板"
    while (f := DllCall("EnumClipboardFormats", "UInt", f)) {
        name := Buffer(256, 0)
        n := DllCall("GetClipboardFormatNameW", "UInt", f, "Ptr", name, "Int", 128)
        out .= (out = "" ? "" : ",") (n ? StrGet(name, "UTF-16") : f)
        if (A_Index >= 12)
            break
    }
    DllCall("CloseClipboard")
    return out = "" ? "空" : out
}

class QuickAIApp {
    Init() {
        this.configPath := EnsureConfig(A_ScriptDir)
        DirCreate(DATA_DIR "\tmp")
        DirCreate(DATA_DIR "\work")
        try FileDelete(DATA_DIR "\tmp\*")   ; 清理上次残留的临时文件
        ScreenSnip.tmpDir := DATA_DIR "\tmp"
        TurnSession.tmpDir := DATA_DIR "\tmp"
        NetClient.dataDir := DATA_DIR "\webview-net"
        NetClient.uiDir := A_ScriptDir "\ui"
        ClaudeSession.workDir := DATA_DIR "\work"
        OnExit((*) => WarmPool.Shutdown())   ; 退出时结束待命 / 对话中的 claude 进程
        OnExit((reason, code) => (FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") "  exit: " reason " code=" code "`n"
            , DATA_DIR "\exit.log", "UTF-8"), 0))
        History.dir := DATA_DIR "\history"
        PluginGate.file := DATA_DIR "\allowed-plugins.txt"
        Classifier.file := A_ScriptDir "\classify.md"
        Classifier.example := A_ScriptDir "\classify.example.md"
        try History.Purge()
        Snippets.file := A_ScriptDir "\snippets.txt"
        Snippets.example := A_ScriptDir "\snippets.example.txt"
        this.cfg := ""
        this.claudePath := ""
        this.paused := false
        this.startupLink := A_Startup "\quickAI.lnk"
        this.iconPath := A_ScriptDir "\assets\quickAI.ico"
        if FileExist(this.iconPath)
            TraySetIcon(this.iconPath)
        this.RepairShortcuts()   ; 文件夹移动过后，自动修正开机自启与启动快捷方式

        ; 界面：WebView2（Apple 风格）；不可用时退回原生窗口
        this.useWeb := true
        WebWindow.uiDir := A_ScriptDir "\ui"
        WebWindow.dataDir := DATA_DIR "\webview"
        WebWindow.iconPath := this.iconPath
        try WebWindow.Warmup().catch(e => (this.useWeb := false))
        catch
            this.useWeb := false

        HotIf((*) => ChatWindow.InputFocused())
        Hotkey("+Enter", ChatWindow.InsertNewline)
        HotIf()

        this.SetupTray()
        this.LoadConfig(true)   ; 启动时弹通知，确认已在运行
    }

    LoadConfig(notify := true) {
        try {
            cfg := AppConfig(this.configPath)
        } catch as e {
            MsgBox("读取配置失败：`n" this.configPath "`n`n" e.Message, APP_NAME, "Icon!")
            return
        }
        this.cfg := cfg
        if cfg.debug {
            try A_TrayMenu.Check(DEBUG_ITEM)
        } else {
            try A_TrayMenu.Uncheck(DEBUG_ITEM)
        }
        this.claudePath := DetectClaude(cfg.claudePathSetting)
        this.codexPath := DetectCodex(cfg.codexPathSetting)
        this.UpdateProviderMenu()
        this.ApplyHotkeys()
        Snippets.Start(cfg.snippets, cfg.excludeExe)
        this.ApplyWarm()
        msg := "已启动（" EngineLabel(cfg.provider) "），加载了 " cfg.actions.Length " 个动作。长按右键即可使用。"
        problem := this.EngineProblem(cfg.provider)
        if (problem != "")
            msg .= "`n⚠ " problem "，请在托盘 →“设置…”里填写。"
        A_IconTip := APP_NAME " · " EngineLabel(cfg.provider) "`n" (this.paused ? "已暂停" : "长按右键 " cfg.longPressMs "ms 打开菜单")
        if (notify || problem != "")
            TrayTip(msg, APP_NAME)
        if (SubStr(cfg.provider, 1, 4) = "api:" && this.useWeb)
            SetTimer(() => NetClient.Start(), -3000)   ; 提前准备好网络组件，第一次请求更快
    }

    ; 当前引擎缺什么（空 = 可用）
    EngineProblem(engine, cfg := "") {
        cfg := cfg ? cfg : this.cfg
        if (engine = "claude")
            return DetectClaude(cfg.claudePathSetting) = "" ? "未找到 Claude CLI" : ""
        if (engine = "codex")
            return DetectCodex(cfg.codexPathSetting) = "" ? "未找到 Codex CLI" : ""
        e := cfg.Engine(engine)
        if !e
            return "找不到引擎「" EngineLabel(engine) "」的配置"
        if (e.kind = "agent")
            return CliAgentSession.Resolve(e.command, &prog, &rest) = "" ? "找不到「" e.name "」的命令 " prog : ""
        if (e.baseUrl = "" || e.model = "")
            return "「" e.name "」缺少接口地址或模型名"
        if (ApiKeyFor(e) = "" && !IsLocalUrl(e.baseUrl))
            return "未设置「" e.name "」的 API Key"
        if !this.useWeb
            return "API 需要 Microsoft Edge WebView2 Runtime"
        return ""
    }

    ApplyHotkeys() {
        if !this.HasOwnProp("hotIfFn") {
            this.hotIfFn := ObjBindMethod(this, "TriggerAllowed")
            this.onR := ObjBindMethod(this, "OnRButton")
            this.onCtrlR := ObjBindMethod(this, "OnCtrlRButton")
        }
        HotIf(this.hotIfFn)
        Hotkey("*RButton", this.onR, this.cfg.enableLongPress ? "On" : "Off")
        Hotkey("^RButton", this.onCtrlR, this.cfg.enableCtrlRButton ? "On" : "Off")
        HotIf()
        ; 键盘快捷键（笔记本触控板也能用）
        if (this.HasOwnProp("keyHotkey") && this.keyHotkey != "")
            try Hotkey(this.keyHotkey, "Off")
        this.keyHotkey := this.cfg.keyHotkey
        if (this.keyHotkey != "") {
            try Hotkey(this.keyHotkey, (*) => this.OnKeyHotkey(), "On")
            catch as e
                TrayTip("快捷键 " this.keyHotkey " 无效：" e.Message, APP_NAME)
        }
        if (this.HasOwnProp("basketKey") && this.basketKey != "")
            try Hotkey(this.basketKey, "Off")
        this.basketKey := this.cfg.basketHotkey
        if (this.basketKey != "") {
            try Hotkey(this.basketKey, (*) => this.OnBasketHotkey(), "On")
            catch as e
                TrayTip("快捷键 " this.basketKey " 无效：" e.Message, APP_NAME)
        }
    }

    ; 资料篮快捷键：记住当前窗口；选中的文字直接收进资料篮，没选中则截图
    OnBasketHotkey() {
        target := WinExist("A")
        if (CandidateWindow.current && CandidateWindow.current.gui && CandidateWindow.current.gui.Hwnd = target)
            return   ; 资料篮自己在前台
        MouseGetPos(&mx, &my)
        exe := ""
        try exe := WinGetProcessName("ahk_id " target)
        KeyWait("Ctrl"), KeyWait("Alt")
        selected := ""
        if !Candidates.IsTerminal(exe) {   ; 终端里 Ctrl+C 会中断正在运行的命令
            saved := ClipSave()
            if (IsObject(saved) && ClipSet("")) {
                Send("^c")
                if ClipWait(0.4)
                    try selected := Trim(A_Clipboard, " `t`r`n")
                ClipSet(saved)
            }
        }
        if !this.useWeb {
            this.ShowBasket()
            return
        }
        BasketCapture(this, target, selected, RegExReplace(exe, "i)\.exe$"), mx, my)
    }

    ; 托盘入口：只打开，不收取
    ShowBasket(target := 0, draft := "", mx := "", my := "") {
        if !this.useWeb {
            MsgBox("资料篮需要 Microsoft Edge WebView2 Runtime。", APP_NAME)
            return
        }
        if (mx = "")
            MouseGetPos(&mx, &my)
        CandidateWindow.Open(this, target, draft, mx, my)
    }

    OnKeyHotkey() {
        MouseGetPos(&x0, &y0)
        this.MenuSelect(x0, y0, "key")
    }

    ; 鼠标下的窗口属于排除列表时，右键完全不拦截
    TriggerAllowed(*) {
        if !this.cfg || !this.cfg.excludeExe.Length
            return true
        try {
            MouseGetPos(, , &hwnd)
            exe := StrLower(WinGetProcessName("ahk_id " hwnd))
            for e in this.cfg.excludeExe
                if (e = exe)
                    return false
        }
        return true
    }

    ; 长按判定：短按 → 原样补发右键；拖动 → 原样补发按下/松开；按满阈值 → 菜单
    OnRButton(*) {
        MouseGetPos(&x0, &y0)
        start := A_TickCount
        loop {
            if !GetKeyState("RButton", "P") {
                Send("{Blind}{RButton}")
                return
            }
            MouseGetPos(&x, &y)
            if (Abs(x - x0) > 8 || Abs(y - y0) > 8) {
                Send("{Blind}{RButton down}")
                KeyWait("RButton")
                Send("{Blind}{RButton up}")
                return
            }
            if (A_TickCount - start >= this.cfg.longPressMs)
                break
            Sleep(10)
        }
        this.MenuSelect(x0, y0, "hold")
    }

    OnCtrlRButton(*) {
        MouseGetPos(&x0, &y0)
        KeyWait("RButton")
        this.MenuSelect(x0, y0, "click")
    }

    ; hold：滑到某项松开即执行，菜单外松开取消
    ; click：单击某项执行，点菜单外或按 Esc 取消
    ; key：数字键直接执行；方向键 / Tab 选择 + 回车执行；也可以单击；Esc 取消
    ; 菜单不抢焦点，期间在后台向原程序发 Ctrl+C 读取选中文字
    MenuSelect(x0, y0, mode) {
        acts := this.cfg.actions
        if (this.cfg.menuStyle = "list") {
            foot := Map("hold", ["按住右键 · 滑到功能上松开", "在菜单外松开取消"]
                , "click", ["单击选择功能", "Esc 取消"], "key", ["↑↓ 选择 · 回车执行", "Esc 取消"])[mode]
            sm := SlideMenu(acts, x0, y0, foot[1], foot[2])
        } else {
            sm := RadialMenu(acts, x0, y0, mode)   ; 轮盘：按方向选择，中心圈 = 取消
        }

        text := "", idx := 0, ih := "", paths := "", seen := ""
        source := "?"
        try source := WinGetProcessName("A") " / " WinGetClass("A")
        ; 出任何错都要关掉菜单，否则轮盘会一直停在屏幕上
        try {
            saved := ClipSave()
            deadline := A_TickCount + this.cfg.clipWaitSec * 1000
            clipDone := false
            if (IsObject(saved) && ClipSet(""))
                Send("^c")
            else {   ; 剪贴板被别的程序占着：这次不读选中文字
                clipDone := true, saved := 0
                sm.SetContext(0)
            }

            ; 键盘模式：拦截按键（不让它们落到原程序里），修饰键放行
            ih := ""
            if (mode = "key") {
                this.lastKey := ""
                ih := InputHook("L0 I")
                ih.KeyOpt("{All}", "NS")
                ih.KeyOpt("{LCtrl}{RCtrl}{LAlt}{RAlt}{LShift}{RShift}{LWin}{RWin}", "-NS")
                ih.OnKeyDown := (h, vk, sc) => (this.lastKey := (GetKeyState("Shift") ? "+" : "") GetKeyName(Format("vk{:x}sc{:x}", vk, sc)))
                ih.Start()
            }
            MouseGetPos(&lastX, &lastY)

            loop {
                if !clipDone {
                    if (paths := Files.FromClipboard()) {   ; 选中的是文件 / 文件夹
                        clipDone := true
                        sm.SetContext(0, "", paths)
                    } else if DllCall("IsClipboardFormatAvailable", "UInt", 13) {   ; CF_UNICODETEXT
                        try text := A_Clipboard
                        clipDone := true
                        sm.SetContext(StrLen(Trim(text, " `t`r`n")), Trim(text, " `t`r`n"))
                    } else if (A_TickCount > deadline) {
                        clipDone := true, seen := this.cfg.debug ? ClipFormats() : ""
                        sm.SetContext(0)
                    }
                    if clipDone {
                        if IsObject(saved)
                            ClipSet(saved)
                        saved := 0
                    }
                }
                MouseGetPos(&mx, &my)
                if (mode != "key" || mx != lastX || my != lastY) {   ; 键盘模式下只在鼠标移动时跟随
                    idx := sm.Track(mx, my)
                    lastX := mx, lastY := my
                }
                if (mode = "hold") {
                    if !GetKeyState("RButton", "P")
                        break
                } else if (mode = "key") {
                    k := this.lastKey, this.lastKey := ""
                    if (k = "Escape") {
                        idx := 0
                        break
                    }
                    if (k ~= "^(Numpad)?[1-8]$") {
                        n := Integer(SubStr(k, -1))
                        if (n <= acts.Length) {
                            idx := n
                            break
                        }
                    } else if (k = "Enter" || k = "NumpadEnter") {
                        idx := sm.hot
                        break
                    } else if (k != "") {
                        idx := sm.MoveHot(k)
                    }
                    if GetKeyState("LButton", "P") {
                        KeyWait("LButton")
                        MouseGetPos(&mx, &my)
                        idx := sm.Track(mx, my)
                        break
                    }
                } else {
                    if GetKeyState("Escape", "P") {
                        idx := 0
                        break
                    }
                    if (GetKeyState("LButton", "P") || GetKeyState("RButton", "P")) {
                        KeyWait("LButton"), KeyWait("RButton")
                        break
                    }
                }
                Sleep(12)
            }
            if !clipDone {   ; 松得比复制完成还快：最后再等一下
                if ClipWait(Max(0.1, (deadline - A_TickCount) / 1000), 0) {
                    if !(paths := Files.FromClipboard())
                        try text := A_Clipboard
                }
                if IsObject(saved)
                    ClipSet(saved)
                saved := 0
            }
        } catch as e {
            LogError(e, "")
            idx := 0
        } finally {
            if ih
                try ih.Stop()
            try sm.Destroy()
        }
        this.LogMenu(mode, source, text, paths, seen, idx ? acts[idx].name : "取消")
        if idx
            this.RunAction(acts[idx], text, x0, y0, paths)
    }

    ; 调试模式下排查“没读到选中内容”用：只记来源程序、读到的类型和扩展名，不记文字、文件名和路径
    LogMenu(mode, source, text, paths, seen, chosen) {
        if !this.cfg.debug
            return
        got := "什么都没有（剪贴板格式：" (seen = "" ? "未记录" : seen) "）"
        if paths {
            exts := ""
            for p in paths
                exts .= " " (Files.IsDir(p) ? "文件夹" : "." Files.Ext(p))
            got := "文件" exts
        } else if (text != "")
            got := "文字 " StrLen(text) " 字"
        try {
            log := DATA_DIR "\menu.log"
            if (FileExist(log) && FileGetSize(log) > 200000)
                FileDelete(log)
            FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") "  " mode "  " source "  读到：" got "  选择：" chosen "`n", log, "UTF-8")
        }
    }

    RunAction(a, text, mx, my, paths := "") {
        if paths {
            RunOnFiles(this, a, paths, mx, my)
            return
        }
        if (a.type = "dictionary") {
            if this.useWeb
                WebDictionaryWindow.Open(text, mx, my)
            else
                MsgBox("查词需要 Microsoft Edge WebView2 Runtime。", APP_NAME)
            return
        }
        if (a.type = "basket") {
            if this.useWeb
                BasketAdd(text, mx, my)
            else
                MsgBox("资料篮需要 Microsoft Edge WebView2 Runtime。", APP_NAME)
            return
        }
        if (a.type = "command") {
            if (a.needSelection && Trim(text, " `t`r`n") = "")
                TrayTip("先选中文字，再运行「" a.name "」。", APP_NAME)
            else if !this.useWeb
                MsgBox("命令插件需要 Microsoft Edge WebView2 Runtime。", APP_NAME)
            else if PluginGate.Confirm(a)
                CommandWindow(this, a, text, mx, my)
            return
        }
        if (this.cfg.provider != "claude") {
            a := a.Clone()
            a.title := StrReplace(a.title, "Claude", EngineLabel(this.cfg.provider))
        }
        if (a.needSelection && Trim(text, " `t`r`n") = "") {
            ToolTip("未检测到选中文字", mx + 16, my + 16)
            SetTimer(() => ToolTip(), -1800)
            return
        }
        if this.useWeb {
            if (a.type = "chat")
                WebChatWindow(this, a, text, mx, my)
            else if (a.type = "translate")
                WebTranslateWindow(this, a, text, mx, my)
            else
                WebResultWindow(this, a, text, mx, my)
            return
        }
        ; 退回原生窗口
        if (a.type = "chat") {
            ChatWindow(this, a, text, mx, my)
            return
        }
        stdin := InStr(a.prompt, "{text}") ? FillTemplate(a.prompt, Map("text", text)) : a.prompt "`n`n" text
        win := ResultWindow(a.title, a.busyText, this.cfg.fontSize, mx, my)
        win.job := this.CreateJob(a, stdin, (r) => win.SetResult(r))
    }


    Snapshot() {
        copy := this.Clone()
        copy.root := this.HasOwnProp("root") ? this.root : this
        copy.cfg := this.cfg.Clone()
        return copy
    }

    NewSession(action, sessionId := "") {
        p := this.cfg.provider
        if (p = "codex") {
            if (sessionId != "")
                return CodexSession(this.codexPath, this.cfg.codexModel, sessionId)
            return WarmPool.Take(this.WarmKey(), this.WarmFactory())
        }
        if (p != "claude") {
            e := this.cfg.Engine(p)
            if (e && e.kind = "api")
                return ApiSession(e)
            if (e && e.kind = "agent")
                return WarmPool.Take(this.WarmKey(), this.WarmFactory())
            return TurnSession("找不到引擎「" EngineLabel(p) "」的配置。请在托盘 →“设置…”里重新选择。")
        }
        args := this.ArgsFor(action)
        if (sessionId != "")
            return ClaudeSession(this.claudePath, args " --resume " sessionId)
        path := this.claudePath
        return WarmPool.Take("claude|" path "|" args, () => ClaudeSession(path, args))
    }

    ; 预热：当前引擎是本地 agent 时，“同一种会话”的标识与新建方法（API 没有预热）
    WarmKey(args := "") {
        p := this.cfg.provider
        if (p = "claude")
            return "claude|" this.claudePath "|" (args != "" ? args : Trim(this.cfg.extraArgs))
        if (p = "codex")
            return "codex|" this.codexPath "|" this.cfg.codexModel
        e := this.cfg.Engine(p)
        return (e && e.kind = "agent") ? "agent|" e.name "|" e.command "|" e.warm : ""
    }

    WarmFactory() {
        p := this.cfg.provider
        if (p = "claude") {
            path := this.claudePath, args := Trim(this.cfg.extraArgs)
            return () => ClaudeSession(path, args)
        }
        if (p = "codex") {
            path := this.codexPath, model := this.cfg.codexModel
            return () => CodexSession(path, model, "")
        }
        e := this.cfg.Engine(p)
        return (e && e.kind = "agent") ? () => CliAgentSession(e, e.warm) : ""
    }

    ; 当前引擎的预热开关：1 / 0；API 返回 -1（不适用）
    WarmOf(p := "") {
        p := p != "" ? p : this.cfg.provider
        if (p = "claude")
            return this.cfg.warm ? 1 : 0
        if (p = "codex")
            return this.cfg.codexWarm ? 1 : 0
        e := this.cfg.Engine(p)
        return (e && e.kind = "agent") ? (e.warm ? 1 : 0) : -1
    }

    ; 备用原生窗口使用：一次问答
    CreateJob(action, text, callback, sessionId := "") =>
        SessionJob(this.NewSession(action, sessionId), text, this.cfg.timeoutSec, callback)

    AllEngines() {
        list := ["claude", "codex"]
        for e in this.cfg.agents
            list.Push(e.id)
        for e in this.cfg.apis
            list.Push(e.id)
        return list
    }

    ; 托盘“引擎”子菜单：本地 agent 一组、API 一组，当前引擎打勾
    UpdateProviderMenu() {
        m := this.engineMenu
        m.Delete()
        prevApi := false
        for id in this.AllEngines() {
            isApi := SubStr(id, 1, 4) = "api:"
            if (isApi && !prevApi)
                m.Add()
            prevApi := isApi
            label := EngineLabel(id) (isApi ? "（API）" : "（本地）")
            m.Add(label, ObjBindMethod(this, "OnProviderMenu", id))
            if (this.cfg.provider = id)
                m.Check(label)
        }
        m.Add()
        m.Add("添加或修改引擎…", (*) => this.ShowSettings())
    }

    OnProviderMenu(engine, *) => this.SetProvider(engine)

    SetProvider(engine) {
        problem := this.EngineProblem(engine)
        if (problem != "") {
            TrayTip(problem "，请先在设置里填写。", APP_NAME)
            this.ShowSettings()
            return
        }
        try this.WriteConfig(Map("Provider", engine))
        catch as e {
            MsgBox("无法保存设置：" e.Message, APP_NAME)
            return
        }
        this.LoadConfig(false)
        TrayTip("已切换到 " EngineLabel(engine) "，新窗口生效。", APP_NAME)
    }

    ; 把 [General] 里的若干键写回配置文件（保留注释与其它内容；没有的键加在 [General] 下面）
    ; agents / apis 给出时，同时重写所有 [Agent.*] / [Api.*] 节
    WriteConfig(values, agents := "", apis := "") {
        txt := FileRead(this.configPath, "UTF-8")
        if (agents is Array)
            txt := RewriteEngineSections(txt, agents, apis)
        for key, value in values {
            value := String(value)
            if InStr(value, "`n") || InStr(value, "`r")
                throw Error(key " 不能包含换行")
            pattern := "im)^[ \t]*" key "[ \t]*=.*$"
            if RegExMatch(txt, pattern)
                txt := RegExReplace(txt, pattern, key "=" StrReplace(value, "$", "$$"), , 1)
            else if InStr(txt, "[General]")
                txt := StrReplace(txt, "[General]", "[General]`r`n" key "=" value, , , 1)
            else
                txt := "[General]`r`n" key "=" value "`r`n" txt
        }
        f := FileOpen(this.configPath, "w", "UTF-8-RAW")
        f.Write(txt), f.Close()
    }

    ShowWorkspace() {
        if !this.useWeb {
            MsgBox("工作窗口需要 Microsoft Edge WebView2 Runtime。", APP_NAME)
            return
        }
        WorkspaceWindow.Open(this)
    }

    ShowSettings() {
        if !this.useWeb {
            Run('notepad.exe "' this.configPath '"')
            return
        }
        SettingsWindow.Open(this)
    }

    ArgsFor(a) => Trim(this.cfg.extraArgs " " a.args)

    ListModels(e, onDone) => ApiSession.ListModels(e, onDone)

    ; 预热加速：当前引擎是本地 agent（Claude / Codex / 命令行 agent）且开了预热时，
    ; 后台常驻一个已启动好的会话，每次调用省掉程序启动时间（Claude 约 2~4 秒、约 200 MB 内存）
    ApplyWarm() {
        w := this.WarmOf()
        WarmPool.Configure(w = 1 && !this.paused, this.WarmKey(), this.WarmFactory(), this.cfg.warmRecycleMin)
        try {
            (w = 1) ? A_TrayMenu.Check(WARM_ITEM) : A_TrayMenu.Uncheck(WARM_ITEM)
            (w = -1) ? A_TrayMenu.Disable(WARM_ITEM) : A_TrayMenu.Enable(WARM_ITEM)
        }
    }

    ToggleWarm() {
        w := this.WarmOf()
        if (w = -1)
            return
        on := !w, p := this.cfg.provider, name := EngineLabel(p)
        try {
            if (p = "claude")
                this.WriteConfig(Map("Warm", on ? 1 : 0))   ; 同步写回 actions.ini
            else if (p = "codex")
                this.WriteConfig(Map("CodexWarm", on ? 1 : 0))
            else {
                this.cfg.Engine(p).warm := on ? 1 : 0
                this.WriteConfig(Map(), this.cfg.agents, this.cfg.apis)
            }
        } catch as e {
            MsgBox("无法保存设置：" e.Message, APP_NAME)
            return
        }
        this.LoadConfig(false)
        TrayTip(on ? "已开启 " name " 的预热加速：后台常驻一个已启动好的进程，调用更快" : "已关闭 " name " 的预热加速：每次调用时再启动", APP_NAME)
    }

    SetupTray() {
        t := A_TrayMenu
        t.Delete()
        t.Add("工作窗口", (*) => this.ShowWorkspace())
        t.Add("资料篮…", (*) => this.ShowBasket())
        t.Add("设置…", (*) => this.ShowSettings())
        t.Add("缩写替换…", (*) => (Snippets.EnsureFile(), Run('notepad.exe "' Snippets.file '"')))
        t.Add()
        this.engineMenu := Menu()
        t.Add("引擎", this.engineMenu)
        t.Add()
        t.Add("重新加载配置", (*) => this.LoadConfig(true))
        t.Add("打开配置文件", (*) => Run('notepad.exe "' this.configPath '"'))
        t.Add("暂停/启用", (*) => this.TogglePause())
        t.Add(WARM_ITEM, (*) => this.ToggleWarm())
        t.Add("开机自启", (*) => this.ToggleStartup())
        t.Add(DEBUG_ITEM, (*) => this.ToggleDebug())
        if this.StartupEnabled()
            t.Check("开机自启")
        t.Add("打开说明", (*) => Run('notepad.exe "' A_ScriptDir '\README.md"'))
        t.Add("检查更新…", (*) => this.CheckUpdate())
        t.Add()
        t.Add("退出", (*) => ExitApp())
        t.Default := "设置…"
    }

    ToggleDebug() {
        on := !this.cfg.debug
        try this.WriteConfig(Map("Debug", on ? 1 : 0))
        catch as e {
            MsgBox("无法保存设置：" e.Message, APP_NAME)
            return
        }
        this.LoadConfig(false)
        TrayTip(on ? "调试模式已开启，记录在 " DATA_DIR "\menu.log" : "调试模式已关闭", APP_NAME)
    }

    CheckUpdate() {
        if !this.useWeb {   ; 没有 WebView2 时无法联网查询：直接打开项目页面
            Run(Update.pageUrl)
            return
        }
        Update.Check(done)
        done(r) {
            if (r.state != "newer")
                TrayTip(r.text, APP_NAME)
            else if (MsgBox(r.text "`n打开下载页面吗？", APP_NAME, "YesNo Iconi") = "Yes")
                Run(Update.pageUrl)
        }
    }

    TogglePause() {
        this.paused := !this.paused
        Suspend(this.paused ? 1 : 0)
        A_TrayMenu.ToggleCheck("暂停/启用")
        this.ApplyWarm()   ; 暂停期间不保留待命进程
        A_IconTip := APP_NAME "`n" (this.paused ? "已暂停" : "已启用")
        TrayTip(this.paused ? "已暂停，右键恢复系统默认行为" : "已启用", APP_NAME)
    }

    ; 快捷方式启动本脚本所需的目标 / 参数（编译成 exe 时直接启动 exe）
    LaunchTarget() => A_IsCompiled ? A_ScriptFullPath : A_AhkPath
    LaunchArgs() => A_IsCompiled ? "" : '"' A_ScriptFullPath '"'

    WriteShortcut(lnk) {
        FileCreateShortcut(this.LaunchTarget(), lnk, A_ScriptDir, this.LaunchArgs(), APP_NAME
            , FileExist(this.iconPath) ? this.iconPath : "")
    }

    ; 快捷方式是否指向当前这份脚本（文件夹被移动、换了 AutoHotkey 路径都会失效）
    ShortcutCurrent(lnk) {
        try {
            FileGetShortcut(lnk, &target, , &args)
            return (target = this.LaunchTarget() && Trim(args) = this.LaunchArgs() && FileExist(target))
        }
        return false
    }

    StartupEnabled() => FileExist(this.startupLink) != ""

    ; 已开启开机自启但快捷方式指向旧位置 → 重写；文件夹里的 quickAI.lnk 同理
    RepairShortcuts() {
        for lnk in [this.startupLink, A_ScriptDir "\quickAI.lnk"] {
            if (lnk != this.startupLink || FileExist(lnk)) && !this.ShortcutCurrent(lnk) {
                try this.WriteShortcut(lnk)
                catch as e
                    LogError(e, "repair-shortcut")
            }
        }
    }

    ToggleStartup() {
        if this.StartupEnabled() {
            FileDelete(this.startupLink)
            A_TrayMenu.Uncheck("开机自启")
            TrayTip("已取消开机自启", APP_NAME)
        } else {
            this.WriteShortcut(this.startupLink)
            A_TrayMenu.Check("开机自启")
            TrayTip("已设置开机自启", APP_NAME)
        }
    }
}
