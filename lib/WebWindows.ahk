; 基于 WebView2 的 Apple 风格窗口：无标题栏、Win11 圆角 + 系统阴影，界面在 ui\*.html
#Include WebView2\WebView2.ahk
#Include ClaudeStream.ahk
#Include EngineSwitch.ahk
#Include Files.ahk
#Include ChatPlugins.ahk

; ---------- 每显示器 DPI ----------
; 让本线程创建的窗口按“每显示器 DPI（v2）”工作：坐标、尺寸都是真实像素，
; 换显示器 / 改缩放时 WebView2 内容与窗口始终一致（否则会出现内容只占窗口一部分的情况）
EnablePerMonitorDpi() => DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")

; 某个屏幕坐标所在显示器的 DPI
DpiAt(x, y) {
    hMon := DllCall("MonitorFromPoint", "Int64", (y << 32) | (x & 0xFFFFFFFF), "UInt", 2, "Ptr")
    if (DllCall("shcore\GetDpiForMonitor", "Ptr", hMon, "Int", 0, "UInt*", &dx := 0, "UInt*", &dy := 0) = 0 && dx)
        return dx
    return A_ScreenDPI
}

; 剪贴板可能正被别的程序占用（打开剪贴板会失败）：重试几次，仍失败就放弃，不抛错
; ClipSave() 返回剪贴板内容（ClipboardAll），失败返回 0；ClipSet(v) 成功返回 true
ClipSave() {
    loop 15 {
        try return ClipboardAll()
        Sleep(20)
    }
    return 0
}
ClipSet(v) {
    loop 15 {
        try {
            A_Clipboard := v
            return true
        }
        Sleep(20)
    }
    return false
}

class WebWindow {
    static byHwnd := Map()
    static envPromise := ""
    static uiDir := ""
    static dataDir := ""
    static iconPath := ""
    static icons := ""

