#!/usr/bin/env python3
"""Compose 2880x1800 App Store screenshots for ResSwitch.

Sources are the real UI captures in docs/images (2x retina). The App Store
build hides the "Clean Up Stale Display Data…" entry, so menu.png matches the
submitted build exactly.

Translucent shapes are drawn on a separate layer and alpha-composited:
ImageDraw on an RGBA canvas overwrites alpha instead of blending, which turns
"10% white" into an opaque white box.

    python3 tools/appstore/make-shots.py
"""

from PIL import Image, ImageDraw, ImageFilter, ImageFont
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "docs", "appstore")
W, H = 2880, 1800

CN = "/System/Library/Fonts/Hiragino Sans GB.ttc"
SF = "/System/Library/Fonts/SFNS.ttf"

INK = (245, 249, 255, 255)
DIM = (156, 174, 196, 255)
FAINT = (104, 122, 146, 255)
ACCENT = (96, 165, 250)
VIOLET = (167, 139, 250)
ORANGE = (240, 162, 75)
GREEN = (52, 211, 153)
CYAN = (56, 189, 248)


def cn(size, weight="w6"):
    return ImageFont.truetype(CN, size, index=2 if weight == "w6" else 0)


def sf(size):
    return ImageFont.truetype(SF, size)


def background():
    top, bottom = (6, 10, 18), (12, 20, 33)
    strip = Image.new("RGB", (1, H))
    for y in range(H):
        t = y / (H - 1)
        strip.putpixel((0, y), tuple(round(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    bg = strip.resize((W, H)).convert("RGBA")

    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    g = ImageDraw.Draw(glow)
    g.ellipse([W - 1350, -780, W + 250, 820], fill=(37, 99, 235, 58))
    g.ellipse([-620, H - 980, 620, H + 220], fill=(124, 58, 237, 40))
    bg.alpha_composite(glow.filter(ImageFilter.GaussianBlur(230)))

    dots = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(dots)
    for x in range(80, W, 96):
        for y in range(80, H, 96):
            d.ellipse([x - 2, y - 2, x + 2, y + 2], fill=(255, 255, 255, 11))
    bg.alpha_composite(dots)
    return bg


def glass(canvas, box, radius=36, fill=(255, 255, 255, 13), outline=None, width=2):
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    ld.rounded_rectangle(box, radius=radius, fill=fill, outline=outline, width=width)
    canvas.alpha_composite(layer)


def place(canvas, img, xy, blur=70, opacity=170, glow=None):
    if glow:
        pad = 500
        halo = Image.new("RGBA", (img.width + pad * 2, img.height + pad * 2), (0, 0, 0, 0))
        hd = ImageDraw.Draw(halo)
        hd.ellipse(
            [pad, pad, pad + img.width, pad + img.height],
            fill=glow + (52,),
        )
        halo = halo.filter(ImageFilter.GaussianBlur(190))
        canvas.alpha_composite(halo, (xy[0] - pad, xy[1] - pad))

    alpha = img.getchannel("A").filter(ImageFilter.GaussianBlur(blur))
    tint = Image.new("RGBA", img.size, (2, 5, 12, 255))
    tint.putalpha(alpha.point(lambda v: v * opacity // 255))
    shadow = Image.new("RGBA", (img.width + 300, img.height + 300), (0, 0, 0, 0))
    shadow.alpha_composite(tint, (150, 150 + 26))
    canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(blur)), (xy[0] - 150, xy[1] - 150))
    canvas.alpha_composite(img, xy)


def round_corners(img, radius):
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, img.width - 1, img.height - 1], radius=radius, fill=255
    )
    out = img.copy()
    out.putalpha(Image.composite(img.getchannel("A"), Image.new("L", img.size, 0), mask))
    return out


def draw_text(d, xy, s, font, fill, anchor="la", spacing=0):
    d.text(xy, s, font=font, fill=fill, anchor=anchor, spacing=spacing)


def brand(canvas, subtitle):
    icon = Image.open(os.path.join(ROOT, "Resources", "AppIcon-1024.png")).convert("RGBA")
    icon = icon.resize((128, 128), Image.LANCZOS)
    canvas.alpha_composite(icon, (142, 122))
    d = ImageDraw.Draw(canvas)
    draw_text(d, (300, 146), "ResSwitch", cn(54, "w6"), INK)
    draw_text(d, (302, 210), subtitle, cn(29, "w3"), FAINT)


def footer(canvas, s):
    d = ImageDraw.Draw(canvas)
    draw_text(d, (144, H - 116), s, cn(27, "w3"), (92, 109, 132, 255))


def headline(canvas, lines, y=336):
    d = ImageDraw.Draw(canvas)
    for i, (s, color, size) in enumerate(lines):
        rgba = color if len(color) == 4 else color + (255,)
        draw_text(d, (142, y + i * (size + 26)), s, cn(size, "w6"), rgba)


def bullets(canvas, rows, y, label=38, detail=29, step=186, detail_gap=16):
    d = ImageDraw.Draw(canvas)
    for dot, head, sub in rows:
        d.ellipse([144, y + 14, 144 + 17, y + 31], fill=dot + (255,))
        draw_text(d, (188, y), head, cn(label, "w6"), INK)
        if sub:
            draw_text(d, (188, y + label + detail_gap), sub, cn(detail, "w3"), DIM)
        y += step


def load_menu(scale):
    img = Image.open(os.path.join(ROOT, "docs", "images", "menu.png")).convert("RGBA")
    return img.resize((round(img.width * scale), round(img.height * scale)), Image.LANCZOS)


def load_dialog(scale):
    img = Image.open(os.path.join(ROOT, "docs", "images", "custom-resolution.png")).convert("RGBA")
    img = img.resize((round(img.width * scale), round(img.height * scale)), Image.LANCZOS)
    return round_corners(img, round(11 * 2 * scale))


def shot_menu(bg):
    c = bg.copy()
    brand(c, "菜单栏里的虚拟显示器")
    headline(c, [("点一下，", INK, 100), ("就多一块屏幕", ACCENT, 100)], y=352)
    d = ImageDraw.Draw(c)
    draw_text(d, (144, 660), "1080p / 2K / 4K / 5K / 带鱼屏，随时切换", cn(38, "w3"), DIM)

    bullets(
        c,
        [
            (ORANGE, "5 个内置预设，固定推荐模式", "4K / 5K 直接 HiDPI，不用再去系统设置里调"),
            (VIOLET, "任意命名自定义分辨率", "1024×720 – 7680×4320，可勾选 HiDPI 2×"),
            (GREEN, "退出即释放，不动物理屏", "只增加一块虚拟屏，不改系统设置、不关闭物理屏"),
            (CYAN, "远程工具里直接可见", "显示器列表中显示 ResSwitch · 4K / 5K"),
        ],
        y=880,
        step=182,
    )

    menu = load_menu(1.62)
    place(c, menu, (W - menu.width - 176, 352), glow=ACCENT, opacity=185)
    footer(c, "macOS 13+  ·  Apple 芯片  ·  不联网，不收集数据")
    return c


def shot_dialog(bg):
    c = bg.copy()
    brand(c, "自定义分辨率")
    headline(c, [("你需要的尺寸，", INK, 92), ("都可以存下来", VIOLET, 92)], y=352)
    d = ImageDraw.Draw(c)
    draw_text(d, (144, 640), "名称、客户端像素、HiDPI 三个字段，存进菜单。", cn(36, "w3"), DIM)

    bullets(
        c,
        [
            (ACCENT, "点击即应用，可编辑可删除", "每个条目记住自己的 1× / 2× 模式"),
            (ORANGE, "精确到像素的 HiDPI", "像素给远程端，逻辑尺寸给桌面"),
            (GREEN, "保存后立即生效", "重启 App 后条目仍在"),
        ],
        y=830,
        label=36,
        detail=28,
        step=190,
    )

    shot = load_dialog(1.34)
    place(c, shot, (W - shot.width - 170, 372), glow=VIOLET, opacity=175)
    footer(c, "例如 15 英寸 MacBook Pro：2880×1800 + HiDPI → 看起来是 1440×900")
    return c


def shot_hidpi(bg):
    c = bg.copy()
    brand(c, "4K / 5K 固定 HiDPI")
    headline(c, [("像素给远程端，", INK, 88), ("大小留给桌面", ORANGE, 88)], y=330)
    d = ImageDraw.Draw(c)
    draw_text(d, (144, 600), "同一块虚拟屏，两种描述方式。", cn(34, "w3"), DIM)

    def panel(x, title, sub, big, note, bottom, color):
        box = [x, 740, x + 800, 1390]
        glass(c, box, radius=38, fill=(255, 255, 255, 14), outline=color + (120,))
        dd = ImageDraw.Draw(c)
        draw_text(dd, (x + 48, 812), title, cn(42, "w6"), color + (255,))
        draw_text(dd, (x + 48, 872), sub, cn(27, "w3"), DIM)
        draw_text(dd, (x + 48, 1000), big, sf(70), INK)
        draw_text(dd, (x + 48, 1112), note, cn(28, "w3"), DIM)
        draw_text(dd, (x + 48, 1288), bottom, cn(26, "w3"), FAINT)

    panel(144, "1×", "逻辑尺寸 = 像素尺寸", "2880×1800 pt",
          "UI 按 2880 个点排布，字与菜单小一半",
          "远程端收到 2880×1800 像素", ACCENT)
    panel(984, "HiDPI 2×", "逻辑尺寸 = 像素 ÷ 2", "1440×900 pt",
          "UI 正常大小，画面仍是 2880×1800 像素",
          "远程端收到 2880×1800 像素", ORANGE)

    menu = load_menu(1.02)
    place(c, menu, (W - menu.width - 150, 690), glow=ORANGE, opacity=155)
    footer(c, "像素决定清晰度，逻辑尺寸决定界面大小：远程 1:1，桌面不缩小")
    return c


def shot_privacy(bg):
    c = bg.copy()
    brand(c, "轻、原生、本地")
    headline(c, [("没有账号，", INK, 96), ("没有网络请求", GREEN, 96)], y=350)
    d = ImageDraw.Draw(c)
    draw_text(d, (144, 664), "所有显示配置都在本机完成，不采集、不上传任何信息。", cn(35, "w3"), DIM)

    bullets(
        c,
        [
            (ACCENT, "原生 Swift + AppKit", "零第三方依赖，包体不到 1 MB"),
            (ORANGE, "只在需要时创建", "启动不建屏，点预设才创建；退出自动释放"),
            (GREEN, "唯一屏保护", "虚拟屏是唯一在线屏时，关闭与退出都会先确认"),
        ],
        y=860,
        step=200,
    )

    icon = Image.open(os.path.join(ROOT, "Resources", "AppIcon-1024.png")).convert("RGBA")
    icon = icon.resize((600, 600), Image.LANCZOS)
    place(c, icon, (W - 760, 620), blur=110, opacity=210, glow=VIOLET)
    footer(c, "macOS 13+  ·  Apple 芯片  ·  开源地址见技术支持网址")
    return c


def main():
    os.makedirs(OUT, exist_ok=True)
    bg = background()
    shots = {
        "01-menu.png": shot_menu(bg),
        "02-custom-resolution.png": shot_dialog(bg),
        "03-hidpi.png": shot_hidpi(bg),
        "04-local-first.png": shot_privacy(bg),
    }
    for name, img in shots.items():
        path = os.path.join(OUT, name)
        img.convert("RGB").save(path, "PNG", optimize=True)
        print(path, img.size)


if __name__ == "__main__":
    main()
