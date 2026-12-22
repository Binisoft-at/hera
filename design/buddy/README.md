# Hera's figure

One 3D model, nine poses, all pictures of her inside the app. The app icon is the owner's own picture (`design/icon-1024.png`).

- `shapes.py`: her body, arms, feet, band and small heart as numbers.
- `poses.py`: the nine poses. Only arms, eyes, mouth and a small lean change.
- `scene.py`: material, light and camera in Blender (Cycles).
- `export.py`: cuts, reduces and writes the image sets and `manifest.json`.

```bash
python3.13 -m venv venv && venv/bin/pip install bpy scipy scikit-image pillow
mkdir -p renders && for kind in figure avatar; do venv/bin/python design/buddy/scene.py all $kind 1024 32 "$PWD/renders/$kind-{}.png"; done
venv/bin/python design/buddy/export.py "$PWD/renders"
```

This is the first master, made from the description of the character in the owner's design system and measured against the approved app icon. It counts as a proposal until the owner has
approved it. There is no view from the side or from behind yet.
