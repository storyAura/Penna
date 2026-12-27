# Penna 插件规范(草稿 v0.1)

> 草稿,接口名和字段可能还会改。第一版实现后定稿为 `apiVersion: 1`。

插件给 Penna 加功能,不用改 Penna 的源码。一个插件可以:

- **带内容**:附带 Skill、Preset、ComfyUI 工作流,装上就能用;还可以教 Penna 认识新的 ComfyUI 节点(见「认识新节点」)。
- **带程序**:附带一个小程序(任何语言),给 Agent 提供新工具、在出图前后插一手,也能反过来请 Penna 出图、读写成稿。
- **加按钮**:在图片右键菜单、ComfyUI 侧栏、最终提示词卡片上放按钮,点了运行插件的功能。

## 1. 插件包

一个插件是一个 zip:

```
watermark.zip
├─ plugin.json          必有:清单
├─ skills/              可选:Skill(.md)
├─ presets/             可选:Preset(.json)
├─ workflows/           可选:ComfyUI 工作流(.json,「导出 (API)」或普通保存都行)
└─ server/              可选:插件程序
```

zip 里的路径不能带 `..`、盘符或绝对路径,有一条不合规整包拒收。

## 2. 清单 plugin.json

```json
{
  "apiVersion": 1,
  "id": "watermark",
  "name": "出图加水印",
  "version": "1.0.0",
  "author": "your-github-name",
  "description": "出图后在右下角加一行文字水印",
  "homepage": "https://github.com/your-github-name/penna-watermark",
  "minPenna": "1.0.5",

  "contents": {
    "skills": ["skills/watermark-tips.md"],
    "presets": [],
    "workflows": []
  },

  "server": {
    "command": "python",
    "args": ["server/main.py"]
  },

  "permissions": ["hook.afterImage"],

  "settings": [
    { "key": "text", "label": "水印文字", "type": "string", "default": "Penna" },
    { "key": "size", "label": "字号", "type": "number", "default": 32 },
    { "key": "corner", "label": "位置", "type": "choice",
      "options": ["右下", "左下", "右上", "左上"], "default": "右下" },
    { "key": "enabled", "label": "出图后自动加", "type": "bool", "default": true }
  ],

  "ui": [
    { "id": "add", "where": "image.menu",
      "label": { "zh": "加水印", "en": "Add watermark" },
      "tool": "ui_add_watermark",
      "form": [
        { "key": "text", "label": "水印文字", "type": "string", "default": "Penna" }
      ] }
  ]
}
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `apiVersion` | 是 | 本规范的版本,现在是 `1`。比 Penna 认得的新时拒绝安装 |
| `id` | 是 | 小写字母、数字、`-`,3–40 位,全局唯一(插件目录按它登记) |
| `name` / `description` | 是 | 显示在「设置 → 插件」里 |
| `version` | 是 | `主.次.补`,更新时比它 |
| `author` / `homepage` | 否 | 作者和主页 |
| `minPenna` | 否 | 最低 Penna 版本 |
| `contents` | 否 | 附带的内容,路径相对 zip 根目录 |
| `server` | 否 | 插件程序怎么启动,见第 3 节。有它就是「带程序的插件」 |
| `nodes` | 否 | 教 Penna 认识的 ComfyUI 节点,见下面「认识新节点」。不用 `server`,也不用权限 |
| `permissions` | 有 `server` 时必填 | 插件要用的能力,见第 6 节 |
| `settings` | 否 | 设置项,Penna 画在插件的设置页里,见第 7 节 |
| `ui` | 否 | 放在 Penna 界面上的按钮,见第 8 节。要有 `server` |
| `backend` | 否 | 能替 Penna 出图,见第 4 节「hook_generate」。要有 `server` 和权限 `image.backend` |

### 认识新节点

有的 ComfyUI 节点把图片直接选在节点里,或者有自己的参数(角色参考、风格参考这类)。清单的 `nodes` 告诉 Penna 怎么认它们:工作流里有这种节点时,侧栏「上传素材」列出放图的格子(对话里附的图也自动填进去),下面多一块参数,Agent 也知道怎么用。插件关掉或卸载后就不认了。

```json
"nodes": [
  {
    "type": "SnapRefMoss",
    "label": { "zh": "角色参考", "en": "Character reference" },
    "empty": "none",
    "images": [
      { "input": "reference_1", "label": { "zh": "角色参考图 1", "en": "Character image 1" } },
      { "input": "reference_2", "label": { "zh": "角色参考图 2", "en": "Character image 2" } }
    ],
    "files": [ { "input": "adapter", "label": "SnapRef" } ],
    "params": [
      { "input": "strength", "label": { "zh": "参考强度", "en": "Strength" }, "min": 0, "max": 2, "key": "ref_strength" },
      { "input": "weight_1", "label": { "zh": "图 1 权重", "en": "Image 1 weight" }, "min": 0, "max": 2, "image": "reference_1" },
      { "input": "style_strength", "label": { "zh": "画风强度", "en": "Style strength" }, "min": 0, "max": 2, "when": { "mode": "Mix" } }
    ],
    "choices": [
      { "input": "mode", "label": { "zh": "参考模式", "en": "Mode" }, "key": "ref_mode", "default": "Character",
        "options": [
          { "value": "Character", "key": "character", "label": { "zh": "角色", "en": "Character" } },
          { "value": "Mix", "key": "mix", "label": { "zh": "每张图单独定", "en": "Mix" } }
        ],
        "when": { "adapter": "!*v1_*" } }
    ],
    "prompt": "眼前的工作流能照参考图画角色,最多 {slots} 张,现在放着 {filled} 张。有参考图时只写场景,不写长相。",
    "prompts": [
      { "when": { "adapter": "!*v1_*" }, "text": "……ref_mode=mix 时每张图单独定用途……" }
    ]
  }
]
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `type` | 是 | 节点类型(ComfyUI 的 `class_type`)。以 `*` 结尾时开头对上就算 |
| `label` | 是 | 侧栏那一块参数的标题。`label` 都可以写一个字符串,或按语言写的表(至少有 `zh`) |
| `images` | 否 | 放图的格子:`input` 是节点的输入名,`label` 是显示的名字。出图前 Penna 把图传到 ComfyUI,再填进这个输入 |
| `empty` | 否 | 没放图时格子里写的值,默认空串。节点要能接受它 |
| `files` | 否 | 能换的模型文件,列在侧栏「模型」里,选项读 ComfyUI 的下拉名单 |
| `params` | 否 | 能调的数字参数,侧栏里是滑块加数字框,`min`、`max` 必填。`key` 是 Agent 改它时用的名字(小写字母、数字和 `_`,不以数字开头,不能和 Penna 自己的 `steps`、`cfg`、`size` 等重名),不写就只有用户能改;`image` 写着某个放图的格子时,至少放了两张图、而且那一格放了图才显示(各张图的权重用) |
| `choices` | 否 | 能选的参数(模式、开关)。侧栏里四个以内的选项排成一排直接点,更多的点开选,所以 `label` 写短一点。`options` 每项是 `value`(写进节点的值:文字、数字或 `true` / `false`)、`label` 和 `key`(Agent 用的词,小写字母、数字和 `_`;这一项写了 `key` 时必填);`default` 必填,是其中一个 `value`。`key`、`image` 同 `params`。`item` 是可选的:输入里放着逗号隔开的一串(每张图各一个用途)时,写第几项,从 1 数。1.0.5-261223-1-dev 起支持,更早的版本忽略它 |
| `prompt` | 否 | 接进 Agent 系统提示的话,最多 2000 字。`{slots}` 换成格子数,`{filled}` 换成放了几张 |
| `prompts` | 否 | 按眼前的参数换一段话:一组 `{ "when": …, "text": "…" }`,用第一条对上的,都对不上用 `prompt`。1.0.5-261223-1-dev 起支持 |

