"""构建《早点》HD-2D 界面皮肤（账本纸面 / 按钮 / 印章 / 进度条 / 分隔线）→ assets/ui/hd2d/*.png

用法：
    /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P tools/blender/build_ui.py

产物全部是像素画小图，在 Godot 里以 StyleBoxTexture 九宫格使用（见 src/ui/theme.gd 的 skin_tex）。
对应关系（Godot 侧名字 → 本文件产出）：
    Paper 面板        paper_panel.png     32×32  九宫格左 12 上 10 右 10 下 10（左侧书脊装订线）
    Card 卡片         card_panel.png      24×24  八向 8（2px 墨线边 + 右下折角）
    Ticket 券         ticket_panel.png    16×16  左 6 上 4 右 4 下 4（左侧朱红印条）
    Chip 名牌         chip_panel.png      12×12  四向 4
    Toast 提示        toast_panel.png     20×20  四向 6
    HUD 纸条          hud_slip.png        20×20  四向 8（左上角半透明米白纸条）
    Primary 按钮      btn_primary_{normal,hover,pressed}.png   24×24 八向 8
    Secondary 按钮    btn_secondary_*.png
    KeyCap 键帽       btn_keycap_*.png
    CommitSel 承诺    btn_commit_*.png
    进度条            bar_bg.png / bar_fill.png   12×12 四向 4
    分隔线            rule.png            12×2   左右 4 上下 1（虚线墨线）
    印章（对账/关末） stamp_on.png stamp_off.png   24×24 九向 9（双线朱印 / 虚线空印）
    选关样式          level_card.png level_sel.png level_locked.png level_stamp_on.png
    库存格子          tile.png           16×16 四向 6
"""

import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import zd_common as z  # noqa: E402
from zd_common import PixCanvas, hexc, jitter  # noqa: E402

UI_DIR = os.path.join(z.ROOT, "assets", "ui", "hd2d")

INK = "#2A241C"
INK_SOFT = "#6F6249"
SEAL = "#C8402A"
SEAL_DEEP = "#B03A28"
SEAL_DARK = "#6E2416"
PAPER = "#F2E8D5"
PAPER_ALT = "#E9DDC4"
PAPER_EDGE = "#D8C7A6"
PAPER_DARK = "#C9B894"
CREAM = "#FFF8E8"


def save(name, canvas):
    img = z.make_image(name, canvas.to_rgba())
    # make_image 存到 TEX_DIR；这里搬到 assets/ui/hd2d/
    src = os.path.join(z.TEX_DIR, name + ".png")
    dst = os.path.join(UI_DIR, name + ".png")
    os.replace(src, dst)
    return dst


def cut_corners(c, n=2):
    """圆角 2px：把四个角切掉（透明）。"""
    for k in range(n):
        for y in range(n):
            x = n - 1 - k
            c.px(k, y, (0, 0, 0, 0))
            c.px(c.w - 1 - k, y, (0, 0, 0, 0))
            c.px(k, c.h - 1 - y, (0, 0, 0, 0))
            c.px(c.w - 1 - k, c.h - 1 - y, (0, 0, 0, 0))


def grain(c, rng, amt=0.012, x0=0, y0=0, x1=None, y1=None):
    x1 = c.w if x1 is None else x1
    y1 = c.h if y1 is None else y1
    for y in range(y0, y1):
        for x in range(x0, x1):
            r, g, b, a = c.buf[y, x]
            if a <= 0.0:
                continue
            d = float(rng.uniform(-amt, amt))
            c.buf[y, x, 0] = min(1.0, max(0.0, r + d))
            c.buf[y, x, 1] = min(1.0, max(0.0, g + d))
            c.buf[y, x, 2] = min(1.0, max(0.0, b + d))


# ---------------------------------------------------------------------------
# 面板类
# ---------------------------------------------------------------------------

