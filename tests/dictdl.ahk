#Requires AutoHotkey v2.0
#Include testlib.ahk
#Include ..\lib\DictData.ahk
TestStart(A_ScriptDir "\dictdl_result.txt", "词典真实下载")
OnError(TestCrash)
global DATA_DIR := A_Temp "\qa_dictdl"
try DirDelete(DATA_DIR, true)
DirCreate(DATA_DIR)
Check("下载前", "未安装", !DictData.Installed())
res := ""
DictData.Download((ok, t) => res := ok ? "ok" : t)
end := A_TickCount + 120000
while (res = "" && A_TickCount < end)
    Sleep(200)
Check("下载", "成功 " res, res = "ok")
Check("已安装", "状态 ready", DictData.State() = "ready")
n := 0
loop files DictData.Dir() "\*.json"
    n++
Check("文件数", "26 个字母分片", n = 26)
DictData.Remove()
Check("移除", "状态 missing", DictData.State() = "missing")
try DirDelete(DATA_DIR, true)
TestEnd()