**几个版本的模型能用的功能不同时**,在 `params`、`choices`、`prompts` 的各项里写 `when`:键是这个节点的另一个输入(`files`、`params`、`choices`、`images` 里列出的),值是一种或一组写法,对上一种就算,写了几个键要都符合。`*` 代表任意一段,`!` 开头的是不能是它,不分大小写。`"when": { "adapter": "!*v1_*" }` 是文件名里带 `v1_` 的适配器不显示这一项。

- 用不上的 `choices` 出图时按 `default` 交给 ComfyUI,工作流里存着的不变,换回来时原来选的还在。工作流里没写、或写的不在 `options` 里的,同样按 `default`;接了线的不动。
- `choices` 按先后一项项定:一项的 `when` 看别的选项时,把被看的那项写在前面。

## 3. 插件程序

插件程序是一个**标准的 MCP 服务**(stdio 方式),用哪种语言、哪个 MCP SDK 都行。

- **启动**:Penna 启动时(或刚装好、刚打开时),在插件文件夹里运行 `command` + `args`,一直开着,Penna 关闭时结束它。意外退出时自动重启,连续失败 3 次就停下,在插件页上标出来。
- **运行环境**:Penna 不带 Python、Node 这类运行环境。`command` 找不到时,插件页上会提示缺什么。也可以把程序打包成 exe,写 `"command": "server/watermark.exe"`。
- **日志**:插件写到 stderr 的内容存进「文档\Penna\plugins\<id>\plugin.log」。stdout 是给 MCP 用的,别往里 print。
- **环境变量**:Penna 启动插件时给它这些:

