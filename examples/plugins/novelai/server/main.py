# Penna 插件:NovelAI 出图(规范见 Penna 的 docs/plugin-spec.md「出图后端」)。
# 在右侧栏的 NovelAI 面板里打开「用 NovelAI 出图」后,Penna 出图时调这里的 hook_generate。
# 只用 Python 标准库,不用另装包。请求的写法参考了 DesmondFox/novelai-mcp(MIT)。
import io
import json
import os
import random
import re
import sys
import threading
import time
import traceback
import urllib.error
import urllib.request
import zipfile

# stdout 只给 MCP 用,别的输出都进插件日志。
_mcp_out, sys.stdout = sys.stdout, sys.stderr

# 测试时换成假的服务器(server/check.py)。
BASE = os.environ.get('NAI_BASE_URL', 'https://image.novelai.net').rstrip('/')
EN = os.environ.get('PENNA_LANG', 'zh') in ('en', 'ja')
OUT = os.path.join(os.environ.get('PENNA_DATA_DIR') or os.path.dirname(os.path.abspath(__file__)), 'out')

# 不想要的内容预设:网页版把这些词接在负面提示词后面,ucPreset 只是记一个编号(V4.5 的写法)。
UC_INDEX = {'strong': 0, 'light': 1, 'furry_focus': 2, 'human_focus': 3, 'none': 4}
UC_TAGS = {
    'strong': 'lowres, artistic error, film grain, scan artifacts, worst quality, bad quality, jpeg artifacts, '
              'very displeasing, chromatic aberration, dithering, halftone, screentone, multiple views, logo, '
              'too many watermarks, negative space, blank page',
    'light': 'lowres, artistic error, scan artifacts, worst quality, bad quality, jpeg artifacts, multiple views, '
             'very displeasing, too many watermarks, negative space, blank page',
    'furry_focus': '{worst quality}, distracting watermark, unfinished, bad quality, {widescreen}, upscale, '
                   '{sequence}, {{grandfathered content}}, blurred foreground, chromatic aberration, sketch, '
                   'everyone, [sketch background], simple, [flat colors], ych (character), outline, '
                   'multiple scenes, [[horror (theme)]], comic',
    'human_focus': 'lowres, artistic error, film grain, scan artifacts, worst quality, bad quality, jpeg artifacts, '
                   'very displeasing, chromatic aberration, dithering, halftone, screentone, multiple views, logo, '
                   'too many watermarks, negative space, blank page, @_@, mismatched pupils, glowing eyes, '
                   'bad anatomy',
    'none': '',
}
QUALITY = 'very aesthetic, masterpiece, no text'

# 同一个账号同时只能出一张(多了回 429),一张一张来。
_one = threading.Lock()


def say(zh, en):
    return en if EN else zh


def join(*parts):
    return ', '.join(p.strip().strip(',').strip() for p in parts if p and p.strip().strip(','))


def number(value, default, lo, hi):
    try:
        n = float(value)
    except (TypeError, ValueError):
        return default
    return min(max(n, lo), hi)