def build_paper_panel():
    rng = np.random.default_rng(301)
    c = PixCanvas(32, 32, hexc(PAPER))
    grain(c, rng, 0.010)
    # 纸纤维：稀疏的浅色横向短纹
    for _ in range(18):
        x = int(rng.integers(7, 29))
        y = int(rng.integers(2, 29))
        c.px(x, y, hexc("#F8EFDE"))
        if rng.random() < 0.5:
            c.px(x + 1, y, hexc("#F7EDDB"))
    # 左侧书脊：6px 米黄布脊 + 装订线
    c.rect(0, 0, 6, 32, hexc(PAPER_EDGE))
    c.vline(0, 0, 32, hexc("#CDBA97"))
    c.vline(5, 0, 32, hexc(PAPER_DARK))
    # 装订白线（每 8px 一道 2px 的粗线迹）
    for y in range(2, 30, 8):
        c.rect(1, y, 4, y + 2, hexc("#F5ECD9"))
    # 外沿：上 / 下 / 右 1px 描边 + 顶部内阴影
    c.hline(0, 32, 0, hexc("#DCCBA9"))
    c.hline(6, 32, 31, hexc("#D3C2A2"))
    c.vline(31, 0, 32, hexc("#D3C2A2"))
    c.hline(6, 31, 1, hexc("#EADFC8"))
    # 纸面左上轻微高光
    c.rect(7, 2, 14, 3, hexc("#F8F0E0"))
    return save("paper_panel", c)


def build_card_panel():
    rng = np.random.default_rng(302)
    c = PixCanvas(24, 24, hexc(PAPER))
    grain(c, rng, 0.010)
    # 2px 墨线边（30% 墨打在纸上的实际色）
    edge = hexc("#B9AE9C")
    edge_d = hexc("#A79C89")
    c.rect(0, 0, 24, 2, edge)
    c.rect(0, 22, 24, 24, edge_d)
    c.rect(0, 0, 2, 24, edge)
    c.rect(22, 0, 24, 24, edge_d)
    # 内侧 1px 亮线
    c.hline(2, 22, 2, hexc("#F8F0E2"))
    c.vline(2, 2, 22, hexc("#F8F0E2"))
    # 右下折角（3×3）
    for i in range(4):
        for j in range(4 - i):
            c.px(22 - i, 22 - j, hexc("#E4D6BA"))
    c.hline(19, 22, 19, hexc("#C9B894"))
    c.vline(19, 19, 22, hexc("#C9B894"))
    cut_corners(c, 1)
    c.rect(0, 0, 1, 1, (0, 0, 0, 0))
    return save("card_panel", c)


def build_ticket_panel():
    rng = np.random.default_rng(303)
    c = PixCanvas(16, 16, hexc(PAPER_ALT))
    grain(c, rng, 0.010)
    # 左侧 4px 朱红印条
    c.rect(0, 0, 4, 16, hexc(SEAL))
    c.vline(0, 0, 16, hexc(SEAL_DEEP))
    c.vline(3, 0, 16, hexc("#A83424"))
    c.vline(1, 1, 15, hexc("#D9563E"))
    # 其余三边 1px 朱线
    c.hline(4, 16, 0, hexc("#D0705C"))
    c.hline(4, 16, 15, hexc("#B8503A"))
    c.vline(15, 0, 16, hexc("#C05A44"))
    c.px(0, 0, (0, 0, 0, 0))
    c.px(0, 15, (0, 0, 0, 0))
    return save("ticket_panel", c)


def build_chip_panel():
    c = PixCanvas(12, 12, hexc(PAPER_ALT))
    c.rect(0, 10, 12, 11, hexc("#CDBE9F"))
    c.hline(1, 11, 0, hexc("#F5EDDC"))
    c.vline(0, 1, 10, hexc("#EFE4CD"))
    cut_corners(c, 1)
    return save("chip_panel", c)


def build_toast_panel():
    c = PixCanvas(20, 20, hexc("#0C121A", 1.0, 0.0)[:3] + (0.82,))
    c.rect(1, 1, 19, 19, (12 / 255.0, 18 / 255.0, 26 / 255.0, 0.80))
    c.hline(2, 18, 0, (255, 255, 255, 0.16))
    c.hline(2, 18, 19, (0, 0, 0, 0.45))
    c.vline(0, 2, 18, (255, 255, 255, 0.08))
    c.vline(19, 2, 18, (0, 0, 0, 0.35))
    # 左侧一点朱红记号，像账本的提示签
    c.rect(3, 5, 5, 15, hexc(SEAL) + (0.9,))
    return save("toast_panel", c)


def build_hud_slip():
    rng = np.random.default_rng(304)
    c = PixCanvas(20, 20, (0, 0, 0, 0))
    c.rect(0, 1, 20, 20, hexc(PAPER) + (0.93,))
    c.rect(0, 1, 4, 20, hexc(SEAL) + (0.95,))
    grain(c, rng, 0.010, 4, 1, 20, 20)
    c.hline(0, 20, 0, hexc("#FFF8EA") + (0.9,))
    c.hline(0, 20, 19, hexc(PAPER_DARK) + (0.95,))
    c.vline(19, 0, 20, hexc(PAPER_DARK) + (0.9,))
    # 右上角切一点，像随手撕的纸条
    c.px(19, 0, (0, 0, 0, 0))
    c.px(18, 0, (0, 0, 0, 0))
    c.px(19, 1, (0, 0, 0, 0))
    return save("hud_slip", c)


