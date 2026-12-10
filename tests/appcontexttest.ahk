; Work with AI 的默认上下文：识别 PowerPoint / Zotero / 浏览器等。用假窗口代替真实软件，不会碰你的界面。
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn All, Off
#Include ..\lib\Json.ahk
#Include testlib.ahk
#Include ..\lib\AppContext.ahk
class WebWindow {
    static byHwnd := Map()
}
TestStart(A_ScriptDir "\appcontexttest_result.txt", "Work with AI：识别所在软件")
OnError(TestCrash)

AppContext.probe := (h) => h = 1 ? [cur[1], cur[2]] : ["", ""]
cur := []
Section("Zotero 窗口", "识别为文献管理，标题当作论文题目")
d := Fake("zotero.exe", "A short history of bridges")
Check("软件", "Zotero", InStr(d, "Zotero"))
Check("题目", "含标题", InStr(d, "A short history of bridges"))
Check("默认讨论", "论文", InStr(d, "论文"))
Section("浏览器", "页面标题去掉浏览器名")
d := Fake("msedge.exe", "Gardening notes - Microsoft Edge")
Check("页面", "含页面标题且没有浏览器后缀", InStr(d, "Gardening notes") && !InStr(d, "Microsoft Edge"))
Section("其它软件", "至少给出软件名和标题")
d := Fake("foo.exe", "Hello")
Check("通用", "含软件名与标题", InStr(d, "foo") && InStr(d, "Hello"))
Check("没有窗口", "返回空串", AppContext.Describe(0) = "")
TestEnd()


Fake(exe, title) {
    global cur := [exe, title]
    return AppContext.Describe(1)
}
