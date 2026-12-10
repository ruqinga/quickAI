; 备忘录功能的入口。程序其它部分只调用 LibraryFeature 的这几个方法。
;   Store.ahk    文件格式和读写      Search.ahk  本机查找
;   Organize.ahk 收进来时的归类合并  Recall.ahk  提问时调取
;   Confirm.ahk  要改旧记录时和用户的对话
;   Browse.ahk   工作窗口里的“备忘录”页    Remind.ahk  待办到点提醒
#Include ..\mosaic\mosaic.ahk
#Include Store.ahk
#Include Search.ahk
#Include Organize.ahk
#Include Confirm.ahk
#Include ..\..\lib\Panels.ahk
#Include Browse.ahk
#Include Recall.ahk
#Include Remind.ahk
#Include Comment.ahk

class LibraryFeature {
    static hotkey := ""

    ; actions.ini 的 [General] → 本功能的设置
    static Settings(general) {
        get := (k, d) => (general.Has(k) && general[k] != "") ? general[k] : d
        return {enabled: Integer(get("Library", 1)), dir: get("LibraryDir", ""), imageDir: get("LibraryImageDir", "")
            , hotkey: general.Has("KeepHotkey") ? general["KeepHotkey"] : "^!r"}   ; 留空 = 不启用
    }

    static Apply(app, general, dataDir) {
        s := LibraryFeature.Settings(general)
        Library.enabled := s.enabled
        Library.imageDir := s.imageDir
        Library.dir := s.dir != "" ? s.dir : dataDir "\library"
        if (LibraryFeature.hotkey != "")
            try Hotkey(LibraryFeature.hotkey, "Off")
        LibraryFeature.hotkey := s.enabled ? s.hotkey : ""
        LibraryRemind.Start()
        if (LibraryFeature.hotkey != "") {
            try Hotkey(LibraryFeature.hotkey, (*) => LibraryFeature.OnHotkey(app), "On")
            catch as e
                TrayTip("快捷键 " LibraryFeature.hotkey " 无效：" e.Message, "quickAI")
        }
    }

    ; 快捷键：选中的文字直接记下，没选中则截图打码后记下
    static OnHotkey(app) {
        target := WinExist("A")
        MouseGetPos(&mx, &my)
        exe := ""
        try exe := WinGetProcessName("ahk_id " target)
        KeyWait("Ctrl"), KeyWait("Alt")
        selected := ""
        if !(exe ~= "i)^(WindowsTerminal|OpenConsole|conhost|cmd|powershell|pwsh|mintty|wezterm-gui|alacritty|putty|bash|wsl)\.exe$") {
            saved := ClipSave()   ; 终端里 Ctrl+C 会中断正在运行的命令，所以不发
            if (IsObject(saved) && ClipSet("")) {
                Send("^c")
                if ClipWait(0.4)
                    try selected := A_Clipboard
                ClipSet(saved)
            }
        }
        LibraryFeature.Capture(app, selected, RegExReplace(exe, "i)\.exe$"), mx, my)
    }

    ; 轮盘里的“记到备忘录”
    static Run(app, text, mx, my) {
        source := ""
        try source := RegExReplace(WinGetProcessName("A"), "i)\.exe$")
        LibraryFeature.Capture(app, text, source, mx, my)
    }

    ; 选中了文字就收文字，否则框选截图并打码
    static Capture(app, selected, source, mx, my, snip := "") {
        if !app.useWeb {
            MsgBox("备忘录需要 Microsoft Edge WebView2 Runtime。", "quickAI")
            return
        }
        if (Trim(selected, " `t`r`n") != "") {
            Keeper.Add(app, {text: Trim(selected, " `t`r`n"), b64: "", source: source})
            return
        }
        shot := snip ? snip() : ScreenSnip.Capture()
        if shot
            MosaicWindow(shot, mx, my, b64 => Keeper.Add(app, {text: "", b64: b64, source: source}), "记到备忘录")
    }

    static OpenFolder() {
        DirCreate(Library.dir)
        Run('explorer.exe "' Library.dir '"')
    }

    ; 退出时还没回答的对话：另存一条，别丢
    static OnQuit(*) {
        if Keeper.pending
            try Keeper.pending.Close()
    }
}

OnExit((*) => (LibraryFeature.OnQuit(), 0))
