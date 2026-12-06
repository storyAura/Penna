# Penna 插件:NovelAI 出图(规范见 Penna 的 docs/plugin-spec.md「出图后端」)。
# 在右侧栏的 NovelAI 面板里打开「用 NovelAI 出图」后,Penna 出图时调这里的 hook_generate。
# 只用 Python 标准库,不用另装包。请求的写法参考了 DesmondFox/novelai-mcp(MIT)。
import base64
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

# Pillow 只有精准参考要用(把参考图补边成 NovelAI 认的画布);没装也能出图。
# 要在主线程里先读进来:在工具的子线程里第一次 import,而主线程正等着读 stdin 时,Windows 上会卡死。
try:
    from PIL import Image
except ImportError:
    Image = None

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

# 面板上的模型名 → 接口的模型名;旧设置里存的接口名照样认。
MODELS = {
    'V5 Full': 'nai-diffusion-5-full',
    'V5 Curated': 'nai-diffusion-5-curated',
    'V4.5 Full': 'nai-diffusion-4-5-full',
    'V4.5 Curated': 'nai-diffusion-4-5-curated',
    'V4 Full': 'nai-diffusion-4-full',
    'V4 Curated': 'nai-diffusion-4-curated',
}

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


GRID = 'ABCDE'
# 成稿里人物段的标注:【角色·名字】(Agent 照清单 backend.prompt 这样写),也认【人物·…】。
CHAR_LABEL = re.compile(r'^(角色|人物|character)\s*[·・:：\-]?', re.I)
SECTION = re.compile(r'^【([^】]*)】(.*)$')


def clean(text):
    """Penna 的提示词里可能带着 ComfyUI 的 LoRA 写法,NovelAI 不认。"""
    return re.sub(r'<lora:[^>]*>', '', str(text or '')).strip().strip(',').strip()


def on(s, key, default=True):
    return str(setting(s, key, default)).lower() != 'false'


def cell(pos):
    """位置格子(A1–E5)换成画面上的点;「AI 决定」是 None。"""
    m = re.fullmatch(r'([A-E])([1-5])', str(pos or ''))
    if not m:
        return None
    return {'x': round(GRID.index(m[1]) * 0.2 + 0.1, 1), 'y': round((int(m[2]) - 1) * 0.2 + 0.1, 1)}


def split_draft(draft):
    """带标注的成稿:【角色·…】的段是角色提示词,其余的段拼成整体。没有角色段返回 None。"""
    parts, cur = [], None
    for line in str(draft or '').splitlines():
        if line.strip().startswith('〔译〕'):
            continue                                # Penna 的中文对照行,不是提示词
        m = SECTION.match(line.strip())
        if m:
            cur = {'char': bool(CHAR_LABEL.match(m[1].strip())), 'lines': [m[2]]}
            parts.append(cur)
        elif cur is not None:
            cur['lines'].append(line)
        elif line.strip():
            parts.append({'char': False, 'lines': [line]})
    text = lambda p: ' '.join(x.strip() for x in p['lines'] if x.strip())  # noqa: E731
    chars = [{'prompt': text(p)} for p in parts if p['char'] and text(p)]
    if not chars:
        return None
    return join(*[text(p) for p in parts if not p['char']]), chars


def split_layout(prompt, width, height):
    """区域控制交来的布局 JSON:人物框是角色提示词(框的中心是位置),别的块拼进整体。不是布局返回 None。"""
    try:
        j = json.loads(prompt)
    except ValueError:
        return None
    if not isinstance(j, dict) or not isinstance(j.get('items'), list):
        return None
    base, chars = [str((j.get('summary') or {}).get('caption') or '')], []
    for it in j['items']:
        if not isinstance(it, dict):
            continue
        cap = str(it.get('caption') or '').strip()
        if it.get('label') == 'text' and it.get('text'):
            cap = join(cap, f'text: "{it["text"]}"')
        if it.get('label') != 'character':
            base.append(cap)
            continue
        c = {'prompt': cap}
        bb = it.get('bbox')
        # 官方格式:[y_min, x_min, y_max, x_max],以画布中心为原点。
        if width and height and isinstance(bb, list) and len(bb) == 4:
            top, left, bottom, right = (float(v) for v in bb)
            c['center'] = {'x': round(min(max(((left + right) / 2 + width / 2) / width, 0), 1), 3),
                           'y': round(min(max(((top + bottom) / 2 + height / 2) / height, 0), 1), 3)}
        chars.append(c)
    return join(*base), chars


