; 检查更新：比较本地 VERSION 与 GitHub main 分支上的 VERSION。只提示，不改本地文件。
; 请求经 NetClient（隐藏的 WebView2 页面）发出，只读取版本号，不上传任何内容。
class Update {
    static versionUrl := "https://raw.githubusercontent.com/ruqinga/quickAI/main/VERSION"
    static pageUrl := "https://github.com/ruqinga/quickAI"

    static Local() {
        try return Trim(FileRead(A_LineFile "\..\..\VERSION", "UTF-8"), " `t`r`n")
        return "0"
    }

    ; onDone({state: "newer" | "latest" | "error", text})
    static Check(onDone) {
        body := ""
        NetClient.Fetch("GET", Update.versionUrl, Map(), "", 15, t => body .= t, done)
        done(status, err) => onDone(Update.Judge(status, err, body, Update.Local()))
    }

    static Judge(status, err, body, mine) {
        remote := Trim(body, " `t`r`n" Chr(0xFEFF))
        if (status = 404)
            return {state: "error", text: "仓库里还没有发布版本号。当前版本 " mine "。"}
        if (status != 200 || err != "" || !(remote ~= "^\d+(\.\d+)*$"))
            return {state: "error", text: "检查失败：" (status = 0 || err != "" ? "无法连接 GitHub，请检查网络或代理。" : "GitHub 返回 " status "。")}
        if VerCompare(remote, ">" mine)
            return {state: "newer", text: "发现新版本 " remote "（当前 " mine "）。"}
        return {state: "latest", text: "已是最新版本（" mine "）。"}
    }
}
