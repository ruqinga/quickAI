; 生成 assets\quickAI.ico（Orbit Q 居中版，#6955DB）
; 用法：AutoHotkey64.exe tools\make_icon.ahk  → 先输出各尺寸 PNG，再调用 tools\pack_ico.py 打包
#Requires AutoHotkey v2.0
DllCall("LoadLibrary", "Str", "gdiplus", "Ptr")
si := Buffer(24, 0), NumPut("UInt", 1, si)
DllCall("gdiplus\GdiplusStartup", "UPtr*", &tk := 0, "Ptr", si, "Ptr", 0)

outDir := A_ScriptDir "\..\assets\png"
DirCreate(outDir)
for size in [16, 20, 24, 32, 40, 48, 64, 128, 256]
    Render(size, outDir "\" size ".png")
DllCall("gdiplus\GdiplusShutdown", "UPtr", tk)
ExitApp

Render(size, path) {
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", size, "Int", size, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &bmp := 0)
    DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bmp, "Ptr*", &G := 0)
    DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", G, "Int", 4)
    DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", G, "Int", 4)
    DllCall("gdiplus\GdipGraphicsClear", "Ptr", G, "UInt", 0)
    ; 标志实际范围约为 viewBox 的 (19..79, 19..81)，放大到占满画布约 92%
    k := size * 0.92 / 62
    ox := size / 2 - 49 * k, oy := size / 2 - 50 * k
    sw := 6 * k * (size <= 20 ? 1.7 : size <= 32 ? 1.45 : size <= 48 ? 1.2 : 1.0)
    argb := 0xFF6955DB
    DllCall("gdiplus\GdipCreatePen1", "UInt", argb, "Float", sw, "Int", 2, "Ptr*", &pen := 0)
    DllCall("gdiplus\GdipSetPenStartCap", "Ptr", pen, "Int", 2)
    DllCall("gdiplus\GdipSetPenEndCap", "Ptr", pen, "Int", 2)
    DllCall("gdiplus\GdipDrawEllipse", "Ptr", G, "Ptr", pen, "Float", ox + 22 * k, "Float", oy + 22 * k, "Float", 50 * k, "Float", 50 * k)
    DllCall("gdiplus\GdipDrawLine", "Ptr", G, "Ptr", pen, "Float", ox + 61 * k, "Float", oy + 65 * k, "Float", ox + 74 * k, "Float", oy + 78 * k)
    DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
    r := 8 * k * (size <= 32 ? 1.15 : 1.0)
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", argb, "Ptr*", &br := 0)
    DllCall("gdiplus\GdipFillEllipse", "Ptr", G, "Ptr", br, "Float", ox + 47 * k - r, "Float", oy + 47 * k - r, "Float", 2 * r, "Float", 2 * r)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", br)
    ; PNG 编码器 {557CF406-1A04-11D3-9A73-0000F81EF32E}
    clsid := Buffer(16)
    DllCall("ole32\CLSIDFromString", "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", clsid)
    DllCall("gdiplus\GdipSaveImageToFile", "Ptr", bmp, "WStr", path, "Ptr", clsid, "Ptr", 0)
    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", G)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", bmp)
}