# ---------------------------------------------------------------------------
# 按钮（24×24，四向 8px 九宫格）
# ---------------------------------------------------------------------------

def _button(name, body_hex, top_hex, bot_hex, edge_hex, rng, left_bar_hex=None, alpha=1.0, radius=2,
            top_shade=False, edge_alpha=1.0):
    c = PixCanvas(24, 24, (0, 0, 0, 0))
    body = hexc(body_hex) + (alpha,)
    c.rect(0, 0, 24, 24, body)
    grain(c, rng, 0.012)
    # 描边 1px
    if edge_hex is not None:
        e = hexc(edge_hex) + (edge_alpha,)
        c.rect(0, 0, 24, 1, e)
        c.rect(0, 23, 24, 24, e)
        c.rect(0, 0, 1, 24, e)
        c.rect(23, 0, 24, 24, e)
    # 顶部高光 / 底部阴影（内 1px 起）
    if top_shade:
        c.rect(1, 1, 23, 3, hexc(bot_hex) + (alpha,))
        c.rect(1, 21, 23, 23, hexc(top_hex) + (alpha,))
    else:
        c.rect(1, 1, 23, 3, hexc(top_hex) + (alpha,))
        c.rect(1, 21, 23, 23, hexc(bot_hex) + (alpha,))
    # 左右内暗边
    c.vline(1, 2, 22, hexc(bot_hex) + (alpha * 0.55,))
    c.vline(22, 2, 22, hexc(bot_hex) + (alpha * 0.55,))
    # 左侧竖条（CommitSel / HUD 纸条的印条）
    if left_bar_hex is not None:
        bar = hexc(left_bar_hex) + (alpha,)
        c.rect(1, 3, 4, 21, bar)
        c.vline(3, 3, 21, hexc(left_bar_hex, 0.82) + (alpha,))
        c.vline(1, 3, 21, hexc(left_bar_hex, 1.12) + (alpha,))
    cut_corners(c, radius)
    # 被切掉的角要补回描边色，不然圆角处像缺口
    if edge_hex is not None and radius >= 1:
        e = hexc(edge_hex) + (edge_alpha * 0.0,)
        for (x, y) in [(1, 1), (22, 1), (1, 22), (22, 22)]:
            c.px(x, y, e)
    return c


def build_buttons():
    out = []
    # Primary：朱红木牌
    rng = np.random.default_rng(311)
    out.append(save("btn_primary_normal", _button("btn_primary_normal", "#B03A28", "#D15A3E", "#872A1B", "#6E2416", rng)))
    out.append(save("btn_primary_hover", _button("btn_primary_hover", "#BE4A36", "#E0704F", "#963122", "#7A2A1B", rng)))
    out.append(save("btn_primary_pressed", _button("btn_primary_pressed", "#96301F", "#B74A33", "#7A2417", "#601C12", rng, top_shade=True)))
    # Secondary：米白纸牌
    rng = np.random.default_rng(312)
    out.append(save("btn_secondary_normal", _button("btn_secondary_normal", "#E9DDC4", "#F8F1E1", "#CFC0A1", "#B0A288", rng)))
    out.append(save("btn_secondary_hover", _button("btn_secondary_hover", "#F1E7D2", "#FFF9EC", "#D8C9AA", "#B7A98F", rng)))
    out.append(save("btn_secondary_pressed", _button("btn_secondary_pressed", "#D9CCB0", "#C9B999", "#E7DAC0", "#A39579", rng, top_shade=True)))
    # KeyCap：墨色键帽（半透明）
    rng = np.random.default_rng(313)
    out.append(save("btn_keycap_normal", _button("btn_keycap_normal", "#121A26", "#2C3C52", "#0A0F17", "#8C99AE", rng, alpha=0.86, edge_alpha=0.55)))
    out.append(save("btn_keycap_hover", _button("btn_keycap_hover", "#1B2838", "#3A4E6A", "#0E141E", "#A6B3C8", rng, alpha=0.92, edge_alpha=0.65)))
    out.append(save("btn_keycap_pressed", _button("btn_keycap_pressed", "#0C121B", "#1B2635", "#18222F", "#76839A", rng, alpha=0.94, edge_alpha=0.5, top_shade=True)))
    # CommitSel：纸牌 + 左侧朱红印条
    rng = np.random.default_rng(314)
    out.append(save("btn_commit_normal", _button("btn_commit_normal", "#E9DDC4", "#F8F1E1", "#CFC0A1", "#D8B5A0", rng, left_bar_hex=SEAL)))
    out.append(save("btn_commit_hover", _button("btn_commit_hover", "#F1E7D2", "#FFF9EC", "#D8C9AA", "#DCAE97", rng, left_bar_hex="#D24A32")))
    out.append(save("btn_commit_pressed", _button("btn_commit_pressed", "#DDD0B4", "#CBB998", "#EADDC3", "#C99C88", rng, left_bar_hex="#A83424", top_shade=True)))
    return out


