; 选中的文件 / 文件夹：从剪贴板取路径、判断哪些功能能处理、读出内容交给页面。
; 文字提取在页面里做（ui\files.js），这里只负责路径和原始字节。

class Files {
    static MAX_COUNT := 10
    static MAX_BYTES := 20 * 1024 * 1024
    ; 页面读不出文字、也不是图片的常见类型：AI 功能对它们没有意义
    static UNREADABLE := "i)^(exe|dll|msi|lnk|zip|rar|7z|gz|tar|iso|mp3|wav|flac|m4a|mp4|mov|avi|mkv|wmv|webm|bin|dat|db|sqlite|ttf|otf|ico|doc|xls|ppt)$"

    ; 剪贴板里复制的是文件时返回路径数组，否则返回 ""
    static FromClipboard() {
        if !DllCall("IsClipboardFormatAvailable", "UInt", 15)   ; CF_HDROP
            return ""
        list := []
        try for p in StrSplit(A_Clipboard, "`n", "`r")
            if (p != "" && FileExist(p))
                list.Push(p)
        return list.Length ? list : ""
    }

    static IsDir(p) => InStr(FileExist(p), "D") > 0

    static Ext(p) {
        SplitPath(p, , , &ext)
        return StrLower(ext)
    }

    static Name(p) {
        SplitPath(RTrim(p, "\"), &name)
        return name != "" ? name : p
    }

    ; 菜单中心和提示里显示的简短说明
    static Describe(paths) {
        dirs := 0
        for p in paths
            dirs += Files.IsDir(p)
        if (paths.Length = 1)
            return dirs ? "1 个文件夹" : "1 个文件"
        return dirs = paths.Length ? dirs " 个文件夹" : dirs ? paths.Length " 项" : paths.Length " 个文件"
    }

    ; 这个功能能不能处理这些路径。
    ; 模块清单里的 Accepts=text,file,folder 和 Extensions=pdf,docx 优先；没写时按功能类型决定
    static Accepts(a, paths) {
        kinds := Files.KindsOf(a)
        for p in paths {
            if Files.IsDir(p) {
                if !InStr(kinds, ",folder,")
                    return false
                continue
            }
            if !InStr(kinds, ",file,")
                return false
            ext := Files.Ext(p)
            if (a.HasProp("extensions") && a.extensions != "") {
                if !InStr("," StrReplace(StrReplace(StrLower(a.extensions), " "), ".") ",", "," ext ",")
                    return false
            } else if (a.type != "command" && ext ~= Files.UNREADABLE)
                return false
        }
        return true
    }

    static KindsOf(a) {
        s := a.HasProp("accepts") ? StrReplace(StrLower(a.accepts), " ") : ""
        if (s = "")
            s := a.type = "chat" ? "text,file,folder" : (a.type = "oneshot" || a.type = "translate") ? "text,file" : "text"
        return "," s ","
    }

    ; 发给 AI 的路径：用户目录写成 ~，不带出用户名
    static ShortPath(p) {
        home := EnvGet("USERPROFILE")
        if (home != "" && SubStr(p, 1, StrLen(home) + 1) = home "\")
            return "~" SubStr(p, StrLen(home) + 1)
        return p
    }

    ; 文件夹只列名称和大小，不读里面的文件
    static Listing(dir, max := 200) {
        out := "", n := 0
        loop files RTrim(dir, "\") "\*", "FD" {
            if InStr(A_LoopFileAttrib, "H") || InStr(A_LoopFileAttrib, "S")
                continue
            if (++n > max)
                continue
            out .= InStr(A_LoopFileAttrib, "D") ? "[文件夹] " A_LoopFileName "`n"
                : A_LoopFileName "（" Files.Size(A_LoopFileSize) "）`n"
        }
        if (n > max)
            out .= "…（共 " n " 项，只列出前 " max " 项）`n"
        return "文件夹里的内容（只有名称，没有读取文件）：`n" (n ? out : "（空）`n")
    }

    static Size(bytes) => bytes >= 1048576 ? Round(bytes / 1048576, 1) " MB" : bytes >= 1024 ? Round(bytes / 1024) " KB" : bytes " 字节"

    ; 交给页面的一项：{name, path, short} + 文件内容（b64）/ 文件夹清单（listing）/ 读不了的原因（error）
    static Item(p) {
        m := Map("name", Files.Name(p), "path", p, "short", Files.ShortPath(p))
        try {
            if Files.IsDir(p)
                m["listing"] := Files.Listing(p)
            else if (FileGetSize(p) > Files.MAX_BYTES)
                m["error"] := "文件太大（超过 20 MB）"
            else
                m["b64"] := Files.Base64(p)
        } catch as e {
            m["error"] := "读取失败：" e.Message
        }
        return m
    }

    static Base64(p) {
        f := FileOpen(p, "r")
        f.Pos := 0
        n := f.Length
        if !n {
            f.Close()
            return ""
        }
        buf := Buffer(n)
        f.RawRead(buf, n), f.Close()
        flags := 0x40000001   ; CRYPT_STRING_BASE64 | NOCRLF
        DllCall("crypt32\CryptBinaryToStringW", "Ptr", buf, "UInt", n, "UInt", flags, "Ptr", 0, "UInt*", &chars := 0)
        out := Buffer(chars * 2)
        DllCall("crypt32\CryptBinaryToStringW", "Ptr", buf, "UInt", n, "UInt", flags, "Ptr", out, "UInt*", &chars)
        return StrGet(out, "UTF-16")
    }
}