    ; 任务栏 / Alt+Tab 显示 quickAI 图标，而不是 AutoHotkey 的 H
    static SetIcon(hwnd) {
        if !WebWindow.icons {
            if (WebWindow.iconPath = "" || !FileExist(WebWindow.iconPath))
                return
            load := sz => DllCall("LoadImage", "Ptr", 0, "Str", WebWindow.iconPath, "UInt", 1, "Int", sz, "Int", sz, "UInt", 0x10, "Ptr")   ; IMAGE_ICON, LR_LOADFROMFILE
            WebWindow.icons := [load(Round(16 * A_ScreenDPI / 96)), load(Round(32 * A_ScreenDPI / 96))]
        }
        ; 窗口此时还是隐藏的，直接调 API（AHK 的 SendMessage 找不到隐藏窗口）
        DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x80, "Ptr", 0, "Ptr", WebWindow.icons[1])   ; WM_SETICON ICON_SMALL
        DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x80, "Ptr", 1, "Ptr", WebWindow.icons[2])   ; ICON_BIG
    }
    ; 所有功能窗口统一宽度；高度从 START_H 起随内容增高，最高为工作区的 MAX_RATIO
    static WIDTH := 560, START_H := 300, MIN_H := 240, MAX_RATIO := 0.8
    pinned := false     ; 是否置顶（顶栏图钉切换）

    ; 预先创建共享的 WebView2 环境（启动时调用一次，之后开窗更快）
    static silent := EnvGet("QUICKAI_SILENT") != ""   ; 环境变量 QUICKAI_SILENT=1：后台静默（测试）

    static Warmup() {
        if !WebWindow.envPromise
            WebWindow.envPromise := WebView2.CreateEnvironmentAsync(0, WebWindow.dataDir)
        return WebWindow.envPromise
    }

    __New(page, wDip, hDip, mx, my, title) {
        this.CreatePage(page, wDip, hDip, mx, my, title)
    }

    CreatePage(page, wDip, hDip, mx, my, title) {
        EnablePerMonitorDpi()
        this.scale := DpiAt(mx, my) / 96
        this.ready := false
        this.manualSize := false
        this.queue := []
        this.ctrl := ""
        this.wv := ""
        this.mx := mx, this.my := my
        g := Gui((this.pinned ? "+AlwaysOnTop " : "") "-Caption +Resize +MinSize320x240 -DPIScale", title)
        g.BackColor := "FBFBFD"
        this.gui := g
        WebWindow.byHwnd[g.Hwnd] := this
        WebWindow.SetIcon(g.Hwnd)
        Frameless.Apply(g.Hwnd)
        g.OnEvent("Size", (*) => (this.ctrl ? this.ctrl.Fill() : 0))
        g.OnEvent("Close", (*) => this.Close())
        g.Show("Hide w" Round(wDip * this.scale) " h" Round(hDip * this.scale))
        this._Place()
        if WebWindow.silent {   ; 测试用：显示在屏幕外，不抢焦点，不遮挡你的界面
            g.Show("NA")
            WinMove(-12000, 100, , , "ahk_id " g.Hwnd)
        } else
            g.Show()
        WebWindow.Warmup()
            .then(env => env.CreateCoreWebView2ControllerAsync(g.Hwnd))
            .then(ctrl => this._OnController(ctrl, page))
            .catch(e => this._OnFail(e))
    }

    _OnController(ctrl, page) {
        if !this.gui {
            ctrl.Close()
            return
        }
        this.ctrl := ctrl
        ; COREWEBVIEW2_COLOR {A,R,G,B} 按字节小端 = 0xBBGGRRAA
        ctrl.DefaultBackgroundColor := 0xFDFBFBFF
        wv := ctrl.CoreWebView2
        this.wv := wv
        s := wv.Settings
        s.AreDevToolsEnabled := false
        s.IsStatusBarEnabled := false
        s.IsZoomControlEnabled := false
        s.AreBrowserAcceleratorKeysEnabled := false
        wv.SetVirtualHostNameToFolderMapping("quickai.ui", WebWindow.uiDir, 1)
        DictData.EnsureDir()
        wv.SetVirtualHostNameToFolderMapping("quickai.dict", DictData.Dir(), 1)
        this.msgToken := wv.add_WebMessageReceived((sender, args) => this._OnArgs(args))
        wv.Navigate("https://quickai.ui/" page)
        ctrl.Fill()
        ctrl.MoveFocus(0)
    }

    _OnFail(e) {
        msg := IsObject(e) && e.HasProp("Message") ? e.Message : String(e)
        if this.gui
            MsgBox("无法创建界面（WebView2）：`n" msg "`n`n请确认已安装 Microsoft Edge WebView2 Runtime。", "quickAI", "Icon!")
        this.Close()
    }

    Post(obj) {
        if !this.ready {
            this.queue.Push(obj)
            return
        }
        try this.wv.PostWebMessageAsJson(Json.Stringify(obj))
    }

    ; 拖入的文件对象只能在回调里取路径
    _OnArgs(args) {
        raw := args.WebMessageAsJson
        if (InStr(raw, '{"type":"paths"') != 1) {
            this._OnRaw(raw)
            return
        }
        paths := []
        try {
            list := args.AdditionalObjects
            loop list.Count {
                item := list.GetValueAtIndex(A_Index - 1)
                file := ComObjQuery(item.Ptr, "{f2c19559-6bc1-4583-a757-90021be9afec}")   ; ICoreWebView2File
                paths.Push(WebView2.File(ComObjValue(file)).Path)
            }
        } catch as e {
            try %"LogError"%(e, "drop-paths")
        }
        SetTimer(() => this._ReplyPaths(raw, paths), -1)
    }

    _ReplyPaths(raw, paths) {
        if !this.gui
            return
        items := []
        for p in paths {
            item := Map("path", p, "short", Files.ShortPath(p))
            if (p != "" && Files.IsDir(p))
                item["listing"] := Files.Listing(p)
            items.Push(item)
        }
        this.Post(Map("type", "paths", "id", Json.Parse(raw).Get("id", 0), "items", items))
    }

    _OnRaw(raw) {
        ; 在 COM 回调里不做重活，交给下一个消息循环（注意：AHK 不区分大小写，参数不能叫 json）
        SetTimer(() => this._OnMessage(raw), -1)
    }

    _OnMessage(raw) {
        if !this.gui
            return
        try m := Json.Parse(raw)
        catch
            return
        t := m.Get("type", "")
        switch t {
            case "ready":
                this.ready := true
                this.Post(Map("type", "pin", "on", this.pinned ? 1 : 0))
                q := this.queue, this.queue := []
                for x in q
                    this.Post(x)
            case "close":
                this.Close()
            case "minimize":
                this.gui.Minimize()
            case "pin":
                this.pinned := !this.pinned
                WinSetAlwaysOnTop(this.pinned, "ahk_id " this.gui.Hwnd)
                this.Post(Map("type", "pin", "on", this.pinned ? 1 : 0))
            case "drag":
                DllCall("ReleaseCapture")
                PostMessage(0xA1, 2, 0, , "ahk_id " this.gui.Hwnd)   ; WM_NCLBUTTONDOWN, HTCAPTION
            case "resize":
                edges := Map("n", 12, "s", 15, "w", 10, "e", 11, "nw", 13, "ne", 14, "sw", 16, "se", 17)
                if edges.Has(m.Get("edge", "")) {
                    this.manualSize := true
                    DllCall("ReleaseCapture")
                    PostMessage(0xA1, edges[m["edge"]], 0, , "ahk_id " this.gui.Hwnd)
                }
            case "copy":
                A_Clipboard := m.Get("text", "")
            case "size":
                this._FitHeight(m["h"])
            case "jserror":
                try FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") "  [page] " m.Get("message", "") "`n"
                    , EnvGet("LOCALAPPDATA") "\quickAI\error.log", "UTF-8")
            default:
                this.OnMessage(m)
        }
    }

    OnMessage(m) {
    }

    ; 页面上报内容的自然高度（CSS 像素），窗口随之伸缩，不超过工作区的 80%
    _FitHeight(hCss) {
        if this.manualSize
            return
        this._WorkArea(&l, &t, &r, &b)
        h := Round(hCss * this.scale)
        h := Max(Round(WebWindow.MIN_H * this.scale), Min(h, Round((b - t) * WebWindow.MAX_RATIO)))
        WinGetPos(&x, &y, &w, &oh, "ahk_id " this.gui.Hwnd)
        if (Abs(h - oh) < 2)
            return
        if (y + h > b)
            y := Max(t, b - h)
        WinMove(x, y, w, h, "ahk_id " this.gui.Hwnd)
    }

    _WorkArea(&l, &t, &r, &b) {
        l := 0, t := 0, r := A_ScreenWidth, b := A_ScreenHeight
        loop MonitorGetCount() {
            MonitorGet(A_Index, &ml, &mt, &mr, &mb)
            if (this.mx >= ml && this.mx < mr && this.my >= mt && this.my < mb) {
                MonitorGetWorkArea(A_Index, &l, &t, &r, &b)
                return
            }
        }
        MonitorGetWorkArea(MonitorGetPrimary(), &l, &t, &r, &b)
    }

    _Place() {
        prev := DetectHiddenWindows(true)
        WinGetPos(, , &w, &h, "ahk_id " this.gui.Hwnd)
        this._WorkArea(&l, &t, &r, &b)
        x := this.mx + 16, y := this.my + 16
        if (x + w > r)
            x := this.mx - w - 16
        if (y + h > b)
            y := this.my - h - 16
        x := Max(l, Min(x, r - w)), y := Max(t, Min(y, b - h))
        WinMove(x, y, , , "ahk_id " this.gui.Hwnd)
        DetectHiddenWindows(prev)
    }

    Close() {
        if !this.gui
            return
        this.OnClose()
        g := this.gui
        this.gui := ""
        WebWindow.byHwnd.Delete(g.Hwnd)
        Frameless.Remove(g.Hwnd)
        if this.ctrl
            try this.ctrl.Close()
        this.ctrl := "", this.wv := ""
        g.Destroy()
    }

    OnClose() {
    }

    ; 去掉标题栏/边框的非客户区，但保留 WS_THICKFRAME 带来的系统阴影
    static NcCalcSize(wParam, lParam, msg, hwnd) {
        if (wParam && Frameless.hwnds.Has(hwnd))
            return 0
    }

    ; 窗口被拖到另一块缩放不同的屏幕：按系统建议的位置/大小调整，并让网页重新铺满
    static OnDpiChanged(wParam, lParam, msg, hwnd) {
        if !WebWindow.byHwnd.Has(hwnd)
            return
        w := WebWindow.byHwnd[hwnd]
        w.scale := (wParam & 0xFFFF) / 96
        x := NumGet(lParam, 0, "Int"), y := NumGet(lParam, 4, "Int")
        r := NumGet(lParam, 8, "Int"), b := NumGet(lParam, 12, "Int")
        DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", x, "Int", y, "Int", r - x, "Int", b - y, "UInt", 0x14)
        if w.ctrl
            try w.ctrl.Fill()
        return 0
    }

    ; 分辨率 / 显示器配置变化：所有窗口的网页重新铺满
    static RefitAll(*) {
        for hwnd, w in WebWindow.byHwnd
            if w.ctrl
                try w.ctrl.Fill()
    }
}
OnMessage(0x83, (w, l, m, h) => WebWindow.NcCalcSize(w, l, m, h))   ; WM_NCCALCSIZE
OnMessage(0x02E0, (w, l, m, h) => WebWindow.OnDpiChanged(w, l, m, h))   ; WM_DPICHANGED：拖到另一块屏幕
OnMessage(0x7E, (*) => WebWindow.RefitAll())                         ; WM_DISPLAYCHANGE：分辨率 / 显示器变化

; 无边框窗口：WS_THICKFRAME 提供系统阴影，WM_NCCALCSIZE 返回 0 去掉边框；Win11 圆角
class Frameless {
    static hwnds := Map()
    static Apply(hwnd) {
        Frameless.hwnds[hwnd] := true
        DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 33, "Int*", 2, "UInt", 4)
        ; 触发一次 WM_NCCALCSIZE：SWP_FRAMECHANGED|NOMOVE|NOSIZE|NOZORDER|NOACTIVATE
        DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x37)
    }
    static Remove(hwnd) => Frameless.hwnds.Delete(hwnd)
}

; ---------- 单次动作结果窗口 ----------
; 每次调用用一个独立的 claude 会话（优先取预热好的待命进程），边生成边显示
class WebResultWindow extends WebAiWindow {
    __New(app, action, text, mx, my) {
        app := app.Snapshot()
        this.app := app, this.action := action, this.text := text
        this.sess := ""
        super.__New("result.html", WebWindow.WIDTH, WebWindow.START_H, mx, my, action.title)
        this.Post(Map("type", "init", "title", action.title, "provider", this.Current(), "engine", this.EngineName(), "engines", this.EngineChoices(), "busyText", action.busyText
            , "source", SubStr(Trim(text, " `t`r`n"), 1, 4000), "sourceLabel", action.sourceLabel
            , "resultLabel", action.resultLabel, "copyLabel", action.copyLabel))
        this.LoadApiModels()
        this.Run()
    }

    HistoryType() => "result"

    Run() {
        this._DropSession()
        a := this.action
        stdin := InStr(a.prompt, "{text}") ? FillTemplate(a.prompt, Map("text", this.text)) : a.prompt "`n`n" this.text
        t0 := A_TickCount
        this.sess := this.app.NewSession(a)
        this.sess.Ask(stdin, this.app.cfg.timeoutSec
            , (d) => this.Post(Map("type", "delta", "text", d))
            , (r) => this._Done(r, t0))
    }

    _Done(r, t0) {
        this._DropSession()
        if !this.gui
            return
        if r.ok {
            this.shown := this.text, this.shownContext := ""
            this.regenerating := this.convId != ""   ; 同一窗口里的重新生成只保留最新结果
            this.SaveTurn(this.text, Trim(r.text, "`r`n"))
            this.answered := true
        } else if !this.answered {   ; 超时或出错也记下来；已有成功结果时不覆盖它
            this.shown := this.text, this.shownContext := ""
            this.regenerating := this.convId != ""
            fail := this.Failure(r, false)
            this.SaveTurn(this.text, Trim(r.text, "`r`n"), fail)
            r.error := fail.text
        }
        this.Post(Map("type", "result", "ok", r.ok ? 1 : 0, "text", Trim(r.text, "`r`n"), "error", r.error
            , "secs", Round((A_TickCount - t0) / 1000, 1)))
    }

    _DropSession() {
        if this.sess
            this.sess.Close()   ; 单次会话，用完即关
        this.sess := ""
    }

    OnMessage(m) {
        if (m["type"] = "engine")
            this.SwitchEngine(m.Get("id", ""))
        else if (m["type"] = "regenerate") {
            this.Post(Map("type", "busy"))
            this.Run()
        }
    }

    ; 换引擎后立即用新引擎重新生成
    OnSwitched() {
        this.Post(Map("type", "busy"))
        this.Run()
    }

    OnClose() {
        this._DropSession()
    }
}