| 变量 | 内容 |
|---|---|
| `PENNA_API_URL` | Penna 接口地址,见第 5 节 |
| `PENNA_TOKEN` | 这个插件专用的令牌,只能用它声明过的能力 |
| `PENNA_PLUGIN_DIR` | 插件文件夹 |
| `PENNA_DATA_DIR` | 给插件存自己数据的文件夹(「文档\Penna\plugins-data\<id>」,更新插件时不清) |
| `PENNA_LANG` | 界面语言:`zh` / `zh-Hant` / `en` / `ja` |
| `PENNA_SETTING_<KEY>` | 每个设置项的当前值(KEY 转成大写)。用户改了设置,Penna 会重启插件 |

### 插件程序提供的工具

- 普通工具:**Agent 能调**,和用户添加的 MCP 服务一样。名字和简介要写清楚做什么、什么时候用,模型靠它们决定调不调。需要权限 `agent.tools`。
- 以 `hook_` 开头的工具是**钩子**,Agent 看不到,只由 Penna 在固定的时刻调用,见第 4 节。
- 以 `ui_` 开头的工具给**按钮**用,Agent 也看不到,用户点了按钮才调用,见第 8 节。

## 4. 钩子

钩子就是插件程序里一个约定好名字的工具。Penna 到了那个时刻就调它,参数和返回值都是 JSON。返回值写在工具结果的文字里(或 `structuredContent`),返回 `{}` 表示不改。

装了好几个插件时,按安装先后一个接一个调,前一个的结果交给后一个。

| 钩子 | 权限 | 什么时候调 | 等多久 |
|---|---|---|---|
| `hook_comfy_before_queue` | `hook.beforeQueue` | 工作流交给 ComfyUI 之前 | 10 秒 |
| `hook_comfy_after_image` | `hook.afterImage` | 每张图(或视频)传回来之后、Penna 存盘之前 | 60 秒 |
| `hook_generate` | `image.backend` | 用户选了用这个插件出图时,代替 ComfyUI 出每一张 | 5 分钟(清单 `backend.wait` 可改) |
| `hook_backend_status` | `image.backend` | 右侧栏面板打开时、面板里改了设置(停手 0.8 秒)、用它出完一张、点刷新时;插件卡片上点「检测」时(任何插件都能提供) | 20 秒 |
| `hook_complete` | `prompt.complete` | 用户在成稿里打字时(停手 0.12 秒) | 2 秒 |

超时、出错或者返回的东西读不了,就当这个插件没改,出图照常进行,原因记在插件日志和那一单出图上。

### hook_comfy_before_queue

参数:

```json
{
  "workflow": { "3": { "class_type": "KSampler", "inputs": { "...": "..." } } },
  "prompt": "1girl, solo, ...",
  "flow": "Penna General WorkFlows",
  "server": "http://127.0.0.1:8188"
}
```

`workflow` 是 Penna 已经填好提示词、尺寸、LoRA 和随机种子的 API 格式工作流。

返回:`{ "workflow": { ... } }` 换成改过的整份工作流,或者 `{}` 不改。

### hook_comfy_after_image

参数:

```json
{
  "path": "C:\\Users\\...\\Temp\\penna-xxxx\\ComfyUI_00012_.png",
  "prompt": "1girl, solo, ...",
  "flow": "Penna General WorkFlows",
  "video": false
}
```

`path` 是传回的原文件,存在临时文件夹里。插件可以直接改它,也可以另存一份再把新路径交回。

返回:`{ "path": "新文件的路径" }`,或者 `{}`(没改,或已经在原文件上改好了)。

> 钩子里别调 `comfy_generate`:出图队列正在等这个钩子,会互相等住。

### hook_generate(出图后端)

插件替 Penna 出图(NovelAI 这类在线服务)。清单里写 `backend`:

```json
"permissions": ["image.backend"],
"backend": {
  "name": { "zh": "NovelAI", "en": "NovelAI" },
  "settings": ["token", "model", "size"],
  "folds": [
    { "label": { "zh": "采样", "en": "Sampling" }, "settings": ["steps", "sampler"] }
  ],
  "prompt": "每个人物单独一段,段首标注写成【角色·人物名】。"
}
```

