; 本地词典数据（约 43 MB，压缩后约 13 MB）不随程序分发：第一次查词时询问是否下载，设置里可下载或移除。
; 数据放在 DATA_DIR\dictionary-data，页面通过虚拟主机 quickai.dict 读取。
class DictData {
    static url := "https://github.com/ruqinga/quickAI/releases/download/dictionary-v1/dictionary-data.zip"
    static sizeText := "约 13 MB"
    static busy := false

    static Dir() => DATA_DIR "\dictionary-data"
    static Installed() => FileExist(DictData.Dir() "\.ready") ? true : false
    static DeclinedFile() => DATA_DIR "\dictionary.declined"
    static Declined() => FileExist(DictData.DeclinedFile()) ? true : false

    static Decline() {
        try FileAppend("1", DictData.DeclinedFile(), "UTF-8-RAW")
    }

    ; 文件夹要先存在，页面才能映射
    static EnsureDir() {
        try DirCreate(DictData.Dir())
    }

    static State() => DictData.busy ? "downloading" : DictData.Installed() ? "ready" : "missing"

    static Remove() {
        if DictData.busy
            return false
        try DirDelete(DictData.Dir(), true)
        DictData.EnsureDir()
        try FileDelete(DictData.DeclinedFile())   ; 移除后再次查词时重新询问
        return !DictData.Installed()
    }

    ; onDone(ok, text)
    static Download(onDone) {
        if DictData.busy
            return
        DictData.busy := true
        DictData.EnsureDir()
        script := DATA_DIR "\dictionary.ps1", status := DATA_DIR "\dictionary.status"
        try FileDelete(status)
        ps := "$ErrorActionPreference='Stop'`r`n"
            . "$dest=$env:QA_DEST; $tmp=Join-Path $env:TEMP 'quickAI-dictionary'`r`n"
            . "try {`r`n"
            . "  [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12`r`n"
            . "  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue`r`n"
            . "  New-Item -ItemType Directory $tmp | Out-Null`r`n"
            . "  Invoke-WebRequest -UseBasicParsing -Uri '" DictData.url "' -OutFile (Join-Path $tmp 'd.zip')`r`n"
            . "  Expand-Archive (Join-Path $tmp 'd.zip') (Join-Path $tmp 'x')`r`n"
            . "  if (-not (Test-Path (Join-Path $tmp 'x\z.json'))) { throw '下载的文件不完整' }`r`n"
            . "  Copy-Item (Join-Path $tmp 'x\*') $dest -Force`r`n"
            . "  'ok' | Set-Content -Encoding ASCII (Join-Path $dest '.ready')`r`n"
            . "  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue`r`n"
            . "  'ok' | Set-Content -Encoding UTF8 $env:QA_STATUS`r`n"
            . "} catch { ('error: ' + $_.Exception.Message) | Set-Content -Encoding UTF8 $env:QA_STATUS }`r`n"
        try FileDelete(script)
        FileAppend(ps, script, "UTF-8")
        EnvSet("QA_DEST", DictData.Dir()), EnvSet("QA_STATUS", status)
        Run('powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' script '"', , "Hide", &pid)
        t0 := A_TickCount
        poll() {
            if FileExist(status) {
                SetTimer(poll, 0)
                DictData.busy := false
                r := Trim(FileRead(status, "UTF-8"), " `t`r`n" Chr(0xFEFF))
                ok := r = "ok" && DictData.Installed()
                if ok
                    try FileDelete(DictData.DeclinedFile())
                onDone(ok, ok ? "" : RegExReplace(r, "^error:\s*"))
            } else if (A_TickCount - t0 > 300000 || !ProcessExist(pid)) {
                SetTimer(poll, 0)
                DictData.busy := false
                onDone(false, "下载没有完成，请检查网络后重试。")
            }
        }
        SetTimer(poll, 500)
    }
}
