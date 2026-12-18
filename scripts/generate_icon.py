#!/usr/bin/env python3
"""Draw the Shixu app icon and its iconset.

Requires Pillow. The committed Resources/AppIcon.icns is produced by running:
  python3 scripts/generate_icon.py --iconset /private/tmp/ShixuIcon.iconset \
      --preview docs/icon-1024.png
  iconutil -c icns /private/tmp/ShixuIcon.iconset -o Resources/AppIcon.icns
"""

from __future__ import annotations

import argparse
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter


SIZE = 1024
SS = 2  # supersampling factor for smooth edges
CANVAS = SIZE * SS


def px(value: float) -> int:
    return int(round(value * SS))


def rgba(hex_color: str, alpha: int = 255) -> tuple[int, int, int, int]:
    value = hex_color.lstrip("#")
    return (int(value[0:2], 16), int(value[2:4], 16), int(value[4:6], 16), alpha)


def mask_for_rounded_rect(bounds: tuple[int, int, int, int], radius: int) -> Image.Image:
    mask = Image.new("L", (CANVAS, CANVAS), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle(bounds, radius=px(radius), fill=255)
    return mask


def gradient_image(
    top_left: str, bottom_right: str, top_left_alpha: int = 255, bottom_right_alpha: int = 255
) -> Image.Image:
    start = rgba(top_left, top_left_alpha)
    end = rgba(bottom_right, bottom_right_alpha)
    gradient = Image.new("RGBA", (CANVAS, CANVAS))
    pixels = gradient.load()
    # A row-wise linear gradient is cheap and gives a soft lighting direction.
    for y in range(CANVAS):
        t = y / (CANVAS - 1)
        color = tuple(int(start[i] + (end[i] - start[i]) * t) for i in range(4))
        ImageDraw.Draw(gradient).line([(0, y), (CANVAS, y)], fill=color)
    return gradient


def add_layer(base: Image.Image, layer: Image.Image) -> None:
    base.alpha_composite(layer)


def draw_photo_card(
    angle: float,
    center: tuple[float, float],
    width: int,
    height: int,
    radius: int,
    card_color: str,
    front: bool,
) -> Image.Image:
    cx, cy = center
    left = cx - width / 2
    top = cy - height / 2
    bounds = (px(left), px(top), px(left + width), px(top + height))
    layer = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))

    if not front:
        shadow = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
        shadow_mask = mask_for_rounded_rect(bounds, radius)
        shadow.paste(rgba("#7D2719", 115), (0, 0), shadow_mask)
        shadow = shadow.filter(ImageFilter.GaussianBlur(px(22)))
        shadow = Image.composite(shadow, Image.new("RGBA", shadow.size), shadow.getchannel("A"))
        layer.alpha_composite(shadow, (px(0), px(18)))

    card = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    draw = ImageDraw.Draw(card)
    draw.rounded_rectangle(bounds, radius=px(radius), fill=rgba(card_color))
    card.putalpha(mask_for_rounded_rect(bounds, radius))

    if front:
        inner_left = left + 27
        inner_top = top + 27
        inner_right = left + width - 27
        inner_bottom = top + height - 27
        inner_bounds = (px(inner_left), px(inner_top), px(inner_right), px(inner_bottom))
        photo = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
        photo_draw = ImageDraw.Draw(photo)

        # Sunset sky, painted as horizontal bands inside the photo.
        sky_top = rgba("#F6B17C")
        sky_mid = rgba("#F8886B")
        sky_bottom = rgba("#A76978")
        for y in range(px(inner_top), px(inner_bottom)):
            t = (y - px(inner_top)) / max(1, px(inner_bottom) - px(inner_top))
            if t < 0.58:
                u = t / 0.58
                color = tuple(int(sky_top[i] + (sky_mid[i] - sky_top[i]) * u) for i in range(4))
            else:
                u = (t - 0.58) / 0.42
                color = tuple(int(sky_mid[i] + (sky_bottom[i] - sky_mid[i]) * u) for i in range(4))
            photo_draw.line([(px(inner_left), y), (px(inner_right), y)], fill=color)

        photo_mask = mask_for_rounded_rect(inner_bounds, 34)
        photo.putalpha(photo_mask)
        card.alpha_composite(photo)

        overlay = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
        od = ImageDraw.Draw(overlay)
        sun_x = (inner_left + inner_right) / 2 + 10
        sun_y = inner_top + (inner_bottom - inner_top) * 0.43
        od.ellipse(
            (px(sun_x - 67), px(sun_y - 67), px(sun_x + 67), px(sun_y + 67)),
            fill=rgba("#FFEAC1", 235),
        )
        # Layered ridges.
        ridge_back = [
            (inner_left - 5, inner_bottom - 145),
            (inner_left + 92, inner_top + 298),
            (inner_left + 190, inner_bottom - 120),
            (inner_left + 297, inner_top + 260),
            (inner_left + 400, inner_bottom - 115),
            (inner_right + 5, inner_bottom - 132),
        ]
        od.polygon([(px(x), px(y)) for x, y in ridge_back], fill=rgba("#73576C"))
        ridge_mid = [
            (inner_left - 5, inner_bottom - 92),
            (inner_left + 138, inner_top + 330),
            (inner_left + 260, inner_bottom - 88),
            (inner_left + 366, inner_top + 317),
            (inner_right + 5, inner_bottom - 102),
        ]
        od.polygon([(px(x), px(y)) for x, y in ridge_mid], fill=rgba("#405E65"))
        ridge_front = [
            (inner_left - 5, inner_bottom - 40),
            (inner_left + 160, inner_top + 397),
            (inner_left + 300, inner_bottom - 44),
            (inner_left + 420, inner_top + 380),
            (inner_right + 5, inner_bottom - 52),
        ]
        od.polygon([(px(x), px(y)) for x, y in ridge_front], fill=rgba("#213D4A"))
        # Soft water glint below the sun.
        od.rounded_rectangle(
            (px(sun_x - 74), px(inner_bottom - 147), px(sun_x + 80), px(inner_bottom - 133)),
            radius=px(7),
            fill=rgba("#F6D5B0", 150),
        )
        # Clip the painted scene to the inner photo rounded rectangle.
        clipped = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
        clipped.paste(overlay, (0, 0), photo_mask)
        card.alpha_composite(clipped)

        # A fine warm edge around the photo.
        draw = ImageDraw.Draw(card)
        draw.rounded_rectangle(
            inner_bounds,
            radius=px(34),
            outline=rgba("#FFF4E4", 210),
            width=px(6),
        )

    layer.alpha_composite(card)
    if angle:
        layer = layer.rotate(angle, resample=Image.Resampling.BICUBIC, center=(px(cx), px(cy)))
    return layer


