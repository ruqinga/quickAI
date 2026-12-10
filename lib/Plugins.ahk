; 命令插件（module.ini 里 Type=command）：运行任意语言的脚本，选中文字从标准输入传入，标准输出显示在结果窗口。
; Command 里的 {dir} 换成插件文件夹。第一次运行（或命令改了）先问用户，允许过的记在 PluginGate.file。
class PluginGate {
    static file := ""

    static Command(a) => StrReplace(a.command, "{dir}", a.dir)

    static Key(a) => a.dir "|" a.command

    static Allowed(a) {
        try for line in StrSplit(FileRead(PluginGate.file, "UTF-8"), "`n", "`r")
            if (line = PluginGate.Key(a))
                return true
        return false
    }

    static Allow(a) => FileAppend(PluginGate.Key(a) "`n", PluginGate.file, "UTF-8")

    static Confirm(a) {
        if PluginGate.Allowed(a)
            return true
        if (MsgBox("插件「" a.name "」要在你的电脑上运行这条命令：`n`n" PluginGate.Command(a)
            . "`n`n它能做你能做的任何事。只允许你信任的插件。允许运行吗？`n（命令不变时以后不再询问）", "quickAI 插件", "YesNo Icon! Default2") != "Yes")
            return false
        PluginGate.Allow(a)
        return true
    }
}

class CommandWindow extends WebResultWindow {
    Run() {
        this._DropSession()
        t0 := A_TickCount
        this.sess := CliAgentSession({name: this.action.name, command: PluginGate.Command(this.action)})
        this.sess.Ask(this.text, this.app.cfg.timeoutSec
            , (d) => this.Post(Map("type", "delta", "text", d))
            , (r) => this._Done(r, t0))
    }

    ; 不经过 AI：没有模型菜单，也不记入对话历史
    EngineChoices() => []
    LoadApiModels() {
    }
    SaveTurn(sent, reply, fail := "") {
    }
}
