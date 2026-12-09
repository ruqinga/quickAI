; 历史记录按模式分开：工作（work）和对话（chat）各显示各的。结果写入 historykindtest_result.txt
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn All, Off
Persistent
#Include ..\lib\Json.ahk
#Include testlib.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\History.ahk

TestStart(A_ScriptDir "\historykindtest_result.txt", "历史记录：工作与对话分开")
OnError(TestCrash)
History.dir := A_ScriptDir "\..\output\historykind"
try DirDelete(History.dir, true)
DirCreate(History.dir)
turn := (u) => Map("user", u, "context", "", "sent", u, "reply", "ok", "engine", "Claude")
a := History.Append("", "chat", turn("聊天一"))
b := History.Append("", "work", turn("整理文件"))
c := History.Append("", "chat", turn("聊天二"))
Check("不分模式", "共 3 条", History.List().Length = 3)
Check("对话模式", "只有 2 条聊天，没有工作记录", History.List(false, "chat").Length = 2 && History.List(false, "chat")[1]["type"] = "chat")
Check("工作模式", "只有 1 条工作记录", History.List(false, "work").Length = 1 && History.List(false, "work")[1]["title"] = "整理文件")
History.Trash(b)
Check("回收站也分开", "工作回收站 1 条，对话回收站 0 条", History.List(true, "work").Length = 1 && History.List(true, "chat").Length = 0)
TestEnd()
