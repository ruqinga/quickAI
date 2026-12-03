"""把 assets/png/*.png 打包成 assets/quickAI.ico（ICO 内嵌 PNG，Windows Vista 起支持）。"""
import struct
from pathlib import Path

root = Path(__file__).resolve().parent.parent / "assets"
pngs = sorted((root / "png").glob("*.png"), key=lambda p: int(p.stem))
data = [p.read_bytes() for p in pngs]
header = struct.pack("<HHH", 0, 1, len(data))
offset = 6 + 16 * len(data)
entries = b""
for p, d in zip(pngs, data):
    n = int(p.stem)
    entries += struct.pack("<BBBBHHII", n % 256, n % 256, 0, 0, 1, 32, len(d), offset)
    offset += len(d)
(root / "quickAI.ico").write_bytes(header + entries + b"".join(data))
print("wrote", root / "quickAI.ico", [int(p.stem) for p in pngs])
