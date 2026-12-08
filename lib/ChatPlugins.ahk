; 聊天窗口的扩展点。功能（features\…）把自己的类登记到这里，聊天窗口只认下面四个可选方法：
;   Init(win)                  窗口打开时
;   OnMessage(win, m) → bool   页面发来的消息，处理了返回 true
;   BeforeSend(win, msg, m) → msg   发给 AI 之前，可以在提问里加内容
;   ForHistory(sent) → sent    写进对话历史之前

class ChatPlugins {
    static list := []

    static Add(plugin) => ChatPlugins.list.Push(plugin)

    static Init(win) {
        for p in ChatPlugins.list
            if HasMethod(p, "Init")
                p.Init(win)
    }

    static OnMessage(win, m) {
        for p in ChatPlugins.list
            if (HasMethod(p, "OnMessage") && p.OnMessage(win, m))
                return true
        return false
    }

    static BeforeSend(win, msg, m) {
        for p in ChatPlugins.list
            if HasMethod(p, "BeforeSend")
                msg := p.BeforeSend(win, msg, m)
        return msg
    }

    static ForHistory(sent) {
        for p in ChatPlugins.list
            if HasMethod(p, "ForHistory")
                sent := p.ForHistory(sent)
        return sent
    }
}
