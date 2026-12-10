; [quickAI 测试] 待办和编辑的存储逻辑（不开窗口）：到期时间、剩几天、改名同步链接、到点只提醒一次
#Requires AutoHotkey v2.0
#SingleInstance Force
#Include ..\features\library\Store.ahk
#Include ..\features\library\Search.ahk
#Include ..\features\library\Remind.ahk

out := A_ScriptDir "\todotest_result.txt"
try FileDelete(out)
Log(s) => FileAppend(s "`n", out, "UTF-8")
OnError((e, *) => (Log("ERR | 脚本中断 | " e.Message "（第 " e.Line " 行）"), ExitApp(), 1))
Check(name, expect, ok) => Log((ok ? "PASS" : "FAIL") " | " name " | " expect)

Log("[quickAI 测试] 待办和编辑的存储逻辑`n每行格式：结果 | 测试项 | 正确时应当")
Library.dir := A_Temp "\quickai_todotest_" A_TickCount
Library.enabled := true
DirCreate(Library.dir)

tomorrow := FormatTime(DateAdd(A_Now, 1, "Days"), "yyyy-MM-dd")
a := Library.Create({title: "测试甲", summary: "交材料", tags: ["工作"], keywords: [], related: [], due: tomorrow " 15:00"})
b := Library.Create({title: "测试乙", summary: "和甲有关", tags: [], keywords: [], related: ["测试甲"]})
Check("剩几天", "明天到期 = 1", Library.DaysLeft(a) = 1)
Check("没有到期时间", "返回空", Library.DaysLeft(b) = "")
Check("日期校验", "合法通过，乱写不过", Library.ValidDue("2026-12-20") && Library.ValidDue("2026-12-20 9:30") && Library.ValidDue("") && !Library.ValidDue("下周三"))
Check("只写日期", "按当天 09:00", SubStr(Library.DueAt(Library.Load(Library.Create({title: "丙", summary: "x", tags: [], keywords: [], related: [], due: "2026-12-20"}).path)), 9) = "090000")
Check("读回来", "due 写进文件再读出一致", Library.Load(a.path).due = tomorrow " 15:00")

Library.SetDue(a, FormatTime(DateAdd(A_Now, -1, "Days"), "yyyy-MM-dd HH:mm"))
Library.Write(a)
Check("过期天数", "昨天 = -1", Library.DaysLeft(a) = -1)
shown := []
LibraryRemind.notify := (t, x) => shown.Push(x)
LibraryRemind.Tick()
Check("到点提醒", "弹一次，内容含标题", shown.Length = 1 && InStr(shown[1], "测试甲"))
LibraryRemind.Tick()
Check("不重复", "再检查一次不再弹", shown.Length = 1)
Check("记下已提醒", "文件里有 reminded，重启后也不重复", Library.Load(a.path).reminded != "")

na := Library.Load(a.path)
na.done := "x"
Library.Write(na)
Library.SetDue(na, FormatTime(DateAdd(A_Now, -2, "Days"), "yyyy-MM-dd"))
Check("改时间", "算新待办：清掉完成和已提醒", na.done = "" && na.reminded = "")

Library.Edit(na, "测试甲改名", "交材料（改）", ["工作", "改"], na.due)
Check("改名", "新文件在，旧文件没了", FileExist(Library.dir "\测试甲改名.md") && !FileExist(Library.dir "\测试甲.md"))
Check("链接同步", "乙里的 [[测试甲]] 变成新名字", Library.Load(b.path).related[1] = "测试甲改名")
Check("内容保存", "结论和标签是新的", Library.Load(Library.dir "\测试甲改名.md").summary = "交材料（改）" && Library.Load(Library.dir "\测试甲改名.md").tags.Length = 2)
Library.AddComment(b.path, "记得先打电话确认")
cb := Library.Load(b.path)
Check("加备注", "备注带时间写进文件，其它内容不变", InStr(cb.comments, "记得先打电话确认") && RegExMatch(cb.comments, "^- \d{4}-\d{2}-\d{2}") && cb.summary = "和甲有关")
Check("备注能搜到", "按备注里的词能找到这条", LibrarySearch.Search("打电话确认", 5, 1).Length = 1)
DirDelete(Library.dir, true)
Log("完成")
ExitApp()
