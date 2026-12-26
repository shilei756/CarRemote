#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""CarRemote 车皮贴图生成器（1024x512，box-project UV）。

背景：
- 云端 bundle.min.js 的 setWrap() 把贴图直接作为 material.map 使用
  （material.color 置 #ffffff），所以贴图本身必须好看、颜色准确。
- computeWrapUV() 用包围盒投影生成 UV：x = 车身长度方向，y = 车身竖直方向。
  因此只做「各向同性 / 纵向柔和」的渐变与反射带，避免会因方向出错的花纹。
- 云端贴图纹理 wrapS/wrapT 为 ClampToEdge，不能平铺，所以金属颗粒
  只能做成低频「云母闪感」；高频随机噪点会让 PNG 体积翻倍且手机屏上看不出。

输出目录：
- 默认 `wraps/tex/`（仓库在线目录，内容寻址文件名 `online_<名称>_v<n>.png`）——
  配合 wraps/catalog.json 上架，用户在 App 内刷新即可看到，**不需要重新出包**。
  改色时把版本号 +1 并换文件名，永远不会命中 CDN 的旧缓存。
- `--builtin` 输出到 `CarRemote/Resources/Wraps/`，随安装包内置（离线可用）。

用法：
    python3 scripts/gen_wraps.py             # 生成到 wraps/tex/（在线上架用）
    python3 scripts/gen_wraps.py --builtin   # 生成到 App 包内（内置款）
新增车皮：改下面 make_paint(...) 调用即可；
  · 想免出包 → 贴图放 wraps/tex/ + 在 wraps/catalog.json 加一条 online_ 条目
    （id 必须以 online_ 开头，path 指向 tex 下的内容寻址文件）；
  · 想内置离线 → 用 --builtin 生成并加入 CarWrapStyle.trendy。
