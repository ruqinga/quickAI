# quickAI

在任何软件里选中文字 → **按住鼠标右键约 0.3 秒，以光标为圆心弹出轮盘 → 不松手，朝某个功能的方向一甩 → 松开即执行**（在中心圈松开 = 取消）→ 调用 AI 并显示结果。引擎分两类：**本地 agent**（本机已登录的 Claude Code、Codex，或任意命令行 agent，如 Gemini CLI、Qwen Code、Ollama）和 **API**（任意 OpenAI 兼容接口：DeepSeek、通义千问、Kimi、智谱、OpenAI、OpenRouter、本机 Ollama…，填 Key 即用）。
交互参考 Quicker 的轮盘：按方向选择，不用精确移到图标上。中心圈显示“N 字已选中”或“未选中文字”；没有选区时，需要选区的功能会变灰。
也可以按住 Ctrl 点右键弹出轮盘，再单击某个方向。`actions.ini` 里设 `MenuStyle=list` 可换回列表菜单。
普通短按右键不受影响，照常弹出系统右键菜单。

所有功能窗口宽度一致（560），高度随内容自动增长，最高到屏幕可用高度的 80%，超出部分滚动。

## 安装

依赖：Windows 10/11、AutoHotkey v2.0+、Microsoft Edge WebView2 Runtime（Win11 自带）；至少一个引擎：已登录的 Claude Code / Codex / 其它命令行 agent，或一个 OpenAI 兼容接口的 API Key。

### 给 AI agent 的安装步骤（可直接照做）

在 PowerShell 里依次执行（把 `<目标文件夹>` 换成想安装的位置，例如 `$env:USERPROFILE\quickAI`）：

```powershell
# 1. 安装 AutoHotkey v2 和 git（已装可跳过）
winget install --id AutoHotkey.AutoHotkey -e --accept-source-agreements --accept-package-agreements
winget install --id Git.Git -e --accept-source-agreements --accept-package-agreements

# 2. 下载代码
git clone https://github.com/ruqinga/quickAI.git "<目标文件夹>"

# 3. 生成个人配置（首次启动也会自动生成，这一步是为了先写好引擎设置）
Copy-Item "<目标文件夹>\actions.example.ini" "<目标文件夹>\actions.ini"
```

4. 选择引擎，编辑 `<目标文件夹>\actions.ini`（`[General]` 节的 `Provider=` 决定当前引擎）：
   - **API（以 DeepSeek 为例）**：`Provider=api:DeepSeek`，在文件末尾的 `[Api.DeepSeek]` 节填 `ApiKey=sk-...`（向用户索要；或让用户自己设置环境变量 `DEEPSEEK_API_KEY`，此时 `ApiKey=` 留空）。其它服务照样加一节 `[Api.名称]`，写 `BaseUrl=`、`ApiKey=`、`Model=`、`Vision=`
   - **Claude**：`Provider=claude`，确认 `claude --version` 能运行且已登录（用户需自己在终端运行 `claude` 后输入 `/login`）
   - **Codex**：`Provider=codex`，确认 `codex --version` 能运行且已登录（`codex login`）
   - **其它命令行 agent**：加一节 `[Agent.名称]`，写 `Command=命令`（例如 `Command=gemini`），然后 `Provider=agent:名称`

