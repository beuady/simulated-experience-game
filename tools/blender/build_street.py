"""构建《早点》老街场景 + 早餐车（HD-2D 3D 重制）→ assets/3d/street.glb

用法：
    /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/build_street.py

场景节点约定（Godot 的 src/stage_3d.gd 按这些名字查找节点）：
    Street
      Ground / Sidewalk / Far
      Bldg_0..5  （立面、店招带、空调外机、晾衣杆、屋顶杂物）
        Win_00..Win_15   独立窗户面片（Godot 用 WinOn / WinOff 材质切换亮灯）
      Cart（空物体，整车的局部原点）
        CartBody / CartCounter / CartSkirt / Wheel_* / Post_* / Awning / Valance
        SignBoard / SignFace / Bottle_* / BottleCap_* / RollPlate / Roll_* / Topping_*
        ChalkBoard / ChalkFace / LanternCord / LanternBulb / LightPoint
        Steamer/
          Slot_0..2/ (Basket, Inner, Lid/, SteamPoint, BarAnchor)
        PackedAnchor, Pack_0..5
    WinOnSample / WinOffSample   （藏在地下的材质样本，Godot 用它们做亮/灭窗材质）
"""

import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import zd_common as z  # noqa: E402
from zd_common import PixCanvas, hexc, jitter, PX_PER_M  # noqa: E402

RNG = np.random.default_rng(20261231)
S = PX_PER_M / 2.0  # 贴图 1 像素 = 1/16 米 → 每米 0.5 个「2m 瓦片」？


# ===========================================================================
# 像素贴图
# ===========================================================================

def tex_wall_plaster(name, base_hex, seam_hex, patch_hex, seed, seam_every=8):
    rng = np.random.default_rng(seed)
    c = PixCanvas(32, 32)
    b, seam, patch = hexc(base_hex), hexc(seam_hex), hexc(patch_hex)
    for y in range(32):
        for x in range(32):
            col = jitter(b, rng, 0.018)
            if y % seam_every == seam_every - 1:
                col = jitter(seam, rng, 0.01)
            c.px(x, y, col)
    for _ in range(5):
        x = int(rng.integers(0, 28))
        y = int(rng.integers(0, 25))
        c.rect(x, y, x + int(rng.integers(2, 5)), y + int(rng.integers(1, 3)), jitter(patch, rng, 0.01))
    return z.make_image(name, c.to_rgba())


def tex_wall_brick(name, base_hex, mortar_hex, seed):
    rng = np.random.default_rng(seed)
    c = PixCanvas(32, 32)
    b, m = hexc(base_hex), hexc(mortar_hex)
    for y in range(32):
        row = y // 4
        off = 0 if row % 2 == 0 else 4
        for x in range(32):
            col = jitter(b, rng, 0.022)
            if y % 4 == 3 or (x + off) % 8 == 7:
                col = m
            c.px(x, y, col)
    return z.make_image(name, c.to_rgba())


def tex_shopstrip(name):
    """临街一层：卷帘门 + 小门，4m × 2m（64 × 32 px）。"""
    rng = np.random.default_rng(7)
    c = PixCanvas(64, 32)
    eave = hexc("#26334a")
    plinth = hexc("#1e2836")
    frame = hexc("#2c3748")
    shutter = hexc("#66788f")
    slat = hexc("#4b5b71")
    door = hexc("#2f3d52")
    door_glass = hexc("#3f5069")
    # 顶檐
    c.rect(0, 0, 64, 2, eave)
    c.rect(0, 2, 64, 3, hexc("#3b4a62"))
    # 两侧卷帘门
    for x0, x1 in ((2, 28), (36, 62)):
        c.rect(x0, 4, x1, 30, frame)
        for y in range(5, 29):
            for x in range(x0 + 1, x1 - 1):
                col = jitter(shutter, rng, 0.015) if (y - 4) % 3 != 0 else slat
                c.px(x, y, col)
        # 把手
        c.rect(x0 + 4, 27, x0 + 8, 29, hexc("#2c3748"))
    # 中间小门
    c.rect(28, 5, 36, 30, frame)
    c.rect(29, 6, 35, 30, door)
    c.rect(30, 8, 34, 14, door_glass)
    c.rect(30, 8, 34, 9, hexc("#5a6e8a"))
    # 踢脚
    c.rect(0, 30, 64, 32, plinth)
    return z.make_image(name, c.to_rgba())


