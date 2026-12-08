# 本地模拟 OpenAI 兼容的流式接口，供 quickAI 测试使用
import json, os, re, sys, time
from http.server import BaseHTTPRequestHandler, HTTPServer

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        ok = self.headers.get('Authorization') == 'Bearer good-key'
        self.send_response(200 if ok else 401); self.send_header('Content-Type', 'application/json'); self.end_headers()
        self.wfile.write(b'{"data":[{"id":"m1"},{"id":"m2-vision"}]}' if ok else b'{"error":{"message":"bad key"}}')
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers['Content-Length'])).decode('utf-8'))
        if self.headers.get('Authorization') != 'Bearer good-key':
            self.send_response(401); self.send_header('Content-Type', 'application/json'); self.end_headers()
            self.wfile.write(b'{"error":{"message":"Authentication Fails (mock)","type":"authentication_error"}}')
            return
        n_user = sum(1 for m in body['messages'] if m['role'] == 'user')
        last = body['messages'][-1]['content']
        if isinstance(last, list):
            last = ' + '.join('图片' if x['type'] == 'image_url' else x['text'] for x in last)
        shown = last[:80] if len(last) <= 200 else last[:60].replace(chr(10), ' ') + f'…（共 {len(last)} 字）'
        reply = f"【quickAI测试·假接口】第{n_user}轮：收到「{shown}」，model={body['model']}，stream={body['stream']}"
        asked = body['messages'][-1]['content']
        asked = ''.join(x.get('text', '') for x in asked) if isinstance(asked, list) else asked
        if '确认要不要改资料库' in asked:   # 确认对话里用户打了字
            said = re.findall(r'^我：(.*)$', asked, re.M)[-1]
            decision = 'separate' if '不是一件事' in said else 'skip' if '不用记' in said else 'replace' if '就这么记' in said else 'ask'
            say = '好的。' if decision != 'ask' else '上次是 Weixin 里记的。' if '？' in said else '好，改成八点，这样记可以吗？'
            summary = '【quickAI测试】周日晚上八点聚餐。' if '八点' in said else ''
            reply = json.dumps({'say': say, 'summary': summary, 'decision': decision}, ensure_ascii=False)
        if '整理进资料库' in asked:   # 资料库的整理请求：按内容里的字样返回固定结果
            new = asked.split('新收到的内容：')[-1] if '新收到的内容：' in asked else '截图'
            ids = re.findall(r'id=(\S+) ｜', asked)
            action = 'duplicate' if ids and '再说一遍' in new else 'update' if ids and '改到' in new else 'new'
            summary = {'update': '【quickAI测试】聚餐改到周日晚上七点，在老地方。'}.get(action, '【quickAI测试】周六晚上七点聚餐，在老地方。')
            reply = '回复格式不对' if '坏回复' in new else json.dumps({
                'action': action, 'target': ids[0] if ids and action != 'new' else '', 'title': '【测试】周末聚餐',
                'summary': summary, 'tags': ['聚餐', '朋友'], 'keywords': ['吃饭', '饭局', '几点'], 'related': [],
                'question': '你上次记的是周六聚餐，这次说改到周日，要改吗？' if action == 'update' else '',
                'original': '截图里的文字：周末聚餐'}, ensure_ascii=False)
        self.send_response(200); self.send_header('Content-Type', 'text/event-stream'); self.end_headers()
        for i in range(0, len(reply), 4):
            chunk = {"choices": [{"delta": {"content": reply[i:i+4]}}]}
            self.wfile.write(("data: " + json.dumps(chunk, ensure_ascii=False) + "\n\n").encode('utf-8')); self.wfile.flush()
            time.sleep(float(os.environ.get('MOCK_DELAY', '0.02')))
        self.wfile.write(b"data: [DONE]\n\n")

HTTPServer(('127.0.0.1', int(sys.argv[1])), H).serve_forever()