# ---------------------------------------------------------------------------
# 进度条 / 分隔线 / 印章 / 选关 / 库存格
# ---------------------------------------------------------------------------

def build_bars():
    # 底槽
    c = PixCanvas(12, 12, hexc(PAPER_ALT))
    c.hline(1, 11, 1, hexc("#D2C3A4"))
    c.hline(1, 11, 10, hexc("#F6EEDC"))
    c.rect(0, 0, 12, 1, hexc("#C9B994"))
    c.rect(0, 11, 12, 12, hexc("#C9B994"))
    c.rect(0, 0, 1, 12, hexc("#C9B994"))
    c.rect(11, 0, 12, 12, hexc("#C9B994"))
    cut_corners(c, 1)
    save("bar_bg", c)
    # 朱红填充：上亮下暗 + 刷痕
    rng = np.random.default_rng(321)
    f = PixCanvas(12, 12, hexc(SEAL))
    grain(f, rng, 0.015)
    f.rect(0, 0, 12, 1, hexc("#8E2C1D"))
    f.rect(0, 1, 12, 2, hexc("#B03A28"))
    f.rect(0, 2, 12, 3, hexc("#D85842"))
    f.rect(0, 9, 12, 10, hexc("#A83525"))
    f.rect(0, 10, 12, 11, hexc("#8E2C1D"))
    for x in range(1, 11, 3):
        f.px(x, 5, hexc("#D65A44"))
        f.px(x + 1, 7, hexc("#A83424"))
    cut_corners(f, 1)
    save("bar_fill", f)


def build_rule():
    # 12×2 虚线墨线：左右各 4px 边角，中间 4px 为一个完整「三墨一空」循环，水平平铺
    c = PixCanvas(12, 2, (0, 0, 0, 0))
    ink = hexc(INK)
    for x in range(12):
        if x % 4 < 3:
            c.px(x, 0, ink + (0.26,))
        if x % 4 in (0, 1):
            c.px(x, 1, ink + (0.12,))
    save("rule", c)


def _stamp(c, x0, y0, x1, y1, thickness, color, rng, double=True):
    """在 9 宫格边角处画一枚带缺墨的印章边框（坐标闭开区间）。"""
    col = hexc(color)
    for t in range(thickness):
        for x in range(x0 + t, x1 - t):
            for y in (y0 + t, y1 - 1 - t):
                a = 1.0 if rng.random() < 0.86 else 0.55
                c.px(x, y, col + (a,))
        for y in range(y0 + t, y1 - t):
            for x in (x0 + t, x1 - 1 - t):
                a = 1.0 if rng.random() < 0.86 else 0.55
                c.px(x, y, col + (a,))
    if double:
        gap = thickness + 1
        for x in range(x0 + gap, x1 - gap):
            c.px(x, y0 + gap, col + (0.85,))
            c.px(x, y1 - 1 - gap, col + (0.85,))
        for y in range(y0 + gap, y1 - gap):
            c.px(x0 + gap, y, col + (0.85,))
            c.px(x1 - 1 - gap, y, col + (0.85,))