- **令牌、账号、本机路径这类重要设置放在插件卡片里**(「设置 → 插件」里这个插件的卡片,点标题行的箭头展开),右侧栏面板只放出图时常调的参数。`secret` 类型的设置项一律不出现在面板里,写进 `backend` 也一样;面板里点名了的其余设置项不在卡片里重复。
- 程序在跑时,右侧栏 ComfyUI 图标下面多一个这个插件的图标,点开是它的面板:最上面是开关「用 NovelAI 出图」,下面是 `backend.settings` 点名的设置项(要是 `settings` 里有的),再下面是 `folds` 的每一块,默认收起。面板里选项画成一行带下拉,数字一行带小框。
- `prompt`(可选):选用这个插件出图时,接在 Agent 系统提示里的话,告诉 Agent 这个后端要怎么写成稿。
- `queue`(可选):写 `"own"` 时这个插件的出图排在**自己的一条队列**里,和 ComfyUI 的队列同时各出各的(在线排队、一张要等很久的服务用它,免得堵住 ComfyUI)。排队那一刻用的是它,之后换回 ComfyUI,排着的照旧交给它。不写就和 ComfyUI 共用一条。
- `emphasis`(可选):这个后端认哪种权重写法。写 `"nai"` 时,插件在跑期间成稿输入框按 NovelAI 的规则给字上底色:`{}` 一层乘 1.05、`[]` 一层除 1.05,`1.5::…::` 一段乘 1.5(可以是负数),加强是橙色、减弱和负数是蓝色、收尾的 `::` 是绿色,颜色越深离 1 越远;侧栏面板里这个插件的多行文字框也一样上色。要 Agent 用这套写法调权重,写进 `prompt`。不写就不上色。
- `wait`(可选):`hook_generate` 最多等几分钟,1 到 120,不写是 5。
- 用户停下正在出的那一张时,Penna 给插件发 MCP 的 `notifications/cancelled`(`requestId` 是那次 `hook_generate` 的请求编号),插件可以借此撤掉服务那边的单子。
- 开关打开后,Penna 的出图(Agent 出图,对外接口的 `comfy_generate` 和 `story_illustrate`)都改调这个钩子,一单一张,排队、进度条外的部分(存图、「出图」页签、档案库配图、`hook_comfy_after_image`)照常。选了它而程序没在跑时,那一单报错,不换回 ComfyUI。
- 开关打开后,工作台「最终提示词」、区域控制顶栏的「出图」左边多一个「插件名 出图」按钮;原来的「出图」照旧交给 ComfyUI。「系列出图」「出选中的图」点了先问用哪个出,页签右键菜单多一项「用 插件名 出图」。每一单用谁出在排进队列那一刻定好,重新生成时还交给它。
- 出好的原图存进「出图存到本地」的文件夹(和云端 ComfyUI 的原图同一处,「Penna_Image\系列名或日期_插件英文名」,如 `26_12_11_NovelAI`),插件数据文件夹里那份删掉;插件卡片上能关掉这一项。
- 在面板里改设置不重启程序:每次调钩子时把全部设置的眼前值放在参数 `settings` 里。

参数:

```json
{
  "prompt": "1girl, solo, ...",
  "width": 832,
  "height": 1216,
  "draft": "【画面】...\n【角色·Alice】1girl, ...",
  "settings": { "token": "…", "model": "nai-diffusion-4-5-full", "steps": 23 },
  "thumbs": { "C:\\…\\ref.png": "data:image/webp;base64,…" }
}
```

- `thumbs`:设置里每张图(`image` 项、`list` 里开着的图)的缩略图,长边 256 的 WebP data URL,键是原图路径。上传参考图时网站要一张小图的,直接用它。
- `width` / `height` 只在 Penna 定了尺寸时有(区域控制、漫画分镜按画板),没有就用插件自己的设置。
- `draft`:这条提示词是工作台某一页的成稿时,带分段标注的样子(〔译〕行去掉);插件可以按标注拆(NovelAI 拆角色提示词)。找不到对应的页时没有。
- 区域控制交来的 `prompt` 是布局 JSON(`summary.caption` 和 `items`,每块有 `label`(`object` / `character` / `text`)、`caption`、`bbox`,坐标以画布中心为原点、`[y_min, x_min, y_max, x_max]`)。

返回:`{ "images": ["出好的图的路径", ...] }`。做不成就让工具报错(`isError`),错误文字显示在那一单出图上。

### hook_backend_status(面板顶上的一行,可选)

出图插件提供这个工具时,右侧栏面板的开关下面多一行文字和一个刷新按钮,用来显示余额、按眼前的设置出一张大概花多少这类信息。参数是 `{ "settings": { ... } }`(全部设置的眼前值),返回 `{ "text": "Anlas 10,500 · Opus · 这张免费", "warn": false }`;`warn` 为真时这一行标红(余额不够这类)。工具报错时显示错误文字。

这一行画成一颗颗小标签,`text` 按「 · 」拆开,每段一颗。想给某一颗单独上色,另外返回 `items`:`[{ "text": "这张免费", "tone": "good" }, ...]`,`tone` 写 `good`(绿,免费这类)、`warn`(红,不够、不支持这类)或不写;有 `items` 时照它画,`text` 留给不认 `items` 的旧版本。

**下拉框的选项由插件交来**:模型这类要登录网站后才知道的,清单里的 `choice` 先写一个占位选项,再在返回里加 `choices`,键是设置项的 `key`,值是选项列表,每项 `{ "value": "存的值", "label": "显示的名字" }` 或直接一个字符串。面板(和插件卡片)里这一项照它列,没问到之前用清单里的。例:`"choices": { "model": [{ "value": "", "label": "NIBBLES Preview" }, { "value": "3", "label": "Nibiru 9EP" }] }`。

