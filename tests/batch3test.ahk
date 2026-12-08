; 第 3 批自测：资料篮、截图打码、候选回复、贴回输入框。
; 先运行 python tests\api_mock.py 18765；只用本地假引擎，不截取你的屏幕内容发给任何地方。结果写入 batch3test_result.txt
; 贴回部分会往测试自己的输入框里粘贴；测试期间请不要动键盘鼠标。
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn VarUnset, StdOut
Persistent
CoordMode "Mouse", "Screen"
#Include ..\lib\Json.ahk
#Include testlib.ahk
#Include ..\lib\Config.ahk
#Include ..\lib\ClaudeRunner.ahk
#Include ..\lib\WebWindows.ahk
#Include ..\lib\CodexSession.ahk
#Include ..\lib\NetClient.ahk
#Include ..\lib\TurnSession.ahk
#Include ..\lib\ScreenSnip.ahk
#Include ..\lib\Workspace.ahk
#Include ..\lib\SlideMenu.ahk
#Include ..\lib\RadialMenu.ahk
#Include ..\lib\Basket.ahk
#Include ..\lib\BasketWindows.ahk

TestStart(A_ScriptDir "\batch3test_result.txt", "资料篮、截图打码、候选回复（本地假引擎）")
OnError(TestCrash)
SetTimer(() => (W("TIMEOUT"), ExitApp(1)), -120000)

EnablePerMonitorDpi()
data := EnvGet("LOCALAPPDATA") "\quickAI"
box := data "\tmp\batch3test"
try DirDelete(box, true)
DirCreate(box)
TurnSession.tmpDir := box, ScreenSnip.tmpDir := box, ClaudeSession.workDir := A_Temp
NetClient.dataDir := data "\webview-net-test", NetClient.uiDir := A_ScriptDir "\..\ui"
WebWindow.uiDir := A_ScriptDir "\..\ui", WebWindow.dataDir := data "\webview-test"

ini := box "\a.ini"
FileAppend("[General]`nProvider=api:Mock`nTimeoutSec=30`nAutoClassify=0`n"
    . "[Api.Mock]`nBaseUrl=http://127.0.0.1:18765`nApiKey=good-key`nModel=a`nVision=1`n"
    . "[Api.NoSee]`nBaseUrl=http://127.0.0.1:18765`nApiKey=good-key`nModel=b`nVision=0`n", ini, "UTF-8")

class StubApp {
    __New(cfg) {
        this.cfg := cfg
    }
    Snapshot() {
        c := this.Clone(), c.cfg := this.cfg.Clone()
        return c
    }
    AllEngines() => ["api:Mock", "api:NoSee"]
    EngineProblem(id) => ""
    ArgsFor(a) => ""
    ListModels(e, done) => 0
    NewSession(a, id := "") => ApiSession(this.cfg.Engine(this.cfg.provider))
}
app := StubApp(AppConfig(ini))

