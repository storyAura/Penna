# Penna × SillyTavern

[English](#english)

SillyTavern 扩展:把最新一条角色回复交给 Penna。Penna 把它发进工作台的对话,Agent 照当前的 Preset 在「SillyTavern」系列里新开一页写成稿,再用当前的工作流出图;图片作为一条消息回到 SillyTavern 的聊天里。对话、成稿和图都留在 Penna 里。

## 安装

1. Penna:「设置 → 实验性功能」打开「插件」,再打开「对外接口」。
2. SillyTavern:把整个 `penna` 文件夹复制到 SillyTavern 的 `data/default-user/extensions/` 里(或 `public/scripts/extensions/third-party/`),刷新页面。
3. SillyTavern「扩展」面板的 Penna 一栏点「连接 Penna」,到 Penna 窗口里点「允许」,令牌自动填好并保存。

在 SillyTavern 1.18.0 上测试通过。SillyTavern 和 Penna 要在同一台电脑上,用 `http://127.0.0.1` 或 `http://localhost` 打开。

## 使用

魔杖菜单里的「生成图片」(画笔)是 SillyTavern 自带的生图扩展,和 Penna 无关。

- 魔杖菜单 →「Penna 出图」:画最新一条角色回复。
- 消息右上角「…」里的羽毛笔:画这一条。
- `/penna`:同上;`/penna 一段文字`:画这段文字。命令返回 Penna 写的提示词。

图片消息不进发给模型的上下文。出图进度、出过的图也在 Penna 的「出图」页签里。

---

## English

A SillyTavern extension: the latest character reply goes to Penna, which sends it into the workspace chat. The Agent writes a draft with the current Preset on a new page of the **SillyTavern** series, the current workflow generates the image, and the image comes back as a message in the SillyTavern chat. The conversation, the draft and the image all stay in Penna.

### Setup

1. Penna: in **Settings → Experimental**, switch on **Plugins**, then **External API**.
2. SillyTavern: copy the whole `penna` folder into SillyTavern's `data/default-user/extensions/` (or `public/scripts/extensions/third-party/`) and reload the page.
3. In the Penna section of SillyTavern's **Extensions** panel, click **Connect to Penna**, then **Allow** in the Penna window. The token is filled in and saved.

Tested with SillyTavern 1.18.0. SillyTavern must run on the same PC as Penna and be opened at `http://127.0.0.1` or `http://localhost`.

### Usage

**Generate Image** (the paintbrush) belongs to SillyTavern's built-in image generation extension, not Penna.

- Wand menu → **Penna image**: illustrate the latest character reply.
- The feather in a message's **…** menu: illustrate that message.
- `/penna`: same; `/penna some text`: illustrate that text. The command returns the prompt Penna wrote.

Image messages stay out of the context sent to the model. Progress and results also show in Penna's **Generate** tab.
