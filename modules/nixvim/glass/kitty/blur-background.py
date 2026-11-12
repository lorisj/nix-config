"""Composite one static wallpaper: blur inside Vim panes, sharp everywhere else.

Only the original RGBA wallpaper enters this renderer, never terminal pixels.
Kitty draws the translucent pane tint and sharp text above the result.
"""
import json
import sys

import numpy as np
from PIL import Image, ImageDraw


def tile(image, size):
    result = Image.new("RGBA", size)
    for y in range(0, size[1], image.height):
        for x in range(0, size[0], image.width):
            result.paste(image, (x, y))
    return result


def blurred_tile(image, radius=2):
    # Keep premultiplied channels in floating point. This wallpaper averages
    # only ~2% alpha: 8-bit RGBa rounding turns smooth colors into large patches.
    pixels = np.asarray(image, dtype=np.float64) / 255
    pixels[..., :3] *= pixels[..., 3:4]
    h, w = pixels.shape[:2]
    fy = np.fft.fftfreq(h)[:, None]
    fx = np.fft.rfftfreq(w)[None, :]
    gaussian = np.exp(-2 * np.pi ** 2 * radius ** 2 * (fx ** 2 + fy ** 2))
    spectrum = np.fft.rfft2(pixels, axes=(0, 1))
    blurred = np.fft.irfft2(spectrum * gaussian[..., None], s=(h, w), axes=(0, 1))
    # Periodic convolution also keeps the original wallpaper tile seamless.
    blurred[..., :3] = np.divide(blurred[..., :3], blurred[..., 3:4],
                                 out=np.zeros_like(blurred[..., :3]), where=blurred[..., 3:4] > 1e-10)
    return Image.fromarray(np.rint(np.clip(blurred, 0, 1) * 255).astype(np.uint8))


def pane_mask(job):
    size = tuple(job["size"])
    mask = Image.new("L", (size[0] * 2, size[1] * 2))
    for window in job["windows"]:
        layout = window["layout"]
        x, y, width, height = window["rect"]
        cw, ch = width / layout["columns"], height / layout["lines"]
        # Match render-panes.py, including its capped raster cell dimensions.
        scale = min(1, 24 / ch)
        rw, rh = max(1, round(cw * scale)), max(1, round(ch * scale))
        sx, sy = cw / rw, ch / rh
        local = Image.new("L", (round(width * 2), round(height * 2)))
        brush = ImageDraw.Draw(local)
        for pane in layout["panes"]:
            left = max(0, pane["col"] * cw - max(1, rw // 4) * sx)
            right = min(width, (pane["col"] + pane["width"]) * cw + max(1, rw // 4) * sx)
            top = pane["row"] * ch + 2 * sy
            bottom = (pane["row"] + pane["height"]) * ch - 5 * sy
            if right > left and bottom > top:
                brush.rounded_rectangle((left * 2, top * 2, right * 2 - 1, bottom * 2 - 1),
                                        radius=ch * 1.8, fill=255)
        for hole in layout.get("holes", []):
            brush.rectangle((hole["col"] * cw * 2, hole["row"] * ch * 2,
                             (hole["col"] + hole["width"]) * cw * 2 - 1,
                             (hole["row"] + hole["height"]) * ch * 2 - 1), fill=0)
        mask.paste(local, (round(x * 2), round(y * 2)))
    return mask.resize(size, Image.Resampling.BOX)


def composite(job, source):
    size = tuple(job["size"])
    if min(size) <= 0 or size[0] * size[1] > 32000000:
        raise ValueError("Unsupported background dimensions")
    sharp = tile(source, size)
    soft = tile(blurred_tile(source), size)
    mask = pane_mask(job)
    # Copy pane interiors and clear gutters exactly. Only the antialiased edge
    # pixels need premultiplied interpolation; never round-trip through RGBa.
    result = np.array(Image.composite(soft, sharp, mask))
    coverage = np.asarray(mask)
    edge = (coverage > 0) & (coverage < 255)
    weight = coverage[edge, None].astype(np.float64) / 255
    foreground = np.asarray(soft)[edge].astype(np.float64) / 255
    background = np.asarray(sharp)[edge].astype(np.float64) / 255
    alpha = foreground[:, 3:4] * weight + background[:, 3:4] * (1 - weight)
    premultiplied = (foreground[:, :3] * foreground[:, 3:4] * weight
                     + background[:, :3] * background[:, 3:4] * (1 - weight))
    rgb = np.divide(premultiplied, alpha, out=np.zeros_like(premultiplied), where=alpha > 1e-10)
    result[edge] = np.rint(np.clip(np.concatenate((rgb, alpha), axis=1), 0, 1) * 255).astype(np.uint8)
    return Image.fromarray(result)


if __name__ == "__main__":
    with Image.open(sys.argv[1]) as image:
        result = composite(json.load(sys.stdin), image.convert("RGBA"))
    result.save(sys.argv[2], compress_level=1)
