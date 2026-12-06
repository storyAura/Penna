# Penna 插件:丝袜纹理(规范见 Penna 的 docs/plugin-spec.md)。
# 真正干活的是 silvermoong/stocking-texture-tool,要先装好它,再在插件设置里填它的文件夹。
# run.cmd 用工具自己的 Python(.venv)启动这里;MCP 协议用标准库写,不用另装包。
import json
import os
import re
import subprocess
import sys
import threading
import traceback

# stdout 只给 MCP 用;丝袜纹理工具和 transformers 会往 stdout 打印状态,一律改到 stderr(进插件日志)。
_mcp_out, sys.stdout = sys.stdout, sys.stderr

TOOL = os.environ.get('PENNA_SETTING_TOOL', '').strip().strip('"')
if TOOL:
    sys.path.insert(0, TOOL)
EN = os.environ.get('PENNA_LANG', 'zh') in ('en', 'ja')
# 出图的提示词里提到这些才自动处理,不相干的图不白跑模型。
WANTED = re.compile(r'pantyhose|stocking|thigh[\s_-]?highs?|knee[\s_-]?highs?|tights|legwear|丝袜|黑丝|白丝|裤袜|长筒袜',
                    re.I)


def say(zh, en):
    return en if EN else zh


def setting(key, default=''):
    return os.environ.get('PENNA_SETTING_' + key.upper(), default)


def problem():
    """工具没装好时给用户看的话,装好了是 None。"""
    if not TOOL or not os.path.isfile(os.path.join(TOOL, 'stocking', 'knit.py')):
        return say('在插件设置里填丝袜纹理工具的文件夹', 'Set the Stocking Texture tool folder in the plugin settings')
    venv = os.path.normcase(os.path.abspath(os.path.join(TOOL, '.venv')))
    if os.path.normcase(os.path.abspath(sys.prefix)) != venv:
        return say('先运行丝袜纹理工具的 install.bat', 'Run install.bat of the Stocking Texture tool first')
    return None


def run_texture(path, style):
    why = problem()
    if why:
        raise RuntimeError(why)
    import auto
    out = os.path.splitext(path)[0] + '-stocking.png'
    params = auto.look_params(style, setting('preset').strip(), setting('sparkle') == 'true')
    return out if auto.texture(path, out, params) else None


# ---------------------------------------------------------------- 工具

def hook_comfy_after_image(path, prompt='', video=False, **_):
    if video or setting('auto', 'true') != 'true' or not WANTED.search(prompt or ''):
        return {}
    if problem():
        print(problem(), file=sys.stderr)
        return {}
    out = run_texture(path, setting('style', '细线'))
    return {'path': out} if out else {}


def ui_texture(path, video=False, form=None, **_):
    if video:
        return {'message': say('视频不支持', 'Videos are not supported')}
    out = run_texture(path, (form or {}).get('style') or setting('style', '细线'))
    if not out:
        return {'message': say('没找到丝袜,可以在丝袜纹理工具里手动涂', 'No stockings found; paint them in the tool')}
    return {'message': say('已加丝袜纹理', 'Stocking texture added'), 'images': [out]}


def ui_open_tool(path, video=False, **_):
    why = problem()
    if why:
        raise RuntimeError(why)
    if video:
        return {'message': say('视频不支持', 'Videos are not supported')}
    exe = os.path.join(TOOL, '.venv', 'Scripts', 'pythonw.exe')
    subprocess.Popen([exe, '-m', 'stocking', path], cwd=TOOL, creationflags=subprocess.DETACHED_PROCESS)
    return {'message': say('已在丝袜纹理工具中打开', 'Opened in Stocking Texture')}


_IMAGE = {'path': {'type': 'string'}, 'video': {'type': 'boolean'}}
TOOLS = {
    'hook_comfy_after_image': (hook_comfy_after_image, '出图后给丝袜加纹理。Penna 调用。',
                               {**_IMAGE, 'prompt': {'type': 'string'}, 'flow': {'type': 'string'}}),
    'ui_texture': (ui_texture, '图片右键菜单的「加丝袜纹理」,另存一份。', {**_IMAGE, 'form': {'type': 'object'}}),
    'ui_open_tool': (ui_open_tool, '图片右键菜单的「在丝袜纹理工具中打开」。', _IMAGE),
}


# ---------------------------------------------------------------- MCP(stdio,一行一条 JSON-RPC)

_out = threading.Lock()
_jobs = []


def send(msg):
    with _out:
        _mcp_out.write(json.dumps(msg) + '\n')
        _mcp_out.flush()


def call(mid, params):
    try:
        fn = TOOLS[params.get('name')][0]
        text, failed = json.dumps(fn(**(params.get('arguments') or {})), ensure_ascii=False), False
    except Exception as e:
        traceback.print_exc()
        text, failed = str(e)[:300] or type(e).__name__, True
    send({'jsonrpc': '2.0', 'id': mid,
          'result': {'content': [{'type': 'text', 'text': text}], 'isError': failed}})


def handle(msg):
    method, mid = msg.get('method'), msg.get('id')
    if mid is None:
        return                                      # 通知(initialized、cancelled)不用回
    if method == 'tools/call':
        # 一个工具跑着时也要能回 ping;真正的出图处理在 auto 里排队,一次一张。
        job = threading.Thread(target=call, args=(mid, msg.get('params') or {}))
        job.start()
        _jobs.append(job)
        return
    if method == 'initialize':
        result = {'protocolVersion': (msg.get('params') or {}).get('protocolVersion', '2025-06-18'),
                  'capabilities': {'tools': {}}, 'serverInfo': {'name': 'stocking-texture', 'version': '1.0.0'}}
    elif method == 'tools/list':
        result = {'tools': [{'name': n, 'description': d,
                             'inputSchema': {'type': 'object', 'properties': props}}
                            for n, (_, d, props) in TOOLS.items()]}
    elif method == 'ping':
        result = {}
    else:
        send({'jsonrpc': '2.0', 'id': mid, 'error': {'code': -32601, 'message': f'unknown method {method}'}})
        return
    send({'jsonrpc': '2.0', 'id': mid, 'result': result})


def warm_up():
    """先把 torch、transformers 这些库读进来(要十来秒,不占显存),第一张图就不用等它们。"""
    try:
        import auto  # noqa: F401
        import segment_anything  # noqa: F401
        import torch  # noqa: F401
        import transformers  # noqa: F401
    except Exception:
        traceback.print_exc()


if __name__ == '__main__':
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    if problem() is None:
        threading.Thread(target=warm_up, daemon=True).start()
    for line in sys.stdin:
        if line.strip():
            try:
                handle(json.loads(line))
            except ValueError:
                print('bad message: ' + line[:200], file=sys.stderr)
    # 输入关了也先做完手上的:Python 开始退出后再 import torch 这类库会报错
    for job in _jobs:
        job.join()
