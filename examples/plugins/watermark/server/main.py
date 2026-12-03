# Penna 示例插件:出图加水印(规范见 docs/plugin-spec.md)。
# 需要:pip install -r requirements.txt
import json
import os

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
    draw.text((x, y), text, font=face, fill=(255, 255, 255),
              stroke_width=max(1, size // 16), stroke_fill=(0, 0, 0))
    img.save(dst)


@mcp.tool()
def hook_comfy_after_image(path: str, prompt: str = "", flow: str = "",
                           video: bool = False) -> str:
    """出图后加水印。Penna 调用,Agent 看不到。"""
    if not video and setting("enabled", "true") == "true":
        # 另存成 PNG 交回(原文件可能是 WebP、JPG)。
        out = os.path.splitext(path)[0] + "-wm.png"
        stamp(path, out, setting("text", "Penna"))
        return json.dumps({"path": out})
    return "{}"


@mcp.tool()
def ui_add_watermark(path: str, form: dict, video: bool = False) -> str:
    """图片右键菜单的「加水印」。另存一份,原图不动。"""
    if video:
        return json.dumps({"message": "视频不支持"})
    out = os.path.splitext(path)[0] + "-watermark.png"
    stamp(path, out, form.get("text") or "Penna")
    return json.dumps({"message": "已加水印", "images": [out]})


if __name__ == "__main__":
    mcp.run()
