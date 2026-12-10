; 在本机查备忘录：按字词匹配打分，不经过 AI。要换成别的查法（全文索引、向量）只改这个文件。

class LibrarySearch {
    static COMMON := ",什么,那天,天说,来着,我们,你们,他们,一下,这个,那个,是不,不是,可以,时候,现在,之前,知道,怎么,有没,没有,帮我,回复,请问,一个,这样,那样,还是,就是,"

    ; 中文取相邻两字（跳过常见虚词组合），英文和数字取整词
    static Grams(text) {
        grams := Map(), pos := 1
        while RegExMatch(text, "[A-Za-z0-9]{2,}|[\x{4e00}-\x{9fff}]+", &m, pos) {
            pos := m.Pos + m.Len
            if (m[0] ~= "^[A-Za-z0-9]")
                grams[m[0]] := true
            else
                loop StrLen(m[0]) - 1 {
                    g := SubStr(m[0], A_Index, 2)
                    if !InStr(LibrarySearch.COMMON, "," g ",")
                        grams[g] := true
                }
        }
        return grams
    }

    ; 最相关的几条。标题、标签、检索词里命中算 3 分，结论和原文里命中算 1 分；低于 minScore 的不要
    static Search(query, max := 5, minScore := 3) {
        grams := LibrarySearch.Grams(query)
        rows := []
        if !grams.Count
            return rows
        for note in Library.All() {
            head := note.title " " Library.Join(note.tags, " ") " " Library.Join(note.keywords, " ")
            body := note.summary "`n" note.comments "`n" note.sources
            score := 0
            for g in grams
                score += InStr(head, g) ? 3 : InStr(body, g) ? 1 : 0
            if (score < minScore)
                continue
            at := rows.Length + 1
            for i, r in rows
                if (score > r.score || (score = r.score && StrCompare(note.updated, r.note.updated) > 0)) {
                    at := i
                    break
                }
            rows.InsertAt(at, {note: note, score: score})
        }
        out := []
        for r in rows {
            if (out.Length >= max)
                break
            out.Push(r.note)
        }
        return out
    }

    ; 整理新内容时给 AI 比对的记录：字面相关的，再加最近动过的。
    ; 补充的话常常和原记录没有相同的字（先记聚餐，后说“记得带泳衣”），所以不能只靠匹配
    static Candidates(text, max := 30) {
        out := LibrarySearch.Search(text, 8, 2)
        have := Map()
        for n in out
            have[n.id] := true
        recent := []
        for n in Library.All() {
            if have.Has(n.id)
                continue
            at := recent.Length + 1
            for i, other in recent
                if (StrCompare(n.id, other.id) > 0 && StrCompare(n.updated, other.updated) >= 0 || StrCompare(n.updated, other.updated) > 0) {
                    at := i
                    break
                }
            recent.InsertAt(at, n)
        }
        for n in recent {
            if (out.Length >= max)
                break
            out.Push(n)
        }
        return out
    }
}