; ---------- 多轮聊天窗口 ----------
; 整个窗口共用一个常驻 claude 进程：后续每一轮都不用重新启动；进程意外退出时用 --resume 续上
class WebChatWindow extends WebAiWindow {
    __New(app, action, selText, mx, my) {
        app := app.Snapshot()
        this.app := app, this.action := action, this.selText := selText
        this.contextPending := Trim(selText, " `t`r`n") != ""
        this.sessionId := ""
        this.busy := false
        this.pendingShot := ""
        this.memory := ChatMemory()
        ; 打开窗口时就取好进程：你打字的这段时间它正好完成启动
        this.sess := app.NewSession(action)
        this.OpenPage(mx, my)
        this.Post(Map("type", "init", "kind", action.type, "title", action.title, "provider", this.Current(), "engine", this.EngineName(), "engines", this.EngineChoices(), "busyText", action.busyText
            , "context", this.contextPending ? SubStr(Trim(selText, " `t`r`n"), 1, 20000) : ""))
        this.LoadApiModels()
        this.Post(Map("type", "history", "on", History.On() && app.cfg.saveHistory ? 1 : 0))
        ChatPlugins.Init(this)
    }

    HistoryType() => this.HasOwnProp("historyKind") ? this.historyKind : this.action.type = "work" ? "work" : "chat"

