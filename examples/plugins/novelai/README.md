# NovelAI 出图

[English](#english)

Penna 插件:用 NovelAI 替 Penna 出图。装好后右侧栏 ComfyUI 下面多一个 NovelAI 图标,点开打开「用 NovelAI 出图」,工作台的出图按钮、Agent 出图、SillyTavern 联动都改由 NovelAI 出图;出图队列、「出图」页签和档案库照常使用。

## 要求

- Penna 1.0.5-261206-8-dev 或更新版本
- 电脑上装有 Python 3(命令行里能运行 `python`),只用标准库
- NovelAI 的 Persistent API Token:登录 novelai.net → User Settings → Account → Get Persistent API Token

## 安装

1. Penna「设置 → 实验性功能」打开「插件」,把 `novelai.zip` 拖进插件那一块,确认安装。
2. 点右侧栏的 NovelAI 图标,填 Persistent API Token,打开「用 NovelAI 出图」。

## 设置

右侧栏面板:令牌、模型(V4 / V4.5 / V5)、尺寸、步数、提示词相关度(CFG)、采样器、不想要的内容预设、质量词、种子。插件设置里另有「另外不想要的内容」和「CFG 回调」。

- 区域控制、漫画分镜交来的画板尺寸优先于面板里的尺寸(取 64 的倍数)。
- 提示词里的 `<lora:…>` 写法会去掉。

## 自检

```
python server/check.py
```

起一个假的 NovelAI 服务器检查请求和返回,打印 `ok` 即通过。

## 许可

MIT。请求写法参考了 [DesmondFox/novelai-mcp](https://github.com/DesmondFox/novelai-mcp)(MIT)。

---

## English

A Penna plugin that generates images with NovelAI. Once installed, a NovelAI icon appears under ComfyUI in the right sidebar; open it and switch on **Generate with NovelAI**. The workspace generate buttons, Agent generation and the SillyTavern bridge then generate with NovelAI, while the queue, the **Generate** tab and the archive work as usual.

### Requirements

- Penna 1.0.5-261206-8-dev or later
- Python 3 on this PC (`python` runs from the command line); standard library only
- A NovelAI Persistent API Token: novelai.net → User Settings → Account → Get Persistent API Token

### Setup

1. In Penna, switch on **Plugins** under **Settings → Experimental**, drop `novelai.zip` onto the plugin area and confirm.
2. Click the NovelAI icon in the right sidebar, enter the Persistent API Token, and switch on **Generate with NovelAI**.

### Settings

The sidebar panel holds the token, model (V4 / V4.5 / V5), size, steps, prompt guidance (CFG), sampler, undesired content preset, quality tags and seed. The plugin settings also hold extra undesired content and CFG rescale.

- Canvas sizes from Regional Control and Comic Storyboard take priority over the panel size (rounded to multiples of 64).
- `<lora:…>` syntax is removed from prompts.

### Self-check

```
python server/check.py
```

Runs against a fake NovelAI server and prints `ok` when everything passes.

### License

MIT. Request format based on [DesmondFox/novelai-mcp](https://github.com/DesmondFox/novelai-mcp) (MIT).
