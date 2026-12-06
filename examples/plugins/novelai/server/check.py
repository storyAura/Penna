# 自检:起一个假的 NovelAI 服务器,像 Penna 一样经 stdio 调 main.py 的 hook_generate。
# 不联网、不用真令牌。运行:python server/check.py,最后打印 ok。
import base64
import http.server
import io
import json
import os
import subprocess
import sys
import tempfile
import threading
import zipfile

# 1×1 的 PNG。
PNG = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==')
seen = []


class FakeNai(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        seen.append(body)
        if self.headers.get('Authorization') != 'Bearer pst-good':
            self.send_response(401)
            self.end_headers()
            self.wfile.write(b'{"message":"Unauthorized"}')
            return
        buf = io.BytesIO()
        with zipfile.ZipFile(buf, 'w') as z:
            z.writestr('image_0.png', PNG)
        self.send_response(200)
        self.send_header('Content-Type', 'application/x-zip-compressed')
        self.end_headers()
        self.wfile.write(buf.getvalue())

    def log_message(self, *_):
        pass


server = http.server.HTTPServer(('127.0.0.1', 0), FakeNai)
threading.Thread(target=server.serve_forever, daemon=True).start()
data = tempfile.mkdtemp()
here = os.path.dirname(os.path.abspath(__file__))
proc = subprocess.Popen(
    [sys.executable, os.path.join(here, 'main.py')],
    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
    env={**os.environ, 'NAI_BASE_URL': f'http://127.0.0.1:{server.server_port}', 'PENNA_DATA_DIR': data,
         'PENNA_LANG': 'zh', 'PYTHONIOENCODING': 'utf-8'})


def rpc(mid, method, params=None):
    proc.stdin.write((json.dumps({'jsonrpc': '2.0', 'id': mid, 'method': method, 'params': params or {}}) + '\n').encode())
    proc.stdin.flush()
    return json.loads(proc.stdout.readline())['result']


def generate(mid, **args):
    r = rpc(mid, 'tools/call', {'name': 'hook_generate', 'arguments': args})
    return r['isError'], r['content'][0]['text']


try:
    rpc(1, 'initialize')
    assert [t['name'] for t in rpc(2, 'tools/list')['tools']] == ['hook_generate']

    failed, text = generate(3, prompt='1girl', settings={'token': 'pst-good', 'model': 'nai-diffusion-4-5-full',
                                                          'size': '1216x832', 'steps': 28, 'uc_preset': 'strong'})
    assert not failed, text
    path = json.loads(text)['images'][0]
    assert open(path, 'rb').read() == PNG and path.startswith(data)
    params = seen[-1]['parameters']
    assert seen[-1]['model'] == 'nai-diffusion-4-5-full' and seen[-1]['action'] == 'generate'
    assert (params['width'], params['height'], params['steps'], params['ucPreset']) == (1216, 832, 28, 0)
    assert params['v4_prompt']['caption']['base_caption'] == '1girl, very aesthetic, masterpiece, no text'
    assert 'worst quality' in params['v4_negative_prompt']['caption']['base_caption']
    assert params['params_version'] == 3 and 'noise_schedule' not in params

    # Penna 给的尺寸(区域控制按画板)取 64 的倍数;LoRA 写法去掉;V5 带 karras。
    generate(4, prompt='a cat <lora:x:0.8>', width=900, height=1300,
             settings={'token': 'pst-good', 'model': 'nai-diffusion-5-full', 'quality': False})
    params = seen[-1]['parameters']
    assert (params['width'], params['height']) == (896, 1280)
    assert params['v4_prompt']['caption']['base_caption'] == 'a cat'
    assert params['params_version'] == 4 and params['noise_schedule'] == 'karras'

    failed, text = generate(5, prompt='x', settings={'token': 'pst-bad'})
    assert failed and '令牌' in text, text
    failed, text = generate(6, prompt='x', settings={})
    assert failed and 'Token' in text, text
    print('ok')
finally:
    proc.kill()
    server.shutdown()
