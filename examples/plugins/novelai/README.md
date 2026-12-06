# NovelAI 出图

[English](#english)

Penna 插件:用 NovelAI 替 Penna 出图。装好后右侧栏 ComfyUI 下面多一个 NovelAI 图标,点开打开「用 NovelAI 出图」,工作台的出图按钮、Agent 出图、SillyTavern 联动都改由 NovelAI 出图;出图队列、「出图」页签和档案库照常使用。

## 要求

- Penna 1.0.5-261206-12-dev 或更新版本
- 电脑上装有 Python 3(命令行里能运行 `python`);用精准参考时另装 Pillow
- NovelAI 的 Persistent API Token:登录 novelai.net → User Settings → Account → Get Persistent API Token

## 安装

1. Penna「设置 → 实验性功能」打开「插件」,点「从 GitHub 安装」填 `https://github.com/storyAura/Penna/tree/dev/examples/plugins/novelai`(或把 `novelai.zip` 拖进插件那一块),确认安装。之后在卡片上「检查更新」就能装新版。
2. 在插件页 NovelAI 卡片的箭头里填 Persistent API Token。
3. 点右侧栏的 NovelAI 图标,打开「用 NovelAI 出图」。

## 设置

右侧栏面板最上面是模型(V5 / V4.5 / V4)、尺寸、质量词,下面五个折叠块:

- **负面提示词**:负面预设和自己写的负面提示词。
- **固定前后缀**:每次出图都接在提示词两头(画风、画师串这类),在质量词之前。
- **角色提示词**:点「+」加角色(卡片标题行的开关能暂时停用),每个角色写提示词、负面,位置选「AI 决定」或在 5×5 格子里点一格。打开「按成稿和区域控制自动拆角色」时,Agent 成稿里【角色·名字】的段、区域控制里的人物框也变成角色提示词(人物框的中心是位置)。手动加的排在前面,V4 / V4.5 最多 6 个,V5 最多 22 个。
- **精准参考**:选一张参考图,参考内容选 character(角色)或 character&style(角色和画风),再调强度和贴合度。要装 Pillow(`pip install pillow`)。
- **采样**:步数、提示词相关度、采样器、种子(0 为随机)、CFG 回调。

区域控制、漫画分镜交来的画板尺寸优先于面板里的尺寸(取 64 的倍数);提示词里的 `<lora:…>` 写法会去掉。

## 自检

```
python server/check.py
```

起一个假的 NovelAI 服务器检查请求和返回,打印 `ok` 即通过。

## 许可

MIT。请求写法参考了 [DesmondFox/novelai-mcp](https://github.com/DesmondFox/novelai-mcp)(MIT);精准参考的字段对照了 NovelAI 接口的公开资料。

---

## English

A Penna plugin that generates images with NovelAI. Once installed, a NovelAI icon appears under ComfyUI in the right sidebar; open it and switch on **Generate with NovelAI**. The workspace generate buttons, Agent generation and the SillyTavern bridge then generate with NovelAI, while the queue, the **Generate** tab and the archive work as usual.

### Requirements

- Penna 1.0.5-261206-12-dev or later
- Python 3 on this PC (`python` runs from the command line); Pillow as well for precise reference
- A NovelAI Persistent API Token: novelai.net → User Settings → Account → Get Persistent API Token

### Setup

1. In Penna, switch on **Plugins** under **Settings → Experimental**, click **Install from GitHub** and enter `https://github.com/storyAura/Penna/tree/dev/examples/plugins/novelai` (or drop `novelai.zip` onto the plugin area), then confirm. Use **Check for updates** on its card to get new versions.
2. Expand the NovelAI card on the plugin page and enter the Persistent API Token.
3. Click the NovelAI icon in the right sidebar and switch on **Generate with NovelAI**.

### Settings

The top of the sidebar panel holds the model (V5 / V4.5 / V4), size and quality tags, followed by five collapsible sections:

- **Negative prompt**: the negative preset and your own negative prompt.
- **Fixed prefix & suffix**: added around every prompt (style or artist tags), before the quality tags.
- **Character prompts**: click **+** to add a character (the switch on its card disables it for now) with its prompt, negative prompt and position (**AI's choice** or a cell in the 5×5 grid). With **Split characters from drafts and layouts** on, 【角色·Name】 sections in Agent drafts and character boxes in Regional Control also become character prompts (a box's center is its position). Manual characters come first; up to 6 on V4 / V4.5 and 22 on V5.
- **Precise reference**: choose a reference image, pick character or character&style, then set strength and fidelity. Requires Pillow (`pip install pillow`).
- **Sampling**: steps, prompt guidance, sampler, seed (0 = random) and CFG rescale.

Canvas sizes from Regional Control and Comic Storyboard take priority over the panel size (rounded to multiples of 64); `<lora:…>` syntax is removed from prompts.

### Self-check

```
python server/check.py
```

Runs against a fake NovelAI server and prints `ok` when everything passes.

### License

MIT. Request format based on [DesmondFox/novelai-mcp](https://github.com/DesmondFox/novelai-mcp) (MIT).
