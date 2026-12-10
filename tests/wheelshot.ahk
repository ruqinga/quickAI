; 导出真实轮盘的画面（不开窗口）到 promo\build\wheel.png。用于宣传图。
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn All, Off
#Include ..\lib\Json.ahk
#Include testlib.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\Files.ahk
#Include ..\lib\RadialMenu.ahk
DpiAt(x, y) => 96
EnablePerMonitorDpi() => 0

TestStart(A_ScriptDir "\wheelshot_result.txt", "导出轮盘图片")
OnError(TestCrash)
box := A_ScriptDir "\..\output\wheelshot"
try DirDelete(box, true)
DirCreate(box)
DirCopy(A_ScriptDir "\..\modules", box "\modules")
FileAppend("[General]`nProvider=claude`n", box "\actions.ini", "UTF-8-RAW")
cfg := AppConfig(box "\actions.ini")
acts := []
for a in cfg.actions
    acts.Push(a)
W("动作：" acts.Length)
for a in acts
    W("  " a.name " / " a.icon)
DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")
RadialMenu.silent := true, RadialMenu.scale := 2
m := RadialMenu(acts, 600, 400)
m.SetContext(26)
m.SetHot(2)
Check("导出", "生成 PNG", m.SavePng(A_ScriptDir "\..\promo\build\wheel.png"))
m.Destroy()
TestEnd()