**预计时间**:返回里加 `eta`(秒),是用户眼前这一单大约还要多久(在线排队这类)。出图队列里正在出的那一单显示「预计还要约 N 分钟」,从问到那一刻往下减;插件出图时 Penna 每 30 秒问一次。不知道就不写。

插件卡片(「设置 → 插件」)展开后有「检测」按钮:立刻调一次 `hook_backend_status`,把结果画在按钮旁边,用来确认账号、令牌通不通。不是出图插件也能提供它,只用来给「检测」看(补全插件报数据下好没有这类)。

### hook_complete(补全,可选)

用户在工作台的成稿里打字时,Penna 把光标前最后一个逗号、换行之后的那一截(最多 48 个字,输入法正在拼字时不问)交给插件,插件给出候选,Penna 在光标下面弹一列。Tab 写入;用 ↑↓ 挑过之后 Enter 也写入(不然 Enter 照常换行);Esc 收起。装了好几个时按安装先后问,第一个给出东西的算数。

参数:`{ "text": "a girl with lo", "where": "draft", "settings": { ... } }`。`where` 现在总是 `draft`(成稿)。

返回:

```json
{
  "replace": 2,
  "items": [
    { "text": "long hair, ", "label": "long hair", "hint": "长发", "count": 5000000 }
  ],
  "note": "画师表下载中 40%"
}
```

- `replace`:换掉光标前几个字(上例换掉 `lo`)。
- `items`:候选,按给的顺序列。`text` 原样写进去(下划线、括号转义、逗号这类写法插件自己按设置处理);`label` 是列表里显示的名字(不写用 `text`),`hint` 是旁边灰字,`count` 是右边的数字(不写不显示)。
- `note`:列表最底下的一行灰字,没有候选时也显示(数据还在下载这类)。
- 不补就返回 `{}`。

## 5. Penna 接口

插件程序反过来请 Penna 做事,走的是 Penna 在本机开的一个 **MCP 接口(HTTP)**。外部 Agent 也用它,见第 9 节。

- 地址:`PENNA_API_URL`,形如 `http://127.0.0.1:47860/mcp`,只开在本机。
- 每个请求带请求头 `Authorization: Bearer <令牌>`。
- 不用先握手:直接 `POST` 一条 `tools/call` 就行,返回普通 JSON(不是 SSE)。用 MCP 客户端连也可以。

第一版的工具:

| 工具 | 权限 | 参数 | 返回 |
|---|---|---|---|
| `comfy_generate` | `comfy.generate` | `prompt`(必填)、`workflow`(工作流名字,不写用当前的)、`count`(张数,默认 1,最多 8)、`inline`(为真时连文件一起返回) | 出完才返回:`{ "images": ["路径", ...] }`,`inline` 时多一个 `"data": ["base64", ...]` |
| `story_illustrate` | `story.illustrate` | `text`(必填,一段故事,比如角色扮演的回复)、`context`(角色设定这类背景)、`ask`(剧情前用户自己发的话,Agent 先看它弄清用户想看什么)、`inline`(同上) | 把故事发进工作台的对话,Agent 照当前 Preset 在「SillyTavern」系列里新开一页写成稿,再用当前工作流出图;出完才返回:`{ "prompt": "...", "images": ["路径", ...] }` |
| `draft_get` | `draft.read` | 无 | 工作台眼前这页:`{ "series": "夏天", "page": 1, "draft": "成稿原文", "prompt": "最终提示词" }` |
| `draft_set` | `draft.write` | `draft`(整份成稿,分段格式同 Agent)、`note`(一句说明) | `{ "ok": true }` |

- `comfy_generate` 排进 Penna 的出图队列,和别的出图一样有进度、能取消,图显示在「出图」页签里。写了 `workflow` 时先换成那个工作流(和 Agent 换工作流一样,侧栏里也跟着换)。
- `draft_set` 不直接改成稿,而是变成「待确认改动」,用户点采纳才生效,和 Agent 改稿一样。

Python 调用的例子(只用标准库):

```python
import json, os, urllib.request

def penna(tool, args):
    body = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
            "params": {"name": tool, "arguments": args}}
    req = urllib.request.Request(
        os.environ["PENNA_API_URL"], data=json.dumps(body).encode(),
        headers={"Authorization": "Bearer " + os.environ["PENNA_TOKEN"],
                 "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=600) as r:
        return json.load(r)["result"]["structuredContent"]

images = penna("comfy_generate", {"prompt": "1girl, solo, smile", "count": 2})["images"]
```

## 6. 权限与安全

| 权限 | 能做什么 |
|---|---|
| `agent.tools` | 插件的普通工具让 Agent 调 |
| `hook.beforeQueue` | 出图前改工作流 |
| `hook.afterImage` | 出图后改图 |
| `comfy.generate` | 请 Penna 出图 |
| `image.backend` | 替 Penna 出图(用户在右侧栏选用) |
| `prompt.complete` | 成稿里打字时给出补全(`hook_complete`) |
| `story.illustrate` | 请 Penna 的 Agent 给一段故事配图(对话、成稿留在 Penna 里) |
| `draft.read` | 读工作台的成稿 |
| `draft.write` | 提交待确认改动 |