def size_of(width, height, s):
    """Penna 给了尺寸(区域控制按画板)就用它,取 64 的倍数;没给用设置里选的。"""
    if width and height:
        return max(64, int(width) // 64 * 64), max(64, int(height) // 64 * 64)
    m = re.match(r'(\d+)\s*[x×]\s*(\d+)', str(s.get('size') or '832x1216'))
    return (int(m[1]), int(m[2])) if m else (832, 1216)


def setting(s, key, default=''):
    v = s.get(key)
    return default if v is None or v == '' else v


def payload(prompt, width, height, s):
    model = str(setting(s, 'model', 'nai-diffusion-4-5-full'))
    v5 = 'diffusion-5' in model
    w, h = size_of(width, height, s)
    seed = int(number(setting(s, 'seed', 0), 0, 0, 4294967295))
    preset = str(setting(s, 'uc_preset', 'light'))
    preset = preset if preset in UC_INDEX else 'light'
    quality = str(setting(s, 'quality', True)).lower() != 'false'
    # Penna 的提示词里可能带着 ComfyUI 的 LoRA 写法,NovelAI 不认。
    text = re.sub(r'<lora:[^>]*>', '', prompt).strip().strip(',')
    if quality:
        text = join(text, QUALITY)
    negative = join(str(setting(s, 'uc', '')), UC_TAGS[preset])
    caption = lambda t: {'caption': {'base_caption': t, 'char_captions': []},  # noqa: E731
                         'use_coords': False, 'use_order': True}
    params = {
        'params_version': 4 if v5 else 3,
        'width': w,
        'height': h,
        'scale': number(setting(s, 'scale', 5), 5, 0, 10),
        'sampler': str(setting(s, 'sampler', 'k_euler_ancestral')),
        'steps': int(number(setting(s, 'steps', 23), 23, 1, 50)),
        'seed': seed or random.randint(1, 2 ** 32 - 1),
        'n_samples': 1,
        'ucPreset': UC_INDEX[preset],
        'qualityToggle': quality,
        'v4_prompt': caption(text),
        'v4_negative_prompt': caption(negative),
        'cfg_rescale': number(setting(s, 'cfg_rescale', 0), 0, 0, 1),
        'dynamic_thresholding': False,
        'deliberate_euler_ancestral_bug': True,
        'prefer_brownian': True,
    }
    if v5:
        params['noise_schedule'] = 'karras'
    return {'input': text, 'model': model, 'action': 'generate', 'parameters': params}


def why(code, body):
    """NovelAI 的错误换成人话;认不出的带上它的原文(截短)。"""
    try:
        message = json.loads(body).get('message') or body
    except (ValueError, AttributeError):
        message = body
    message = str(message)[:200]
    return {
        401: say('NovelAI 不认这个令牌:在右侧栏重新填 Persistent API Token',
                 'NovelAI rejected the token: enter the Persistent API Token again'),
        402: say('NovelAI 要订阅或 Anlas 不够:' + message, 'NovelAI needs a subscription or more Anlas: ' + message),
        429: say('NovelAI 同时只能出一张,稍后再试', 'NovelAI allows one image at a time; try again shortly'),
    }.get(code, f'NovelAI {code}: {message}')


def hook_generate(prompt='', width=None, height=None, settings=None, **_):
    s = settings or {}
    token = str(setting(s, 'token', os.environ.get('PENNA_SETTING_TOKEN', ''))).strip()
    if not token:
        raise RuntimeError(say('在右侧栏的 NovelAI 面板里填 Persistent API Token',
                               'Enter the Persistent API Token in the NovelAI panel of the right sidebar'))
    body = json.dumps(payload(prompt, width, height, s)).encode()
    req = urllib.request.Request(BASE + '/ai/generate-image', data=body, method='POST', headers={
        'Authorization': 'Bearer ' + token,
        'Content-Type': 'application/json',
        'User-Agent': 'Penna-NovelAI/1.0',
    })
    with _one:
        try:
            with urllib.request.urlopen(req, timeout=240) as r:
                data = r.read()
        except urllib.error.HTTPError as e:
            raise RuntimeError(why(e.code, e.read().decode('utf-8', 'replace'))) from None
        except urllib.error.URLError as e:
            raise RuntimeError(say('连不上 NovelAI:', 'Cannot reach NovelAI: ') + str(e.reason)) from None
    # 回来的是一个 zip,里面是 image_0.png。
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            names = [n for n in z.namelist() if n.lower().endswith(('.png', '.webp', '.jpg'))]
            images = [z.read(n) for n in names]
    except zipfile.BadZipFile:
        raise RuntimeError(say('NovelAI 返回的不是图片', 'NovelAI did not return an image')) from None
    os.makedirs(OUT, exist_ok=True)
    paths = []
    for i, img in enumerate(images):
        path = os.path.join(OUT, f'novelai-{time.strftime("%Y%m%d-%H%M%S")}-{i}.png')
        with open(path, 'wb') as f:
            f.write(img)
        paths.append(path)
    return {'images': paths}


TOOLS = {
    'hook_generate': (hook_generate, '替 Penna 出图(Penna 调用,Agent 看不到)。', {
        'prompt': {'type': 'string'}, 'width': {'type': 'integer'}, 'height': {'type': 'integer'},
        'settings': {'type': 'object'},
    }),
}


# ---------------------------------------------------------------- MCP(stdio,一行一条 JSON-RPC)

_out = threading.Lock()


def send(msg):
    with _out:
        _mcp_out.write(json.dumps(msg, ensure_ascii=False) + '\n')
        _mcp_out.flush()


def call(mid, params):
    try:
        fn = TOOLS[params.get('name')][0]
        text, failed = json.dumps(fn(**(params.get('arguments') or {})), ensure_ascii=False), False
    except Exception as e:
        if not isinstance(e, RuntimeError):
            traceback.print_exc()
        text, failed = str(e)[:300] or type(e).__name__, True
    send({'jsonrpc': '2.0', 'id': mid,
          'result': {'content': [{'type': 'text', 'text': text}], 'isError': failed}})


def handle(msg):
    method, mid = msg.get('method'), msg.get('id')
    if mid is None:
        return                                      # 通知(initialized、cancelled)不用回
    if method == 'tools/call':
        threading.Thread(target=call, args=(mid, msg.get('params') or {}), daemon=True).start()
        return
    if method == 'initialize':
        result = {'protocolVersion': (msg.get('params') or {}).get('protocolVersion', '2025-06-18'),
                  'capabilities': {'tools': {}}, 'serverInfo': {'name': 'novelai', 'version': '1.0.0'}}
    elif method == 'tools/list':
        result = {'tools': [{'name': n, 'description': d, 'inputSchema': {'type': 'object', 'properties': props}}
                            for n, (_, d, props) in TOOLS.items()]}
    elif method == 'ping':
        result = {}
    else:
        send({'jsonrpc': '2.0', 'id': mid, 'error': {'code': -32601, 'message': f'unknown method {method}'}})
        return
    send({'jsonrpc': '2.0', 'id': mid, 'result': result})


def main():
    for line in sys.stdin.buffer:
        line = line.strip()
        if not line:
            continue
        try:
            handle(json.loads(line))
        except Exception:
            traceback.print_exc()


if __name__ == '__main__':
    main()