    ; 把选中的文件挂到对话里；auto 非空时读完直接发送（label 是气泡里显示的文字）
    AttachFiles(paths, auto := "", label := "") {
        items := []
        for p in paths {
            if (A_Index > Files.MAX_COUNT)
                break
            items.Push(Files.Item(p))
        }
        if (paths.Length > Files.MAX_COUNT)
            this.Post(Map("type", "notice", "text", "一次最多 " Files.MAX_COUNT " 个，其余没有添加。"))
        this.Post(Map("type", "files", "files", items, "auto", auto, "label", label))
    }

    OpenPage(mx, my) => this.CreatePage("chat.html", WebWindow.WIDTH, WebWindow.START_H, mx, my, this.action.title)

    OnMessage(m) {
        if (m["type"] = "permission") {   ; 用户在确认卡上的选择（此时 busy 为真，要先处理）
            this._OnPermission(m)
            return
        }
        if (m["type"] = "expand") {   ; 小窗 → 工作窗口
            if !this.busy {
                id := this.convId, app := this.app
                this.Close()
                WorkspaceWindow.Open(app, id)
            }
            return
        }
        if (m["type"] = "image") {   ; 拖进来的图片（页面已转成 PNG）
            b64 := m.Get("b64", "")
            bytes := StrLen(b64) * 3 // 4
            if (bytes > 3600000)
                this.Post(Map("type", "notice", "text", "图片太大（超过 3.6 MB），请换一张小一些的。"))
            else if (b64 != "") {
                this.pendingShot := {b64: b64, bytes: bytes}
                this.Post(Map("type", "attachment", "src", "data:image/png;base64," b64))
            }
            return
        }
        if (m["type"] = "engine") {
            this.SwitchEngine(m.Get("id", ""))
            return
        }
        if (m["type"] = "regenerate") {
            this.Regenerate()
            return
        }
        if this.busy
            return
        if (m["type"] = "snip") {
            this._Snip()
            return
        }
        if (m["type"] = "removeImage") {
            this.pendingShot := ""
            return
        }
        if ChatPlugins.OnMessage(this, m)
            return
        if (m["type"] != "send")
            return
        q := m.Get("text", "")
        if this.contextPending
            msg := FillTemplate(this.action.prompt != "" ? this.action.prompt : "{text}`n`n{input}"
                , Map("text", this.selText, "input", q))
        else
            msg := q
        msg := ChatPlugins.BeforeSend(this, msg, m)
        if this.pendingShot {
            msg := [Map("type", "image", "source", Map("type", "base64", "media_type", "image/png", "data", this.pendingShot.b64)), Map("type", "text", "text", msg)]
            this.pendingShot := ""
        }
        this.answered := false
        this.shown := m.Get("shown", q)
        this.shownContext := this.contextPending ? Trim(this.selText, " `t`r`n") : ""
        this.Send(msg)
    }

