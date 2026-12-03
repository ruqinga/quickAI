; 滑动菜单渲染与命中测试（不发送键鼠事件）
#Requires AutoHotkey v2.0
#SingleInstance Force
CoordMode "Mouse", "Screen"
#Include ..\lib\Json.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\ScreenSnip.ahk
#Include ..\lib\SlideMenu.ahk
out := A_ScriptDir "\slidetest_result.txt"
try FileDelete(out)
sm := SlideMenu(["翻译为中文", "Chat with Claude", "总结要点"], 600, 400, 10)
r := ""
r .= "原地(600,400) → " sm.Track(600, 400) "`n"
r .= "第2项中心 → " sm.Track(sm.cx + 50, sm.cy + sm.hh + sm.ih + sm.ih // 2) "`n"
r .= "标题栏 → " sm.Track(sm.cx + 50, sm.cy + 5) "`n"
r .= "菜单下方 → " sm.Track(sm.cx + 50, sm.cy + sm.hh + 3 * sm.ih + 5) "`n"
sm.Track(sm.cx + 50, sm.cy + sm.hh + sm.ih + sm.ih // 2)
sm.SetHeader("已选中 527 字 · 滑到功能上松开")
FileAppend(r, out, "UTF-8")
Sleep(2500)
sm.Destroy()
ExitApp