"""
import os
import sys
import numpy as np
from PIL import Image

W, H = 1024, 512
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "wraps", "tex")
BUILTIN_OUT = os.path.join(ROOT, "CarRemote", "Resources", "Wraps")

if "--builtin" in sys.argv:
    OUT = BUILTIN_OUT


def hexc(s):
    s = s.lstrip("#")
    return np.array([int(s[i:i + 2], 16) for i in (0, 2, 4)], dtype="float32")


def smooth_noise(h, w, cells, seed):
    """低频平滑噪声（云母感），entropy 低 → PNG 体积友好。"""
    rs = np.random.RandomState(seed)
    small = rs.rand(cells, cells)
    im = Image.fromarray((small * 255).astype("uint8")).resize((w, h), Image.BICUBIC)
    return np.asarray(im).astype("float32") / 255.0


def make_paint(out_name, c_dark, c_light, c_hi, seed,
               sheen=0.22, sheen_pos=0.46, sheen_w=0.055,
               bands=(1.0, 0.55, 0.28), vignette=0.16,
               m1=0.0, m2=0.0, warm=0.0, version=1):
    """c_dark 暗部 / c_light 亮部 / c_hi 腰线高光。

    在线目录使用内容寻址文件名 online_<name>_v<n>.png：
    改色时把 version +1 并同步更新 wraps/catalog.json 的 path / version 字段。

    1.28.4：默认 m1/m2 = 0，即**纯色漆面**（不叠加任何噪声）。
    之前用低频「云母闪感」噪声，在车身大面积 box-project 投影后会变成明显的
    云斑（一坨一坨），用户反馈观感很差 → 改为纯色 + 平滑反射带 + 腰线高光，
    漆面干净，靠 3D 材质本身的高光/环境反射表现金属感。
    """
    rs = np.random.RandomState(seed)
    x = np.linspace(0.0, 1.0, W, dtype="float32")[None, :]
    y = np.linspace(0.0, 1.0, H, dtype="float32")[:, None]

    # 沿车身长度方向的环境反射带（多条柔和明暗）
    acc = np.zeros((H, W), dtype="float32")
    for k, amp in enumerate(bands):
        ph = rs.rand() * 2 * np.pi
        acc += amp * np.cos(2 * np.pi * (k + 1) * x + ph)
    acc -= acc.min()
    acc /= (acc.max() - acc.min() + 1e-6)
    t = np.clip(acc, 0, 1)

    # 竖直方向柔和收边（上下都略暗），贴图边界不会露硬边
    vy = 1.0 - vignette * ((y - 0.5) * 2.0) ** 2
    t = np.clip(t * vy, 0, 1)

    cd, cl, ch = hexc(c_dark), hexc(c_light), hexc(c_hi)
    img = cd[None, None, :] * (1 - t[:, :, None]) + cl[None, None, :] * t[:, :, None]

    # 腰线高光：窄亮带，混入高光色（金属漆的「闪」）
    if sheen > 0:
        s = np.exp(-((y - sheen_pos) ** 2) / (2 * sheen_w ** 2)).astype("float32")
        s = s * (0.55 + 0.45 * np.cos(2 * np.pi * x + rs.rand() * 6.28) ** 2)
        k = np.clip(sheen * s, 0, 1)[:, :, None]
        img = img * (1 - k) + ch[None, None, :] * k

    # 云母闪感（低频）
    n1 = smooth_noise(H, W, 36, seed + 11)
    n2 = smooth_noise(H, W, 110, seed + 12)
    img = img + (n1 - 0.5)[:, :, None] * m1 + (n2 - 0.5)[:, :, None] * m2

    # 轻微暖 / 冷偏移，增加金属层次
    if warm != 0.0:
        img[:, :, 0] *= (1 + warm)
        img[:, :, 2] *= (1 - warm)

    img = np.clip(img, 0, 255).astype("uint8")
    file_name = (f"online_{out_name}_v{version}.png"
                 if os.path.basename(OUT) == "tex" else f"{out_name}.png")
    out = os.path.join(OUT, file_name)
    Image.fromarray(img, "RGB").save(out, optimize=True)
    mean = img.reshape(-1, 3).mean(axis=0)
    print(f"{file_name:<32} {os.path.getsize(out) / 1024:7.1f}KB  "
          f"mean=({mean[0]:.0f},{mean[1]:.0f},{mean[2]:.0f})")


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    builtin = "--builtin" in sys.argv

    # ---- 印第安斯灰：用户反馈原版太白、与白色车没区别 → 压暗成冷调石墨灰 ----
    # 在线版 v3（v1 浅色被否、v2 带云母噪声有斑块），内置版不带版本号
    make_paint("indian_gray", "#3A3F47", "#6E757F", "#9BA3AE",
               seed=41, sheen=0.16, sheen_pos=0.46, sheen_w=0.06,
               bands=(1.0, 0.5, 0.22), vignette=0.20, warm=-0.02,
               version=3)

    # 内置模式只需重绘内置款（当前内置只有 indian_gray 一款纯色化）
    if builtin:
        raise SystemExit(0)

    # ---- 金属漆（纯色，v2：去掉云母噪声改为干净漆面）----
    make_paint("midnight_purple", "#241739", "#4E3382", "#9C7CD8",
               seed=101, sheen=0.26, sheen_pos=0.44, sheen_w=0.05,
               bands=(1.0, 0.6, 0.3), vignette=0.17, warm=0.01, version=2)

    make_paint("abyss_blue", "#0A1D38", "#1E4A80", "#6FA8E0",
               seed=202, sheen=0.24, sheen_pos=0.47, sheen_w=0.05,
               bands=(1.0, 0.58, 0.26), vignette=0.17, warm=-0.01, version=2)

    make_paint("obsidian_black", "#08090B", "#24272C", "#8C9299",
               seed=303, sheen=0.30, sheen_pos=0.45, sheen_w=0.045,
               bands=(1.0, 0.62, 0.3), vignette=0.22, warm=-0.02, version=2)

    make_paint("candy_red", "#7E1119", "#E0334C", "#FFB3A6",
               seed=404, sheen=0.28, sheen_pos=0.44, sheen_w=0.05,
               bands=(1.0, 0.56, 0.26), vignette=0.17, warm=0.02, version=2)

    make_paint("titanium_gray", "#3C4046", "#7C838D", "#C3CAD3",
               seed=505, sheen=0.22, sheen_pos=0.47, sheen_w=0.055,
               bands=(1.0, 0.6, 0.28), vignette=0.18, warm=-0.03, version=2)

    make_paint("emerald_green", "#08301F", "#157048", "#69D8A4",
               seed=606, sheen=0.25, sheen_pos=0.45, sheen_w=0.05,
               bands=(1.0, 0.56, 0.26), vignette=0.17, warm=-0.01, version=2)

    make_paint("sunset_orange", "#6E2107", "#E86A18", "#FFC077",
               seed=707, sheen=0.27, sheen_pos=0.44, sheen_w=0.05,
               bands=(1.0, 0.56, 0.26), vignette=0.17, warm=0.03, version=2)

    make_paint("rose_gold", "#6B3B33", "#CE9182", "#FFDDD0",
               seed=808, sheen=0.25, sheen_pos=0.46, sheen_w=0.05,
               bands=(1.0, 0.55, 0.25), vignette=0.17, warm=0.04, version=2)

    make_paint("teal_frost", "#0B2E33", "#1D6B6E", "#8FE6DE",
               seed=909, sheen=0.24, sheen_pos=0.45, sheen_w=0.05,
               bands=(1.0, 0.56, 0.26), vignette=0.17, warm=-0.02, version=2)

    # ---- 新增：液态金属银（宽幅流动反射带，水银质感）----
    make_paint("liquid_silver", "#8D97A6", "#DCE5EE", "#FFFFFF",
               seed=111, sheen=0.44, sheen_pos=0.40, sheen_w=0.13,
               bands=(1.0, 0.85, 0.55), vignette=0.14, warm=-0.04, version=1)

    # ---- 新增：毒液绿（高饱和荧光黄绿）----
    make_paint("toxic_green", "#1F6B18", "#9BE82A", "#EDFFC4",
               seed=222, sheen=0.32, sheen_pos=0.45, sheen_w=0.055,
               bands=(1.0, 0.55, 0.25), vignette=0.17, warm=0.0, version=1)
