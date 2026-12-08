; 在选中的文件 / 文件夹上运行一个功能。
; 命令插件：路径逐行从标准输入给脚本。AI 功能：打开聊天窗口挂上文件，按该功能的提示词发送，之后可以追问。

RunOnFiles(app, a, paths, mx, my) {
    if !Files.Accepts(a, paths) {
        ToolTip("「" a.name "」处理不了" Files.Describe(paths) "里的内容", mx + 16, my + 16)
        SetTimer(() => ToolTip(), -2200)
        return ""
    }
    if !app.useWeb {
        MsgBox("处理文件需要 Microsoft Edge WebView2 Runtime。", "quickAI")
        return ""
    }
    if (a.type = "command") {
        if !PluginGate.Confirm(a)
            return ""
        list := ""
        for p in paths
            list .= (list = "" ? "" : "`n") p
        return CommandWindow(app, a, list, mx, my)
    }
    act := a.Clone()
    act.type := "chat", act.prompt := ""
    win := WebChatWindow(app, act, "", mx, my)
    if (a.type = "translate")
        win.historyKind := "translate"   ; 和翻译窗口一样，记录直接进回收站
    win.AttachFiles(paths, FileQuestion(a), a.type = "chat" ? "" : a.name)
    return win
}

; 非聊天功能对文件直接发送的问题；聊天功能返回空，由用户自己提问
FileQuestion(a) {
    if (a.type = "chat")
        return ""
    if InStr(a.prompt, "{text}")
        return FillTemplate(a.prompt, Map("text", "（见上面提供的文件）"))
    if (a.type = "translate")
        return a.prompt "`n`n请按上面的规则翻译我提供的文件内容。"
    return a.prompt "`n`n要处理的内容见上面提供的文件。"
}
