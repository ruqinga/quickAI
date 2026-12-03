; Claude CLI 的路径检测与报错提示

; 读取文本：优先按 UTF-8，不是合法 UTF-8 时按系统代码页（cmd 自身的报错是 GBK）
ReadTextSmart(path) {
    if !FileExist(path)
        return ""
    buf := FileRead(path, "RAW")
    if (buf.Size = 0)
        return ""
    ; MB_ERR_INVALID_CHARS = 8
    if DllCall("MultiByteToWideChar", "UInt", 65001, "UInt", 8, "Ptr", buf, "Int", buf.Size, "Ptr", 0, "Int", 0)
        return FileRead(path, "UTF-8")
    return FileRead(path, "CP0")
}

FriendlyError(raw, code := "") {
    raw := Trim(raw, " `t`r`n")
    if (raw ~= "i)No conversation found|session .*not found")
        hint := "会话已失效，无法续接上一轮对话。请关闭窗口重新开始。"
    else if (raw ~= "i)not logged in|/login|invalid api key|authentication_error|oauth token|\b401\b|credential")
        hint := "Claude Code 未登录或登录已过期。请打开终端运行 claude，输入 /login 完成登录后再试。"
    else if (raw ~= "i)ENOTFOUND|ECONNREFUSED|ECONNRESET|ETIMEDOUT|EAI_AGAIN|getaddrinfo|fetch failed|network|socket hang up|connection error|proxy")
        hint := "网络错误：无法连接到 Claude 服务。请检查网络或代理设置。"
    else if (raw ~= "i)rate.?limit|\b429\b|overloaded|\b529\b|usage limit|quota")
        hint := "服务繁忙或已达到用量上限，请稍后再试。"
    else if (raw ~= "i)is not recognized|不是内部或外部命令|系统找不到指定的|cannot find the path")
        hint := "找不到 claude 程序。请在 actions.ini 的 ClaudePath 里填写 claude.exe 的完整路径。"
    else
        hint := "调用 Claude 失败" (code != "" ? "（退出码 " code "）" : "") "。"
    if (raw != "")
        hint .= "`n`n详细信息：`n" SubStr(raw, 1, 1500)
    return hint
}

; 自动检测 claude 路径：配置优先，其次 PATH（where claude），最后常见安装位置
DetectClaude(setting) {
    return DetectCli("claude", setting, [
        EnvGet("USERPROFILE") "\.local\bin\claude.exe",            ; 官方安装脚本
        EnvGet("APPDATA") "\npm\claude.cmd",                        ; npm -g
        EnvGet("LOCALAPPDATA") "\Microsoft\WinGet\Links\claude.exe", ; winget
        EnvGet("USERPROFILE") "\scoop\shims\claude.exe"])           ; scoop
}

; 配置里的路径可写 %USERPROFILE% 之类的环境变量，也可写相对脚本目录的路径
ResolveCliPath(setting) {
    p := Trim(setting, ' "')
    if (p = "")
        return ""
    while RegExMatch(p, "%(\w+)%", &m)
        p := StrReplace(p, m[0], EnvGet(m[1]))
    if !(p ~= "^([A-Za-z]:|\\\\)")
        p := A_ScriptDir "\" p
    return p
}

; 通用 CLI 检测：setting 非空时只认它；否则在 PATH 里找（.exe 优先），再试 candidates。
; 直接查文件，不运行 where 之类的命令
DetectCli(name, setting, candidates) {
    if (setting != "") {
        p := ResolveCliPath(setting)
        return (FileExist(p) && !InStr(FileExist(p), "D")) ? p : ""
    }
    found := FindOnPath(name)
    if (found != "")
        return found
    for f in candidates
        if FileExist(f)
            return f
    return ""
}

; 在 PATH 中查找命令：name 不带扩展名时按 .exe → .cmd → .bat → .com 的顺序；返回完整路径或空
FindOnPath(name) {
    if (name ~= "[\\/:]")   ; 已经是路径
        return (FileExist(name) && !InStr(FileExist(name), "D")) ? name : ""
    exts := (name ~= "i)\.(exe|cmd|bat|com)$") ? [""] : [".exe", ".cmd", ".bat", ".com"]
    for ext in exts {
        for dir in StrSplit(EnvGet("PATH"), ";") {
            dir := Trim(dir, ' "')
            if (dir = "")
                continue
            while RegExMatch(dir, "%(\w+)%", &m)
                dir := StrReplace(dir, m[0], EnvGet(m[1]))
            p := RTrim(dir, "\") "\" name ext
            if (FileExist(p) && !InStr(FileExist(p), "D"))
                return p
        }
    }
    return ""
}
