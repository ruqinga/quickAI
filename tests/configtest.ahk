; 配置读写自测：旧 DeepSeek 写法迁移、[Api.*]/[Agent.*] 重写后注释与其它设置保留
#Requires AutoHotkey v2.0
#Include ..\lib\Json.ahk
#Include ..\lib\Config.ahk
global out := A_ScriptDir "\configtest_result.txt"
try FileDelete(out)
W(s) => FileAppend(s "`n", out, "UTF-8")
dir := A_Temp "\quickai_cfgtest"
DirCreate(dir)
p := dir "\actions.ini"
legacy := "; 注释保留`r`n[General]`r`nProvider=deepseek`r`nDeepSeekApiKey=sk-old`r`nDeepSeekModel=deepseek-reasoner`r`nLongPressMs=350`r`n`r`n[Action1]`r`nName=旧动作`r`nPrompt=hi`r`n"
FileOpen(p, "w", "UTF-8-RAW").Write(legacy)
c := AppConfig(p)
W("legacy provider=" c.provider " apis=" c.apis.Length " key=" c.apis[1].apiKey " model=" c.apis[1].model " engineFound=" (c.Engine(c.provider) ? 1 : 0) " actions=" c.actions.Length)
txt := RewriteEngineSections(FileRead(p, "UTF-8"), [{name: "Gemini", command: "gemini -m x"}]
    , [{name: "DeepSeek", baseUrl: "https://api.deepseek.com", apiKey: "sk-old", model: "deepseek-reasoner", vision: 0}
     , {name: "Qwen", baseUrl: "https://dashscope.aliyuncs.com/compatible-mode/v1", apiKey: "", model: "qwen-vl-plus", vision: 1}])
FileOpen(p, "w", "UTF-8-RAW").Write(txt)
c := AppConfig(p)
W("rewritten agents=" c.agents.Length " apis=" c.apis.Length " qwenVision=" c.apis[2].vision " longPress=" c.longPressMs " actions=" c.actions.Length " hasComment=" (InStr(txt, "; 注释保留") ? 1 : 0) " oldKeysGone=" (InStr(txt, "DeepSeekApiKey") ? 0 : 1))
txt2 := RewriteEngineSections(txt, [], [c.apis[1]])
W("second rewrite stable: agents gone=" (InStr(txt2, "[Agent.") ? 0 : 1) " qwen gone=" (InStr(txt2, "[Api.Qwen]") ? 0 : 1) " action kept=" (InStr(txt2, "[Action1]") ? 1 : 0))
W("labels: " EngineLabel("claude") "," EngineLabel("api:DeepSeek") "," EngineLabel("agent:Gemini"))