    Send(msg) {
        if (!this.sess || !this.sess.Alive()) {
            if this.sess
                this.sess.Close()
            this.sess := this.app.NewSession(this.action, this.sessionId)
        }
        if (this.action.type = "work" && this.sess.HasOwnProp("onPermission")) {
            this.sess.onPermission := ObjBindMethod(this, "_AskPermission")
            this.sess.onTool := ObjBindMethod(this, "_ToolUsed")
        }
        this.busy := true
        this.asked := msg
        this.sess.Ask(this.memory.Wrap(msg, this.Vision()), this.app.cfg.timeoutSec
            , (d) => this.Post(Map("type", "delta", "text", d))
            , (r) => this._OnReply(r))
    }

    CanSwitch() => !this.busy

    OnSwitched() => this.Fresh()

    ; ---- Work with AI：工具授权 ----
    ; 读类工具已预先放行；其余每类工具问一次，可选“本次对话内同类不再询问”
    _AskPermission(req) {
        if !this.HasOwnProp("allowed")
            this.allowed := Map()
        if this.allowed.Has(req.tool) {
            this.sess.RespondPermission(req.id, true, req.input)
            return
        }
        this.perms := this.HasOwnProp("perms") ? this.perms : Map()
        this.perms[req.id] := req
        this.Post(Map("type", "perm", "id", req.id, "tool", req.tool, "text", WebChatWindow.DescribeTool(req)))
    }

    static DescribeTool(req) {
        i := req.input
        v := k => (i is Map && i.Has(k)) ? String(i[k]) : ""
        switch req.tool, "Off" {
            case "Write": return "写入文件：" v("file_path")
            case "Edit", "MultiEdit": return "修改文件：" v("file_path")
            case "PowerShell", "Bash": return "执行命令：" SubStr(v("command"), 1, 600)
            case "WebFetch": return "访问网址：" v("url")
            case "WebSearch": return "联网搜索：" v("query")
            case "Read": return "读取文件：" v("file_path")
        }
        return req.tool (req.description != "" ? "：" req.description : "")
    }

    _OnPermission(m) {
        id := m.Get("id", "")
        if (!this.HasOwnProp("perms") || !this.perms.Has(id))
            return
        req := this.perms[id]
        this.perms.Delete(id)
        d := m.Get("decision", "deny")
        if (d = "always") {
            if !this.HasOwnProp("allowed")
                this.allowed := Map()
            this.allowed[req.tool] := true
        }
        if (this.sess && this.sess.HasOwnProp("onPermission"))
            this.sess.RespondPermission(id, d != "deny", req.input)
    }

    _ToolUsed(name, input) {
        if !this.gui
            return
        i := input, v := k => (i is Map && i.Has(k)) ? String(i[k]) : ""
        text := name = "Read" ? "读取 " v("file_path")
            : name = "Glob" || name = "Grep" ? "搜索 " (v("pattern") != "" ? v("pattern") : v("path"))
            : name = "Write" || name = "Edit" ? "修改 " v("file_path")
            : name = "PowerShell" || name = "Bash" ? "执行命令"
            : "使用 " name
        this.Post(Map("type", "tool", "text", text))
    }

