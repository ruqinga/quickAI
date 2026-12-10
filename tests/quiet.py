# 在看不见的独立桌面上跑 AHK 测试：不弹窗、不抢焦点。用法：python -I quiet.py 测试名…（在项目目录下）
import ctypes, os, subprocess, sys
from ctypes import wintypes as w
from pathlib import Path
u, k = ctypes.windll.user32, ctypes.windll.kernel32
u.CreateDesktopW.restype = w.HANDLE
desk = u.CreateDesktopW("quickai-test", None, None, 0, 0x10000000, None)
assert desk, "CreateDesktop failed"
class SI(ctypes.Structure):
    _fields_ = [("cb", w.DWORD), ("r", w.LPWSTR), ("lpDesktop", w.LPWSTR), ("t", w.LPWSTR)] + [(n, w.DWORD) for n in "x y xs ys xc yc fa flags".split()] + [("show", w.WORD), ("cb2", w.WORD), ("p2", ctypes.c_void_p), ("i", w.HANDLE), ("o", w.HANDLE), ("e", w.HANDLE)]
class PI(ctypes.Structure):
    _fields_ = [("hp", w.HANDLE), ("ht", w.HANDLE), ("pid", w.DWORD), ("tid", w.DWORD)]
ahk = os.environ["LOCALAPPDATA"] + r"\Programs\AutoHotkey\v2\AutoHotkey64.exe"
srv = subprocess.Popen([sys.executable, "-I", r"tests\api_mock.py", "18765"], creationflags=0x08000000)
try:
    for n in sys.argv[1:]:
        res = Path(f"tests/{n}_result.txt"); res.unlink(missing_ok=True)
        si, pi = SI(), PI(); si.cb = ctypes.sizeof(si); si.lpDesktop = "quickai-test"
        cmd = ctypes.create_unicode_buffer(f'"{ahk}" /ErrorStdOut "{os.path.abspath(f"tests/{n}.ahk")}"')
        assert k.CreateProcessW(None, cmd, None, None, False, 0, None, os.getcwd(), ctypes.byref(si), ctypes.byref(pi)), ctypes.GetLastError()
        if k.WaitForSingleObject(pi.hp, 200000): k.TerminateProcess(pi.hp, 1); print(n, "超时")
        sys.stdout.buffer.write(f"== {n}\n".encode())
        text = res.read_text(encoding="utf-8-sig") if res.exists() else "没有结果"
        for line in text.splitlines():
            if any(x in line for x in ("FAIL", "ERR", "TIMEOUT", "结束", "没有")): sys.stdout.buffer.write((line + "\n").encode())
finally:
    srv.kill()
