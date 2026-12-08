# 模拟命令行 agent：从标准输入读提示词，分几段输出回答（含空行和终端颜色码）；参数 fail / slow 用于测试出错与中止
import sys, time
args = sys.argv[1:]
if 'slow' in args:
    time.sleep(60)
if 'slowstart' in args:   # 模拟启动慢的 CLI（用于测试预热）
    time.sleep(1.5)
    sys.stdout.write('banner: fake agent ready' + chr(10)); sys.stdout.flush()
prompt = sys.stdin.buffer.read().decode('utf-8')
if 'fail' in args:
    sys.stderr.write('模拟错误：缺少登录信息\n'); sys.exit(3)
out = sys.stdout.buffer
first = prompt.strip().splitlines()[-1][:40] if prompt.strip() else ''
for part in ['\x1b[32m【quickAI测试·假agent】第一段\x1b[0m：收到「' + first + '」\n', '\n', '第二段（中间有空行）\n', f'提示词共 {len(prompt)} 字\n']:
    out.write(part.encode('utf-8')); out.flush(); time.sleep(0.2)
