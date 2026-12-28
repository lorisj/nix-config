"""Dark translucent panes over Kitty's blurred background.

Input is a Neovim grid layout. Output is Kitty graphics protocol with replies
disabled, behind text, restoring the cursor and replacing only our own image.
The plain tint and rim are translucent. The companion Kitty watcher
handles background-only blur. Neither layer captures or blurs rendered text.
"""
import base64
import fcntl
import json
import math
import os
import struct
import sys
import termios
import zlib


def cell_size():
    try:
        fd = os.open("/dev/tty", os.O_RDONLY | os.O_NOCTTY)
        try:
            rows, cols, width, height = struct.unpack("HHHH", fcntl.ioctl(fd, termios.TIOCGWINSZ, b"\0" * 8))
        finally:
            os.close(fd)
        if width and height and rows and cols:
            # Preserve cell proportions without rasterizing a huge Retina image.
            scale = min(1, 24 / (height / rows))
            return max(1, round(width / cols * scale)), max(1, round(height / rows * scale))
    except OSError:
        pass
    return 10, 20


def raster(layout, cell=(10, 20)):
    cw, ch = cell
    width, height = layout["columns"] * cw, layout["lines"] * ch
    if not 0 < width * height <= 16000000:
        raise ValueError("Unsupported terminal dimensions")
    canvas = bytearray(width * height * 4)
    for pane in layout["panes"]:
        # The rim belongs outside the text viewport. Insetting it caused the
        # first/last glyphs (and terminal cell backgrounds) to cross the edge.
        # Use part of the existing split separator, leaving an open gutter.
        outset = max(1, cw // 4)
        left = max(0, pane["col"] * cw - outset)
        right = min(width, (pane["col"] + pane["width"]) * cw + outset)
        top = max(0, pane["row"] * ch + 2)
        bottom = min(height, (pane["row"] + pane["height"]) * ch - 5)
        if right <= left or bottom <= top:
            continue
        radius = min(ch * .9, (right - left) / 2, (bottom - top) / 2)
        half_w, half_h = (right - left) / 2, (bottom - top) / 2
        center_x, center_y = (left + right) / 2, (top + bottom) / 2
        edge_width = math.ceil(radius + 2)
        # A uniform near-black tint darkens the pane while letting the blurred
        # wallpaper show through. No noise or surface pattern is added.
        fill = (8, 10, 14, 94)
        row = bytes(fill) * (right - left)
        for y in range(top, bottom):
            start = (y * width + left) * 4
            canvas[start:start + (right - left) * 4] = row
            edge_x = range(left, right) if y < top + 2 or y >= bottom - 2 else (
                list(range(left, min(right, left + edge_width)))
                + list(range(max(left + edge_width, right - edge_width), right)))
            for x in edge_x:
                qx = abs(x + .5 - center_x) - half_w + radius
                qy = abs(y + .5 - center_y) - half_h + radius
                distance = math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - radius
                coverage = min(1, max(0, .5 - distance))
                rim = min(1, max(0, 1.3 + distance)) * coverage * .10
                alpha = fill[3] / 255 * coverage
                out_alpha = rim + alpha * (1 - rim)
                rgb = [round((c * alpha * (1 - rim) + b * rim) / out_alpha) if out_alpha else 0
                       for c, b in zip(fill[:3], (212, 214, 209))]
                at = (y * width + x) * 4
                canvas[at:at + 4] = bytes((*rgb, round(out_alpha * 255)))
    for hole in layout.get("holes", []):
        left, right = max(0, hole["col"] * cw), min(width, (hole["col"] + hole["width"]) * cw)
        top, bottom = max(0, hole["row"] * ch), min(height, (hole["row"] + hole["height"]) * ch)
        for y in range(top, bottom):
            start = (y * width + left) * 4
            canvas[start:start + max(0, right - left) * 4] = b"\0" * max(0, right - left) * 4
    return width, height, bytes(canvas)


def encode(layout, cell=None):
    width, height, rgba = raster(layout, cell or cell_size())
    data = base64.b64encode(zlib.compress(rgba)).decode("ascii")
    esc, image_id = "\x1b", layout["image_id"]
    output = [esc + "7", esc + "[1;1H", f"{esc}_Ga=d,d=I,i={image_id},q=2;{esc}\\"]
    for offset in range(0, len(data), 4096):
        settings = (f"a=T,f=32,o=z,s={width},v={height},c={layout['columns']},r={layout['lines']},"
                    f"i={image_id},z=-1,C=1,q=2,") if offset == 0 else ""
        more = int(offset + 4096 < len(data))
        output.append(f"{esc}_G{settings}m={more};{data[offset:offset + 4096]}{esc}\\")
    output.append(esc + "8")
    return "".join(output)


if __name__ == "__main__":
    sys.stdout.write(encode(json.load(sys.stdin)))
