#!/usr/bin/env python3
"""Генерирует res/rdp_nskpc.ico (16, 32, 48, 64, 128, 256 px) из res/rdp_nskpc.png.

Запуск из корня репозитория:  python res/make_rdp_ico.py
Нужен Pillow:                 pip install pillow
Готовый .ico подключается в код через include_bytes! (src/nskpc_rdp.rs),
поэтому после перегенерации достаточно пересобрать проект.
"""
from pathlib import Path
from PIL import Image

HERE = Path(__file__).resolve().parent
SRC = HERE / "rdp_nskpc.png"
DST = HERE / "rdp_nskpc.ico"
SIZES = [16, 32, 48, 64, 128, 256]

img = Image.open(SRC).convert("RGBA")
bbox = img.getchannel("A").getbbox()
if bbox:
    img = img.crop(bbox)
side = max(img.size)
canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
canvas.paste(img, ((side - img.width) // 2, (side - img.height) // 2))
canvas = canvas.resize((256, 256), Image.LANCZOS)
canvas.save(DST, format="ICO", sizes=[(s, s) for s in SIZES])
print(f"OK: {DST} ({DST.stat().st_size} bytes, sizes: {SIZES})")
