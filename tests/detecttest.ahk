#Requires AutoHotkey v2.0
#Include ..\lib\Json.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\ClaudeStream.ahk
#Include ..\lib\CodexSession.ahk
ClaudeJob.tmpDir := A_Temp
out := "claude=" DetectClaude("") "`ncodex=" DetectCodex("") "`nenv=" DetectClaude("%USERPROFILE%\.local\bin\claude.exe") "`nbad=" DetectClaude("nope\claude.exe")
FileAppend(out "`n", "*", "UTF-8")