```powershell
# 5. 启动（AutoHotkey 默认装在用户目录；装在 Program Files 时改成对应路径）
$ahk = "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe"
if (!(Test-Path $ahk)) { $ahk = "$env:ProgramFiles\AutoHotkey\v2\AutoHotkey64.exe" }
Start-Process $ahk "`"<目标文件夹>\quickAI.ahk`""
```

6. 验证：托盘出现 quickAI 图标并弹出“已启动（引擎名）”通知。在任意文本里选中一句英文，按 **Ctrl+Alt+Q** → 按 **1**（翻译），应弹出译文窗口。
7. 可选：设置 → 通用 → 打开“开机自启”。

不要把 `actions.ini` 提交到 git：里面可能有 API Key（已在 `.gitignore` 中）。

**杀毒软件提示**：360 等软件可能把 AutoHotkey 脚本误报为木马（因为要拦截右键、读写剪贴板、模拟按键）。quickAI 不在后台运行 PowerShell、taskkill、where、curl 这类命令：网络请求在内置的 WebView2 页面里完成，截图识别直接调用 Windows OCR 接口，查找程序直接查 PATH，结束子进程用 Windows 作业对象。只有 npm 安装的 `.cmd` 形式的 CLI（如 `codex.cmd`）必须经由 cmd.exe 启动。仍被拦截时，在杀毒软件的恢复区恢复文件，并把 quickAI 文件夹加入信任区。

### 手动安装

1. 安装 AutoHotkey v2：`winget install AutoHotkey.AutoHotkey`
2. 确认 CLI 可用并已登录：在终端运行 `claude --version`（没登录就运行 `claude` 后输入 `/login`）；用 Codex 则运行 `codex --version`
3. 第一次双击 `quickAI.ahk` 启动，托盘里出现 quickAI 图标。首次运行会自动：
   - 从 `actions.example.ini` 复制出个人配置 `actions.ini`（已在 `.gitignore` 里，不会提交）
   - 在文件夹里生成 `quickAI.lnk`（带 quickAI 图标的快捷方式，以后双击它启动即可）
4. 开机自启：设置 → 通用 → 打开“开机自启”（会在 `shell:startup` 里建一个快捷方式）

**移动文件夹后**：手动双击一次 `quickAI.ahk`，程序会把开机自启快捷方式和 `quickAI.lnk` 改成新位置。快捷方式只能存绝对路径，所以移动后需要这样启动一次。

### 配置在哪里

| 位置 | 用途 |
|---|---|
| `actions.example.ini` | 默认配置模板，随仓库发布 |
| `actions.ini` | 个人配置，首次运行时自动生成；托盘里的设置会写到这里 |
| 环境变量 `QUICKAI_CONFIG` | 设了就改用这个文件作为配置（例如放在 OneDrive 之外） |
| `%LOCALAPPDATA%\quickAI\` | 临时文件、WebView 缓存、`error.log` / `exit.log` |

CLI 路径（`ClaudePath` / `CodexPath`）留空时自动检测，顺序是：PATH → `%USERPROFILE%\.local\bin` → npm 全局目录 → winget → scoop。手动填写时可以写 `%USERPROFILE%` 这样的环境变量，也可以写相对本文件夹的路径。

## 使用

| 动作 | 说明 |
|---|---|
| 翻译 | 规则在 `modules\01-translate\prompt.md`：中文 → 英文；英文 / 西语 → 中文（英文语法问题多时附润色版本）；中英混杂 → 润色成英文；写“回复”帮你拟回复。译文加粗在最前，说明在虚线下方。选中的文字作为“引用的原文”默认折叠（点击展开），可以在下方输入框**连续发送句子**（连发会排队逐条翻译）；点 **✂ 截图翻译**（或 Ctrl+Shift+S）框选屏幕区域，识别其中文字并翻译，Esc / 右键取消。每条有“复制译文”“复制全部”。没选中文字时也能打开 |
| Chat with Claude | 选中的文字作为“引用的内容”附在第一条消息里，支持多轮对话；回复支持粗体、列表、代码块，每条可单独复制。Enter 发送，Shift+Enter 换行，Esc 关闭 |

- 等待结果期间可以继续用电脑，也可以同时开多个窗口
- 关闭窗口时，正在进行的调用会被终止
- 托盘右键：工作窗口 / 设置 / 重启 / 退出。工作窗口左栏是 对话 / 备忘录 / 插件，左下角打开设置；暂停在设置 → 通用
- 检查更新：启动 20 秒后在后台查一次（设置 → 通用可关，配置项 `AutoUpdate=0`），只在发现新版时询问；也可在设置里手动点“检查更新”。比较本地 `VERSION` 与 GitHub `main` 上的 `VERSION`，点“下载并更新”后：用 git 安装的执行 `git pull --ff-only`，否则下载 main 的压缩包覆盖程序文件，`actions.ini`、`snippets.txt`、`classify.md`、`*.local.md` 和备忘录不会被改动，完成后自动重启。发布新版时要把 `VERSION` 的数字调大
- 界面风格：Apple（取自 `style-preview.html` 的 01 方案）。结果/聊天窗口用 WebView2 渲染（Win11 自带运行库），页面在 `ui\`，改 `ui\base.css` 可调整配色字号
- 安全设置：默认用 `--tools ""` 调用，Claude **没有任何工具**，不能读写文件，也不能执行命令

## 备忘录：随手记，聊天时自动查

**存**：在微信、网页邮件里选中文字后按 `Ctrl+Alt+R`（或轮盘“记到备忘录”）。没有选中时框选截图，**打码**（拖动框住名字、头像、号码）后存入。先提示“收到”，整理完在鼠标旁提示记到了哪条（标题和标签）。

**整理**：当前 AI 给每条内容起标题、写一两句结论、打标签和检索词，并和已有记录比对：

- 新内容、重复内容：直接记下，不弹窗（重复的只在原记录“来源”下添一条）
- 要改旧记录（时间改了、隔天又多一条要求等）：弹出一段**对话**，说明变了什么、打算记成什么样。引用框点开能看上次记了什么、什么时候记的。点“是的”就记；有别的想法直接打字（追问、改内容、“不是同一件事”“不用记”）。直接关掉 = 原记录不改，新内容另存一条。旧说法保留在“以前的说法”
- AI 失败：原文照样记下，打“待整理”标签

隔几天分次补充的内容会并进同一条（没回答上一个对话时，下一条排队）。拿不准是不是同一件事时另建一条。

**用**：聊天窗口和工作窗口勾着“备忘录”时，提问前在本机查相关记录，最多带 5 条给 AI，问题下面列出参考了哪些，点标题打开。带上的记录不写进对话历史（AI 回答里引用的内容除外）。

**格式**：一条记录一个 Markdown 文件，带 `tags`、`[[链接]]`。工作窗口 →“备忘录”里查看、搜索，按日历和标签筛选，右键或“⋯”删除；用 Obsidian 打开该文件夹可看图谱，也可以直接改文件。

- 备忘录只存文字。截图由当前 AI 读出文字（看不了图的模型用 Windows 本机识别），**默认不留图**；读不出文字就不记录
- 想留图：`LibraryImageDir=` 填一个文件夹，打码后的图存到那里，记录里放链接（相对路径按备忘录文件夹算）
- 位置：默认 `%LOCALAPPDATA%\quickAI\library`。记录和图片文件夹在备忘录页的“存放位置”里改（对应 `LibraryDir=`、`LibraryImageDir=`），换文件夹不搬已有内容。**里面有别人的聊天内容**；放进同步盘或 Obsidian 同步时会一起上传
- 存入时内容就会发给当前 AI 做整理（截图发打码后的图；当前模型看不了图时只发本机识别的文字）
- `Library=0` 整个关闭；快捷键 `KeepHotkey=`
- 终端里按快捷键不发 Ctrl+C，直接进截图

## 选中文件和文件夹

在资源管理器或桌面选中文件后打开菜单，处理不了这类内容的功能会变灰。

| 功能 | 对文件做什么 |
|---|---|
| 聊天 | 打开对话挂上文件，等你提问；选中文件夹时只发送里面的名称和大小，不读文件 |
| 翻译、总结等提示词功能 | 打开对话挂上文件，按该功能的提示词直接发送，之后可以追问 |
| 命令插件 | 文件路径逐行从标准输入交给脚本（清单里要写 `Accepts=file`） |
| Work with AI | 和聊天一样挂上文件，可让 Claude 读取、整理（见下） |

- 支持读取：文本、代码、PDF、Word、PowerPoint、Excel、图片（一次一张）。最多 10 个文件，单个不超过 20 MB
- 发给 AI 的内容里带文件路径；用户目录写成 `~`
- 模块清单里可以改默认值：`Accepts=text,file,folder`、`Extensions=pdf,docx`

## 缩写替换

插件页 →“缩写替换”→“编辑规则”打开规则文件 `snippets.txt`（第一次由 `snippets.example.txt` 复制，不会被更新覆盖）。打出缩写立即换成预设文字，不经过 AI，保存规则后几秒生效。

- 缩写以标点开头（`; : / , .`），区分大小写；支持 `{date}`、`{time}`、`{datetime}`、`{clipboard}`
- 中文输入状态下不触发，切到英文再打
- 多行或超过 60 字的内容用粘贴插入（逐键打换行在聊天软件里会直接发送），之后还原剪贴板
- `ExcludeExe` 里的程序不触发；`Snippets=0` 整个关闭

### 调试模式

轮盘读不到选中内容时，在设置 → 通用里打开“调试模式”（或 `actions.ini` 写 `Debug=1`），再操作一次，查看 `%LOCALAPPDATA%\quickAI\menu.log`：来源程序、读到的类型和扩展名、选了哪个功能。不记文字、文件名和路径。默认关闭。

## 工作窗口、置顶、历史记录

- 打开：托盘 →“工作窗口”，或聊天小窗顶栏的“展开”（带着当前对话过去）
- 窗口默认**不置顶**，点顶栏 📌 切换
- 左侧是历史记录：按类型自动分类，可搜索；右键或“⋯”改类别、重新分类、删除。手动改过类别的对话不再自动变动
- 删除的对话进 quickAI 自己的回收站，30 天后清除。**翻译对话不进历史列表，直接放在回收站**
- 分类规则是 `classify.md`（首次从 `classify.example.md` 复制，更新时不覆盖）。“调整分类规则”可以直接改，或说出要求让 AI 改，看过改动再保存。改规则只影响之后的对话
- 历史保存在 `%LOCALAPPDATA%\quickAI\history`，只在本机，**包含引用的邮件、聊天等原文**。`actions.ini` 的 `SaveHistory=0` 关闭记录，`AutoClassify=0` 关闭自动分类（分类会让每个新对话多一次很小的 AI 调用）
- 查词和命令插件不记录。截图在历史里只记为“【截图】”

## 速度：预热加速 + 边生成边显示

- **边生成边显示**：译文和聊天回复是一段一段出现的，不用等全部写完
- **预热加速**：所有本地 agent 都可以开（Claude 默认开启，Codex 和命令行 agent 默认关闭），只对当前引擎生效。quickAI 在后台常驻一个已启动好的进程，你一触发就直接用，省掉程序启动时间；用掉后自动补一个，每 30 分钟换新
  - Claude 实测（英文邮件翻译）：首字约 1~2 秒、完成约 3 秒；关闭预热时首字约 4~6 秒、完成约 6~8 秒；代价是后台多占约 200 MB 内存
  - Codex：提前连好 app-server 并建好对话
  - 命令行 agent：提前把命令启动好、停在等待读取提示词的状态；每轮结束后再提前启动下一个。命令里用了 `{file}` 时不能预热
  - 开关：设置窗口里各引擎的“预热加速”（写回 `actions.ini` 的 `Warm=` / `CodexWarm=` / `[Agent.名称]` 的 `Warm=`）
- 聊天窗口整个对话共用一个进程，第二轮起每次回复都很快

## 笔记本 / 触控板怎么用

| 方式 | 操作 | 说明 |
|---|---|---|
| **键盘快捷键（推荐）** | 选中文字 → 按 **Ctrl+Alt+Q** → 轮盘在鼠标处弹出 → 按数字 **1~8** 直接执行；或用方向键 / Tab 选中后按回车；Esc 取消 | 不碰触控板，最稳。快捷键可在 `actions.ini` 的 `KeyHotkey` 修改 |
| 按住触控板右下角 | 在触控板右下角**按下去不松开**约 0.3 秒 → 轮盘出现 → 手指滑向某个方向 → 松开 | 适用于能按下去的触控板（多数 Windows 笔记本） |
| Ctrl + 双指轻点 | 按住 Ctrl，双指轻点一下 → 轮盘出现 → 单击某个方向 | 所有触控板都可以 |

双指轻点本身是一次瞬间的点击，没有“长按”，所以普通双指轻点不会弹出轮盘（照常是系统右键菜单）。

## 功能模块（modules）

每个功能 = `modules\` 下的一个文件夹，轮盘按文件夹名排序（`01-`、`02-`…，最多 8 个）：

```
modules\
  01-translate\   module.ini · prompt.md（翻译规则）· image.md（截图翻译说明）
  02-chat\        module.ini · prompt.md（第一条消息模板）