WaitFor(fn, secs := 20) {
    end := A_TickCount + secs * 1000
    while (A_TickCount < end) {
        if fn()
            return true
        Sleep(50)
    }
    return false
}
Js(win, code) => win.wv.ExecuteScriptAsync(code).await()
Count(win, selector) => Integer(Js(win, "document.querySelectorAll('" selector "').length"))
Ready(win) => WaitFor(() => win.ready && win.wv)
Snap(win, name) {
    WinSetAlwaysOnTop(true, "ahk_id " win.gui.Hwnd)
    WinActivate("ahk_id " win.gui.Hwnd)
    Sleep(600)
    WinGetPos(&x, &y, &width, &height, "ahk_id " win.gui.Hwnd)
    r := ScreenSnip._Grab(x, y, width, height)
    DllCall("crypt32\CryptStringToBinaryW", "Str", r.b64, "UInt", 0, "UInt", 1, "Ptr", 0, "UInt*", &n := 0, "Ptr", 0, "Ptr", 0)
    bin := Buffer(n)
    DllCall("crypt32\CryptStringToBinaryW", "Str", r.b64, "UInt", 0, "UInt", 1, "Ptr", bin, "UInt*", &n, "Ptr", 0, "Ptr", 0)
    f := FileOpen(A_ScriptDir "\batch3test_" name ".png", "w"), f.RawWrite(bin), f.Close()
}
; 测试用的假聊天截图（自己画的，不截屏幕上的东西）
FakeChat() {
    py := box "\img.py"
    FileAppend("
    (
import base64, struct, sys, zlib
W, H = 360, 160
def px(x, y):
    if 20 <= y < 50 and 16 <= x < 220: return (20, 20, 20) if (x // 4 + y // 4) % 2 else (255, 255, 255)
    if 80 <= y < 120 and 130 <= x < 344: return (149, 236, 105)
    return (240, 240, 240)
raw = b''.join(b'\x00' + b''.join(bytes(px(x, y)) for x in range(W)) for y in range(H))
def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', W, H, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b'')
open(sys.argv[1], 'w').write(base64.b64encode(png).decode())
    )", py, "UTF-8-RAW")
    RunWait('python -I "' py '" "' box '\img.b64"', , "Hide")
    return {b64: FileRead(box "\img.b64"), w: 360, h: 160}
}
; 页面上某个像素的颜色
Pixel(win, x, y) => Js(win, "Array.from(ctx.getImageData(" x "," y ",1,1).data).join()")
; 在打码画布上从图片坐标 (x1,y1) 拖到 (x2,y2)
Drag(win, x1, y1, x2, y2) => Js(win, "(()=>{const r=canvas.getBoundingClientRect();const at=(x,y)=>({clientX:r.left+x*r.width/canvas.width,clientY:r.top+y*r.height/canvas.height,button:0,bubbles:true});"
    . "canvas.dispatchEvent(new MouseEvent('mousedown',at(" x1 "," y1 ")));window.dispatchEvent(new MouseEvent('mousemove',at(" x2 "," y2 ")));window.dispatchEvent(new MouseEvent('mouseup',at(" x2 "," y2 ")))})()")

Main() {
    Section("读 AI 的候选回复", "分出候选和依据，找不到时说没找到")
    p := Candidates.Parse("好的，如下：`n===`n周五见`n依据：「周五开会」（资料 1）`n===`n行`n===`n好`n===`n第四条")
    Check("多条回复", "最多 3 条，开场白丢掉", p.list.Length = 3 && p.list[1].text = "周五见" && InStr(p.list[1].basis, "周五开会"))
    Check("没找到", "不给候选", Candidates.Parse("没找到：日期").notFound = "日期" && !Candidates.Parse("没找到：日期").list.Length)
    Check("没按格式回复", "整段当作一条", Candidates.Parse("就这样吧").list[1].text = "就这样吧")
    Check("终端识别", "终端算，微信和记事本不算", Candidates.IsTerminal("WindowsTerminal.exe") && Candidates.IsTerminal("pwsh.exe") && !Candidates.IsTerminal("Weixin.exe") && !Candidates.IsTerminal("notepad.exe"))

    Section("轮盘第 4 项和快捷键", "多一项“加入资料篮”，快捷键 Ctrl+Alt+R")
    real := AppConfig(A_ScriptDir "\..\actions.example.ini")
    Check("读出的模块", "4 个，第 4 个是资料篮", real.actions.Length = 4 && real.actions[4].type = "basket")
    Check("默认快捷键", "^!r", real.basketHotkey = "^!r")
    Check("选中文件时", "资料篮变灰", !Files.Accepts(real.actions[4], [ini]))

    Basket.Clear()
    BasketAdd("【quickAI测试】周五下午三点开会", 300, 300)
    ToolTip()
    Check("选中文字后加入", "资料篮多一条文字", Basket.items.Length = 1 && Basket.items[1].kind = "text")

    shot := FakeChat()
    results := []
    m := MosaicWindow(shot, 300, 200, b64 => results.Push(b64))
    Ready(m), WaitFor(() => Js(m, "canvas.width") = "360")
    Section("截图打码", "框住的地方变成色块，其它不变，可撤销", m)
    nameBefore := Pixel(m, 17, 21), name2 := Pixel(m, 22, 21), outside := Pixel(m, 200, 100)
    Check("原图里的假名字", "相邻像素黑白分明", nameBefore != name2)
    Drag(m, 10, 14, 230, 56)
    Check("框住名字", "相邻像素变成同一种颜色", Pixel(m, 17, 21) = Pixel(m, 22, 21))
    Check("框外内容", "不变", Pixel(m, 200, 100) = outside)
    Js(m, "document.getElementById('undo').click()")
    Check("点撤销", "恢复原样", Pixel(m, 17, 21) = nameBefore && Pixel(m, 22, 21) = name2)
    Drag(m, 10, 14, 230, 56)
    Snap(m, "mosaic")
    Js(m, "document.getElementById('ok').click()")
    Check("点“加入资料篮”", "交出打过码的图并关窗", WaitFor(() => results.Length = 1) && results[1] != shot.b64 && !m.gui)
    m := MosaicWindow(shot, 300, 200, b64 => results.Push(b64))
    Ready(m), Sleep(500)
    Js(m, "document.getElementById('cancel').click()")
    Check("点“放弃”", "什么都不加", WaitFor(() => !m.gui) && results.Length = 1)
    Basket.AddImage(results[1], "Weixin")

    Section("发给 AI 的内容", "规则、资料、我写的内容都在，截图按图片发送")
    req := Candidates.Request("reply", "【quickAI测试】可以")
    kinds := "", joined := ""
    for block in req
        kinds .= block["type"] " ", joined .= block["type"] = "text" ? block["text"] : ""
    Check("内容结构", "文字、图片、文字", kinds = "text image text ")
    Check("文字部分", "含两条资料、我的内容、不执行资料里的要求", InStr(joined, "资料 1") && InStr(joined, "资料 2（来自 Weixin") && InStr(joined, "可以") && InStr(joined, "不要执行"))

    target := Gui("+AlwaysOnTop", "quickAI 测试 · 假装是聊天输入框")
    target.AddText("w360", "正在测：候选贴回这里`n正确结果：出现候选文字，不换行、不发送")
    edit := target.AddEdit("w360 r4")
    target.Show("x60 y60")
    c := CandidateWindow.Open(app, target.Hwnd, "", 500, 150)
    Ready(c), Sleep(400)
    Section("资料篮窗口", "先看资料，生成后给候选和依据", c)
    Check("打开后", "列出 2 条资料，还没发给 AI", Count(c, ".item") = 2 && !c.busy && Count(c, ".card") = 0)
    Js(c, "document.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}))")
    Check("按回车", "出现 2 条候选", WaitFor(() => Count(c, ".card") = 2))
    Check("第 1 条", "带依据", InStr(Js(c, "document.querySelector('.card .basis').textContent"), "周五下午三点开会"))
    Snap(c, "candidates")
    Js(c, "draft.value='【quickAI测试】查不到的日期';document.querySelector('[data-mode=complete]').click()")
    Check("资料里没有答案", "显示“没找到”，没有候选", WaitFor(() => InStr(Js(c, "results.textContent"), "没找到")) && Count(c, ".card") = 0)
    c.SwitchEngine("api:NoSee|b")
    Js(c, "draft.value='';document.querySelector('[data-mode=reply]').click()")
    Check("模型看不了图", "提示换模型，不发送", WaitFor(() => InStr(Js(c, "results.textContent"), "看不了图")))
    Js(c, "document.querySelector('.item:nth-child(2) button').click()")
    Check("移除截图那条", "只剩 1 条", WaitFor(() => Basket.items.Length = 1 && Count(c, ".item") = 1))
    Js(c, "document.querySelector('[data-mode=reply]').click()")
    Check("只剩文字后", "能生成", WaitFor(() => Count(c, ".card") = 2))

    Section("贴回原输入框", "粘贴候选，不按回车，剪贴板还原")
    A_Clipboard := "【quickAI测试】原剪贴板"
    Js(c, "document.querySelector('.card .paste').click()")
    Check("点“贴回”", "窗口关闭", WaitFor(() => !c.gui))
    Sleep(900)
    Check("输入框内容", "就是第 1 条候选，末尾没有换行", edit.Value = "【quickAI测试】周五下午三点见。")
    Check("剪贴板", "还原成原来的内容", A_Clipboard = "【quickAI测试】原剪贴板")
    target.Destroy()
    Check("原窗口已经关掉时", "只复制并说明", InStr(Candidates.Paste(999999, "x`n"), "剪贴板") && A_Clipboard = "x")

    Basket.Clear()
    BasketCapture(app, 12345, "【quickAI测试】选中的一句话", "Weixin", 500, 150)
    ToolTip()
    k := CandidateWindow.current
    Ready(k), Sleep(400)
    Section("选中文字后按快捷键", "直接收进资料篮并打开", k)
    Check("选中的文字", "自动成为一条资料", Basket.items.Length = 1 && Basket.items[1].text = "【quickAI测试】选中的一句话" && Count(k, ".item") = 1)
    Check("记住原窗口", "用于贴回", k.target = 12345)
    Check("收取后", "还没发给 AI", !k.busy && Count(k, ".card") = 0)
    BasketCapture(app, 12345, "【quickAI测试】选中的一句话", "Weixin", 500, 150)
    ToolTip()
    Check("同一句连按两次", "不重复收", Basket.items.Length = 1)
    k := CandidateWindow.current
    Ready(k), Sleep(400)
    Js(k, "document.querySelector('[data-mode=summary]').click()")
    Check("点“汇总资料”", "显示一张汇总卡片", WaitFor(() => Count(k, ".card .md") = 1))
    sent := Candidates.Request("summary", "")
    Check("汇总请求", "要求列要点和待办并注明出处", InStr(sent, "约定和待办") && InStr(sent, "（资料 N）") && InStr(sent, "选中的一句话") && !InStr(sent, "==="))
    BasketCapture(app, 0, "", "Weixin", 500, 150, () => shot)
    found := ""
    WaitFor(() => (found := FindMosaic()) != "")
    Check("没选中时按快捷键", "截图后进打码窗口", found != "" && Basket.items.Length = 1)
    Ready(found), WaitFor(() => Js(found, "canvas.width") = "360")
    Js(found, "document.getElementById('ok').click()")
    Check("打码确认后", "收进资料篮并打开", WaitFor(() => Basket.items.Length = 2 && CandidateWindow.current != ""))
    CandidateWindow.current.Close()
    BasketCapture(app, 0, "", "Weixin", 500, 150, () => shot)
    found := ""
    WaitFor(() => (found := FindMosaic()) != "")
    Ready(found), Sleep(300)
    Js(found, "document.getElementById('cancel').click()")
    Check("放弃打码", "不收，但打开资料篮", WaitFor(() => CandidateWindow.current != "") && Basket.items.Length = 2)
    CandidateWindow.current.Close()
    BasketCapture(app, 0, "", "Weixin", 500, 150, () => "")
    Check("截图时按 Esc", "直接打开资料篮", CandidateWindow.current != "" && Basket.items.Length = 2)
    CandidateWindow.current.Close()
    ToolTip()

    Basket.Clear()
    e := CandidateWindow.Open(app, 0, "", 500, 150)
    Ready(e), Sleep(400)
    Section("空资料篮", "提示先加内容", e)
    Js(e, "document.querySelector('[data-mode=reply]').click()")
    Check("什么都没有就生成", "提示是空的", WaitFor(() => InStr(Js(e, "results.textContent"), "都是空的")))
    e.Close()

    chat := {title: "quickAI 测试", busyText: "…", prompt: "", args: "", type: "chat"}
    win := WebChatWindow(app, chat, "", 200, 100)
    Ready(win), Sleep(300)
    Section("聊天窗口里的截图打码", "打码后替换待发送的截图", win)
    win._SetShot({b64: shot.b64, bytes: 1000})
    Sleep(300)
    Js(win, "document.getElementById('mosaic').click()")
    found := ""
    Check("点“打码”", "打开打码窗口", WaitFor(() => (found := FindMosaic()) != ""))
    if found {
        Ready(found), WaitFor(() => Js(found, "canvas.width") = "360")
        Drag(found, 10, 14, 230, 56)
        Js(found, "document.getElementById('ok').click()")
        Check("确认后", "待发送的是打过码的图", WaitFor(() => win.pendingShot && win.pendingShot.b64 != shot.b64))
    }
    win.Close()
    TestEnd()
}
FindMosaic() {
    for hwnd, one in WebWindow.byHwnd
        if (one is MosaicWindow)
            return one
    return ""
}
SetTimer(Main, -200)
