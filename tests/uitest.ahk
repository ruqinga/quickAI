; 界面自测：不发送键鼠事件，直接打开 Apple 风格的菜单、结果窗口、聊天窗口
#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent
CoordMode "Mouse", "Screen"
#Include ..\lib\Json.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\SlideMenu.ahk
#Include ..\lib\RadialMenu.ahk

dataDir := EnvGet("LOCALAPPDATA") "\quickAI"
DirCreate(dataDir "\tmp"), DirCreate(dataDir "\work")
ClaudeJob.tmpDir := dataDir "\tmp", ClaudeJob.workDir := dataDir "\work"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := dataDir "\webview"
WebWindow.Warmup()
cfg := AppConfig(A_ScriptDir "\..\actions.ini")
ClaudeSession.workDir := dataDir "\work"
ClaudePool.Configure(false, DetectClaude(cfg.claudePathSetting), Trim(cfg.extraArgs))
OnExit((*) => ClaudePool.Shutdown())
app := { cfg: cfg, claudePath: DetectClaude(cfg.claudePathSetting), ArgsFor: (self, a) => Trim(cfg.extraArgs " " a.args) }
out := A_ScriptDir "\uitest_result.txt"
try FileDelete(out)

; 1) 轮盘：当前 2 个动作（4 格），方向指向右侧 = 第 2 项
rm := RadialMenu(cfg.actions, 260, 260, "key")   ; 键盘模式：显示数字角标；空闲时中心显示 logo
rm.SetContext(527)
FileAppend("wheel right = " rm.Track(rm.cx + 120, rm.cy + 10) "  center = " (rm.Track(rm.cx + 5, rm.cy) ) "`n", out, "UTF-8")
rm.SetHot(0)
; 6 个动作（8 格，每格 45°，从正上方顺时针）：指向右侧 = 第 3 项；未选中文字时需要选区的项变灰
more := [cfg.actions[1], cfg.actions[2]
    , {name: "润色英文邮件", icon: "✎", desc: "", needSelection: 1}
    , {name: "总结要点", icon: "≡", desc: "", needSelection: 1}
    , {name: "解释概念", icon: "?", desc: "", needSelection: 1}
    , {name: "回复邮件", icon: "↩", desc: "", needSelection: 1}]
rm2 := RadialMenu(more, 260, 640, "hold")
rm2.SetContext(0)
FileAppend("wheel8 right = " rm2.Track(rm2.cx + 120, rm2.cy) "`n", out, "UTF-8")

; 2) 结果窗口
email := FileRead(A_ScriptDir "\samples\email_en.txt", "UTF-8")
rw := WebResultWindow(app, cfg.actions[1], email, 560, 60)

; 3) 聊天窗口：页面就绪后自动提问
cw := WebChatWindow(app, cfg.actions[2], "Project Falcon kickoff moved to Thursday 3pm. Owner: Priya 🚀", 1150, 60)
SetTimer(AskInChat, -2500)
AskInChat() {
    global cw
    if cw.ready
        cw.wv.ExecuteScriptAsync("input.value='负责人是谁？会议改到什么时候？用**粗体**标出名字';send()")
    else
        SetTimer(AskInChat, -500)
}
SetTimer(() => ExitApp(), -40000)