```

新增功能：复制一个模块文件夹、改文件夹名，修改 `module.ini` 和 `prompt.md`，然后设置 → 通用 →“重新加载配置”。`prompt.md` 可以多行、可以用 Markdown。示例 `modules\03-polish\module.ini`：

```ini
Name=润色英文邮件
Icon=✎
Type=oneshot
BusyText=润色中…
```

- 命令插件 `Type=command`：见下节
- `Type=oneshot`：调用一次，结果显示在小窗口里；`Type=chat`：多轮聊天窗口；`Type=translate`：翻译窗口（连续发送 + 截图）
- `prompt.md` 里的占位符：`{text}` = 选中的文字；chat 模板里 `{input}` = 你输入的第一个问题。oneshot 不写 `{text}` 时，选中文字自动接在提示词后面
- translate 的 `prompt.md` 是整套规则，只随窗口里的第一条消息发送一次，之后的句子直接续写同一个对话
- 旧写法（`actions.ini` 里的 `[ActionN]` 节）仍然可用，排在模块后面
- `NeedSelection=1`：没选中文字时只提示“未检测到选中文字”，不调用 Claude
- `Args=` 可以给单个动作加额外参数，例如 `Args=--model opus`
- `Icon=` / `Desc=`：菜单里的图标（一个字符）和一行说明；`ResultLabel=` / `CopyLabel=`：结果窗口里的标题与复制按钮文字

### 插件页

工作窗口 →“插件”。分三组：

- **功能**：备忘录、缩写替换。开关立即生效
- **已安装 · 轮盘项目**：`modules\` 里的每个文件夹。可停用（记在 `actions.ini` 的 `DisabledPlugins=`）；非内置的可卸载（移到回收站）
- **未安装**：`examples\` 里的示例。“从文件夹安装…”可装别处的插件

没有在线插件市场。装进来的命令插件第一次运行前仍会先问你。

### 命令插件

不经过 AI，运行任意语言的脚本。`module.ini` 里写：

```ini
Name=字数统计
Type=command
NeedSelection=1
Command=python "{dir}\run.py"
```

- 选中文字（UTF-8）从标准输入传入，标准输出显示在结果窗口；`{dir}` 换成插件文件夹
- 第一次运行前会弹窗显示完整命令并征得同意（记在 `%LOCALAPPDATA%\quickAI\allowed-plugins.txt`）。命令行改了会重新询问；脚本文件内容的改动不会触发询问，所以只装信任的插件
- 示例在 `examples\`（字数统计、合并换行），在插件页点“安装”

索引插件接口尚未实现。

`[General]` 节里的常用设置：

| 键 | 作用 |
|---|---|
| `Provider` | 当前引擎：`claude`、`codex`、`agent:名称` 或 `api:名称` |
| `ClaudePath` / `CodexPath` | CLI 路径，留空则自动检测（见“配置在哪里”） |
| `CodexModel` | Codex 模型，留空用 CLI 默认 |
| `LongPressMs` | 长按多久弹出菜单（毫秒） |
| `TimeoutSec` | 单次调用超时（秒） |
| `EnableLongPress` / `EnableCtrlRButton` | 分别开关两种触发方式 |
| `Warm` / `CodexWarm` / `WarmRecycleMin` | Claude、Codex 的预热加速开关（1/0）与待命进程换新间隔（分钟） |
| `KeyHotkey` | 键盘快捷键，默认 `^!q`（Ctrl+Alt+Q），留空不启用 |
| `MenuStyle` | `wheel` 轮盘（默认）或 `list` 列表 |
| `ExcludeExe` | 在这些程序里不拦截右键 |
| `ExtraArgs` | 传给 claude 的公共参数 |

引擎的节（可以有多个，设置窗口会自动维护）：

| 节 | 键 |
|---|---|
| `[Agent.名称]` | `Command=` 命令；提示词从标准输入传入，命令里的 `{file}` 换成提示词文件路径；`Warm=1` 预热加速 |
| `[Api.名称]` | `BaseUrl=` 接口地址；`ApiKey=` 密钥（留空读环境变量 `名称_API_KEY`）；`Model=` 模型；`Vision=1/0` 模型能否看图 |

## 已知限制

- **右键拖拽**：长按时如果移动鼠标超过 8 像素，会按原样还原成右键拖拽（例如浏览器的鼠标手势）。但在按下后、移动之前的这段时间，程序收到右键的时机会稍微滞后
- **复制不到文字的情况**：PDF 阅读器的某些模式、图片里的文字、远程桌面/虚拟机、游戏、以管理员身份运行的程序（这种情况需要用管理员身份运行本脚本）、禁止复制的网页
- **以管理员身份运行的窗口**：脚本没有管理员权限时，在这些窗口里长按右键不会生效
- 关闭预热时，每次调用都要启动一次 claude，通常需要 4～10 秒；长文本需要 20 秒左右
- 命令行 agent 每轮启动一次命令，没有会话：多轮对话时 quickAI 把之前的问答一起发过去

## 卸载

1. 设置里关掉“开机自启”，然后托盘右键“退出”
   （也可以直接删除 `shell:startup` 文件夹里的 `quickAI.lnk`：按 Win+R，输入 `shell:startup` 回车）
2. 删除本文件夹，以及 `%LOCALAPPDATA%\quickAI`（临时文件、对话工作目录、WebView2 缓存 `webview` / `webview-net`、error.log）
3. 如果不再需要 AutoHotkey：`winget uninstall AutoHotkey.AutoHotkey`

## 文件说明

```
quickAI.ahk              主程序（热键、菜单、托盘）
actions.ini              配置（动作、超时、路径）
ui\                      结果窗口 / 聊天窗口的页面（HTML + CSS）
assets\quickAI.ico      托盘图标（Orbit Q，由 tools\make_icon.ahk + pack_ico.py 生成）
lib\RadialMenu.ahk       轮盘菜单（GDI+ 绘制，按方向选择，最多 8 个动作）
lib\SlideMenu.ahk        列表菜单（MenuStyle=list 时使用）
lib\WebWindows.ahk       WebView2 窗口：无边框圆角、与页面通信
lib\ClaudeStream.ahk     常驻 claude 进程（管道 + stream-json）：流式输出、预热待命池
lib\CodexSession.ahk     Codex app-server 适配
lib\History.ahk          对话历史、回收站、自动分类
lib\Workspace.ahk        工作窗口（页面是 ui\chat.html + ui\workspace.js / .css）
lib\Plugins.ahk          命令插件与运行许可
lib\EngineSwitch.ahk     窗口内切换引擎：下拉菜单、对话记录与带给新引擎的上下文
lib\TurnSession.ahk      OpenAI 兼容 API（ApiSession）与通用命令行 agent（CliAgentSession）
lib\NetClient.ahk        网络请求：隐藏的 WebView2 页面（ui\net.html）用 fetch 流式读取，不启动外部程序
lib\WinOcr.ahk           Windows 自带文字识别（进程内直接调用 WinRT 接口，离线）
ui\files.js              聊天窗口拖入文件的读取（文本 / PDF / docx / pptx / xlsx / 图片）
ui\vendor\pdfjs\         第三方：pdf.js 4.10.38（Apache-2.0），提取 PDF 文字
lib\SettingsWindow.ahk   设置窗口（页面在 ui\settings.html）
lib\Panels.ahk           工作窗口左栏页面的扩展点（样式 ui\panels.css）
lib\ClaudeRunner.ahk     CLI 路径检测（直接查 PATH）与 Claude 报错提示
lib\Windows.ahk          WebView2 不可用时的备用原生窗口
lib\Config.ahk, Json.ahk 配置读取、JSON 解析
lib\WebView2\, Promise.ahk, ComVar.ahk   第三方：thqby/ahk2_lib（MIT）；WebView2Loader.dll 来自微软 NuGet 包
tests\                   quickAI 测试。switchtest / workspacetest / batch2test / librarytest 先运行 python tests\api_mock.py 18765；updatetest 需联网；paneltest（备忘录页、插件页）直接运行；real* 调用真实 AI。结果写入同名 _result.txt
```

## 引擎：本地 agent 与 API

功能窗口里可以直接切换模型；双击托盘图标（或右键 →“设置”）可以添加、修改、删除引擎和指定当前引擎。

### 在窗口里切换

聊天和翻译窗口的输入框右下角、结果窗口的“重新生成”旁边有下拉菜单，按提供商分组选模型，显示为“提供商 · 模型”（只列出当前可用的提供商）。模型清单的来源：

| 提供商 | 清单 |
|---|---|
| Claude | `actions.ini` 的 `ClaudeModels=`，默认 `sonnet,opus,haiku` |
| Codex | Codex CLI 缓存在本机的 `models_cache.json`（`CODEX_HOME` 或用户目录下的 `.codex`） |
| API（DeepSeek 等） | 打开窗口时向 `<接口地址>/models` 查询，最多列 40 个；查不到时只列设置里填的模型。“模型能看图”沿用该 API 的设置 |
| 命令行 agent | 模型由命令决定，只有一项 |
这里的切换只影响本窗口，不改默认引擎。

- 聊天 / 翻译窗口：下一次提问起用新引擎，之前的问答会一起发过去（对话越长、拖入的文件越大，这一次发送的内容越多）。回答生成中不能切换
- 聊天 / 翻译窗口里最近一条回答下面有“↻ 重新生成”：用当前选中的引擎重答这一问，成功后替换原回答，失败则保留原回答
- 结果窗口：切换后立即用新引擎重新生成
- 换到不能看图的引擎时，之前的截图以本机识别出的文字发送

### 本地 agent

- **Claude**：本机已登录的 Claude Code CLI。默认 `--tools "" --safe-mode --model sonnet`：没有任何工具，不能读写文件、不能执行命令。可开“预热加速”
- **Codex**：本机已登录的 Codex CLI（先在终端运行 `codex login`），通过 app-server 实时接收文字，只读沙箱，不开放工具审批。模型由 `CodexModel` 设置
- **任意命令行 agent**：设置 →“＋ 添加本地 agent”，填一条命令（例如 `gemini`、`qwen`、`ollama run qwen2.5`）。每轮启动一次命令：提示词从标准输入传入（命令里写 `{file}` 则换成提示词文件路径），回答从标准输出读取，边输出边显示。没有会话，多轮对话时把之前的问答一起发过去。点“测试”可以先试一下

Claude 与 Codex 可以直接看截图；其它命令行 agent 收到的是截图里识别出的文字（见下文“截图与文字识别”）。

### API（OpenAI 兼容）

设置 →“＋ 添加 API”，从预设里选（DeepSeek、通义千问、Kimi、智谱 GLM、硅基流动、OpenAI、OpenRouter、本机 Ollama）或“自定义…”，然后：

1. 填 API Key（预设会给出申请地址）；也可以不填，改为设置环境变量 `<名称>_API_KEY`，例如 `DEEPSEEK_API_KEY`
2. 模型：可直接填写，或点“获取列表”从接口读取可用模型
3. “模型能看图”：模型支持图片输入时打开（例如 gpt-4o、qwen-vl-plus），截图会直接发给模型；关闭时截图先在本机识别成文字
4. 点“测试连接”，然后“设为当前引擎”并保存

说明：
- 请求 `<接口地址>/chat/completions`（流式），边生成边显示；聊天 / 翻译窗口里的多轮对话保存在窗口内，关闭即丢弃
- 网络请求由一个隐藏的 WebView2 页面发出（单独的浏览器数据目录 `%LOCALAPPDATA%\quickAI\webview-net`），不启动 curl 等外部程序
- API Key 只写在本机 `actions.ini`
- 推理模型（如 `deepseek-reasoner`）只显示最终回答，不显示思考过程

## 设置窗口

双击托盘图标，或右键 →“设置”打开：

- **AI 引擎**：上面一行是本地 agent，下面一行是 API。卡片右上角圆点：绿 = 可用，橙 = 缺少程序或 Key；蓝框和“当前”标记 = 当前引擎。点卡片在下方查看和修改，点“设为当前引擎”切换
- **触发方式**：长按右键开关与时长、Ctrl+右键、键盘快捷键（点输入框后直接按组合键录入）、轮盘 / 列表
- **通用**：单次调用超时、开机自启、打开功能模块文件夹

保存时会检查当前引擎是否可用（找得到程序、有 Key），不可用会提示原因。WebView2 不可用时，“设置…”改为用记事本打开 `actions.ini`。

## 截图与文字识别

翻译窗口和聊天窗口都可以框选截图（“✂ 截图”或 Ctrl+Shift+S，Esc 取消；超过 3.6 MB 会被拒绝）。

- 能看图的引擎（Claude、Codex、打开了“模型能看图”的 API）直接收到图片
- 其它引擎先用 **Windows 自带的文字识别**（Windows.Media.Ocr，离线、约 0.3 秒）把截图转成文字再发送。识别语言是系统已安装的 OCR 语言（中文系统一般含中文和英文；缺少时在 设置 → 时间和语言 → 语言 里给对应语言装“光学字符识别”）。图表、照片等没有文字的截图需要能看图的引擎

## 拖入文件：基于文件讨论

也可以把文件拖进翻译窗口（直接翻译其中的文字）。聊天和工作窗口里拖入的文件夹只发送名称清单。

把文件拖进聊天窗口（可以一次拖多个），输入框上方会出现文件标签；然后提问，回答会基于文件内容。不输入问题直接发送 = 请 AI 概括文件。

- 支持：文本与代码（UTF-8 / GBK）、PDF（pdf.js 提取文字）、Word `.docx`、PowerPoint `.pptx`、Excel `.xlsx`、图片（作为图片附件，同截图）
- 文件在窗口里本地读取，只把读出的文字随问题发给当前引擎；每个文件最多发送 15 万字，超出部分截断并标注
- 扫描版 PDF（没有文字层）读不出内容，可以截图后提问；旧版 `.doc` / `.ppt` / `.xls` 请先另存为新格式
- 文件内容随第一次提问发送，之后的追问在同一个对话里继续，不用重复拖入

## 聊天截图

Chat with AI 的标题会显示当前引擎。点“✂ 截图”或按 Ctrl+Shift+S 框选屏幕区域，确认或移除附件后输入问题发送；只发图片时默认请求“分析这张截图”。Esc 取消框选。截图超过 3.6 MB 会被拒绝，请框选更小的区域。


### 翻译（含查词）与窗口缩放

翻译和查词合并成轮盘上的一个“翻译”：选中单词（或 3 个词以内的短语）显示词典释义，选中句子或段落直接翻译；下面的输入框一直在，输入单词查词、输入句子翻译。词典本地优先，查不到由 AI 解释。已经开着翻译窗口时，再选单词会在原窗口里查。**点顶栏 📌 置顶后，在其他软件里选中的文字会持续处理**：单词查词、句子翻译，不用再点轮盘（终端窗口里不取词；同一段文字不重复处理）。

拖动标题栏移动，拖动四边或四角调整大小。手动缩放后保持尺寸。

查词同时显示中文和英文释义：中文来自有道词典，英文来自 Free Dictionary API；分别加载、分别缓存。查询词会发送给这两项在线服务，无需 AI。中文接口不可用时仍保留英文查询结果。


### 本地查词（当前实现）
中文、音标与基础英文释义使用随应用附带的 ECDICT 本地词库，无需联网，不再调用有道。未收录的英文释义尝试 Free Dictionary API 在线补充。

**本地词典没有时由 AI 解释**：单词不在本地词库里，或选中的是短语（2~3 个词，如 `take it for granted`），由当前引擎给出音标、中文释义和例句，标题显示“AI 释义”。结果在窗口打开期间缓存；换词时自动中止上一次解释。词库来源与 MIT 许可见 ui/dictionary-data/SOURCE.txt 和 LICENSE.txt。查词用翻译窗口底部的输入框，不再有单独的搜索框。

## 代码分工

一个功能一个地方，改功能时不动别处。

| 位置 | 内容 |
| --- | --- |
| `features/library/` | 备忘录：`Store` 文件格式、`Search` 查找、`Organize` 归类合并、`Recall` 聊天时调取、`library.ahk` 入口 |
| `features/mosaic/` | 截图打码 |
| `features/plugins/` | 插件页 |
| `lib/` | 公共部分：窗口、AI 引擎、配置、历史等 |
| `ui/` | 页面；功能自己的页面脚本单独成文件（如 `library-chat.js`） |
| `modules/` | 轮盘上的项目 |

- 页面样式：字号、圆角、颜色、输入框只用 `ui/base.css` 里定义的；改完运行 `tests\gallery.ahk` 截全部页面对照
- 新功能放 `features/<名字>/`，自己读 `actions.ini` 里的设置（`cfg.general`）
- 提示词里涉及个人信息（身份、单位、研究方向等）的写在 `modules/<模块>/prompt.local.md`：不提交，存在时优先于 `prompt.md`。仓库里只放通用版
- 要接进聊天窗口用 `lib/ChatPlugins.ahk`，要在工作窗口加一页用 `lib/Panels.ahk`；不要把功能代码写进窗口类
- `lib/` 里的代码不引用 `features/`
- 较早的功能（翻译、词典、缩写、文件）还在 `lib/` 里，改到时再拆出来


## 许可

MIT，见 [LICENSE](LICENSE)。内置词库的许可见 `ui/dictionary-data/LICENSE.txt`。


### Work with AI（让 Claude 使用工具）

轮盘上与 Chat with AI 并列，工作窗口左栏的“工作”也是它。和聊天的区别：Claude 可以读文件、搜索、写文件、执行命令。

- 只在 **Claude** 和 **Codex** 引擎下可用（其它引擎没有工具，会提示切换）；Codex 用 `approvalPolicy=untrusted` + 工作文件夹内可写的沙箱，每次执行命令、修改文件都经确认卡；工作文件夹默认是文档文件夹，可在 `actions.ini` 的 `[General]` 写 `WorkDir=` 改
- **读取、搜索**（Read / Glob / Grep）直接放行；**写入、执行命令、联网**等在对话里出现一张确认卡，一次决定：允许 / 本次对话内同类不再询问 / 拒绝。回答前会用一行小字显示它正在做什么
- 技术上：Claude 用 `--permission-prompt-tool stdio`，Codex 用 app-server 的 `requestApproval` 请求；每次未放行的调用都发给 quickAI，由你的选择决定。其它窗口仍是 `--tools ""`，没有任何工具

### 确认与撤销

可恢复的操作（删除备忘录记录、卸载插件、历史对话进回收站）直接执行，用轻提示告知结果，文件在系统回收站里；只有不可恢复的操作（清空回收站里的对话）才确认一次。

### 测试

`tests\*.ahk` 会开真实窗口。设环境变量 `QUICKAI_SILENT=1` 后窗口显示在屏幕外、不抢焦点，可后台运行（需要真实键盘输入或截图的测试除外）。需要接口的测试先运行 `python testspi_mock.py 18765`。按改动只跑相关的测试。
