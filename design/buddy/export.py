"""Turns the rendered pictures into the files of the app: python export.py <folder with the renders>
Writes the image sets of Hera and design/buddy/manifest.json. The app icon is a picture of its own: see design/icon.py."""
import json, os, sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(os.path.dirname(HERE)); SRC = sys.argv[1]
STATES = ["idle", "listening", "thinking", "explaining", "encouraging", "celebrating", "resting", "uncertain", "supportive"]
VERSION = "v1.0"
files = []

def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True); open(path, "w").write(text)

def info(images, **extra):
    return json.dumps({"images": images, "info": {"author": "xcode", "version": 1}, **extra}, indent=2) + "\n"

def small(image, size):
    """Reduced with the colours weighted by their opacity, so no dark or light seam appears at the edge."""
    a = np.asarray(image.convert("RGBA"), np.float32) / 255
    a[..., :3] *= a[..., 3:]
    parts = [np.asarray(Image.fromarray(a[..., k], "F").resize(size, Image.LANCZOS)) for k in range(4)]
    out = np.clip(np.stack(parts, -1), 0, 1)
    out[..., :3] = np.where(out[..., 3:] > 1 / 512, out[..., :3] / np.maximum(out[..., 3:], 1 / 512), 0)
    return Image.fromarray((np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA")

def save(image, path, what):
    os.makedirs(os.path.dirname(path), exist_ok=True); image.save(path, optimize=True)
    files.append({"file": os.path.relpath(path, ROOT), "pixels": list(image.size), "bytes": os.path.getsize(path), **what})

def imageset(catalog, name, image, sizes, what):
    folder = f"{catalog}/{name}.imageset"; images = []
    for scale, size in sizes:
        file = f"{name.replace('avatar_', 'avatar_front_').replace('figure_', 'buddy_front_')}_transparent_{VERSION}@{scale}x.png"
        save(small(image, size), f"{folder}/{file}", what | {"scale": scale})
        images.append({"filename": file, "idiom": "universal", "scale": f"{scale}x"})
    write(f"{folder}/Contents.json", info(images))

figures = {s: Image.open(f"{SRC}/figure-{s}.png").convert("RGBA") for s in STATES}
boxes = np.array([f.getchannel("A").point(lambda v: 255 if v > 10 else 0).getbbox() for f in figures.values()])
left, top, right, bottom = boxes[:, 0].min(), boxes[:, 1].min(), boxes[:, 2].max(), boxes[:, 3].max()
middle = figures["idle"].width / 2
half = max(middle - left, right - middle) + 3; top -= 3; bottom += 3
RATIO = 1.3           # width to height, the same number as in BuddyFigure.swift
height = max(bottom - top, 2 * half / RATIO); half = height * RATIO / 2; top = bottom - height
box = tuple(int(round(v)) for v in (middle - half, top, middle + half, bottom))
print("one frame for all poses", box, "width to height", (box[2] - box[0]) / (box[3] - box[1]))
app, shared = f"{ROOT}/App/Resources/Assets.xcassets/Hera", f"{ROOT}/Shared/Design/Hera.xcassets"
write(f"{app}/Contents.json", json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
write(f"{shared}/Contents.json", json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
for s, f in figures.items():
    f = f.crop(box)
    imageset(app, f"hera_figure_{s}", f, [(2, (416, 320)), (3, (624, 480))], {"asset": "buddy", "view": "front", "state": s})
for s in STATES:
    imageset(shared, f"hera_avatar_{s}", Image.open(f"{SRC}/avatar-{s}.png"), [(2, (128, 128)), (3, (192, 192))], {"asset": "avatar", "view": "front", "state": s})

write(f"{HERE}/manifest.json", json.dumps({
    "app": "hera", "version": VERSION, "status": "first master, made from the character description and the approved app icon; approved by the owner on 2026-12-22",
    "source": "design/buddy: shapes.py, poses.py and scene.py (Blender, Cycles), then export.py", "states": STATES, "files": files}, indent=1) + "\n")
print(len(files), "files", sum(f["bytes"] for f in files) // 1024, "KB")
