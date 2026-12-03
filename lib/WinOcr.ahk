; Windows 自带文字识别（Windows.Media.Ocr）：在本进程内直接调用系统 WinRT 接口，离线运行，不启动任何外部程序。
; 识别语言 = 系统已安装的 OCR 语言（中文系统通常包含中文和英文）。
;   WinOcr.FromBase64(pngBase64) → 识别出的文字（按行，换行分隔）；失败时抛出 Error
class WinOcr {
    static FromBase64(b64) {
        png := WinOcr._Unbase64(b64)
        ocrStatics := WinOcr._Factory("Windows.Media.Ocr.OcrEngine", "{5BFFA85A-3384-3540-9940-699120D428A8}")
        ComCall(6, ocrStatics, "UInt*", &maxDim := 0)                       ; get_MaxImageDimension
        ComCall(10, ocrStatics, "Ptr*", &pEngine := 0)                      ; TryCreateFromUserProfileLanguages
        if !pEngine
            throw Error("系统没有可用的文字识别语言。请在 设置 → 时间和语言 → 语言 中为中文或英文安装“光学字符识别”。")
        engine := ComValue(13, pEngine)

        stream := WinOcr._ScaledPngStream(png, maxDim ? maxDim : 4096)
        iidRas := WinOcr._Guid("{905A0FE1-BC53-11DF-8C49-001E4FC686DA}")   ; IRandomAccessStream
        DllCall("shcore\CreateRandomAccessStreamOverStream", "Ptr", stream, "UInt", 0, "Ptr", iidRas, "Ptr*", &pRas := 0, "HRESULT")
        ras := ComValue(13, pRas)

        decoderStatics := WinOcr._Factory("Windows.Graphics.Imaging.BitmapDecoder", "{438CCB26-BCEF-4E95-BAD6-23A822E58D01}")
        ComCall(14, decoderStatics, "Ptr", ras, "Ptr*", &op := 0)          ; CreateAsync(stream)
        decoder := WinOcr._Await(op)
        frame := ComObjQuery(decoder, "{FE287C9A-420C-4963-87AD-691436E08383}")   ; IBitmapFrameWithSoftwareBitmap
        ComCall(6, frame, "Ptr*", &op := 0)                                 ; GetSoftwareBitmapAsync
        bitmap := WinOcr._Await(op)
        ComCall(6, engine, "Ptr", bitmap, "Ptr*", &op := 0)                 ; RecognizeAsync
        result := WinOcr._Await(op)

        ComCall(6, result, "Ptr*", &pLines := 0)                            ; get_Lines
        lines := ComValue(13, pLines)
        ComCall(7, lines, "UInt*", &n := 0)                                 ; IVectorView.get_Size
        cjk := "[\x{2E80}-\x{9FFF}\x{F900}-\x{FAFF}\x{FF00}-\x{FFEF}\x{3000}-\x{303F}]"
        out := ""
        loop n {
            ComCall(6, lines, "UInt", A_Index - 1, "Ptr*", &pLine := 0)     ; GetAt
            line := ComValue(13, pLine)
            ComCall(7, line, "Ptr*", &hs := 0)                              ; IOcrLine.get_Text
            t := WinOcr._HString(hs)
            ; 中文按字切分，字与字之间带空格：去掉相邻中文之间的空格
            out .= RegExReplace(t, "(?<=" cjk ") +(?=" cjk ")") "`n"
        }
        return RTrim(out, "`n")
    }

