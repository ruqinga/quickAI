; 工作窗口左栏页面的扩展点。功能把自己的类登记到这里（OnMessage(win, m) → bool），
; 页面部分是单独的脚本（ui\*-page.js），工作窗口的代码不认识具体功能。

class Panels {
    static list := []

    static Add(page) => Panels.list.Push(page)

    static OnMessage(win, m) {
        for p in Panels.list
            if p.OnMessage(win, m)
                return true
        return false
    }
}
