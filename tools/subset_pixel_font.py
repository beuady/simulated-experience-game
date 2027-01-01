#!/usr/bin/env python3
"""按当前分支实际用到的字符重新生成 FusionPixel12.woff2 子集（英文分支减包用）。

用法：
  python3 -m pip install --target /tmp/ft fonttools brotli
  PYTHONPATH=/tmp/ft python3 tools/subset_pixel_font.py

字符来源：src/**/*.gd 的字符串字面量（不含注释）+ data/content.json + data/balance.json
+ 可打印 ASCII + 少量 UI 符号。替换后需重新 `Godot --headless --path . --import`。
"""
import glob
import os
import string
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def scan_gd_literals(path):
    s = open(path, encoding="utf-8").read()
    i, n, out = 0, len(s), []
    while i < n:
        c = s[i]
        if c == "#":
            j = s.find("\n", i)
            i = n if j < 0 else j
            continue
        if c in '"\'':
            q = s[i:i + 3] if s[i:i + 3] in ('"""', "'''") else c
            j = i + len(q)
            buf = []
            while j < n and not s.startswith(q, j):
                if s[j] == "\\" and j + 1 < n:
                    buf.append(s[j:j + 2]); j += 2
                else:
                    buf.append(s[j]); j += 1
            out.append("".join(buf))
            i = j + len(q)
            continue
        i += 1
    return out


def main():
    chars = set()
    for f in glob.glob(os.path.join(ROOT, "src/**/*.gd"), recursive=True):
        for lit in scan_gd_literals(f):
            chars |= set(lit)
    for f in ["data/content.json", "data/balance.json"]:
        chars |= set(open(os.path.join(ROOT, f), encoding="utf-8").read())
    chars |= set(string.printable) | set(" ·×—–…→←↑↓≥≤✓○●−¥")
    chars -= set("\n\r\t\x0b\x0c")
    text = "".join(sorted(c for c in chars if 32 <= ord(c) != 127))
    chars_file = "/tmp/font_chars.txt"
    open(chars_file, "w", encoding="utf-8").write(text)
    src_font = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "assets/fonts/FusionPixel12.full.woff2")
    dst_font = os.path.join(ROOT, "assets/fonts/FusionPixel12.woff2")
    subprocess.check_call([
        sys.executable, "-m", "fontTools.subset", src_font,
        "--text-file=" + chars_file, "--output-file=" + dst_font,
        "--flavor=woff2", "--layout-features=*", "--no-hinting",
    ])
    print(f"[subset] {len(text)} chars -> {os.path.getsize(dst_font)} bytes ({dst_font})")


if __name__ == "__main__":
    main()