    SetShot(shot) {
        if !this.gui
            return
        this.pendingShot := shot
        this.Post(Map("type", "attachment", "src", "data:image/png;base64," shot.b64))
    }

    _Snip() {
        if this.busy
            return
        g := this.gui
        g.Hide()
        shot := ""
        try shot := ScreenSnip.Capture()
        catch as e
            this.Post(Map("type", "notice", "text", "Screenshot failed: " e.Message))
        if !this.gui
            return
        g.Show()
        try WinActivate(g)
        if this.ctrl
            try this.ctrl.MoveFocus(0)
        if shot {
            if (shot.bytes > 3600000) {
                this.Post(Map("type", "notice", "text", "截图太大，请框选更小的区域。"))
            } else {
                this.pendingShot := shot
                this.Post(Map("type", "attachment", "src", "data:image/png;base64," shot.b64))
            }
        }
        this.Post(Map("type", "focus"))
    }

    _OnReply(r) {
        this.busy := false
        if !this.gui
            return
        if r.ok {
            if (r.sessionId != "")
                this.sessionId := r.sessionId
            this.contextPending := false
        } else if (this.sess && !this.sess.Alive()) {
            this.sess.Close()   ; 下次发送时重新启动（带 --resume）
            this.sess := ""
        }
        this.Record(r)
        this.Post(Map("type", "reply", "ok", r.ok ? 1 : 0, "text", Trim(r.text, "`r`n"), "error", r.error
            , "resume", r.HasOwnProp("resume") ? r.resume : ""))
    }

    OnClose() {
        if this.sess
            this.sess.Close()
        this.sess := ""
    }
}

; ---------- 翻译窗口 ----------
; 像聊天窗口一样可以连续发送句子；选中的原文作为第一条，默认折叠；可框选截图翻译。
; 整个窗口共用一个常驻 claude 进程；连续发送时按顺序排队，一条译完再译下一条
class WebTranslateWindow extends WebAiWindow {
    static current := ""        ; 最近打开的窗口：再选单词时复用它；窗口置顶（📌）时，在别处选中的文字也交给它
    static selectionKeys := ["~LButton Up", "~+Left Up", "~+Right Up", "~+Up Up", "~+Down Up"]
    static lastSel := ""

    ; 选中的是单词或 3 个词以内的短语 = 查词；其余（句子、段落）= 翻译
    static IsLookup(text) {
        t := Trim(text, " `t`r`n" Chr(34) "“”.,;:!?()")
        return StrLen(t) <= 40 && RegExMatch(t, "i)^[a-z]+(?:['’-][a-z]+)*(?: [a-z]+(?:['’-][a-z]+)*){0,2}$")
    }

    ; 打开窗口；已经开着且这次是查词，就直接在原窗口里查
    static Open(app, action, text, mx, my) {
        w := WebTranslateWindow.current
        if (w && w.gui && WebTranslateWindow.IsLookup(text)) {
            WinActivate("ahk_id " w.gui.Hwnd)
            w.Lookup(text)
            return w
        }
        return WebTranslateWindow(app, action, text, mx, my)
    }

    __New(app, action, selText, mx, my) {
        app := app.Snapshot()
        this.aiSess := ""
        this.app := app, this.action := action
        this.sessionId := ""
        this.busy := false
        this.pending := []   ; 待发送的消息内容（字符串或 content 数组）
        this.primed := false ; 翻译规则（prompt.md）是否已经发过
        this.memory := ChatMemory()
        this.sess := app.NewSession(action)
        super.__New("translate.html", WebWindow.WIDTH, WebWindow.START_H, mx, my, action.title)
        sel := Trim(selText, " `t`r`n")
        word := WebTranslateWindow.IsLookup(sel)
        this.Post(Map("type", "init", "title", action.title, "provider", this.Current(), "engine", this.EngineName(), "engines", this.EngineChoices(), "busyText", action.busyText
            , "context", word ? "" : SubStr(sel, 1, 20000)))
        this.LoadApiModels()
        WebTranslateWindow.current := this
        WebTranslateWindow.lastSel := sel
        for key in WebTranslateWindow.selectionKeys
            Hotkey(key, WebTranslateWindow.OnSelection, "On")
        if word
            this.Lookup(sel)
        else if (sel != "")
            this._Enqueue(this._TextContent(sel), sel)
    }


    HistoryType() => "translate"

    ; prompt.md 是整套翻译规则：只随第一条消息发送一次，之后的句子直接续写同一个对话
    ; （兼容旧写法：含 {text} 的模板每条都套用）
    _TextContent(t) {
        p := this.action.prompt
        if InStr(p, "{text}")
            return FillTemplate(p, Map("text", t))
        return this._Rules() t
    }

