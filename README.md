# quickAI

在任何软件里选中文字，按住鼠标右键，弹出轮盘，一甩就用 AI：翻译、查词、聊天、让 AI 动手干活、记备忘录。

![quickAI 功能一览](docs/poster.png)

## 能做什么

- **翻译**：选中单词就查词，选中句子就翻译，也能截图翻译。窗口 📌 置顶后，在别的软件里选词选句会持续处理
- **Chat with AI**：围绕选中的文字聊天，可拖入文件、截图，随时换模型
- **Work with AI**：让 AI 读文件、整理、执行命令；读取直接做，写入和执行先问你一次。自动识别你在用的软件（PowerPoint、Zotero、浏览器等），“这个”默认指它打开的内容
- **备忘录**：一键记下，聊天时 AI 会自己翻；记完可点小提示加备注，自己要做的事自动成为待办，到点在屏幕角落提醒；页面里直接编辑
- **引擎自选**：本机已登录的 Claude Code、Codex、Gemini CLI 等，或任意 OpenAI 兼容 API（DeepSeek、通义、Kimi、OpenAI……）
- **本地词典**：第一次查词时询问是否下载（约 13 MB），可离线用
- 对话与工作记录分开保存；启动时自动检查更新，一键更新

## 安装

需要 Windows 10/11、[AutoHotkey v2](https://www.autohotkey.com/)、WebView2（Win11 自带），以及一个引擎。

```powershell
winget install AutoHotkey.AutoHotkey
git clone https://github.com/ruqinga/quickAI.git
```

双击 `quickAI.ahk`，托盘出现图标即启动成功。然后在 设置 里选引擎：用 API 就填 Key，用 Claude / Codex 就先在终端登录。

> 没有 git：在 GitHub 页面点 Code → Download ZIP，解压后双击 `quickAI.ahk`。
> 交给 AI agent 安装：让它照 [详细说明](docs/详细说明.md#安装) 里的步骤做。

## 使用

| 操作 | 效果 |
|---|---|
| 选中文字，**按住右键约 0.3 秒** | 弹出轮盘，朝功能方向一甩，松开执行；中心圈松开 = 取消 |
| **Ctrl+Alt+Q** | 键盘呼出，按数字或方向键选择（触控板用户用这个） |
| 选中文件 / 文件夹后呼出 | 基于文件讨论 |
| 普通短按右键 | 不受影响，照常弹系统右键菜单 |

设置在托盘图标里：引擎、功能开关、开机自启、本地词典、检查更新。

## 隐私

没有账号，也不上传到 quickAI 的服务器。文字只发给你自己选的引擎；历史记录、备忘录都是本机的 Markdown 文件。API Key 在 `actions.ini`（已加入 `.gitignore`）。

## 文档

- [详细说明](docs/详细说明.md)：全部功能、配置、引擎、插件、已知限制、卸载
- 遇到问题：先看详细说明里的“已知限制”，再到 [Issues](https://github.com/ruqinga/quickAI/issues) 提问

## 许可

[MIT](LICENSE)。本地词典的许可见 `ui/dictionary-data/LICENSE.txt`。