def build_stamps():
    # 对账 / 关末印章：双线朱印（透明底）
    rng = np.random.default_rng(331)
    c = PixCanvas(24, 24, (0, 0, 0, 0))
    _stamp(c, 0, 0, 24, 24, 3, SEAL_DEEP, rng, double=True)
    # 角落缺墨
    for (x, y) in [(0, 0), (23, 0), (0, 23), (23, 23)]:
        c.px(x, y, (0, 0, 0, 0))
    save("stamp_on", c)

    # 空印：虚线墨边（透明底）
    c2 = PixCanvas(16, 16, (0, 0, 0, 0))
    ink = hexc(INK_SOFT)
    for t in range(2):
        for i in range(16):
            if (i + t) % 4 < 2:
                c2.px(i, t, ink + (0.32,))
                c2.px(i, 15 - t, ink + (0.32,))
                c2.px(t, i, ink + (0.32,))
                c2.px(15 - t, i, ink + (0.32,))
    cut_corners(c2, 1)
    save("stamp_off", c2)


def build_level_select():
    # level_card：未选中的关卡卡 = 米白卡纸 + 细墨边
    rng = np.random.default_rng(341)
    c = PixCanvas(24, 24, hexc(PAPER))
    grain(c, rng, 0.010)
    c.rect(0, 0, 24, 1, hexc("#C3B8A5"))
    c.rect(0, 23, 24, 24, hexc("#A79C89"))
    c.rect(0, 0, 1, 24, hexc("#C3B8A5"))
    c.rect(23, 0, 24, 24, hexc("#A79C89"))
    c.hline(1, 23, 1, hexc("#F9F2E4"))
    cut_corners(c, 2)
    save("level_card", c)

    # level_sel：当前选中的关卡 = 纸底 + 3px 朱红框 + 四角回纹
    c2 = PixCanvas(24, 24, hexc(PAPER_ALT))
    grain(c2, rng, 0.010)
    red = hexc(SEAL)
    red_d = hexc(SEAL_DEEP)
    c2.rect(0, 0, 24, 3, red)
    c2.rect(0, 21, 24, 24, red_d)
    c2.rect(0, 0, 3, 24, red)
    c2.rect(21, 0, 24, 24, red_d)
    # 角上 1px 亮线
    for i in range(3, 9):
        c2.px(i, 3, hexc("#E8745C"))
        c2.px(3, i, hexc("#E8745C"))
    cut_corners(c2, 2)
    save("level_sel", c2)

    # level_locked：未解锁 = 压暗的纸 + 虚线墨边
    c3 = PixCanvas(24, 24, hexc("#DED2B9"))
    grain(c3, rng, 0.010)
    ink = hexc(INK)
    for i in range(24):
        if i % 4 < 3:
            c3.px(i, 0, ink + (0.28,))
            c3.px(i, 23, ink + (0.28,))
        if (i + 2) % 4 < 3:
            c3.px(0, i, ink + (0.28,))
            c3.px(23, i, ink + (0.28,))
    cut_corners(c3, 2)
    save("level_locked", c3)

    # level_stamp_on：已盖的章（纸底 + 朱红粗框）
    c4 = PixCanvas(24, 24, hexc(PAPER_ALT))
    grain(c4, rng, 0.010)
    red, red_d = hexc(SEAL), hexc(SEAL_DEEP)
    c4.rect(0, 0, 24, 3, red)
    c4.rect(0, 21, 24, 24, red_d)
    c4.rect(0, 0, 3, 24, red)
    c4.rect(21, 0, 24, 24, red_d)
    cut_corners(c4, 2)
    save("level_stamp_on", c4)


def build_tile():
    rng = np.random.default_rng(351)
    c = PixCanvas(16, 16, hexc(PAPER_ALT))
    grain(c, rng, 0.010)
    c.hline(1, 15, 0, hexc("#F7F0E0"))
    c.vline(0, 1, 15, hexc("#F2E9D6"))
    c.hline(0, 16, 15, hexc("#C9B894"))
    c.vline(15, 0, 16, hexc("#D2C3A4"))
    cut_corners(c, 1)
    save("tile", c)


def main():
    z.reset_scene()
    os.makedirs(UI_DIR, exist_ok=True)
    os.makedirs(z.TEX_DIR, exist_ok=True)
    z.TEX_DIR = UI_DIR  # 直接存到 UI 目录，避免污染 assets/3d/tex
    build_paper_panel()
    build_card_panel()
    build_ticket_panel()
    build_chip_panel()
    build_toast_panel()
    build_hud_slip()
    build_buttons()
    build_bars()
    build_rule()
    build_stamps()
    build_level_select()
    build_tile()
    files = sorted(f for f in os.listdir(UI_DIR) if f.endswith(".png"))
    print(f"[blender] exported {len(files)} UI textures -> {UI_DIR}")
    for f in files:
        print("  ", f)


if __name__ == "__main__":
    main()
