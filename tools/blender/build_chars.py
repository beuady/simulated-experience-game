"""构建《早点》HD-2D 像素风 3D 人物 → assets/3d/chars.glb

用法：
    /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/build_chars.py

节点约定：
    Chars
      generic_a..f / wang / li / zhou / student / chen   每个是脚底在原点、面朝 +Z 的方块人
    （generic_* 对应原 2D 立绘 cust.a..f；其余对应街坊 kind）
"""

import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import zd_common as z  # noqa: E402
from zd_common import PixCanvas, hexc, jitter  # noqa: E402

CHARS = {
    "generic_a": dict(coat="#3c5a78", hair="#2a241c", pants="#2a241c", face=0),
    "generic_b": dict(coat="#46695a", hair="#3a2a1e", pants="#2a241c", face=0, bag="#a8865a", bag_side=1),
    "generic_c": dict(coat="#6b5f7c", hair="#8a9bb0", pants="#3a3f4a", face=1, bag="#8a5a3a", bag_side=-1),
    "generic_d": dict(coat="#2f5273", hair="#2a241c", pants="#2a241c", face=0, band="#f2e8d5"),
    "generic_e": dict(coat="#5a4a7a", hair="#2a241c", pants="#2a241c", face=0, hat="#e0b23a"),
    "generic_f": dict(coat="#4a5a6a", hair="#2a241c", pants="#2a241c", face=0, bag="#3a5a8a", bag_side=1),
    "wang": dict(coat="#57525e", hair="#8a3a3a", pants="#2a241c", face=1, bag="#a8865a", bag_side=-1),
    "li": dict(coat="#2f7f8a", hair="#2a241c", pants="#2a241c", face=0, bag="#3a5a8a", bag_side=1, hat="#e0b23a"),
    "zhou": dict(coat="#7a5a2e", hair="#2a241c", pants="#2a241c", face=2, bag="#8a6a42", bag_side=1, hat="#e0b23a"),
    "student": dict(coat="#5a4a6a", hair="#2a241c", pants="#2a241c", face=0, bag="#3a5a8a", bag_side=1),
    "chen": dict(coat="#e3eaee", hair="#2a241c", pants="#3a4a5a", face=1, bag="#c8402a", bag_side=-1),
}

SKIN = hexc("#d8b48e")
SKIN_SHADE = hexc("#c9a27c")
DARK = hexc("#2a241c")


# ---------------------------------------------------------------------------
# 像素贴图
# ---------------------------------------------------------------------------

def tex_face(variant):
    """12 × 12 px 脸（整幅贴到头部正面的 0.30m 面片上）。"""
    c = PixCanvas(12, 12, fill=SKIN)
    c.rect(0, 0, 12, 2, SKIN_SHADE)
    # 眉毛
    brow = hexc("#4a3526") if variant != 2 else hexc("#8a8a8a")
    c.rect(2, 4, 5, 5, brow)
    c.rect(7, 4, 10, 5, brow)
    # 眼睛 2×2
    c.rect(2, 5, 4, 7, DARK)
    c.rect(8, 5, 10, 7, DARK)
    # 嘴
    c.rect(5, 9, 7, 10, hexc("#a86a58"))
    if variant == 1:
        c.rect(0, 8, 2, 9, hexc("#e2a48e"))
        c.rect(10, 8, 12, 9, hexc("#e2a48e"))
    if variant == 2:
        # 老花镜
        c.rect(1, 5, 5, 6, DARK)
        c.rect(7, 5, 11, 6, DARK)
        c.rect(5, 5, 7, 6, DARK)
    return z.make_image(f"face_{variant}", c.to_rgba())


def tex_coat(name, base_hex):
    """12 × 12 px 上衣：领口高光、门襟、扣子、下摆阴影。"""
    rng = np.random.default_rng(sum(ord(ch) for ch in name))
    b = hexc(base_hex)
    c = PixCanvas(12, 12)
    for y in range(12):
        for x in range(12):
            col = jitter(b, rng, 0.012)
            c.px(x, y, col)
    c.rect(0, 0, 12, 1, hexc(base_hex, 1.22))       # 领口
    c.rect(4, 0, 8, 2, hexc(base_hex, 0.72))        # V 领
    c.vline(0, 0, 12, hexc(base_hex, 0.82))         # 两侧暗边
    c.vline(11, 0, 12, hexc(base_hex, 0.82))
    c.vline(6, 2, 12, hexc(base_hex, 0.80))         # 门襟
    for by in (4, 7, 10):
        c.px(6, by, hexc(base_hex, 1.45))           # 扣子
    c.rect(0, 11, 12, 12, hexc(base_hex, 0.82))     # 下摆
    return z.make_image(name, c.to_rgba())


# ---------------------------------------------------------------------------
# 人物模型
# ---------------------------------------------------------------------------

