"""Turns the rendered pictures into the files of the app: python export.py <folder with the renders>
Writes the image sets of Hera, the app icons of iPhone, Mac and Watch, and design/buddy/manifest.json."""
import json, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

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
        file = f"{name.replace('hera_', 'hera_', 1).replace('avatar_', 'avatar_front_').replace('figure_', 'buddy_front_')}_transparent_{VERSION}@{scale}x.png"
        save(small(image, size), f"{folder}/{file}", what | {"scale": scale})
        images.append({"filename": file, "idiom": "universal", "scale": f"{scale}x"})
    write(f"{folder}/Contents.json", info(images))

figures = {s: Image.open(f"{SRC}/figure-{s}.png").convert("RGBA") for s in STATES}
boxes = np.array([f.getchannel("A").point(lambda v: 255 if v > 10 else 0).getbbox() for f in figures.values()])
left, top, right, bottom = boxes[:, 0].min(), boxes[:, 1].min(), boxes[:, 2].max(), boxes[:, 3].max()
half = max(512 - left, right - 512) + 4; top -= 4; bottom += 4
RATIO = 1.25
height = max(bottom - top, 2 * half / RATIO); half = height * RATIO / 2; top = bottom - height
box = tuple(int(round(v)) for v in (512 - half, top, 512 + half, bottom))
print("one frame for all poses", box, "width to height", (box[2] - box[0]) / (box[3] - box[1]))
app, shared = f"{ROOT}/App/Resources/Assets.xcassets/Hera", f"{ROOT}/Shared/Design/Hera.xcassets"
write(f"{app}/Contents.json", json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
write(f"{shared}/Contents.json", json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
for s, f in figures.items():
    f = f.crop(box)
    imageset(app, f"hera_figure_{s}", f, [(2, (420, 336)), (3, (630, 504))], {"asset": "buddy", "view": "front", "state": s})
for s in STATES:
    imageset(shared, f"hera_avatar_{s}", Image.open(f"{SRC}/avatar-{s}.png"), [(2, (128, 128)), (3, (192, 192))], {"asset": "avatar", "view": "front", "state": s})

# App icon: her whole figure on the brand colour, square and without transparency. The systems cut their own shape out of it.
def ground(top_colour, bottom_colour, light, n=1024):
    y, x = np.mgrid[0:n, 0:n] / (n - 1)
    t = np.clip(0.25 * x + 0.75 * y, 0, 1)[..., None]
    c = np.array(top_colour) * (1 - t) + np.array(bottom_colour) * t
    glow = np.exp(-(((x - 0.38) / 0.55) ** 2 + ((y - 0.30) / 0.50) ** 2))[..., None]
    c = c + (np.array(light) - c) * 0.42 * glow
    return Image.fromarray(np.clip(c + np.random.default_rng(1).uniform(-0.6, 0.6, c.shape), 0, 255).astype(np.uint8), "RGB").convert("RGBA")

def icon(figure, back, shadow, up=0):
    image = back.copy(); box = figure.getchannel("A").getbbox()
    s = Image.new("RGBA", image.size, (0, 0, 0, 0)); d = ImageDraw.Draw(s)
    w, y = (box[2] - box[0]) * 0.27, box[3] - 14 - up
    d.ellipse((512 - w, y - 26, 512 + w, y + 26), fill=shadow)
    image.alpha_composite(s.filter(ImageFilter.GaussianBlur(20)))
    image.alpha_composite(figure, (0, 0)) if not up else image.alpha_composite(figure.crop((0, up, 1024, 1024)), (0, 0))
    return image

BRAND = ground((222, 92, 131), (176, 44, 88), (244, 142, 168))
NIGHT = ground((52, 30, 52), (18, 20, 36), (112, 46, 76))
main = icon(Image.open(f"{SRC}/icon-idle.png").convert("RGBA"), BRAND, (90, 14, 44, 150))
dark = icon(Image.open(f"{SRC}/icon-idle.png").convert("RGBA"), NIGHT, (0, 0, 0, 170))
watch = icon(Image.open(f"{SRC}/round-idle.png").convert("RGBA"), BRAND, (90, 14, 44, 150))
gray = icon(Image.open(f"{SRC}/icon-idle.png").convert("RGBA"), Image.new("RGBA", (1024, 1024), (0, 0, 0, 255)), (0, 0, 0, 0)).convert("L").convert("RGB")
ios, wat = f"{ROOT}/App/Resources/Assets.xcassets/AppIcon.appiconset", f"{ROOT}/Watch/Resources/Assets.xcassets/AppIcon.appiconset"
save(main.convert("RGB"), f"{ios}/AppIcon-1024.png", {"asset": "icon", "variant": "light"})
save(dark.convert("RGB"), f"{ios}/AppIcon-dark-1024.png", {"asset": "icon", "variant": "dark"})
save(gray, f"{ios}/AppIcon-tinted-1024.png", {"asset": "icon", "variant": "tinted"})
save(watch.convert("RGB"), f"{wat}/AppIcon-1024.png", {"asset": "icon", "variant": "watch"})
images = [{"filename": "AppIcon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}]
for look in ("dark", "tinted"):
    images.append({"appearances": [{"appearance": "luminosity", "value": look}], "filename": f"AppIcon-{look}-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"})
# The Mac shows icons in a rounded shape with room around it.
mask = Image.new("L", (2048, 2048), 0); ImageDraw.Draw(mask).rounded_rectangle((200, 200, 1848, 1848), 372, fill=255); mask = mask.resize((1024, 1024), Image.LANCZOS)
mac = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
shade = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0)); shade.putalpha(mask.point(lambda v: v * 90 // 255)); shade = shade.filter(ImageFilter.GaussianBlur(12))
mac.alpha_composite(shade.crop((0, 0, 1024, 1012)), (0, 12))
tile = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0)); tile.paste(small(main, (824, 824)), (100, 100)); tile.putalpha(mask); mac.alpha_composite(tile)
for size in (16, 32, 128, 256, 512):
    for scale in (1, 2):
        name = f"mac-{size}{'@2x' if scale == 2 else ''}.png"
        save(mac if size * scale == 1024 else small(mac, (size * scale, size * scale)), f"{ios}/{name}", {"asset": "icon", "variant": "mac"})
        images.append({"filename": name, "idiom": "mac", "scale": f"{scale}x", "size": f"{size}x{size}"})
write(f"{ios}/Contents.json", info(images))
save(main.convert("RGB"), f"{ROOT}/design/icon-1024.png", {"asset": "icon", "variant": "light"})
save(mac, f"{ROOT}/design/icon-mac-1024.png", {"asset": "icon", "variant": "mac"})
write(f"{HERE}/manifest.json", json.dumps({
    "app": "hera", "version": VERSION, "status": "first master, made from the character description; not yet approved by the owner",
    "source": "design/buddy: shapes.py, poses.py and scene.py (Blender, Cycles), then export.py", "states": STATES, "files": files}, indent=1) + "\n")
print(len(files), "files", sum(f["bytes"] for f in files) // 1024, "KB")
