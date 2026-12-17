#!/usr/bin/env python3
"""Генерация фирменного анимированного сплэша распаковщика NSKPC Доступ (libs/portable/src/res/spin.gif)."""
import math
import os
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICON_PATH = os.path.join(ROOT, "res", "icon.png")
OUT_GIF = os.path.join(ROOT, "libs", "portable", "src", "res", "spin.gif")

W, H = 380, 156
SCALE = 2
SW, SH = W * SCALE, H * SCALE
FRAMES = 24
DELAY_MS = 50

try:
    LANCZOS = Image.Resampling.LANCZOS
except AttributeError:
    LANCZOS = Image.LANCZOS

try:
    DITHER_NONE = Image.Dither.NONE
except AttributeError:
    DITHER_NONE = Image.NONE


def load_font(size, bold=False):
    candidates = (
        [
            r"C:\Windows\Fonts\segoeuib.ttf",
            r"C:\Windows\Fonts\arialbd.ttf",
            r"C:\Windows\Fonts\calibrib.ttf",
        ]
        if bold
        else [
            r"C:\Windows\Fonts\segoeui.ttf",
            r"C:\Windows\Fonts\arial.ttf",
            r"C:\Windows\Fonts\calibri.ttf",
        ]
    )
    for path in candidates:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size)
            except Exception:
                pass
    return ImageFont.load_default()


