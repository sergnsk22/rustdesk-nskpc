#!/usr/bin/env python3
"""Генерация иконок и логотипа NSKPC-Desk. Запуск из корня репозитория: python3 nskpc/gen_icons.py
Требуется: pip install pillow. Источник логотипа: nskpc/logo-source.png (баннер с сайта 154pk.ru).
Чтобы заменить значок на свой — положите готовый квадратный PNG 1024x1024 в nskpc/icon-source.png."""
import os
from PIL import Image, ImageDraw, ImageFont

BLUE = (57, 49, 133, 255)      # фирменный цвет логотипа NSKPC
ACCENT = (157, 183, 255, 255)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def p(*a): return os.path.join(ROOT, *a)

def make_icon(size=1024):
    src = p('nskpc', 'icon-source.png')
    if os.path.exists(src):
        return Image.open(src).convert('RGBA').resize((size, size), Image.LANCZOS)
    S = size * 2
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((0, 0, S - 1, S - 1), radius=int(S * 0.22), fill=BLUE)
    d.rounded_rectangle((int(S*.05), int(S*.05), int(S*.95), int(S*.95)), radius=int(S*.18),
                        outline=(255, 255, 255, 70), width=int(S*.008))
    font_path = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
    def centered(text, fs, cy, fill):
        f = ImageFont.truetype(font_path, fs)
        l, t, r, b = d.textbbox((0, 0), text, font=f)
        d.text(((S - (r - l)) / 2 - l, cy - (b - t) / 2 - t), text, font=f, fill=fill)
    centered('NSK', int(S * 0.36), S * 0.38, (255, 255, 255, 255))
    centered('PC', int(S * 0.36), S * 0.70, ACCENT)
    return im.resize((size, size), Image.LANCZOS)

def make_logo():
    im = Image.open(p('nskpc', 'logo-source.png')).convert('RGB')
    return im.resize((im.width * 2, im.height * 2), Image.LANCZOS)

icon = make_icon(1024)
sizes = [(16,16),(20,20),(24,24),(32,32),(40,40),(48,48),(64,64),(96,96),(128,128),(256,256)]
for ico in ('res/icon.ico', 'flutter/windows/runner/resources/app_icon.ico', 'flutter/assets/icon.ico'):
    icon.save(p(ico), sizes=sizes)
icon.resize((32, 32), Image.LANCZOS).save(p('res/tray-icon.ico'), sizes=[(32, 32)])
for name, s in (('res/32x32.png',32),('res/64x64.png',64),('res/128x128.png',128),('res/128x128@2x.png',256),
                ('res/icon.png',1024),('res/mac-icon.png',1024),('flutter/assets/icon.png',256)):
    icon.resize((s, s), Image.LANCZOS).save(p(name))
logo = make_logo()
for name in ('flutter/assets/logo.png',):
    logo.save(p(name))
# icon.svg используется как запасной вариант: вшиваем PNG в SVG
import base64, io
buf = io.BytesIO(); icon.resize((256, 256), Image.LANCZOS).save(buf, 'PNG')
b64 = base64.b64encode(buf.getvalue()).decode()
open(p('flutter/assets/icon.svg'), 'w').write(
    f'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="256" height="256" viewBox="0 0 256 256"><image width="256" height="256" xlink:href="data:image/png;base64,{b64}"/></svg>\n')
print('icons generated')
