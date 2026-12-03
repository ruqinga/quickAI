; 网络请求：由一个隐藏的 WebView2 页面（ui\net.html）用浏览器自带的 fetch 发起，流式读取后分段回传。
; 不启动 curl 等外部程序。这个 WebView 用单独的环境（%LOCALAPPDATA%\quickAI\webview-net），
; 开启 --disable-web-security 以便直接访问各家 API（不受跨域限制）；界面窗口的环境不受影响。
;   id := NetClient.Fetch(method, url, headers, body, timeoutSec, onChunk(text), onDone(status, error))
;   NetClient.Abort(id)
class NetClient {
    static dataDir := A_Temp "\quickAI-webview-net"
    static uiDir := A_ScriptDir "\ui"
    static gui := "", ctrl := "", wv := "", ready := false, starting := false
    static queue := [], reqs := Map(), seq := 0, failCount := 0

    static Start() {
        if (NetClient.ready || NetClient.starting)
            return
        NetClient.starting := true
        if !NetClient.gui
            NetClient.gui := Gui("+ToolWindow -Caption")   ; 不显示，只作为 WebView 的宿主窗口
        WebView2.CreateEnvironmentAsync({AdditionalBrowserArguments: "--disable-web-security"}, NetClient.dataDir)
            .then(env => env.CreateCoreWebView2ControllerAsync(NetClient.gui.Hwnd))
            .then(ctrl => NetClient._OnController(ctrl))
            .catch(e => NetClient._OnStartFail(e))
    }

    static _OnController(ctrl) {
        NetClient.ctrl := ctrl   ; 必须保留引用，否则 WebView 会被释放
        wv := ctrl.CoreWebView2
        NetClient.wv := wv
        wv.Settings.AreDevToolsEnabled := false
        wv.SetVirtualHostNameToFolderMapping("quickai.ui", NetClient.uiDir, 1)
        NetClient.token := wv.add_WebMessageReceived((s, a) => NetClient._OnRaw(a.WebMessageAsJson))
        wv.Navigate("https://quickai.ui/net.html")
    }

    static _OnStartFail(e) {
        NetClient.starting := false
        NetClient.failCount++
        msg := IsObject(e) && e.HasProp("Message") ? e.Message : String(e)
        if (NetClient.failCount <= 2) {   ; 旧的浏览器进程可能还没退出：稍后重试
            SetTimer(() => NetClient.Start(), -1500)
            return
        }
        q := NetClient.queue, NetClient.queue := []
        for r in q
            NetClient._Done(r["id"], 0, "无法初始化网络组件（WebView2）：" msg)
    }

    static _OnRaw(raw) => SetTimer(() => NetClient._OnMessage(raw), -1)

    static _OnMessage(raw) {
        try m := Json.Parse(raw)
        catch
            return
        t := m.Get("type", "")
        if (t = "ready") {
            NetClient.ready := true, NetClient.starting := false, NetClient.failCount := 0
            q := NetClient.queue, NetClient.queue := []
            for r in q
                NetClient._Post(r)
            return
        }
        id := m.Get("id", 0)
        if !NetClient.reqs.Has(id)
            return
        r := NetClient.reqs[id]
        if (t = "chunk") {
            try r.onChunk.Call(m.Get("text", ""))
        } else if (t = "done")
            NetClient._Done(id, m.Get("status", 0), m.Get("error", ""))
    }

    static Fetch(method, url, headers, body, timeoutSec, onChunk, onDone) {
        NetClient.seq++
        id := NetClient.seq
        NetClient.reqs[id] := {onChunk: onChunk, onDone: onDone}
        msg := Map("type", "fetch", "id", id, "method", method, "url", url, "headers", headers
            , "body", body, "timeoutSec", timeoutSec)
        if NetClient.ready
            NetClient._Post(msg)
        else {
            NetClient.queue.Push(msg)
            NetClient.Start()
        }
        return id
    }

    static Abort(id) {
        if !NetClient.reqs.Has(id)
            return
        NetClient.reqs.Delete(id)
        for i, r in NetClient.queue
            if (r["id"] = id) {
                NetClient.queue.RemoveAt(i)
                return
            }
        if NetClient.ready
            try NetClient.wv.PostWebMessageAsJson(Json.Stringify(Map("type", "abort", "id", id)))
    }

    static _Post(msg) {
        try NetClient.wv.PostWebMessageAsJson(Json.Stringify(msg))
        catch as e
            NetClient._Done(msg["id"], 0, "网络组件出错：" e.Message)
    }

    static _Done(id, status, err) {
        if !NetClient.reqs.Has(id)
            return
        r := NetClient.reqs[id]
        NetClient.reqs.Delete(id)
        try r.onDone.Call(status, err)
    }
}