def main():
    font_title = load_font(22 * SCALE, bold=True)
    font_sub = load_font(12 * SCALE, bold=False)
    font_site = load_font(10 * SCALE, bold=False)

    # Глубокий фирменный градиент с мягкой радиальной подсветкой за значком
    base = Image.new("RGBA", (SW, SH), (20, 17, 46, 255))
    px = base.load()
    cx_glow, cy_glow = int(SW * 0.20), int(SH * 0.48)
    for y in range(SH):
        fy = y / float(SH - 1)
        for x in range(SW):
            fx = x / float(SW - 1)
            t = 0.55 * fx + 0.45 * fy
            r = 21 + 14 * t
            g = 18 + 13 * t
            b = 46 + 34 * (1.0 - abs(t - 0.45))
            dx = (x - cx_glow) / (SW * 0.28)
            dy = (y - cy_glow) / (SH * 0.58)
            d2 = dx * dx + dy * dy
            if d2 < 1.8:
                glow = math.exp(-d2 * 2.1)
                r += 38 * glow
                g += 46 * glow
                b += 96 * glow
            px[x, y] = (
                max(0, min(255, int(r))),
                max(0, min(255, int(g))),
                max(0, min(255, int(b))),
                255,
            )

    draw_base = ImageDraw.Draw(base)

    # Лёгкая декоративная сетка точек
    for gx in range(24 * SCALE, SW - 16 * SCALE, 28 * SCALE):
        for gy in range(20 * SCALE, SH - 28 * SCALE, 28 * SCALE):
            draw_base.ellipse((gx - 1, gy - 1, gx + 1, gy + 1), fill=(130, 145, 225, 22))

    # Верхняя акцентная полоса 3px (#4D4288 -> #4C8DFF -> #7C6CF0)
    bar_h = 3 * SCALE
    for x in range(SW):
        fx = x / float(SW - 1)
        if fx < 0.5:
            u = fx * 2.0
            cr = int(77 + (76 - 77) * u)
            cg = int(66 + (141 - 66) * u)
            cb = int(136 + (255 - 136) * u)
        else:
            u = (fx - 0.5) * 2.0
            cr = int(76 + (124 - 76) * u)
            cg = int(141 + (108 - 141) * u)
            cb = int(255 + (240 - 255) * u)
        draw_base.line([(x, 0), (x, bar_h - 1)], fill=(cr, cg, cb, 255))

    draw_base.rectangle((0, bar_h, SW - 1, SH - 1), outline=(118, 128, 220, 48), width=SCALE)

    icon_size = 54 * SCALE
    if os.path.exists(ICON_PATH):
        icon_im = Image.open(ICON_PATH).convert("RGBA").resize((icon_size, icon_size), LANCZOS)
    else:
        icon_im = Image.new("RGBA", (icon_size, icon_size), (57, 49, 133, 255))

    text_x = 132 * SCALE
    draw_base.text((text_x, 32 * SCALE), "NSKPC Доступ", font=font_title, fill=(255, 255, 255, 255))
    draw_base.text((text_x, 67 * SCALE), "Подготовка к запуску", font=font_sub, fill=(186, 198, 232, 255))
    draw_base.text((text_x, 90 * SCALE), "nskpc.ru", font=font_site, fill=(124, 152, 228, 210))

    pb_x0, pb_x1 = 26 * SCALE, SW - 26 * SCALE
    pb_y0, pb_y1 = SH - 24 * SCALE, SH - 17 * SCALE
    pb_r = (pb_y1 - pb_y0) // 2
    draw_base.rounded_rectangle((pb_x0, pb_y0, pb_x1, pb_y1), radius=pb_r, fill=(255, 255, 255, 26))

    ecx, ecy = 68 * SCALE, 69 * SCALE
    ring_r_outer = 40 * SCALE
    ring_r_inner = 33 * SCALE

    out_frames = []
    for i in range(FRAMES):
        p = i / float(FRAMES)
        frame = base.copy()
        overlay = Image.new("RGBA", (SW, SH), (0, 0, 0, 0))
        d = ImageDraw.Draw(overlay)

        # Пульсирующее внешнее кольцо
        pulse = 0.5 + 0.5 * math.sin(p * 2.0 * math.pi)
        halo_r = int(ring_r_outer + 5 * SCALE * pulse)
        halo_alpha = int(52 * (1.0 - 0.55 * pulse))
        d.ellipse(
            (ecx - halo_r, ecy - halo_r, ecx + halo_r, ecy + halo_r),
            outline=(110, 156, 255, halo_alpha),
            width=2 * SCALE,
        )
        d.ellipse(
            (ecx - ring_r_outer, ecy - ring_r_outer, ecx + ring_r_outer, ecy + ring_r_outer),
            outline=(140, 155, 235, 50),
            width=2 * SCALE,
        )

        # Вращающийся светящийся шлейф (внешняя орбита)
        angle_deg = p * 360.0 - 90.0
        for seg in range(18):
            frac = seg / 18.0
            a0 = angle_deg - seg * 7.5
            a1 = a0 + 8.5
            alpha = int(235 * ((1.0 - frac) ** 1.5))
            cr = int(76 + (156 - 76) * (1.0 - frac))
            cg = int(141 + (205 - 141) * (1.0 - frac))
            d.arc(
                (ecx - ring_r_outer, ecy - ring_r_outer, ecx + ring_r_outer, ecy + ring_r_outer),
                start=a0,
                end=a1,
                fill=(cr, cg, 255, alpha),
                width=int(2.6 * SCALE),
            )

        # Встречная внутренняя дуга
        angle2 = -p * 360.0 + 45.0
        d.arc(
            (ecx - ring_r_inner, ecy - ring_r_inner, ecx + ring_r_inner, ecy + ring_r_inner),
            start=angle2,
            end=angle2 + 110.0,
            fill=(164, 146, 255, 130),
            width=int(1.6 * SCALE),
        )

        # Светящаяся точка-лидер на орбите
        rad = math.radians(angle_deg + 4.0)
        dx = ecx + math.cos(rad) * ring_r_outer
        dy = ecy + math.sin(rad) * ring_r_outer
        dot_r = 3.2 * SCALE
        d.ellipse((dx - dot_r, dy - dot_r, dx + dot_r, dy + dot_r), fill=(215, 235, 255, 255))

        # Живые точки после "Подготовка к запуску"
        bbox = d.textbbox((text_x, 67 * SCALE), "Подготовка к запуску", font=font_sub)
        dots_x = bbox[2] + 5 * SCALE
        dots_y = 67 * SCALE + 11 * SCALE
        phase = p * 3.0
        for k in range(3):
            dist = abs(((phase - k + 1.5) % 3.0) - 1.5)
            lift = max(0.0, 1.0 - dist * 1.4)
            da = int(95 + 160 * lift)
            dy_off = int(2.2 * SCALE * lift)
            dr = int((1.7 + 0.5 * lift) * SCALE)
            cx_d = dots_x + k * 7 * SCALE
            cy_d = dots_y - dy_off
            d.ellipse((cx_d - dr, cy_d - dr, cx_d + dr, cy_d + dr), fill=(150, 195, 255, da))

        # Бегущий неоновый луч в нижней полосе загрузки
        pb_w = pb_x1 - pb_x0
        beam_w = int(pb_w * 0.34)
        bx = pb_x0 + int((pb_w + beam_w) * p) - beam_w
        beam_layer = Image.new("RGBA", (SW, SH), (0, 0, 0, 0))
        bd = ImageDraw.Draw(beam_layer)
        x_start = max(pb_x0, bx)
        x_end = min(pb_x1, bx + beam_w)
        if x_end > x_start:
            for x in range(x_start, x_end):
                u = (x - bx) / float(beam_w)
                intensity = math.sin(u * math.pi) ** 1.3
                cr = int(98 + 115 * intensity)
                cg = int(130 + 110 * intensity)
                ca = int(245 * intensity)
                bd.line([(x, pb_y0), (x, pb_y1)], fill=(cr, cg, 255, ca))
            mask = Image.new("L", (SW, SH), 0)
            ImageDraw.Draw(mask).rounded_rectangle((pb_x0, pb_y0, pb_x1, pb_y1), radius=pb_r, fill=255)
            beam_layer.putalpha(Image.composite(beam_layer.split()[3], Image.new("L", (SW, SH), 0), mask))
            overlay = Image.alpha_composite(overlay, beam_layer)

        frame = Image.alpha_composite(frame, overlay)
        frame.alpha_composite(icon_im, (ecx - icon_size // 2, ecy - icon_size // 2))
        out_frames.append(frame.convert("RGB").resize((W, H), LANCZOS))

    # Единая 256-цветная палитра и полные кадры (optimize=False) для чистой отрисовки в Windows WIC
    pal = out_frames[len(out_frames) // 2].quantize(colors=256)
    q_frames = [f.quantize(palette=pal, dither=DITHER_NONE) for f in out_frames]
    q_frames[0].save(
        OUT_GIF,
        save_all=True,
        append_images=q_frames[1:],
        duration=DELAY_MS,
        loop=0,
        optimize=False,
        disposal=2,
    )
    print(f"OK: {OUT_GIF} ({os.path.getsize(OUT_GIF) / 1024:.1f} KB, {len(q_frames)} frames, {W}x{H})")


if __name__ == "__main__":
    main()