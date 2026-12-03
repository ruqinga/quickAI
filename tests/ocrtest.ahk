; WinOcr 自测：识别 tests\samples\ocr_sample.png，结果写入 ocrtest_result.txt
#Requires AutoHotkey v2.0
#Warn All, StdOut
#Include ..\lib\WinOcr.ahk
global out := A_ScriptDir "\ocrtest_result.txt"
try FileDelete(out)
img := A_Args.Length ? A_Args[1] : A_ScriptDir "\samples\ocr_sample.png"
data := FileRead(img, "RAW")
flags := 0x40000001
DllCall("crypt32\CryptBinaryToStringW", "Ptr", data, "UInt", data.Size, "UInt", flags, "Ptr", 0, "UInt*", &n := 0)
b := Buffer(n * 2)
DllCall("crypt32\CryptBinaryToStringW", "Ptr", data, "UInt", data.Size, "UInt", flags, "Ptr", b, "UInt*", &n)
t0 := A_TickCount
try {
    text := WinOcr.FromBase64(StrGet(b, n, "UTF-16"))
    FileAppend("ok ms=" (A_TickCount - t0) "`n" text "`n", out, "UTF-8")
} catch as e {
    FileAppend("error " e.Message " line " e.Line "`n", out, "UTF-8")
}
