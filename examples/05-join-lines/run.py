# 空行分段；段内换行接起来：中文直接相连，英文补空格，行尾连字符去掉
import re
import sys

sys.stdout.reconfigure(encoding="utf-8")
text = sys.stdin.buffer.read().decode("utf-8").replace("\r\n", "\n")
out = []
for block in re.split(r"\n\s*\n", text):
    joined = ""
    for line in (x.strip() for x in block.split("\n")):
        if not line:
            continue
        if not joined:
            joined = line
        elif re.search(r"[A-Za-z]-$", joined) and re.match(r"[a-z]", line):
            joined = joined[:-1] + line
        elif re.search(r"[　-鿿＀-￯]$", joined) or re.match(r"[　-鿿＀-￯]", line):
            joined += line
        else:
            joined += " " + line
    if joined:
        out.append(joined)
print("\n\n".join(out))
