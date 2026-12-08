# 本地模拟 OpenAI 兼容的流式接口，供 deepseektest.ahk 使用
import json, os, sys, time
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
        if '===' in asked:   # 资料篮的候选请求：返回固定内容
            if '查不到' in asked:
                reply = '没找到：【quickAI测试】资料里没有聚餐日期'
            else:
                reply = chr(10).join(['===', '【quickAI测试】周五下午三点见。', '依据：「周五下午三点开会」（资料 1）',
                                      '===', '【quickAI测试】好的，周五见。', ''])
        self.send_response(200); self.send_header('Content-Type', 'text/event-stream'); self.end_headers()
        for i in range(0, len(reply), 4):
            chunk = {"choices": [{"delta": {"content": reply[i:i+4]}}]}
            self.wfile.write(("data: " + json.dumps(chunk, ensure_ascii=False) + "\n\n").encode('utf-8')); self.wfile.flush()
            time.sleep(float(os.environ.get('MOCK_DELAY', '0.02')))
        self.wfile.write(b"data: [DONE]\n\n")

HTTPServer(('127.0.0.1', int(sys.argv[1])), H).serve_forever()
