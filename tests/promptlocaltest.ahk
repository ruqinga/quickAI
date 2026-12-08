; quickAI 测试：个人版提示词（prompt.local.md）优先于仓库里的通用版
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn All, Off
#Include ..\lib\Json.ahk
#Include testlib.ahk
#Include ..\lib\Config.ahk

TestStart(A_ScriptDir "\promptlocaltest_result.txt", "个人版提示词")
OnError(TestCrash)
box := A_Temp "\quickai-promptlocal"
try DirDelete(box, true)
DirCreate(box "\modules\01-x")
FileAppend("[General]`n", box "\actions.ini", "UTF-8-RAW")
FileAppend("[Module]`nName=x`nType=chat`n", box "\modules\01-x\module.ini", "UTF-8-RAW")
FileAppend("通用版", box "\modules\01-x\prompt.md", "UTF-8")
Check("没有个人版", "用 prompt.md", AppConfig(box "\actions.ini").actions[1].prompt = "通用版")
FileAppend("个人版", box "\modules\01-x\prompt.local.md", "UTF-8")
Check("有个人版", "用 prompt.local.md", AppConfig(box "\actions.ini").actions[1].prompt = "个人版")
DirDelete(box, true)
TestEnd()
ExitApp
