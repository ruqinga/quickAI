; 插件页：哪些装了、哪些没装、哪些在运行；启用、停用、安装、卸载。页面：ui\plugins-page.js
; 轮盘上的项目 = modules\ 里的文件夹；没安装的示例在 examples\；停用的记在 actions.ini 的 DisabledPlugins。

class PluginsPage {
    static BUILTIN := Map("01-translate", 1, "02-chat", 1, "03-dictionary", 1, "04-keep", 1)
    ; 不在轮盘上或不只在轮盘上的功能；module = 跟着它一起开关的轮盘项目
    static FEATURES := [
        {id: "library", name: "备忘录", desc: "聊天、邮件随手记（Ctrl+Alt+R），提问时自动查", key: "Library", module: "04-keep", open: "查看内容"},
        {id: "snippets", name: "缩写替换", desc: "打 `;date 之类的缩写，自动换成整段话", key: "Snippets", module: "", open: "编辑规则"}]
    static confirm := (text) => MsgBox(text, "quickAI 插件", "YesNo Icon! Default2") = "Yes"   ; 测试时替换

    static Root(app) {
        SplitPath(app.configPath, , &dir)
        return dir
    }

    static Disabled(app) {
        off := Map()
        off.CaseSense := "Off"
        g := app.cfg.general
        for name in StrSplit(g.Has("DisabledPlugins") ? g["DisabledPlugins"] : "", ",", " `t")
            if (name != "")
                off[name] := true
        return off
    }

    static Folders(dir) {
        out := []
        loop files dir "\*", "D"
            if FileExist(A_LoopFileFullPath "\module.ini")
                out.Push(A_LoopFileName)
        return AppConfig.SortStrings(out)
    }

    static Running(dir) {
        for hwnd, w in WebWindow.byHwnd
            if (Type(w) = "CommandWindow" && w.gui && w.action.dir = dir && w.HasOwnProp("busy") && w.busy)
                return true
        return false
    }

    static List(app) {
        root := PluginsPage.Root(app), off := PluginsPage.Disabled(app), list := []
        g := app.cfg.general
        for f in PluginsPage.FEATURES {
            on := !(g.Has(f.key) && g[f.key] = "0")
            list.Push(Map("id", f.id, "group", "feature", "name", f.name, "desc", f.desc, "source", "内置"
                , "enabled", on ? 1 : 0, "state", on ? "运行中" : "已停用", "open", f.open))
        }
        for id in PluginsPage.Folders(root "\modules") {
            if (id = "04-keep")   ; 随“备忘录”开关
                continue
            a := AppConfig.LoadModule(root "\modules\" id)
            on := !off.Has(id)
            builtin := PluginsPage.BUILTIN.Has(id)
            item := Map("id", id, "group", "module", "name", a.name, "desc", a.desc, "source", builtin ? "内置" : "插件"
                , "enabled", on ? 1 : 0, "state", !on ? "已停用" : PluginsPage.Running(a.dir) ? "运行中" : "已启用"
                , "removable", builtin ? 0 : 1)
            if (a.type = "command") {
                item["command"] := PluginGate.Command(a)
                item["allowed"] := PluginGate.Allowed(a) ? 1 : 0
            }
            list.Push(item)
        }
        for id in PluginsPage.Folders(root "\examples") {
            if DirExist(root "\modules\" id)
                continue
            a := AppConfig.LoadModule(root "\examples\" id)
            list.Push(Map("id", id, "group", "available", "name", a.name, "desc", a.desc, "source", "示例"
                , "enabled", 0, "state", "未安装", "command", a.type = "command" ? PluginGate.Command(a) : ""))
        }
        return list
    }

    ; 返回出错信息；成功返回 ""
    static Toggle(app, id, on) {
        off := PluginsPage.Disabled(app), values := Map(), module := id
        for f in PluginsPage.FEATURES
            if (f.id = id)
                values[f.key] := on ? 1 : 0, module := f.module
        if (module != "") {
            if on
                off.Has(module) ? off.Delete(module) : 0
            else {
                folder := ""
                for a in app.cfg.actions {
                    SplitPath(a.dir, &folder)
                    if (folder != module)
                        continue
                    if (app.cfg.actions.Length <= 1)
                        return "轮盘上至少要留一个项目。"
                }
                off[module] := true
            }
            names := ""
            for name in off
                names .= (names = "" ? "" : ",") name
            values["DisabledPlugins"] := names
        }
        return PluginsPage.Save(app, values)
    }

    static Save(app, values) {
        try app.WriteConfig(values)
        catch as e
            return "无法保存设置：" e.Message
        app.LoadConfig(false)
        return ""
    }

    ; 把一个插件文件夹复制进 modules\
    static Install(app, source) {
        SplitPath(source, &name)
        target := PluginsPage.Root(app) "\modules\" name
        if !FileExist(source "\module.ini")
            return "这个文件夹里没有 module.ini，不是插件。"
        if DirExist(target)
            return "已经装过同名插件：" name
        try DirCopy(source, target)
        catch as e
            return "安装失败：" e.Message
        return PluginsPage.Toggle(app, name, true)
    }

    static Uninstall(app, id) {
        dir := PluginsPage.Root(app) "\modules\" id
        if (PluginsPage.BUILTIN.Has(id) || !(id ~= "^[^\\/:]+$") || id ~= "^\.+$" || !DirExist(dir))
            return "这个项目不能卸载。"
        ask := PluginsPage.confirm
        if !ask("卸载插件「" AppConfig.LoadModule(dir).name "」？`n文件夹会移到回收站。")
            return ""
        try FileRecycle(dir)
        catch as e
            return "卸载失败：" e.Message
        app.LoadConfig(false)
        return ""
    }

    static OnMessage(win, m) {
        app := win.app.HasOwnProp("root") ? win.app.root : win.app, id := m.Get("id", ""), error := ""
        switch m["type"] {
            case "pluginsList":
            case "pluginToggle":
                error := PluginsPage.Toggle(app, id, m.Get("on", 0))
            case "pluginInstall":
                if (id ~= "^[^\\/:]+$" && !(id ~= "^\.+$"))
                    error := PluginsPage.Install(app, PluginsPage.Root(app) "\examples\" id)
            case "pluginUninstall":
                error := PluginsPage.Uninstall(app, id)
            case "pluginAdd":
                win.gui.Opt("+OwnDialogs")
                source := FileSelect("D", , "选择插件文件夹（里面有 module.ini）")
                if (source != "")
                    error := PluginsPage.Install(app, source)
            case "pluginFolder":
                dir := PluginsPage.Root(app) "\modules"
                if (id ~= "^[^\\/:]+$" && !(id ~= "^\.+$") && DirExist(dir "\" id))
                    dir .= "\" id
                Run('explorer.exe "' dir '"')
                return true
            case "pluginOpen":
                if (id = "snippets")
                    Snippets.EnsureFile(), Run('notepad.exe "' Snippets.file '"')
                return true
            default:
                return false
        }
        win.Post(Map("type", "plugins", "list", PluginsPage.List(app), "error", error))
        return true
    }
}

Panels.Add(PluginsPage)