def tex_window(name, lit):
    """16 × 20 px 窗：暗窗 / 亮窗（暖光）。"""
    c = PixCanvas(16, 20)
    frame = hexc("#243048")
    if not lit:
        glass = hexc("#596c83")
        hi = hexc("#7b90a8")
    else:
        glass = hexc("#ffe0a2")
        hi = hexc("#fff3cf")
    c.rect(0, 0, 16, 20, frame)
    c.rect(2, 2, 14, 16, glass)
    if lit:
        c.rect(3, 3, 8, 8, hi)
        c.rect(9, 7, 13, 15, hexc("#f4c983"))
        # 窗帘剪影
        c.rect(2, 11, 5, 16, hexc("#e4b271"))
        c.rect(11, 11, 14, 16, hexc("#e4b271"))
    else:
        c.rect(3, 3, 7, 6, hi)
        c.rect(9, 9, 13, 15, hexc("#4a5c73"))
    # 窗棂
    c.rect(7, 2, 9, 16, frame)
    c.rect(2, 8, 14, 10, frame)
    # 窗台
    c.rect(0, 16, 16, 19, hexc("#8a97a8"))
    c.rect(0, 19, 16, 20, hexc("#5a6678"))
    return z.make_image(name, c.to_rgba())


def tex_road(name):
    rng = np.random.default_rng(11)
    c = PixCanvas(32, 32)
    base = hexc("#55616f")
    for y in range(32):
        for x in range(32):
            col = jitter(base, rng, 0.03)
            if x == 15 or y == 15:
                col = hexc("#48535f")
            c.px(x, y, col)
    for _ in range(10):
        x = int(rng.integers(0, 31))
        y = int(rng.integers(0, 31))
        c.px(x, y, hexc("#677483"))
    # 一条裂缝
    for i in range(6):
        c.px(20 + i, 3 + i // 2, hexc("#3f4a56"))
    return z.make_image(name, c.to_rgba())


def tex_sidewalk(name):
    rng = np.random.default_rng(12)
    c = PixCanvas(32, 32)
    base = hexc("#6e7a89")
    joint = hexc("#566270")
    for y in range(32):
        for x in range(32):
            col = jitter(base, rng, 0.02)
            if x % 16 == 15 or y % 16 == 15:
                col = joint
            elif x % 16 == 0 or y % 16 == 0:
                col = hexc("#7d8998")
            c.px(x, y, col)
    return z.make_image(name, c.to_rgba())


def tex_wood(name, base_hex, dark_hex, light_hex, seed, planks=4):
    rng = np.random.default_rng(seed)
    c = PixCanvas(16, 16)
    base, dark, light = hexc(base_hex), hexc(dark_hex), hexc(light_hex)
    ph = 16 // planks
    for y in range(16):
        p = y // ph
        tint = 1.0 + (p % 2) * 0.05
        for x in range(16):
            col = jitter(hexc(base_hex, tint), rng, 0.02)
            if y % ph == ph - 1:
                col = dark
            elif rng.random() < 0.08:
                col = light
            c.px(x, y, col)
    # 钉子
    for p in range(planks):
        c.px(2, p * ph + 1, dark)
        c.px(13, p * ph + 1, dark)
    return z.make_image(name, c.to_rgba())


def tex_awning(name):
    """7 条红白竖条纹（64 × 16 px，贴满整幅雨棚）。"""
    c = PixCanvas(64, 16)
    paper = hexc("#f2e8d5")
    paper2 = hexc("#d9cdb4")
    red = hexc("#c8402a")
    red2 = hexc("#a83a2e")
    n = 7
    bounds = [int(round(i * 64.0 / n)) for i in range(n + 1)]
    rng = np.random.default_rng(3)
    for i in range(n):
        col = paper if i % 2 == 0 else red
        col2 = paper2 if i % 2 == 0 else red2
        for y in range(16):
            for x in range(bounds[i], bounds[i + 1]):
                cc = col if y < 12 else col2
                if x == bounds[i + 1] - 1 and i < n - 1:
                    cc = hexc("#000000", 1.0, 0.0) if False else cc
                c.px(x, y, jitter(cc, rng, 0.012))
    # 接缝暗线
    for i in range(1, n):
        c.vline(bounds[i], 0, 13, hexc("#5a3a30"))
    return z.make_image(name, c.to_rgba())


def tex_sign(name):
    c = PixCanvas(32, 16)
    c.rect(0, 0, 32, 16, hexc("#b83826"))
    c.rect(1, 1, 31, 15, hexc("#c8402a"))
    # 奶油色内框
    c.rect(2, 2, 30, 3, hexc("#f2e8d5"))
    c.rect(2, 13, 30, 14, hexc("#f2e8d5"))
    c.rect(2, 2, 3, 14, hexc("#f2e8d5"))
    c.rect(29, 2, 30, 14, hexc("#f2e8d5"))
    rng = np.random.default_rng(5)
    for y in range(4, 12):
        for x in range(4, 28):
            if rng.random() < 0.12:
                c.px(x, y, hexc("#d14a31"))
    return z.make_image(name, c.to_rgba())


def tex_bamboo(name):
    rng = np.random.default_rng(21)
    c = PixCanvas(32, 16)
    a, b, seam = hexc("#d8b268"), hexc("#c49a52"), hexc("#8a6a38")
    for y in range(16):
        strip = y // 4
        base = a if strip % 2 == 0 else b
        for x in range(32):
            col = jitter(base, rng, 0.015)
            if y % 4 == 3:
                col = seam
            if x % 8 == 0:
                col = hexc("#b8894a")
            c.px(x, y, col)
    return z.make_image(name, c.to_rgba())


def tex_lid(name):
    c = PixCanvas(16, 16)
    ring_a, ring_b, dark = hexc("#dcb972"), hexc("#c49a52"), hexc("#8a6a38")
    cx = cy = 7.5
    for y in range(16):
        for x in range(16):
            d = ((x - cx) ** 2 + (y - cy) ** 2) ** 0.5
            col = ring_a if int(d) % 2 == 0 else ring_b
            if int(d) % 3 == 0 and d > 1.5:
                col = dark
            c.px(x, y, col)
    c.rect(6, 6, 10, 10, hexc("#a87a42"))
    c.rect(7, 7, 9, 9, hexc("#6a4a26"))
    return z.make_image(name, c.to_rgba())


def tex_inner(name):
    c = PixCanvas(16, 16)
    base, hole = hexc("#4c3a22"), hexc("#281d10")
    for y in range(16):
        for x in range(16):
            col = base if (x % 4 != 0 and y % 4 != 0) else hole
            c.px(x, y, col)
    return z.make_image(name, c.to_rgba())


def tex_bag(name):
    c = PixCanvas(16, 16)
    paper, fold, red, dark = hexc("#f6efdd"), hexc("#e4d8bd"), hexc("#c8402a"), hexc("#b8ab8e")
    c.rect(0, 0, 16, 16, paper)
    c.rect(0, 0, 16, 3, fold)
    c.rect(0, 3, 16, 4, dark)
    c.rect(0, 6, 16, 9, red)
    c.rect(0, 14, 16, 16, hexc("#d8caa8"))
    c.vline(0, 0, 16, dark)
    c.vline(15, 0, 16, dark)
    return z.make_image(name, c.to_rgba())


def tex_chalk(name):
    rng = np.random.default_rng(31)
    c = PixCanvas(32, 16)
    frame, slate = hexc("#8a6540"), hexc("#2b3138")
    c.rect(0, 0, 32, 16, frame)
    c.rect(2, 2, 30, 14, slate)
    for y in range(2, 14):
        for x in range(2, 30):
            if rng.random() < 0.15:
                c.px(x, y, hexc("#343b44"))
    return z.make_image(name, c.to_rgba())


def tex_far(name):
    rng = np.random.default_rng(41)
    c = PixCanvas(16, 32)
    base, dim = hexc("#3b4d6c"), hexc("#4d6184")
    lit = hexc("#b8986c")
    for y in range(32):
        for x in range(16):
            c.px(x, y, jitter(base, rng, 0.015))
    # 小窗点阵
    for gy in range(1, 31, 4):
        for gx in range(1, 16, 4):
            col = lit if rng.random() < 0.12 else dim
            c.rect(gx, gy, gx + 2, gy + 2, col)
    return z.make_image(name, c.to_rgba())


# ===========================================================================
# 场景搭建
# ===========================================================================

FACADE_Z = -8.0
BLDG_DEPTH = 2.5
SIDEWALK_FRONT_Z = -5.4
BLDG_WIDTHS = [3.1, 2.5, 3.8, 2.7, 3.2, 2.55]
BLDG_HEIGHTS = [4.2, 5.6, 3.4, 6.4, 4.8, 6.0]
WINS_PER_BLDG = [4, 4, 2, 2, 2, 2]  # 合计 16 扇
CART_POS = (-3.45, 0.0, 1.45)
COUNTER_Y = 1.205


def build_materials():
    m = {}
    m["wall_a"] = z.mat_tex("WallA", tex_wall_plaster("wall_plaster_a", "#3d4d67", "#33415a", "#44546f", 101))
    m["wall_b"] = z.mat_tex("WallB", tex_wall_brick("wall_brick_b", "#46506a", "#2c3648", 102))
    m["wall_c"] = z.mat_tex("WallC", tex_wall_plaster("wall_plaster_c", "#374b59", "#2c3d4a", "#40545f", 103, 16))
    m["trim"] = z.mat_flat("Trim", hexc("#26334a"))
    m["trim2"] = z.mat_flat("Trim2", hexc("#3b4a62"))
    m["shopstrip"] = z.mat_tex("ShopStrip", tex_shopstrip("shopstrip"))
    m["road"] = z.mat_tex("Road", tex_road("road"))
    m["sidewalk"] = z.mat_tex("Sidewalk", tex_sidewalk("sidewalk"))
    m["curb"] = z.mat_flat("Curb", hexc("#7c8896"))
    m["far"] = z.mat_tex("FarFacade", tex_far("far_facade"))
    win_off_img = tex_window("window_off", False)
    win_on_img = tex_window("window_on", True)
    m["win_off"] = z.mat_tex("WinOff", win_off_img)
    m["win_on"] = z.mat_tex("WinOn", win_on_img, emission_strength=2.6)
    m["ac"] = z.mat_flat("ACUnit", hexc("#56657a"))
    m["ac_dark"] = z.mat_flat("ACGrille", hexc("#3a4658"))
    m["cloth_red"] = z.mat_flat("ClothRed", hexc("#c8402a"))
    m["cloth_cream"] = z.mat_flat("ClothCream", hexc("#f2e8d5"))
    m["cloth_teal"] = z.mat_flat("ClothTeal", hexc("#2f7f8a"))
    m["tank"] = z.mat_flat("RoofTank", hexc("#4a586e"))
    # 餐车
    m["wood"] = z.mat_tex("CartWood", tex_wood("cart_wood", "#6a4a30", "#4a3220", "#7c5a3a", 51))
    m["wood_dark"] = z.mat_flat("CartWoodDark", hexc("#5a3f28"))
    m["wood_top"] = z.mat_tex("CartWoodTop", tex_wood("cart_wood_top", "#8a6540", "#644628", "#9c7850", 52))
    m["awning"] = z.mat_tex("Awning", tex_awning("awning"))
    m["sign"] = z.mat_tex("Sign", tex_sign("sign"))
    m["sign_back"] = z.mat_flat("SignBack", hexc("#9c2f20"))
    m["tire"] = z.mat_flat("Tire", hexc("#1a1410"))
    m["hub"] = z.mat_flat("Hub", hexc("#8a6540"))
    m["cream"] = z.mat_flat("BottleCream", hexc("#fff8e8"))
    m["cap"] = z.mat_flat("BottleCap", hexc("#d8c8a8"))
    m["bulb"] = z.mat_flat("LanternBulb", hexc("#ffd890"), emission=hexc("#ffd890"), emission_strength=4.0)
    m["cord"] = z.mat_flat("LanternCord", hexc("#2a241c"))
    m["bamboo"] = z.mat_tex("Bamboo", tex_bamboo("steamer_bamboo"))
    m["lid"] = z.mat_tex("BambooLid", tex_lid("steamer_lid"))
    m["inner"] = z.mat_tex("BambooInner", tex_inner("steamer_inner"))
    m["bag"] = z.mat_tex("PaperBag", tex_bag("bag"))
    m["chalk"] = z.mat_tex("ChalkBoard", tex_chalk("chalk"))
    m["plate"] = z.mat_flat("Plate", hexc("#fff8e8"))
    m["roll"] = z.mat_flat("RiceRoll", hexc("#f7f2e4"))
    m["egg"] = z.mat_flat("ToppingEgg", hexc("#f0c24a"))
    m["meat"] = z.mat_flat("ToppingMeat", hexc("#8a5436"))
    return m


def build_ground(m, root):
    # 马路（顶面 y = 0）
    z.add_box("Road", (0.0, -0.25, 3.0), (44.0, 0.5, 22.0), m["road"], parent=root, uv_scale=0.5)
    # 人行道（z ∈ [-8.0, -5.4]，顶面 y = 0.14）
    z.add_box("Sidewalk", (0.0, 0.07, (FACADE_Z + SIDEWALK_FRONT_Z) * 0.5),
              (44.0, 0.14, FACADE_Z - SIDEWALK_FRONT_Z), m["sidewalk"], parent=root, uv_scale=0.5)
    # 路缘石
    z.add_box("Curb", (0.0, 0.07, SIDEWALK_FRONT_Z + 0.06), (44.0, 0.15, 0.12), m["curb"], parent=root, unit=True)


def build_buildings(m, root):
    x_cursor = -sum(BLDG_WIDTHS) * 0.5
    win_idx = 0
    for i, (w, h) in enumerate(zip(BLDG_WIDTHS, BLDG_HEIGHTS)):
        xc = x_cursor + w * 0.5
        b = z.add_empty(f"Bldg_{i}", (xc, 0.0, FACADE_Z - BLDG_DEPTH * 0.5), root)
        wall_key = ["wall_a", "wall_b", "wall_c"][i % 3]
        # 主体：局部坐标以 (xc, 0, facade_center_z) 为原点
        z.add_box(f"Bldg_{i}_Body", (0.0, h * 0.5, 0.0), (w, h, BLDG_DEPTH), m[wall_key], parent=b, uv_scale=0.5)
        # 顶部压檐
        z.add_box(f"Bldg_{i}_Ledge", (0.0, h + 0.08, 0.02), (w + 0.18, 0.16, BLDG_DEPTH + 0.16), m["trim"], parent=b, unit=True)
        # 一层店招带（立面片）
        strip_w = w - 0.14
        strip_h = 1.85
        z.add_quad(f"Bldg_{i}_ShopStrip", (0.0, 0.14 + strip_h * 0.5, BLDG_DEPTH * 0.5 + 0.012), strip_w, strip_h,
                   m["shopstrip"], parent=b, uv_rect=(0.0, 0.0, strip_w / 4.0, strip_h / 2.0))
        # 窗户
        n = WINS_PER_BLDG[i]
        cols = 2 if n >= 2 else 1
        rows = 2 if n >= 4 else 1
        row_ys = [2.32, min(2.32 + 1.42, h - 0.82)] if rows == 2 else [min(2.55, h - 0.85)]
        col_xs = [-w * 0.24, w * 0.24] if cols == 2 else [0.0]
        for r in range(rows):
            for cc in range(cols):
                wq = z.add_quad(f"Win_{win_idx:02d}", (col_xs[cc], row_ys[r], BLDG_DEPTH * 0.5 + 0.02), 0.86, 1.06,
                                m["win_off"], parent=b)
                wq["win_index"] = win_idx
                win_idx += 1
        # 空调外机
        if i in (1, 3, 4):
            z.add_box(f"Bldg_{i}_AC", (w * 0.5 - 0.55, 2.95 if h > 4.0 else 2.5, BLDG_DEPTH * 0.5 + 0.11),
                      (0.46, 0.32, 0.22), m["ac"], parent=b, unit=True)
            z.add_box(f"Bldg_{i}_ACGrille", (w * 0.5 - 0.55, 2.95 if h > 4.0 else 2.5, BLDG_DEPTH * 0.5 + 0.225),
                      (0.34, 0.18, 0.012), m["ac_dark"], parent=b, unit=True)
        # 晾衣杆 + 衣物
        if w >= 3.6:
            py = h - 0.95
            pz = BLDG_DEPTH * 0.5 + 0.30
            z.add_box(f"Bldg_{i}_Pole", (0.0, py, pz), (w - 0.7, 0.035, 0.035), m["trim"], parent=b, unit=True)
            cloth_mats = [m["cloth_red"], m["cloth_cream"], m["cloth_teal"]]
            for j in range(3):
                cx = -w * 0.22 + j * 0.42
                z.add_box(f"Bldg_{i}_Cloth_{j}", (cx, py - 0.26, pz), (0.30, 0.40, 0.03), cloth_mats[j], parent=b, unit=True)
        # 屋顶杂物
        if i == 1:
            z.add_cylinder(f"Bldg_{i}_Tank", (0.2, h + 0.44, -0.3), 0.34, 0.62, 10, m["tank"], parent=b)
        elif i == 3:
            z.add_box(f"Bldg_{i}_RoofBox", (-0.6, h + 0.26, -0.4), (0.9, 0.36, 0.7), m["trim2"], parent=b, unit=True)
        elif i == 5:
            z.add_box(f"Bldg_{i}_Antenna", (0.2, h + 0.62, -0.2), (0.04, 1.1, 0.04), m["trim"], parent=b, unit=True)
            z.add_box(f"Bldg_{i}_AntennaBar", (0.2, h + 0.92, -0.2), (0.5, 0.03, 0.03), m["trim"], parent=b, unit=True)
        x_cursor += w
    print(f"[street] windows = {win_idx}")

    # 远景楼群（拉开纵深，交给雾去淡化）
    far = z.add_empty("Far", (0.0, 0.0, -16.5), root)
    far_defs = [(-15.8, 7.4, 5.0), (-10.4, 6.0, 4.2), (-4.6, 9.0, 5.2), (2.4, 6.8, 4.2), (8.4, 8.4, 4.8), (14.2, 6.2, 4.0)]
    for i, (fx, fh, fw) in enumerate(far_defs):
        z.add_box(f"Far_{i}", (fx, fh * 0.5, 0.0), (fw, fh, 2.4), m["far"], parent=far, uv_scale=0.25)


def build_cart(m, root):
    cart = z.add_empty("Cart", CART_POS, root)
    # 车体
    z.add_box("CartSkirt", (0.0, 0.22, 0.0), (2.42, 0.24, 0.60), m["wood_dark"], parent=cart, unit=True)
    z.add_box("CartBody", (0.0, 0.74, 0.0), (2.60, 0.84, 0.72), m["wood"], parent=cart, uv_scale=1.0)
    z.add_box("CartCounter", (0.0, 1.17, 0.02), (2.74, 0.07, 0.88), m["wood_top"], parent=cart, uv_scale=1.0)
    # 车轮
    for i, (wx, wz) in enumerate([(-0.95, 0.395), (0.95, 0.395), (-0.95, -0.365), (0.95, -0.365)]):
        z.add_cylinder(f"Wheel_{i}", (wx, 0.24, wz), 0.24, 0.09, 12, m["tire"], parent=cart, axis="z", uv_scale=1.0)
        z.add_cylinder(f"Hub_{i}", (wx, 0.24, wz + (0.02 if wz > 0 else -0.02)), 0.085, 0.10, 8, m["hub"], parent=cart, axis="z", uv_scale=1.0)
    # 立柱
    for i, (px, pz) in enumerate([(-1.29, 0.34), (1.29, 0.34), (-1.29, -0.34), (1.29, -0.34)]):
        z.add_box(f"Post_{i}", (px, 1.75, pz), (0.07, 1.12, 0.07), m["wood_top"], parent=cart, uv_scale=1.0)
    # 雨棚（前低后高 16°）+ 垂边
    z.add_box("Awning", (0.0, 2.27, 0.10), (2.86, 0.04, 1.05), m["awning"], parent=cart, unit=True, rot_x=16.0)
    z.add_box("Valance", (0.0, 2.03, 0.60), (2.86, 0.19, 0.035), m["awning"], parent=cart, unit=True)
    # 招牌
    z.add_box("SignBoard", (-0.68, 1.70, 0.50), (0.94, 0.40, 0.05), m["sign_back"], parent=cart, unit=True)
    z.add_quad("SignFace", (-0.68, 1.70, 0.528), 0.94, 0.40, m["sign"], parent=cart)
    # 保温瓶 ×3
    for i, bx in enumerate([-1.16, -1.02, -0.88]):
        z.add_cylinder(f"Bottle_{i}", (bx, COUNTER_Y + 0.13, 0.20), 0.055, 0.26, 10, m["cream"], parent=cart, uv_scale=1.0)
        z.add_cylinder(f"BottleCap_{i}", (bx, COUNTER_Y + 0.285, 0.20), 0.040, 0.05, 10, m["cap"], parent=cart, uv_scale=1.0)
    # 餐盘里的肠粉（装饰）
    z.add_box("RollPlate", (-0.27, COUNTER_Y + 0.015, 0.26), (0.42, 0.03, 0.28), m["plate"], parent=cart, unit=True)
    for i, rz in enumerate([0.18, 0.26, 0.34]):
        z.add_box(f"Roll_{i}", (-0.27, COUNTER_Y + 0.075, rz), (0.36, 0.065, 0.065), m["roll"], parent=cart, unit=True)
    z.add_box("Topping_0", (-0.35, COUNTER_Y + 0.115, 0.18), (0.12, 0.02, 0.04), m["egg"], parent=cart, unit=True)
    z.add_box("Topping_1", (-0.19, COUNTER_Y + 0.115, 0.26), (0.14, 0.02, 0.04), m["meat"], parent=cart, unit=True)
    z.add_box("Topping_2", (-0.27, COUNTER_Y + 0.115, 0.34), (0.16, 0.02, 0.04), m["meat"], parent=cart, unit=True)
    z.add_box("Topping_3", (-0.39, COUNTER_Y + 0.115, 0.34), (0.08, 0.02, 0.04), m["egg"], parent=cart, unit=True)
    # 打包区：黑板 + 纸袋位
    z.add_box("ChalkBoard", (-1.04, COUNTER_Y + 0.19, 0.40), (0.34, 0.38, 0.035), m["wood_dark"], parent=cart, unit=True)
    z.add_quad("ChalkFace", (-1.04, COUNTER_Y + 0.19, 0.420), 0.30, 0.34, m["chalk"], parent=cart)
    z.add_empty("PackedAnchor", (-0.62, COUNTER_Y, 0.30), cart)
    for i in range(6):
        col = i % 3
        row = i // 3
        px = -0.84 + col * 0.15
        pz = 0.25 + row * 0.13
        z.add_box(f"Pack_{i}", (px, COUNTER_Y + 0.125, pz), (0.15, 0.24, 0.10), m["bag"], parent=cart, unit=True)
    # 灯泡 + 光点标记
    z.add_box("LanternCord", (1.10, 2.26, 0.42), (0.022, 0.24, 0.022), m["cord"], parent=cart, unit=True)
    z.add_box("LanternBulb", (1.10, 2.09, 0.42), (0.11, 0.14, 0.11), m["bulb"], parent=cart, unit=True)
    z.add_empty("LightPoint", (1.10, 1.98, 0.58), cart)
    # 蒸笼三格
    steamer = z.add_empty("Steamer", (0.44, COUNTER_Y, 0.06), cart)
    for i in range(3):
        sx = (i - 1) * 0.40
        slot = z.add_empty(f"Slot_{i}", (sx, 0.0, 0.0), steamer)
        z.add_cylinder(f"Slot_{i}_Basket", (0.0, 0.070, 0.0), 0.185, 0.14, 14, m["bamboo"], parent=slot,
                       uv_scale=PX_PER_M / 4.0, cap_mat=m["inner"])
        z.add_cylinder(f"Slot_{i}_Inner", (0.0, 0.144, 0.0), 0.158, 0.012, 14, m["inner"], parent=slot,
                       uv_scale=PX_PER_M / 4.0, cap_mat=m["inner"])
        lid = z.add_empty(f"Slot_{i}_Lid", (0.0, 0.0, 0.0), slot)
        z.add_cylinder(f"Slot_{i}_LidMesh", (0.0, 0.172, 0.0), 0.198, 0.055, 14, m["bamboo"], parent=lid,
                       uv_scale=PX_PER_M / 4.0, cap_mat=m["lid"], top_uv_rect=(0.0, 0.0, 1.0, 1.0))
        z.add_box(f"Slot_{i}_LidHandle", (0.0, 0.214, 0.0), (0.12, 0.038, 0.038), m["wood_top"], parent=lid, unit=True)
        z.add_empty(f"Slot_{i}_SteamPoint", (0.0, 0.33, 0.0), slot)
        z.add_empty(f"Slot_{i}_BarAnchor", (0.0, 0.56, 0.05), slot)


def build_samples(m, root):
    # 藏在地下的材质样本面片：Godot 从它们身上取 WinOn / WinOff 材质
    s1 = z.add_quad("WinOffSample", (0.0, -20.0, 0.0), 0.1, 0.1, m["win_off"], parent=root)
    s2 = z.add_quad("WinOnSample", (0.0, -20.5, 0.0), 0.1, 0.1, m["win_on"], parent=root)
    s1.hide_render = True
    s2.hide_render = True


def main():
    z.reset_scene()
    root = z.add_empty("Street")
    m = build_materials()
    build_ground(m, root)
    build_buildings(m, root)
    build_cart(m, root)
    build_samples(m, root)
    z.export_glb("street.glb")


if __name__ == "__main__":
    main()