def build_char(name, cfg, mats, parent):
    root = z.add_empty(name, (0.0, 0.0, 0.0), parent)
    coat_m = mats["coat"][name]
    hair_m = z.mat_flat(f"{name}_Hair", hexc(cfg["hair"]))
    pants_m = mats["pants"][cfg["pants"]]
    skin_m = mats["skin"]
    # 鞋 / 腿
    for sx, side in ((-0.095, "L"), (0.095, "R")):
        z.add_box(f"{name}_Shoe{side}", (sx, 0.04, 0.025), (0.15, 0.08, 0.24), mats["shoe"], parent=root, unit=True)
        z.add_box(f"{name}_Leg{side}", (sx, 0.33, 0.0), (0.14, 0.50, 0.16), pants_m, parent=root, unit=True)
    # 躯干 + 正面贴图
    z.add_box(f"{name}_Torso", (0.0, 0.86, 0.0), (0.44, 0.56, 0.27), coat_m, parent=root, unit=True)
    z.add_quad(f"{name}_CoatFace", (0.0, 0.86, 0.1375), 0.42, 0.54, mats["coats"][name], parent=root)
    # 手臂 + 手
    for sx, side in ((-0.285, "L"), (0.285, "R")):
        z.add_box(f"{name}_Arm{side}", (sx, 0.84, 0.0), (0.12, 0.48, 0.15), coat_m, parent=root, unit=True)
        z.add_box(f"{name}_Hand{side}", (sx, 0.555, 0.0), (0.10, 0.10, 0.11), skin_m, parent=root, unit=True)
    # 头 + 脸
    z.add_box(f"{name}_Head", (0.0, 1.30, 0.0), (0.30, 0.30, 0.28), skin_m, parent=root, unit=True)
    z.add_quad(f"{name}_Face", (0.0, 1.30, 0.1415), 0.30, 0.30, mats["faces"][cfg["face"]], parent=root)
    # 头发 / 帽子
    if cfg.get("hat") is not None:
        hat_m = z.mat_flat(f"{name}_Hat", hexc(cfg["hat"]))
        z.add_box(f"{name}_HatCrown", (0.0, 1.51, 0.0), (0.34, 0.11, 0.33), hat_m, parent=root, unit=True)
        z.add_box(f"{name}_HatBrim", (0.0, 1.462, 0.22), (0.34, 0.035, 0.16), hat_m, parent=root, unit=True)
        z.add_box(f"{name}_HairBack", (0.0, 1.36, -0.15), (0.32, 0.18, 0.05), hair_m, parent=root, unit=True)
    else:
        z.add_box(f"{name}_HairTop", (0.0, 1.475, 0.0), (0.33, 0.11, 0.31), hair_m, parent=root, unit=True)
        z.add_box(f"{name}_HairBack", (0.0, 1.36, -0.15), (0.33, 0.20, 0.05), hair_m, parent=root, unit=True)
        z.add_box(f"{name}_HairFringe", (0.0, 1.435, 0.135), (0.32, 0.045, 0.03), hair_m, parent=root, unit=True)
    if cfg.get("band") is not None:
        band_m = z.mat_flat(f"{name}_Band", hexc(cfg["band"]))
        z.add_box(f"{name}_Band", (0.0, 1.425, 0.0), (0.318, 0.045, 0.30), band_m, parent=root, unit=True)
    # 挎包
    if cfg.get("bag") is not None:
        bag_m = z.mat_flat(f"{name}_Bag", hexc(cfg["bag"]))
        side = cfg.get("bag_side", 1)
        z.add_box(f"{name}_Bag", (0.40 * side, 0.72, 0.02), (0.13, 0.26, 0.24), bag_m, parent=root, unit=True)
        z.add_box(f"{name}_Strap", (0.34 * side, 0.95, 0.02), (0.03, 0.34, 0.03), bag_m, parent=root, unit=True)
    return root


def main():
    z.reset_scene()
    root = z.add_empty("Chars")
    mats = {
        "shoe": z.mat_flat("Shoe", DARK),
        "skin": z.mat_flat("Skin", SKIN),
        "faces": [z.mat_tex(f"Face{i}", tex_face(i)) for i in range(3)],
        "coats": {},
        "coat": {},
        "pants": {},
    }
    for name, cfg in CHARS.items():
        mats["coats"][name] = z.mat_tex(f"{name}_CoatTex", tex_coat(f"{name}_coat", cfg["coat"]))
        mats["coat"][name] = z.mat_flat(f"{name}_Coat", hexc(cfg["coat"]))
        if cfg["pants"] not in mats["pants"]:
            mats["pants"][cfg["pants"]] = z.mat_flat(f"Pants_{cfg['pants'].strip('#')}", hexc(cfg["pants"]))
    for name, cfg in CHARS.items():
        build_char(name, cfg, mats, root)
    z.export_glb("chars.glb")


if __name__ == "__main__":
    main()