def draw_clock(center: tuple[float, float], radius: float) -> Image.Image:
    cx, cy = center
    layer = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))

    # Soft shadow behind the badge.
    shadow = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.ellipse(
        (px(cx - radius), px(cy - radius + 12), px(cx + radius), px(cy + radius + 12)),
        fill=rgba("#52170F", 145),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(px(20)))
    layer.alpha_composite(shadow)

    draw = ImageDraw.Draw(layer)
    # White rim makes the badge stand out against the orange background.
    draw.ellipse(
        (px(cx - radius - 15), px(cy - radius - 15),
         px(cx + radius + 15), px(cy + radius + 15)),
        fill=rgba("#FFF7EC"),
    )
    draw.ellipse(
        (px(cx - radius), px(cy - radius), px(cx + radius), px(cy + radius)),
        fill=rgba("#192F3A"),
    )
    # Inner rim.
    inner = radius - 20
    draw.ellipse(
        (px(cx - inner), px(cy - inner), px(cx + inner), px(cy + inner)),
        outline=rgba("#F8E4D2", 180),
        width=px(5),
    )

    # Hour ticks.
    for hour in (0, 3, 6, 9):
        angle = math.radians(hour * 30)
        r_outer = radius - 36
        r_inner = radius - (59 if hour in (0, 6) else 54)
        x1 = cx + math.sin(angle) * r_inner
        y1 = cy - math.cos(angle) * r_inner
        x2 = cx + math.sin(angle) * r_outer
        y2 = cy - math.cos(angle) * r_outer
        draw.line((px(x1), px(y1), px(x2), px(y2)), fill=rgba("#FFEEDF"), width=px(12))

    # Hands: 10:10, drawn with round caps.
    def hand(angle_degrees: float, length: float, width: int, color: str) -> None:
        angle = math.radians(angle_degrees)
        x = cx + math.sin(angle) * length
        y = cy - math.cos(angle) * length
        draw.line((px(cx), px(cy), px(x), px(y)), fill=rgba(color), width=px(width))
        cap = width / 2
        draw.ellipse((px(x - cap), px(y - cap), px(x + cap), px(y + cap)), fill=rgba(color))
        draw.ellipse((px(cx - cap), px(cy - cap), px(cx + cap), px(cy + cap)), fill=rgba(color))

    hand(305, radius * 0.46, 24, "#FFEEDF")
    hand(60, radius * 0.66, 18, "#FFEEDF")
    draw.ellipse(
        (px(cx - 18), px(cy - 18), px(cx + 18), px(cy + 18)),
        fill=rgba("#FF8B50"),
    )
    return layer


