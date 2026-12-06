# 丝袜纹理(Penna 插件)

ComfyUI 出的图传回 Penna 后,自动给丝袜加上织物纹理。纹理由 [silvermoong/stocking-texture-tool](https://github.com/silvermoong/stocking-texture-tool)(MIT)渲染,插件负责自动找出丝袜、画走向线。

## 安装

1. 按丝袜纹理工具的 README 安装它(运行 `install.bat`)。
2. Penna「设置 → 实验性功能」打开「插件」,安装 `stocking-texture.zip`。
3. 在插件设置里填丝袜纹理工具的文件夹,例如 `D:\stocking-texture-tool`。

第一次处理时会下载 CLIPSeg 模型(约 600 MB,来自 Hugging Face,连不上时换 hf-mirror.com)。

## 用法

- **出图后自动加**:提示词里有 pantyhose、stockings、thighhighs、丝袜这类词时自动处理,结果存成 `原名-stocking.png`。
- **大图右键「加丝袜纹理」**:选一个样式,另存一份。
- **大图右键「在丝袜纹理工具中打开」**:用工具自己的界面手动涂部位、画走向线。自动找的范围不准(比如长筒袜上方露出的皮肤也带上了纹理)时用它。

每次启动后第一张图要加载模型,约 20 秒(显卡);之后每张 1 秒左右。

## 设置

| 设置 | 说明 |
|---|---|
| 丝袜纹理工具文件夹 | 工具的安装位置 |
| 出图后自动加 | 关掉后只在右键菜单里用 |
| 样式 | 细线、针织、线圈、斜单线、加濑风、油光 |
| 工具里的预设 | 填丝袜纹理工具里存的预设名,按预设渲染(优先于样式) |
| 亮点 | 纱线反光的亮点 |

## 自检

```
<工具文件夹>\.venv\Scripts\python.exe server\auto.py <工具文件夹>
```

用一条假腿检查走向线和渲染,不用模型。