def reference(s):
    """精准参考:参考图按比例缩放、补边成 NovelAI 认的几种画布,再写成请求里的字段。"""
    path = str(setting(s, 'ref_image', '')).strip()
    if not path:
        return {}
    if not os.path.isfile(path):
        raise RuntimeError(say('参考图找不到:', 'Reference image not found: ') + path)
    if Image is None:
        raise RuntimeError(say('精准参考要先装 Pillow:pip install pillow',
                               'Precise reference needs Pillow: pip install pillow'))
    img = Image.open(path).convert('RGB')
    w, h = img.size
    canvas = (1024, 1536) if h > w else (1536, 1024) if w > h else (1472, 1472)
    k = min(canvas[0] / w, canvas[1] / h)
    img = img.resize((max(1, round(w * k)), max(1, round(h * k))), Image.LANCZOS)
    board = Image.new('RGB', canvas, (0, 0, 0))
    board.paste(img, ((canvas[0] - img.width) // 2, (canvas[1] - img.height) // 2))
    buf = io.BytesIO()
    board.save(buf, 'PNG')
    kind = 'character&style' if setting(s, 'ref_type', 'character') == 'character&style' else 'character'
    return {
        'director_reference_images': [base64.b64encode(buf.getvalue()).decode()],
        'director_reference_descriptions': [{'caption': {'base_caption': kind, 'char_captions': []},
                                             'use_coords': False, 'use_order': False, 'legacy_uc': False}],
        'director_reference_information_extracted': [1],
        'director_reference_strength_values': [number(setting(s, 'ref_strength', 1), 1, 0, 1)],
        'director_reference_secondary_strength_values': [round(1 - number(setting(s, 'ref_fidelity', 1), 1, 0, 1), 3)],
    }


def characters(prompt, width, height, s, draft, limit):
    """整体提示词和角色提示词:侧栏里手动加的在前,再是从布局或成稿里拆出来的。"""
    base, auto = clean(prompt), []
    layout = split_layout(prompt, width, height)
    if layout:
        base, auto = layout
    elif draft and on(s, 'auto_characters'):
        split = split_draft(draft)
        if split:
            base, auto = split
    if layout and not on(s, 'auto_characters'):
        base, auto = join(base, *[c['prompt'] for c in auto]), []
    manual = []
    for c in s.get('characters') or []:
        # 卡片标题行的开关关掉的不用(值里写着 "_on": false)。
        if isinstance(c, dict) and c.get('_on') is not False and clean(c.get('prompt')):
            manual.append({'prompt': c.get('prompt'), 'negative': c.get('negative') or '',
                           'center': cell(c.get('position'))})
    chars = [{**c, 'prompt': clean(c['prompt'])} for c in manual + auto]
    if len(chars) > limit:
        print(f'角色超过 {limit} 个,只用前 {limit} 个', file=sys.stderr)
    return clean(base), chars[:limit]


def setting(s, key, default=''):
    v = s.get(key)
    return default if v is None or v == '' else v


def payload(prompt, width, height, s, draft=None):
    model = str(setting(s, 'model', 'V4.5 Full'))
    model = MODELS.get(model, model)
    v5 = 'diffusion-5' in model
    w, h = size_of(width, height, s)
    seed = int(number(setting(s, 'seed', 0), 0, 0, 4294967295))
    preset = str(setting(s, 'uc_preset', 'light'))
    preset = preset if preset in UC_INDEX else 'light'
    quality = on(s, 'quality')
    text, chars = characters(prompt, width, height, s, draft, 22 if v5 else 6)
    # 固定前后缀:每次出图都接上(画风、画师串这类)。
    text = join(clean(setting(s, 'prefix', '')), text, clean(setting(s, 'suffix', '')))
    if quality:
        text = join(text, QUALITY)
    negative = join(str(setting(s, 'uc', '')), UC_TAGS[preset])
    coords = any(c.get('center') for c in chars)

    def caption(t, key):
        return {'caption': {'base_caption': t, 'char_captions': [
            {'char_caption': c.get(key) or '', 'centers': [c['center']] if c.get('center') else []}
            for c in chars]}, 'use_coords': coords, 'use_order': True}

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
        'v4_prompt': caption(text, 'prompt'),
        'v4_negative_prompt': caption(negative, 'negative'),
        'cfg_rescale': number(setting(s, 'cfg_rescale', 0), 0, 0, 1),
        'dynamic_thresholding': False,
        'deliberate_euler_ancestral_bug': True,
        'prefer_brownian': True,
    }
    if v5:
        params['noise_schedule'] = 'karras'
    params.update(reference(s))
    return {'input': text, 'model': model, 'action': 'generate', 'parameters': params}


def why(code, body):
    """NovelAI 的错误换成人话;认不出的带上它的原文(截短)。"""
    try:
        message = json.loads(body).get('message') or body
    except (ValueError, AttributeError):
        message = body
    message = str(message)[:200]
    return {
        401: say('NovelAI 不认这个令牌:在「设置 → 实验性功能 → 插件」重新填 Persistent API Token',
                 'NovelAI rejected the token: enter the Persistent API Token again'),
        402: say('NovelAI 要订阅或 Anlas 不够:' + message, 'NovelAI needs a subscription or more Anlas: ' + message),
        429: say('NovelAI 同时只能出一张,稍后再试', 'NovelAI allows one image at a time; try again shortly'),
    }.get(code, f'NovelAI {code}: {message}')


def hook_generate(prompt='', width=None, height=None, settings=None, draft=None, **_):
    s = settings or {}
    token = str(setting(s, 'token', os.environ.get('PENNA_SETTING_TOKEN', ''))).strip()
    if not token:
        raise RuntimeError(say('在「设置 → 实验性功能 → 插件」的 NovelAI 卡片里填 Persistent API Token',
                               'Enter the Persistent API Token in the NovelAI card under Settings → Experimental → Plugins'))
    body = json.dumps(payload(prompt, width, height, s, draft)).encode()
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
        'settings': {'type': 'object'}, 'draft': {'type': 'string'},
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
