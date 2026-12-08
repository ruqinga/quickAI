; 内部函数一律按引用传 s：按值传会每次复制整个字符串，几百 KB 要解析几秒
; 最小 JSON 解析器：对象 -> Map，数组 -> Array，true/false -> 1/0，null -> ""
class Json {
    static Parse(s) {
        pos := 1
        v := Json._Val(&s, &pos)
        return v
    }

    ; 序列化：Map/对象 → JSON 对象，Array → 数组，数字原样，其余按字符串
    static Stringify(v) {
        if (v is Map) {
            out := ""
            for k, x in v
                out .= (out = "" ? "" : ",") Json._Q(k) ":" Json.Stringify(x)
            return "{" out "}"
        }
        if (v is Array) {
            out := ""
            for x in v
                out .= (out = "" ? "" : ",") Json.Stringify(x)
            return "[" out "]"
        }
        if IsObject(v) {
            out := ""
            for k, x in v.OwnProps()
                out .= (out = "" ? "" : ",") Json._Q(k) ":" Json.Stringify(x)
            return "{" out "}"
        }
        if (v is Number)
            return String(v)
        return Json._Q(v)
    }

    static _Q(s) {
        s := StrReplace(String(s), "\", "\\")
        s := StrReplace(s, '"', '\"')
        s := StrReplace(s, "`r", "\r")
        s := StrReplace(s, "`n", "\n")
        s := StrReplace(s, "`t", "\t")
        while RegExMatch(s, "[\x00-\x1F\x{2028}\x{2029}]", &m)
            s := StrReplace(s, m[0], Format("\u{:04x}", Ord(m[0])))
        return '"' s '"'
    }

    static _Ws(&s, &pos) {
        if RegExMatch(s, "\G[ \t\r\n]*", &m, pos)
            pos += m.Len
    }

    static _Val(&s, &pos) {
        Json._Ws(&s, &pos)
        ch := SubStr(s, pos, 1)
        if (ch = "{") {
            obj := Map()
            pos++
            Json._Ws(&s, &pos)
            if (SubStr(s, pos, 1) = "}") {
                pos++
                return obj
            }
            loop {
                Json._Ws(&s, &pos)
                if (SubStr(s, pos, 1) != '"')
                    throw Error("JSON: 位置 " pos " 处应为键名")
                k := Json._Str(&s, &pos)
                Json._Ws(&s, &pos)
                if (SubStr(s, pos, 1) != ":")
                    throw Error("JSON: 位置 " pos " 处应为冒号")
                pos++
                obj[k] := Json._Val(&s, &pos)
                Json._Ws(&s, &pos)
                c := SubStr(s, pos, 1)
                pos++
                if (c = "}")
                    return obj
                if (c != ",")
                    throw Error("JSON: 位置 " pos " 处应为 , 或 }")
            }
        }
        if (ch = "[") {
            arr := []
            pos++
            Json._Ws(&s, &pos)
            if (SubStr(s, pos, 1) = "]") {
                pos++
                return arr
            }
            loop {
                arr.Push(Json._Val(&s, &pos))
                Json._Ws(&s, &pos)
                c := SubStr(s, pos, 1)
                pos++
                if (c = "]")
                    return arr
                if (c != ",")
                    throw Error("JSON: 位置 " pos " 处应为 , 或 ]")
            }
        }
        if (ch = '"')
            return Json._Str(&s, &pos)
        if (SubStr(s, pos, 4) == "true") {
            pos += 4
            return true
        }
        if (SubStr(s, pos, 5) == "false") {
            pos += 5
            return false
        }
        if (SubStr(s, pos, 4) == "null") {
            pos += 4
            return ""
        }
        if RegExMatch(s, "\G-?\d+(\.\d+)?([eE][-+]?\d+)?", &m, pos) {
            pos += m.Len
            return m[0] + 0
        }
        throw Error("JSON: 位置 " pos " 处有无法识别的字符")
    }

    static _Str(&s, &pos) {
        pos++  ; 跳过开头的引号
        out := ""
        loop {
            RegExMatch(s, '\G[^"\\]*', &m, pos)
            out .= m[0]
            pos += m.Len
            c := SubStr(s, pos, 1)
            if (c = '"') {
                pos++
                return out
            }
            if (c = "")
                throw Error("JSON: 字符串未结束")
            e := SubStr(s, pos + 1, 1)
            pos += 2
            switch e, true {
                case "n": out .= "`n"
                case "t": out .= "`t"
                case "r": out .= "`r"
                case "b": out .= Chr(8)
                case "f": out .= Chr(12)
                case "u":
                    cp := Integer("0x" SubStr(s, pos, 4))
                    pos += 4
                    if (cp >= 0xD800 && cp <= 0xDBFF && SubStr(s, pos, 2) = "\u") {
                        lo := Integer("0x" SubStr(s, pos + 2, 4))
                        if (lo >= 0xDC00 && lo <= 0xDFFF) {
                            cp := 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00)
                            pos += 6
                        }
                    }
                    out .= Chr(cp)
                default: out .= e   ; \" \\ \/
            }
        }
    }
}