def render_icon() -> Image.Image:
    canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))

    body_bounds = (px(88), px(70), px(936), px(918))
    body_mask = mask_for_rounded_rect(body_bounds, 206)

    # Drop shadow around the rounded square.
    shadow = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    shadow_mask = Image.new("L", (CANVAS, CANVAS), 0)
    ImageDraw.Draw(shadow_mask).rounded_rectangle(
        (px(94), px(91), px(942), px(933)), radius=px(206), fill=255
    )
    shadow.paste(rgba("#8F2416", 130), (0, 0), shadow_mask)
    shadow = shadow.filter(ImageFilter.GaussianBlur(px(28)))
    canvas.alpha_composite(shadow, (0, px(10)))

    # Main warm gradient body.
    background = gradient_image("#FFB55C", "#DB382E")
    canvas.paste(background, (0, 0), body_mask)

    # Subtle top-left glow, clipped to the rounded background.
    glow = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    glow_draw = ImageDraw.Draw(glow)
    glow_draw.ellipse(
        (px(-70), px(-150), px(520), px(440)),
        fill=rgba("#FFF2CF", 80),
    )
    glow = glow.filter(ImageFilter.GaussianBlur(px(70)))
    glow_clipped = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    glow_clipped.paste(glow, (0, 0), body_mask)
    canvas.alpha_composite(glow_clipped)

    # A faint inner highlight around the top edge.
    inner_edge = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    ImageDraw.Draw(inner_edge).rounded_rectangle(
        body_bounds, radius=px(206), outline=rgba("#FFFFFF", 60), width=px(5)
    )
    canvas.alpha_composite(inner_edge)

    # Stack of photo cards.
    add_layer(
        canvas,
        draw_photo_card(
            angle=12,
            center=(548, 430),
            width=478,
            height=460,
            radius=50,
            card_color="#F8DFCC",
            front=False,
        ),
    )
    add_layer(
        canvas,
        draw_photo_card(
            angle=-12,
            center=(454, 430),
            width=478,
            height=460,
            radius=50,
            card_color="#FFEBDD",
            front=False,
        ),
    )
    add_layer(
        canvas,
        draw_photo_card(
            angle=-2.5,
            center=(492, 446),
            width=500,
            height=478,
            radius=52,
            card_color="#FFF9F0",
            front=True,
        ),
    )

    # Time badge overlaps the lower-right corner of the front photo.
    add_layer(canvas, draw_clock(center=(704, 690), radius=117))

    # Small accent dots near the top-right for a little sparkle.
    dots = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    dd = ImageDraw.Draw(dots)
    for dx, dy, r, a in [(786, 180, 16, 190), (834, 230, 9, 140), (748, 152, 7, 130)]:
        dd.ellipse((px(dx - r), px(dy - r), px(dx + r), px(dy + r)), fill=rgba("#FFF7E9", a))
    canvas.alpha_composite(dots)

    return canvas.resize((SIZE, SIZE), Image.Resampling.LANCZOS)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--preview", type=Path, help="Write a 1024px PNG preview")
    parser.add_argument("--iconset", type=Path, help="Write an .iconset directory")
    args = parser.parse_args()

    icon = render_icon()

    if args.preview:
        args.preview.parent.mkdir(parents=True, exist_ok=True)
        icon.save(args.preview)
        print(f"Wrote {args.preview}")

    if args.iconset:
        args.iconset.mkdir(parents=True, exist_ok=True)
        for size in (16, 32, 128, 256, 512):
            base = icon.resize((size, size), Image.Resampling.LANCZOS)
            base.save(args.iconset / f"icon_{size}x{size}.png")
            double = icon.resize((size * 2, size * 2), Image.Resampling.LANCZOS)
            double.save(args.iconset / f"icon_{size}x{size}@2x.png")
        print(f"Wrote iconset {args.iconset}")


if __name__ == "__main__":
    main()