    _Rules() {
        if (this.primed || this.action.prompt = "")
            return ""
        this.primed := true
        return this.action.prompt "`n`n---`n以下是我的第一条消息：`n`n"
    }

    OnMessage(m) {
        switch m["type"] {
            case "send":
                t := Trim(m.Get("text", ""), " `t`r`n")
                if (t != "")
                    this._Enqueue(this._TextContent(t), m.Get("shown", t))
            case "image":   ; 拖进来的图片（页面已转成 PNG）
                b64 := m.Get("b64", "")
                if (b64 != "")
                    this._TranslateImage({b64: b64, bytes: StrLen(b64) * 3 // 4}, "（图片翻译）")
            case "snip":
                this._Snip()
            case "engine":
                this.SwitchEngine(m.Get("id", ""))
            case "regenerate":
                this.Regenerate()
            case "ai":
                this._AiStart(m)
            case "aiCancel":
                this._AiStop()
            case "dictDownload":
                this.DictDownload()
            case "dictDecline":
                DictData.Decline()
        }
    }

    ; ---- 本地词典：第一次查词时询问下载 ----
    DictDownload() {
        this.Post(Map("type", "dict", "state", "downloading"))
        DictData.Download((ok, text) => this.gui ? this.Post(Map("type", "dict", "state", ok ? "ready" : "error", "text", text)) : 0)
    }

    ; ---- 查词 ----
    Lookup(text) {
        word := RegExReplace(Trim(text, " `t`r`n" Chr(34) "“”.,;:!?()[]{}"), "\s+", " ")
        ; 单词，或 2~6 个词的短语（本地词典查不到时交给 AI 解释）
        if (StrLen(word) > 60 || !RegExMatch(word, "i)^[a-z]+(?:['’-][a-z]+)*(?: [a-z]+(?:['’-][a-z]+)*){0,5}$"))
            return
        this.Post(Map("type", "lookup", "word", word))
        if (!DictData.Installed() && !DictData.busy && !DictData.Declined())
            this.Post(Map("type", "dict", "state", "ask", "size", DictData.sizeText))
    }

    ; ---- 置顶后持续取词：在别的软件里选中文字，单词就查词、句子就翻译 ----
    static OnSelection(*) {
        w := WebTranslateWindow.current
        if (w && w.gui && w.pinned)
            w.SelectionChanged()
    }

    static IsTerminal(hwnd) {
        window := "ahk_id " hwnd
        try {
            if RegExMatch(WinGetClass(window), "i)^(ConsoleWindowClass|CASCADIA_HOSTING_WINDOW_CLASS|VirtualConsoleClass)$")
                return true
            return RegExMatch(WinGetProcessName(window), "i)^(WindowsTerminal|WindowsTerminalPreview|OpenConsole|conhost|powershell|powershell_ise|pwsh|cmd|mintty|wezterm-gui|alacritty|ConEmu64|ConEmu|Tabby|Hyper)\.exe$")
        } catch TargetError {
            return true
        }
    }

    SelectionChanged() {
        if (!this.gui || this.HasOwnProp("capturing") && this.capturing || !App.TriggerAllowed())
            return
        target := WinExist("A")
        if !target || WebWindow.byHwnd.Has(target) || WebTranslateWindow.IsTerminal(target)
            return
        if GetKeyState("Ctrl", "P") || GetKeyState("Alt", "P")
            return
        this.capturing := true
        try {
            Sleep(100)   ; 等点击或 Shift 选择完成后再复制
            if !this.gui || WinExist("A") != target || GetKeyState("Ctrl", "P") || GetKeyState("Alt", "P")
                return
            saved := ClipSave()
            if !IsObject(saved) || !this.gui || WinExist("A") != target
                return
            if !ClipSet("")
                return
            try {
                Send("^c")
                if ClipWait(0.25) && this.gui && WinExist("A") = target {
                    text := ""
                    try text := Trim(A_Clipboard, " `t`r`n")
                    if (text != "" && StrLen(text) <= 5000 && text != WebTranslateWindow.lastSel)
                        this.Incoming(text)
                }
            } finally {
                ClipSet(saved)
            }
        } catch as e {
            try %"LogError"%(e, "")   ; 剪贴板等偶发错误：记下来，不弹框、不影响后续
        } finally {
            this.capturing := false
        }
    }

    ; 在别处选中的文字：单词查词，句子翻译（对话区里照常显示一条）
    Incoming(text) {
        WebTranslateWindow.lastSel := text
        if WebTranslateWindow.IsLookup(text) {
            this.Lookup(text)
            return
        }
        this.Post(Map("type", "incoming", "text", text))
        this._Enqueue(this._TextContent(text), text)
    }

    ; 本地词典没有收录：请当前引擎解释（一次性会话，换词时中止上一个）
    _AiStart(m) {
        this._AiStop()
        word := m.Get("word", ""), id := m.Get("id", 0)
        kind := m.Get("phrase", 0) ? "短语" : "单词"
        prompt := "请像英汉词典一样解释英文" kind "「" word "」。用 Markdown，不要开场白，不要客套：`n"
            . (kind = "单词" ? "- 第一行写音标`n" : "")
            . "- 按词性列出常用中文释义，每条一行，写成「**词性** 释义」，常用义在前`n"
            . "- 给 2 个简短的英文例句，各附中文翻译`n"
            . "- 如果拼写有误或不是常见英文，先指出最可能的正确写法`n"
            . "全文不超过 150 字。"
        engine := EngineLabel(this.app.cfg.provider)
        s := this.app.NewSession({args: ""})
        this.aiSess := s
        s.Ask(prompt, this.app.cfg.timeoutSec
            , d => (this.aiSess == s && this.gui) ? this.Post(Map("type", "aiDelta", "id", id, "text", d)) : 0
            , r => this._AiDone(s, id, engine, r))
    }

    _AiDone(s, id, engine, r) {
        if (this.aiSess != s)
            return
        this.aiSess := ""
        s.Close()
        if this.gui
            this.Post(Map("type", "aiDone", "id", id, "ok", r.ok ? 1 : 0, "text", Trim(r.text, " `r`n"), "error", r.error, "engine", engine))
    }

    _AiStop() {
        if !this.HasOwnProp("aiSess") || !this.aiSess
            return
        s := this.aiSess, this.aiSess := ""
        s.Close()
    }

    CanSwitch() => !this.busy && !this.pending.Length

    OnSwitched() {
        this.Fresh()
        if !this.memory.turns.Length
            this.primed := false   ; 还没有成功的对话：下一条重新带上翻译规则
    }

    Send(content) {
        this.primed := true   ; 重发的内容或对话记录里已经带了翻译规则
        this._Enqueue(content, this.shown)
    }

    _Snip() {
        g := this.gui
        g.Hide()
        try shot := ScreenSnip.Capture()
        catch as e
            shot := "", TrayTip("截图失败：" e.Message, "quickAI")
        if !this.gui
            return
        g.Show()
        try WinActivate(g)
        if this.ctrl
            try this.ctrl.MoveFocus(0)
        if !shot {
            this.Post(Map("type", "focus"))
            return
        }
        this._TranslateImage(shot, "（截图翻译）")
    }

    _TranslateImage(shot, shown) {
        if (shot.bytes > 3600000) {
            this.Post(Map("type", "notice", "text", "图片太大（" Round(shot.bytes / 1048576, 1) " MB），请换小一点的区域或图片"))
            return
        }
        this.Post(Map("type", "image", "src", "data:image/png;base64," shot.b64))
        content := [Map("type", "image", "source", Map("type", "base64", "media_type", "image/png", "data", shot.b64))
            , Map("type", "text", "text", this._Rules() this.action.imagePrompt)]
        this._Enqueue(content, shown)
    }

    _Enqueue(content, shown) {
        this.pending.Push({content: content, shown: shown})
        if !this.busy
            this._Next()
    }

    _Next() {
        if (!this.gui || !this.pending.Length)
            return
        item := this.pending.RemoveAt(1)
        content := item.content, this.shown := item.shown
        if (!this.sess || !this.sess.Alive()) {
            if this.sess
                this.sess.Close()
            args := this.app.ArgsFor(this.action)
            if (this.sessionId != "")
                args .= " --resume " this.sessionId
            this.sess := this.app.NewSession(this.action, this.sessionId)
        }
        this.busy := true
        this.answered := false
        this.asked := content
        this.sess.Ask(this.memory.Wrap(content, this.Vision()), this.app.cfg.timeoutSec
            , (d) => this.Post(Map("type", "delta", "text", d))
            , (r) => this._OnReply(r))
    }

    _OnReply(r) {
        this.busy := false
        if !this.gui
            return
        if (r.ok && r.sessionId != "")
            this.sessionId := r.sessionId
        else if (!r.ok && this.sess && !this.sess.Alive()) {
            this.sess.Close()
            this.sess := ""
            if (this.sessionId = "")
                this.primed := false   ; 第一条就失败了：下一条重新带上规则
        }
        this.Record(r)
        this.Post(Map("type", "reply", "ok", r.ok ? 1 : 0, "text", Trim(r.text, "`r`n"), "error", r.error
            , "resume", r.HasOwnProp("resume") ? r.resume : ""))
        this._Next()
    }

    OnClose() {
        this.pending := []
        if this.sess
            this.sess.Close()
        this.sess := ""
        this._AiStop()
        if (WebTranslateWindow.current == this) {
            for key in WebTranslateWindow.selectionKeys
                try Hotkey(key, "Off")
            WebTranslateWindow.current := ""
        }
    }
}

