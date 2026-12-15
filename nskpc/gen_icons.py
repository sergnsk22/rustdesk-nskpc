#!/usr/bin/env python3
"""Генерация иконок и логотипа NSKPC-Remote. Запуск из корня репозитория: python3 nskpc/gen_icons.py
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
    # Круг фирменного цвета с белой буквой N (рисуем в 2x и сжимаем, чтобы края были гладкими)
    S = size * 2
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    m = int(S * 0.02)
    d.ellipse((m, m, S - m, S - m), fill=BLUE)
    r2 = int(S * 0.075)  # тонкое светлое кольцо внутри, как двойная рамка на баннере
    d.ellipse((m + r2, m + r2, S - m - r2, S - m - r2), outline=ACCENT, width=int(S * 0.012))
    h, w, t = S * 0.44, S * 0.40, S * 0.105   # высота, ширина и толщина штриха буквы
    x0, x1 = (S - w) / 2, (S + w) / 2
    y0, y1 = (S - h) / 2, (S + h) / 2
    white = (255, 255, 255, 255)
    d.rectangle((x0, y0, x0 + t, y1), fill=white)
    d.rectangle((x1 - t, y0, x1, y1), fill=white)
    d.polygon([(x0, y0), (x0 + t * 1.25, y0), (x1, y1), (x1 - t * 1.25, y1)], fill=white)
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
