; quickAI 测试的公共部分：报告格式，以及测试窗口顶部的说明条。
; 每个测试脚本先调用 TestStart，再用 Section 说明正在测什么、正确时应看到什么，用 Check 记录每一项。
global TEST_OUT := "", TEST_FAILS := 0, TEST_PASSES := 0

TestStart(file, title) {
    global TEST_OUT := file
    try FileDelete(file)
    W("[quickAI 测试] " title)
    W("时间：" FormatTime(, "yyyy-MM-dd HH:mm:ss"))
    W("每行格式：结果 | 测试项 | 正确时应当")
}

; 报告文件可能正被同步盘或查看器占用：重试，仍不行就丢掉这一行，不弹错误框
W(s) {
    loop 50 {
        try {
            FileAppend(s "`n", TEST_OUT, "UTF-8")
            return
        }
        Sleep(100)
    }
}

Check(name, expect, ok) {
    global TEST_FAILS, TEST_PASSES
    ok ? TEST_PASSES++ : TEST_FAILS++
    W((ok ? "PASS" : "FAIL") " | " name " | " expect)
}

; 一组检查开始：写进报告；给了窗口就在窗口顶部和任务栏标题上标明
Section(what, expect, win := "") {
    W("`n== 正在测：" what "（正确结果：" expect "）")
    if !win
        return
    end := A_TickCount + 10000
    while !(win.ready && win.wv) && A_TickCount < end
        Sleep(50)
    try WinSetTitle("quickAI 测试 · " what, "ahk_id " win.gui.Hwnd)
    text := "【quickAI 测试】正在测：" what "　｜　正确结果：" expect
    try win.wv.ExecuteScriptAsync("(()=>{let b=document.getElementById('qa-test');"
        . "if(!b){b=document.createElement('div');b.id='qa-test';document.body.append(b);"
        . "b.style.cssText='position:fixed;left:0;right:0;top:48px;z-index:300;pointer-events:none;"
        . "background:#fff3bf;color:#5c4400;border-bottom:1px solid #e0c36a;font:12px/1.6 sans-serif;padding:4px 14px'}"
        . "b.textContent=" Json.Stringify(text) "})()").await()
}

TestEnd() {
    W("`n[quickAI 测试] 结束：通过 " TEST_PASSES " 项，失败 " TEST_FAILS " 项")
    ExitApp(TEST_FAILS ? 1 : 0)
}

; 意外中断时也写清楚
TestCrash(e, mode) {
    W("ERR | 测试脚本中断 | " e.Message " " e.Extra "（" e.File " 第 " e.Line " 行）")
    ExitApp(1)
    return 1
}