- 没声明的权限,Penna 不给:令牌调不了对应的工具,钩子也不会被调用。
- **安装带程序的插件时**,Penna 弹一次确认框,写明:这个插件会在本机运行程序,和用户本人一样能读写文件、联网;只装信得过的来源。框里列出它要的权限。只带内容的插件不弹。
- 更新后权限变多了,再弹一次。
- 权限只管插件能找 Penna 做什么。插件程序本身在系统里能做的事,Penna 管不了,所以才要安装前提醒。

## 7. 设置项

`settings` 里每一项,Penna 在插件页这个插件的卡片里画成对应的控件:

| type | 控件 | 额外字段 |
|---|---|---|
| `string` | 输入框 | `multiline`(可选) |
| `number` | 数字框 | `min` / `max`(可选) |
| `bool` | 开关 | |
| `choice` | 下拉 | `options`(必填);`optionLabels`(可选):选项显示出来的名字,按语言各写一组、和 `options` 一一对应,如 `{ "zh": ["角色", "风格"], "en": ["Character", "Style"] }`,没写的语言用 `zh` 那组。存的值、交给插件的仍是 `options` 里的那一项 |
| `secret` | 打码的输入框 | 令牌、Key 这类;存进 Penna 加密的 `keys.dat`,不写进 `config.json`;只显示在插件卡片里 |
| `image` | 选一张本机的图 | 值是文件路径。点按钮选,也可以把图拖到这一行上、或鼠标在这一行上时按 Ctrl+V 粘贴;粘贴进来的图(截图这类)存成插件数据文件夹 `pasted/` 下的 PNG |
| `position` | 「AI 决定」或 5×5 格子 | 值是 `auto` 或 `A1`–`E5`(列 A–E 从左到右,行 1–5 从上到下) |
| `list` | 可增删的一组小卡片 | `fields`(必填,每一项里的字段,不能再套 `list`)、`toggle`(可选,每张卡片标题行带一个启用开关,关掉的项写着 `"_on": false`,插件跳过它);值是数组,每一项是对象,带一个 `_id` 供 Penna 认它,插件不用管。`fields` 里有 `image` 时,把几张图拖到这个列表上、或按 Ctrl+V 粘贴,每张图各加一项 |

每一项(包括 `list` 的 `fields` 里的)可以写 `when`,只在别的设置项取某些值时才显示,用来把只有某个模型才有的参数收起来:`"when": { "model": ["V5 Full", "V5 Curated"] }`。键是 `settings` 里另一项的 `key`,值是一个值或一组值(照交给插件的文字形式比:`bool` 是 `true` / `false`);写了几个键要都符合。藏起来的项值照旧存着、照旧交给插件,插件自己按模型决定用不用。面板里一个折叠块的项眼前都不显示时,整块不画。

`label` 照 Penna 界面文案的要求写短。值存在 Penna 的设置里,通过环境变量 `PENNA_SETTING_<KEY>` 交给插件程序:`bool` 是 `true` / `false`,`number` 是数字的文字,`choice` 是选中的那一项,`list` 是 JSON。

## 8. 界面上的按钮

插件不画界面,只在清单的 `ui` 里声明「在哪放一个按钮、点了调哪个工具」,Penna 用自己的部件画出来,深浅色和界面风格跟着 Penna 走。