    ; PNG → IStream；太小的截图放大（识别更准），超过引擎上限的缩小
    static _ScaledPngStream(png, maxDim) {
        src := DllCall("shlwapi\SHCreateMemStream", "Ptr", png, "UInt", png.Size, "Ptr")
        if !src
            throw Error("无法读取截图")
        DllCall("LoadLibrary", "Str", "gdiplus", "Ptr")
        si := Buffer(24, 0), NumPut("UInt", 1, si)
        DllCall("gdiplus\GdiplusStartup", "UPtr*", &token := 0, "Ptr", si, "Ptr", 0)
        bmp := bmp2 := g := 0, dst := 0
        try {
            if DllCall("gdiplus\GdipCreateBitmapFromStream", "Ptr", src, "Ptr*", &bmp)
                throw Error("无法解码截图")
            DllCall("gdiplus\GdipGetImageWidth", "Ptr", bmp, "UInt*", &w := 0)
            DllCall("gdiplus\GdipGetImageHeight", "Ptr", bmp, "UInt*", &h := 0)
            scale := h < 600 ? Min(2.5, 900 / h) : 1
            scale := Min(scale, (maxDim - 1) / Max(w, h))
            nw := Max(1, Round(w * scale)), nh := Max(1, Round(h * scale))
            DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", nw, "Int", nh, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &bmp2)
            DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bmp2, "Ptr*", &g)
            DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", g, "Int", 7)    ; HighQualityBicubic
            DllCall("gdiplus\GdipDrawImageRectI", "Ptr", g, "Ptr", bmp, "Int", 0, "Int", 0, "Int", nw, "Int", nh)
            dst := DllCall("shlwapi\SHCreateMemStream", "Ptr", 0, "UInt", 0, "Ptr")
            clsid := WinOcr._Guid("{557CF406-1A04-11D3-9A73-0000F81EF32E}")   ; PNG 编码器
            if DllCall("gdiplus\GdipSaveImageToStream", "Ptr", bmp2, "Ptr", dst, "Ptr", clsid, "Ptr", 0)
                throw Error("无法处理截图")
            ComCall(5, dst, "Int64", 0, "UInt", 0, "Ptr", 0)                   ; IStream.Seek(0, SET)
            return ComValue(13, dst)
        } catch as e {
            if dst
                ObjRelease(dst)
            throw e
        } finally {
            if g
                DllCall("gdiplus\GdipDeleteGraphics", "Ptr", g)
            if bmp2
                DllCall("gdiplus\GdipDisposeImage", "Ptr", bmp2)
            if bmp
                DllCall("gdiplus\GdipDisposeImage", "Ptr", bmp)
            DllCall("gdiplus\GdiplusShutdown", "UPtr", token)
            ObjRelease(src)
        }
    }

    static _Factory(className, iid) {
        DllCall("combase\WindowsCreateString", "WStr", className, "UInt", StrLen(className), "Ptr*", &hs := 0, "HRESULT")
        try DllCall("combase\RoGetActivationFactory", "Ptr", hs, "Ptr", WinOcr._Guid(iid), "Ptr*", &p := 0, "HRESULT")
        finally DllCall("combase\WindowsDeleteString", "Ptr", hs)
        return ComValue(13, p)
    }

    ; 等待 IAsyncOperation 完成（期间照常处理消息，界面不卡死），返回结果
    static _Await(pOp, timeoutMs := 15000) {
        op := ComValue(13, pOp)
        info := ComObjQuery(op, "{00000036-0000-0000-C000-000000000046}")   ; IAsyncInfo
        deadline := A_TickCount + timeoutMs
        loop {
            ComCall(7, info, "UInt*", &status := 0)                          ; get_Status
            if status
                break
            if (A_TickCount > deadline) {
                ComCall(9, info)                                             ; Cancel
                throw Error("文字识别超时")
            }
            Sleep(10)
        }
        if (status != 1) {
            ComCall(8, info, "Int*", &hr := 0)                               ; get_ErrorCode
            throw Error("文字识别失败（" Format("0x{:08X}", hr & 0xFFFFFFFF) "）")
        }
        ComCall(8, op, "Ptr*", &res := 0)                                    ; GetResults
        return ComValue(13, res)
    }

    static _HString(hs) {
        p := DllCall("combase\WindowsGetStringRawBuffer", "Ptr", hs, "UInt*", &len := 0, "Ptr")
        s := StrGet(p, len, "UTF-16")
        DllCall("combase\WindowsDeleteString", "Ptr", hs)
        return s
    }

    static _Guid(s) {
        g := Buffer(16)
        DllCall("ole32\CLSIDFromString", "WStr", s, "Ptr", g, "HRESULT")
        return g
    }

    static _Unbase64(b64) {
        DllCall("crypt32\CryptStringToBinaryW", "WStr", b64, "UInt", 0, "UInt", 1, "Ptr", 0, "UInt*", &n := 0, "Ptr", 0, "Ptr", 0)
        buf := Buffer(n)
        if !DllCall("crypt32\CryptStringToBinaryW", "WStr", b64, "UInt", 0, "UInt", 1, "Ptr", buf, "UInt*", &n, "Ptr", 0, "Ptr", 0)
            throw Error("截图数据无效")
        return buf
    }
}
