; 定时器回调自测：到点提醒的定时器和备注小提示的自动收起（直接调用方法的测试发现不了回调写错）。结果写入 timertest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn VarUnset, Off
Persistent
#Include testlib.ahk
#Include ..\lib\Json.ahk
#Include ..\features\library\Store.ahk
#Include ..\features\library\Remind.ahk
#Include ..\features\library\Comment.ahk

TestStart(A_ScriptDir "\timertest_result.txt", "到点提醒和备注小提示的定时器")
OnError(TestCrash)
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -30000)

Library.dir := A_Temp "\quickai_timertest_" A_TickCount, Library.enabled := true
DirCreate(Library.dir)
Library.Create({title: "测试甲", summary: "交材料", tags: [], keywords: [], related: [], due: FormatTime(DateAdd(A_Now, -1, "Days"), "yyyy-MM-dd HH:mm")})
shown := []
LibraryRemind.notify := (t, x) => shown.Push(x)
LibraryRemind.Start()
Sleep(3800)
Check("启动提醒", "启动几秒后弹一次", shown.Length = 1)
CommentToast.Show("【quickAI测试】已记下", "", 500)
Check("小提示出现", "有窗口", !!CommentToast.gui)
Sleep(1200)
Check("小提示自动收起", "到时间窗口关闭", !CommentToast.gui)
CommentToast.Show("【quickAI测试】再记一条", "")
CommentToast.Show("【quickAI测试】又记一条", "")
Check("连续记两条", "不报错，保留一个提示", !!CommentToast.gui)
CommentToast.Close()
try DirDelete(Library.dir, true)
TestEnd()
