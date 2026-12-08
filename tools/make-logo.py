"""Builds media/logo.tga, the picture in the settings window header, from media/art/logo.png
(sandy's logo, already on a clear background).

Crops to the art, scales with premultiplied alpha (no dark fringe on the soft edges) and puts it
in the top-left corner of a 1024x512 texture. Prints the size it uses for Options.lua.

Usage: python3 tools/make-logo.py  (needs Pillow)
"""
from PIL import Image

im = Image.open("media/art/logo.png").convert("RGBA")
im = im.crop(im.split()[3].getbbox())
w, h = im.size
out_w = 1024
out_h = round(h * out_w / w)
small = im.convert("RGBa").resize((out_w, out_h), Image.LANCZOS).convert("RGBA")
canvas = Image.new("RGBA", (1024, 512), (0, 0, 0, 0))
canvas.paste(small, (0, 0))
canvas.save("media/logo.tga")
print("logo uses %dx%d of 1024x512" % (out_w, out_h))