```json
"ui": [
  { "id": "upscale", "where": "image.menu", "label": "高清放大",
    "tool": "ui_upscale",
    "form": [ { "key": "scale", "label": "倍数", "type": "choice",
                "options": ["2", "4"], "default": "2" } ] }
]
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `id` | 是 | 这个插件里不重复 |
| `where` | 是 | 放在哪,见下表 |
| `label` | 是 | 按钮上的字。可以是一个字符串,也可以按语言写:`{ "zh": "…", "zh-Hant": "…", "en": "…", "ja": "…" }`,缺的语言用 `zh` |
| `tool` | 是 | 点了调插件程序里的哪个工具,名字以 `ui_` 开头 |
| `form` | 否 | 点了先弹一个小表单,字段写法同第 7 节的设置项。Penna 记着上次填的值 |

### 放在哪

| `where` | 位置 | 工具收到的参数 |
|---|---|---|
| `image.menu` | 看大图时的右键菜单(对话、「出图」页签、档案库里的图点开都是它),插件的项排在菜单最后 | `path`(图片文件)、`video` |
| `comfy.panel` | ComfyUI 侧栏最下面的「插件」一栏,每个按钮一行 | `flow`(当前工作流的名字)、`server`(当前 ComfyUI 地址) |
| `prompt.card` | 「最终提示词」卡片上的「插件」菜单 | `series`、`page`、`prompt`(最终提示词)、`draft`(成稿原文) |
| `backend.panel` | 出图插件在右侧栏的面板里,状态那一行下面(只显示这个插件自己的按钮) | 无 |

有 `form` 时,填的值放在参数 `form` 里,例如 `{ "path": "…", "form": { "scale": "2" } }`。

### 显示结果

工具的返回值(JSON)决定显示什么,几项都可以没有:

```json
{
  "message": "放大完成",
  "text": "一段可以复制的文字",
  "images": ["C:\\…\\upscaled.png"]
}
```

- `message`:一句话,显示在结果卡片顶上。
- `text`:显示在卡片里,带「复制」按钮。
- `images`:显示在卡片里,点开是 Penna 的大图(能复制、附到输入框、在文件夹中显示)。
- 结果显示在一个小窗口里,三个位置都一样。
- 跑的时候显示转圈和「取消」,点取消 Penna 给插件发 MCP 的 `notifications/cancelled`。最多等 10 分钟。
- 工具报错(结果的 `isError` 为真)时,卡片上显示它给的错误文字(截到 300 字)。
- 想改成稿,在工具里调 `draft_set`(要 `draft.write` 权限),同样变成待确认改动;想出图,调 `comfy_generate`。

### 画廊窗口(`"view": "gallery"`)

按钮写 `"view": "gallery"` 时,点了打开一个画廊窗口(翻在线服务的作品这类),内容全由这个工具交来:

- 列一页:参数 `{ "tab": "页签", "filters": { "筛选的 key": "选中的值" }, "cursor": "下一页的游标或 null" }`(第一次 `tab` 是空的)。返回:

```json
{
  "tabs": [{ "value": "all", "label": "全部分享" }],
  "filters": [{ "key": "sort", "options": [{ "value": "latest", "label": "最新发布" }] }],
  "items": [{ "id": "g1", "thumb": "C:\\…\\g1.webp", "title": "标题", "subtitle": "作者 · 时间",
              "badge": "R18", "blur": true, "prompt": "1girl, …" }],
  "next": "下一页的游标,没有了写 null"
}
```

  `thumb` 是插件下载好的本机文件。`blur` 为真的先糊着,点一下才显示(照服务自己的偏好设置定);`badge` 画在左上角;有 `prompt` 的卡片带「复制提示词」。往下滚到底时用 `next` 要下一页;换页签、换筛选从头列。
- 点开一张:参数 `{ "open": "g1" }`,返回 `{ "image": "大图的本机路径" }`,Penna 用自己的大图查看器打开。
- 按钮的工具收不到设置的眼前值,要登录就用环境变量 `PENNA_SETTING_<KEY>`。

## 9. 对外接口(给外部 Agent 用)

「设置 → MCP」里的「对外接口」默认关,和「插件」开不开无关。打开后,本机别的程序(DeepSeek Harness、Claude Code 这类 Agent)可以连第 5 节那个地址,用 Penna 出图、读写成稿。

- 页面上显示地址和令牌,能一键复制,能重新生成令牌(旧的立即失效)。端口默认 47860,可以改。
- 对外的令牌能用第 5 节全部工具。
- 有带程序的插件在跑时,这个地址也开着(插件要用),但只认插件自己的令牌;对外接口打开后才认对外的那把。
- 只监听 `127.0.0.1`,同一网络里的别的电脑连不上。
- 浏览器里的网页也能调,但只限开在本机的网页(`http://127.0.0.1`、`localhost`、`[::1]`,端口不限),比如 SillyTavern;Penna 回答跨域预检(`OPTIONS`)。别的网站发来的请求一律拒绝。SillyTavern 的扩展在 [https://github.com/storyAura/SillyTavern-Penna](https://github.com/storyAura/SillyTavern-Penna)。
- **配对**:不想让用户复制令牌时,`POST /pair`(和 `/mcp` 同一个端口,不带令牌),正文 `{"name": "SillyTavern"}`。Penna 把窗口提到最前、弹框问用户;对外接口开着且用户点了「允许」,回 `{"token": "..."}`,否则回 403。同时只问一个。
- 在外部 Agent 的 MCP 设置里加一个 HTTP 服务:地址填上面的地址,请求头加 `Authorization: Bearer <令牌>`。具体写法看那个 Agent 的文档。

## 10. 安装、卸载、更新

- **安装**:在「设置 → 插件」把 zip 拖进这一页,或点「安装插件」选文件。
- **从文件夹安装**:点「从文件夹安装」选插件的文件夹(最外层有 `plugin.json`),或把文件夹拖进来。复制一份装进去,和装 zip 一样;`.git`、`__pycache__`、`plugin.log` 不带。写插件时改完再装一次就是更新。先校验清单和路径,再弹安全提醒(带程序时),确认后解到「文档\Penna\plugins\<id>\」,附带的 Skill、Preset、工作流加进各自的列表。
- **从 GitHub 安装**:点「从 GitHub 安装」填地址。认两种:
  - 仓库 `https://github.com/作者/仓库`:装最新 Release 里的第一个 `.zip`,版本按 Release 的标签(`v1.2.0` 算 `1.2.0`);仓库没有 Release 时,用默认分支的代码。
  - 仓库里的一个文件夹 `https://github.com/作者/仓库/tree/分支/路径`:版本按那个文件夹里 `plugin.json` 的 `version`,装那个分支的代码里的这个文件夹。
  装前同样核对、同样弹安全提醒。装好后记着这个地址。
