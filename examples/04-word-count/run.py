# 选中文字从标准输入读入，结果打印到标准输出
import re
import sys

sys.stdout.reconfigure(encoding="utf-8")
text = sys.stdin.buffer.read().decode("utf-8")
chars = len(re.sub(r"\s", "", text))
hanzi = len(re.findall(r"[一-鿿]", text))
words = len(re.findall(r"[A-Za-z]+(?:['-][A-Za-z]+)*", text))
print(f"字符（不含空白）：{chars}")
print(f"汉字：{hanzi}")
print(f"英文单词：{words}")
print(f"行数：{len(text.splitlines())}")
