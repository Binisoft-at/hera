"""Writes the app icons from design/icon-1024.png: python design/icon.py

That picture is the owner's approved icon. The iPhone and the App Store get exactly that file. The Mac shows icons in a rounded shape with
room around it, and the Watch cuts a circle, so there the ground around Hera goes on a little further. She herself is never redrawn."""
import json, os, shutil

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = f"{ROOT}/design/icon-1024.png"
IOS, WATCH = f"{ROOT}/App/Resources/Assets.xcassets/AppIcon.appiconset", f"{ROOT}/Watch/Resources/Assets.xcassets/AppIcon.appiconset"
source = Image.open(SOURCE)
assert source.size == (1024, 1024) and source.mode == "RGB"

def contents(folder, images):
    with open(f"{folder}/Contents.json", "w") as file:
        file.write(json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n")

shutil.copyfile(SOURCE, f"{IOS}/AppIcon-1024.png")
images = [{"filename": "AppIcon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}]

# Watch: 87 % of the size, the outermost colours carried on to the edge and softened there.
inner = 892; edge = (1024 - inner) // 2
small = np.asarray(source.resize((inner, inner), Image.LANCZOS)).astype(np.float32)
calm = small.copy()   # the four outermost lines without the light around her hands, which would be drawn out into stripes
for line in (np.s_[0], np.s_[-1], np.s_[:, 0], np.s_[:, -1]):
    wide = np.pad(calm[line], ((120, 120), (0, 0)), mode="edge")
    calm[line] = np.median(np.lib.stride_tricks.sliding_window_view(wide, 241, axis=0), axis=-1)
ground = np.pad(calm, ((edge, edge), (edge, edge), (0, 0)), mode="edge")
ground[edge + 1:-edge - 1, edge + 1:-edge - 1] = small[1:-1, 1:-1]
ground = Image.fromarray(ground.round().astype(np.uint8))
soft = ground.filter(ImageFilter.GaussianBlur(26))
keep = Image.new("L", (1024, 1024), 0)
ImageDraw.Draw(keep).rectangle((edge + 4, edge + 4, 1019 - edge, 1019 - edge), fill=255)
Image.composite(ground, soft, keep.filter(ImageFilter.GaussianBlur(3))).save(f"{WATCH}/AppIcon-1024.png", optimize=True)

# Mac: Apple's grid, 824 of 1024 points with a soft shadow.
mask = Image.new("L", (2048, 2048), 0)
ImageDraw.Draw(mask).rounded_rectangle((200, 200, 1847, 1847), 372, fill=255)
mask = mask.resize((1024, 1024), Image.LANCZOS)
shade = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0)); shade.putalpha(mask.point(lambda v: v * 90 // 255))
mac = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
mac.alpha_composite(shade.filter(ImageFilter.GaussianBlur(12)).crop((0, 0, 1024, 1012)), (0, 12))
tile = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0)); tile.paste(source.resize((824, 824), Image.LANCZOS), (100, 100)); tile.putalpha(mask)
mac.alpha_composite(tile)
mac.save(f"{ROOT}/design/icon-mac-1024.png", optimize=True)
for size in (16, 32, 128, 256, 512):
    for scale in (1, 2):
        name = f"mac-{size}{'@2x' if scale == 2 else ''}.png"
        (mac if size * scale == 1024 else mac.resize((size * scale, size * scale), Image.LANCZOS)).save(f"{IOS}/{name}", optimize=True)
        images.append({"filename": name, "idiom": "mac", "scale": f"{scale}x", "size": f"{size}x{size}"})
contents(IOS, images)
