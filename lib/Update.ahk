; 检查更新：比较本地 VERSION 与 GitHub main 分支上的 VERSION。只提示，不改本地文件。
; 请求经 NetClient（隐藏的 WebView2 页面）发出，只读取版本号，不上传任何内容。
class Update {
    static versionUrl := "https://raw.githubusercontent.com/ruqinga/quickAI/main/VERSION"
    static pageUrl := "https://github.com/ruqinga/quickAI"
    static zipUrl := "https://github.com/ruqinga/quickAI/archive/refs/heads/main.zip"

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

    ; 下载并覆盖本地文件，用户自己的文件（actions.ini、snippets.txt、classify.md、*.local.md）不动。
    ; 有 .git 且装了 git 时用 git pull --ff-only，否则下载 main 的压缩包。onDone(ok, text)；完成后由调用方重启
    static Apply(onDone) {
        DirCreate(DATA_DIR)
        script := DATA_DIR "\update.ps1", status := DATA_DIR "\update.status"
        try FileDelete(status)
        ps := "$ErrorActionPreference='Stop'`r`n"
            . "$dest=$env:QA_DEST; $tmp=Join-Path $env:TEMP 'quickAI-update'`r`n"
            . "try {`r`n"
            . "  if ((Test-Path (Join-Path $dest '.git')) -and (Get-Command git -ErrorAction SilentlyContinue)) {`r`n"
            . "    git -C $dest pull --ff-only 2>&1 | Out-Null; if ($LASTEXITCODE -ne 0) { throw 'git pull 失败（本地有改动或有冲突？）' }`r`n"
            . "  } else {`r`n"
            . "    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue`r`n"
            . "    New-Item -ItemType Directory $tmp | Out-Null`r`n"
            . "    Invoke-WebRequest -UseBasicParsing -Uri '" Update.zipUrl "' -OutFile (Join-Path $tmp 'u.zip')`r`n"
            . "    Expand-Archive (Join-Path $tmp 'u.zip') (Join-Path $tmp 'x')`r`n"
            . "    $src=(Get-ChildItem (Join-Path $tmp 'x') -Directory | Select-Object -First 1).FullName`r`n"
            . "    robocopy $src $dest /E /XF actions.ini snippets.txt classify.md *.local.md /XD output exports .git | Out-Null`r`n"
            . "    if ($LASTEXITCODE -ge 8) { throw '复制文件失败' }`r`n"
            . "  }`r`n"
            . "  'ok' | Set-Content -Encoding UTF8 $env:QA_STATUS`r`n"
            . "} catch { ('error: ' + $_.Exception.Message) | Set-Content -Encoding UTF8 $env:QA_STATUS }`r`n"
        try FileDelete(script)
        FileAppend(ps, script, "UTF-8")
        EnvSet("QA_DEST", RTrim(A_ScriptDir, "\")), EnvSet("QA_STATUS", status)
        Run('powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' script '"', , "Hide", &pid)
        t0 := A_TickCount
        poll() {
            if FileExist(status) {
                SetTimer(poll, 0)
                r := Trim(FileRead(status, "UTF-8"), " `t`r`n" Chr(0xFEFF))
                onDone(r = "ok", RegExReplace(r, "^error:\s*"))
            } else if (A_TickCount - t0 > 180000 || !ProcessExist(pid)) {
                SetTimer(poll, 0)
                onDone(false, "下载没有完成，请检查网络后重试。")
            }
        }
        SetTimer(poll, 500)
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