- **检查更新**:从 GitHub 装的插件,卡片上有「检查更新」,顶上有「检查全部更新」;查到更新的版本时卡片上出现「更新到 x.y.z」,点了照上面的方式重新装(权限变多时再弹提醒)。换成用本地 zip 装就不再检查。
- **关掉**:插件程序停掉,钩子和工具不再生效,附带的内容留着。
- **卸载**:删掉插件文件夹和它带进来的内容,`plugins-data` 里插件自己的数据一并删除(确认框里写明)。
- **更新**:装同一个 `id` 的 zip(`version` 写新的),覆盖程序和内容,保留设置和 `plugins-data`。
- **导出**:把装着的插件重新打成 zip,方便发给别人。

## 11. 插件市场

- 「设置 → 插件」的「插件市场」页签读插件目录仓库 [storyAura/Penna-Plugin](https://github.com/storyAura/Penna-Plugin) 的 `index.json`,列出每个插件的名字、作者、介绍和原仓库链接;点「安装」照「从 GitHub 安装」那条路装(同样核对、同样弹安全提醒),已装的显示版本,查到新版时显示「更新到 x.y.z」。
- 插件作者把插件放在自己的 GitHub 仓库,用 Release 发 zip(也可以不发 Release,装默认分支)。
- 登记:Fork 目录仓库,在 `index.json` 的 `plugins` 末尾加一项,两份 README 的插件表各加一行,提 PR:

```json
{
  "id": "watermark",
  "name": { "zh": "出图加水印", "en": "Watermark" },
  "author": "your-github-name",
  "repo": "https://github.com/your-github-name/penna-watermark",
  "description": {
    "zh": "出图后在右下角加一行文字水印",
    "en": "Adds a text watermark to the bottom-right corner"
  },
  "program": true
}
```

- `id` 和插件 `plugin.json` 里的相同;`program` 是插件带不带程序。目录里不记版本号,更新只要在原仓库发新的 Release。
- PR 上有自动检查(`tools/check_index.py`):字段齐不齐、`id` 撞没撞、仓库地址是不是 GitHub、README 的表里有没有它。

## 12. 完整例子:出图加水印

这个插件做两件事:出图后自动加水印(钩子),以及图片右键菜单里「加水印」,先填文字再加(按钮)。`plugin.json` 见第 2 节。`server/main.py`(要装 `mcp`(2.x)和 `pillow`):

```python
import json, os
from mcp.server.mcpserver import MCPServer
from PIL import Image, ImageDraw, ImageFont

mcp = MCPServer("watermark")

def setting(key, default):
    return os.environ.get("PENNA_SETTING_" + key.upper(), default)

# 系统里的中文字体;都没有时用 Pillow 自带的(只有英文)。
FONTS = [
    "C:/Windows/Fonts/msyh.ttc",
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
    "/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc",
]


def font(size: int):
    for f in FONTS:
        if os.path.exists(f):
            return ImageFont.truetype(f, size)
    return ImageFont.load_default(size)


def stamp(src: str, dst: str, text: str) -> None:
    img = Image.open(src).convert("RGB")
    size = int(float(setting("size", "32")))
    face = font(size)
    draw = ImageDraw.Draw(img)
    w, h = draw.textbbox((0, 0), text, font=face)[2:]
    pad = size // 2
    corner = setting("corner", "右下")
    x = img.width - w - pad if "右" in corner else pad
    y = img.height - h - pad if "下" in corner else pad
    draw.text((x, y), text, font=face, fill=(255, 255, 255))
    img.save(dst)

@mcp.tool()
def hook_comfy_after_image(path: str, prompt: str = "", flow: str = "",
                           video: bool = False) -> str:
    """出图后加水印。Penna 调用,Agent 看不到。"""
    if not video and setting("enabled", "true") == "true":
        stamp(path, path, setting("text", "Penna"))
    return "{}"

@mcp.tool()
def ui_add_watermark(path: str, form: dict, prompt: str = "",
                     video: bool = False) -> str:
    """图片右键菜单的「加水印」。另存一份,原图不动。"""
    if video:
        return json.dumps({"message": "视频不支持"})
    root, _ = os.path.splitext(path)
    out = root + "-watermark.png"
    stamp(path, out, form.get("text") or "Penna")
    return json.dumps({"message": "已加水印", "images": [out]})

mcp.run()
```
