"""Builds Hera's figure in Blender and renders one pose. Usage: python scene.py <pose> <kind> <pixels> <samples> <out.png>
kind: figure (whole body, transparent), avatar (body and face only, transparent), icon (full square)."""
import sys, math, json
import numpy as np
import bpy
from mathutils import Vector
import shapes as S
from poses import POSES

def srgb(h, a=1.0):
    c = [((h >> k) & 255) / 255 for k in (16, 8, 0)]
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c) + (a,)

import os
EXTRA = os.environ.get("EXTRA", "band").split(",")
BODY, LIGHT, SHADE, FACE = 0xF37392, 0xFFB2C1, 0xC9496C, 0x17213B
WARM, WARM_EDGE, BRAND = 0xFFE3A6, 0xFF9A5C, 0xCF426F

def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)

def mesh(name, v, f, material, smooth=2, parent=None):
    m = bpy.data.meshes.new(name)
    m.from_pydata([tuple(p) for p in np.asarray(v)], [], [tuple(int(i) for i in q) for q in f])
    m.update(); m.validate()
    o = bpy.data.objects.new(name, m); bpy.context.collection.objects.link(o)
    m.polygons.foreach_set("use_smooth", [True] * len(m.polygons))
    if smooth:
        s = o.modifiers.new("soft", "SMOOTH"); s.iterations = smooth; s.factor = 0.5
    m.materials.append(material)
    if parent: o.parent = parent
    return o

def nodes(name):
    m = bpy.data.materials.new(name)
    if not m.node_tree: m.use_nodes = True
    t = m.node_tree
    p = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
    return m, t, p

def put(p, **k):
    for name, value in k.items():
        s = p.inputs.get(name.replace("_", " "))
        if s is None: print("no input", name); continue
        s.default_value = value

def skin(name="skin", glow=False, dim=1.0):
    """Matte satin with a very fine grain, a little light under the surface and a soft light edge."""
    m, t, p = nodes(name)
    put(p, Base_Color=srgb(BODY), Roughness=0.62, Subsurface_Weight=0.22, Subsurface_Scale=0.05, Sheen_Weight=0.35, Sheen_Roughness=0.42)
    p.inputs["Subsurface Radius"].default_value = (1.0, 0.38, 0.34)
    p.inputs["Sheen Tint"].default_value = srgb(0xFFE1E8)
    p.inputs["Specular IOR Level"].default_value = 0.32
    N, L = t.nodes, t.links
    noise = N.new("ShaderNodeTexNoise"); noise.inputs["Scale"].default_value = 95; noise.inputs["Detail"].default_value = 3
    co = N.new("ShaderNodeTexCoord"); L.new(co.outputs["Object"], noise.inputs["Vector"])
    bump = N.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = 0.16; bump.inputs["Distance"].default_value = 0.004
    L.new(noise.outputs["Fac"] if "Fac" in noise.outputs else noise.outputs[0], bump.inputs["Height"]); L.new(bump.outputs["Normal"], p.inputs["Normal"])
    # Deeper colour towards the bottom and the edge, as in the reference.
    sep = N.new("ShaderNodeSeparateXYZ"); L.new(co.outputs["Object"], sep.inputs[0])
    ramp = N.new("ShaderNodeMapRange"); ramp.inputs["From Min"].default_value = -0.5; ramp.inputs["From Max"].default_value = 0.45
    L.new(sep.outputs["Z"], ramp.inputs["Value"])
    mix = N.new("ShaderNodeMix"); mix.data_type = "RGBA"
    mix.inputs[6].default_value = srgb(0xF4657F); mix.inputs[7].default_value = srgb(0xFF879C)
    L.new(ramp.outputs[0], mix.inputs[0])
    colour = mix.outputs[2]
    if glow:
        a = N.new("ShaderNodeAttribute"); a.attribute_name = "glow"
        g = N.new("ShaderNodeMix"); g.data_type = "RGBA"; g.inputs[7].default_value = srgb(0xFF7A55)
        L.new(a.outputs["Fac"], g.inputs[0]); L.new(colour, g.inputs[6]); colour = g.outputs[2]
        k = N.new("ShaderNodeMath"); k.operation = "MULTIPLY"; k.inputs[1].default_value = 0.42 * dim
        L.new(a.outputs["Fac"], k.inputs[0]); L.new(k.outputs[0], p.inputs["Emission Strength"])
        p.inputs["Emission Color"].default_value = srgb(0xFF6A45)
    L.new(colour, p.inputs["Base Color"])
    return m

def warm(name, strength, edge=None, along=False):
    m, t, p = nodes(name)
    put(p, Base_Color=srgb(WARM), Roughness=0.5, Emission_Strength=strength)
    p.inputs["Emission Color"].default_value = srgb(WARM)
    if along:
        N, L = t.nodes, t.links
        co = N.new("ShaderNodeTexCoord"); sep = N.new("ShaderNodeSeparateXYZ"); L.new(co.outputs["Object"], sep.inputs[0])
        r = N.new("ShaderNodeMapRange"); r.inputs["From Min"].default_value = -0.42; r.inputs["From Max"].default_value = 0.10
        r.inputs["To Min"].default_value = 0.16 * strength; r.inputs["To Max"].default_value = strength
        r.interpolation_type = "SMOOTHSTEP"
        L.new(sep.outputs["X"], r.inputs["Value"]); L.new(r.outputs[0], p.inputs["Emission Strength"])
        r2 = N.new("ShaderNodeMapRange"); r2.inputs["From Min"].default_value = -0.45; r2.inputs["From Max"].default_value = 0.05; L.new(sep.outputs["X"], r2.inputs["Value"])
        mix = N.new("ShaderNodeMix"); mix.data_type = "RGBA"; mix.inputs[6].default_value = srgb(0xFFB39A); mix.inputs[7].default_value = srgb(WARM)
        L.new(r2.outputs[0], mix.inputs[0]); L.new(mix.outputs[2], p.inputs["Base Color"]); L.new(mix.outputs[2], p.inputs["Emission Color"])
    return m

def dark():
    m, t, p = nodes("face"); put(p, Base_Color=srgb(FACE), Roughness=0.38); p.inputs["Specular IOR Level"].default_value = 0.35
    return m

def build(pose, kind="figure"):
    body = S.Heart()
    avatar = kind == "avatar"
    root = bpy.data.objects.new("root", None); bpy.context.collection.objects.link(root)
    top = bpy.data.objects.new("body_root", None); bpy.context.collection.objects.link(top); top.parent = root
    v, f = body.mesh()
    sk, sg = skin(), skin("belly", glow=True, dim=pose.get("glow", 1))
    o = mesh("body", v, f, sg, smooth=6, parent=top)
    # The glow around the small heart and along the band, painted on the belly.
    hx, hz, hs = 0.0, (-0.128 if not avatar else -0.17), 0.222
    bx = np.linspace(-0.45, 0.52, 100); line = np.c_[bx, S.band_line(bx)]
    d1 = np.hypot(v[:, 0] - hx, (v[:, 2] - hz)) / 0.155
    d2 = np.min(np.hypot(v[:, None, 0] - line[None, :, 0], v[:, None, 2] - line[None, :, 1]), 1) / 0.055
    right = np.clip((v[:, 0] + 0.30) / 0.45, 0, 1)
    g = np.clip((np.exp(-d1 ** 2 * 1.1) if not avatar or 'heart' in EXTRA else 0) + (0.55 * np.exp(-d2 ** 2) * right if not avatar or 'band' in EXTRA else 0), 0, 1) * (v[:, 1] < 0.02)
    a = o.data.attributes.new("glow", "FLOAT", "POINT"); a.data.foreach_set("value", (g * pose.get("glow", 1)).astype(np.float32))
    k = pose.get("glow", 1)
    if not avatar or "band" in EXTRA: v, f = S.band(body); mesh("band", v, f, warm("band", 0.92 * k, along=True), smooth=3, parent=top)
    if not avatar or "heart" in EXTRA: v, f = S.small_heart(body, (hx, hz), hs); mesh("small_heart", v, f, warm("heart", 0.70 * k), smooth=2, parent=top)
    ink = dark()
    big = 1.32 if avatar else 1.0
    ex, ez, w, h = 0.122 * (1.10 if avatar else 1), 0.170, 0.051 * big, 0.099 * (1.24 if avatar else 1)
    look = pose.get("look", (0, 0))
    for side, name in ((-1, "eye_L"), (1, "eye_R")):
        eye = pose.get("eyes", "open")
        if isinstance(eye, tuple): eye = eye[0 if side < 0 else 1]
        if eye == "open": v, f = S.eye_open(body, side * ex, ez, w, h, look)
        elif eye == "smile": v, f = S.curve_on_face(body, side * ex, ez + 0.014, 0.082 * big, -0.030, 0.0105 * big)
        else: v, f = S.curve_on_face(body, side * ex, ez, 0.084 * big, 0.026, 0.0105 * big)
        mesh(name, v, f, ink, smooth=1, parent=top)
    mw, mb, sk_ = pose.get("mouth", (0.120, 0.030, 0))
    v, f = S.curve_on_face(body, look[0] * 0.6, 0.068 - (0.012 if avatar else 0), mw * (1.18 if avatar else 1), mb * (1.1 if avatar else 1), 0.0098 * big, sk_)
    mesh("mouth", v, f, ink, smooth=1, parent=top)
    if not avatar:
        for side, key in ((-1, "left"), (1, "right")):
            v, f = S.arm(body, side, **pose[key]); mesh("arm_" + "LR"[side > 0], v, f, sk, smooth=3, parent=top)
            v, f = S.foot(side); mesh("foot_" + "LR"[side > 0], v, f, sk, smooth=3, parent=root)
    # Lean and tilt around the feet.
    top.location = (0, 0, -0.45 + pose.get("lift", 0)); 
    for c in top.children: c.location = (0, 0, 0.45)
    top.rotation_euler = (math.radians(pose.get("lean", 0)), math.radians(pose.get("tilt", 0)), math.radians(pose.get("turn", 0)))
    return root

def area(name, where, to, size, power, colour):
    l = bpy.data.lights.new(name, "AREA"); l.energy = power; l.size = size; l.color = srgb(colour)[:3]
    o = bpy.data.objects.new(name, l); bpy.context.collection.objects.link(o); o.location = where
    o.rotation_euler = (Vector(to) - Vector(where)).to_track_quat("-Z", "Y").to_euler()
    return o

def light(power=1.0):
    area("key", (-1.7, -2.3, 2.7), (0, 0, 0.05), 1.7, 112 * power, 0xFFF6F2)
    area("fill", (2.7, -2.0, 0.2), (0, 0, 0), 2.6, 34 * power, 0xFFD2D8)
    area("front", (-0.3, -4.0, -0.5), (0, 0, -0.1), 3.0, 34 * power, 0xFFE9E2)
    area("edge_R", (2.0, 1.5, 1.2), (0, 0, 0.1), 1.2, 95 * power, 0xFFD6E2)
    area("edge_L", (-2.1, 1.4, 1.4), (0, 0, 0.1), 1.2, 80 * power, 0xFFE8EC)
    area("top", (0, 0.9, 2.6), (0, 0, 0.2), 1.6, 42 * power, 0xFFEFF2)
    w = bpy.data.worlds.new("w"); bpy.context.scene.world = w
    if not w.node_tree: w.use_nodes = True
    b = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND"); b.inputs[0].default_value = srgb(0xFFDDDC); b.inputs[1].default_value = 0.27 * power

def camera(scale, centre=(0, 0)):
    c = bpy.data.cameras.new("c"); c.type = "ORTHO"; c.ortho_scale = scale
    o = bpy.data.objects.new("c", c); bpy.context.collection.objects.link(o)
    o.location = (centre[0], -5, centre[1]); o.rotation_euler = (math.pi / 2, 0, 0)
    bpy.context.scene.camera = o; return o

def render(px, samples, out, transparent=True):
    s = bpy.context.scene
    s.render.threads_mode = "FIXED"; s.render.threads = int(os.environ.get("THREADS", "2")); s.render.engine = "CYCLES"; s.cycles.device = "CPU"; s.cycles.samples = samples
    s.cycles.use_denoising = True
    try: s.cycles.denoiser = "OPENIMAGEDENOISE"
    except Exception as e: print("denoiser", e)
    s.cycles.max_bounces = 6; s.cycles.use_adaptive_sampling = True
    s.render.resolution_x = s.render.resolution_y = px; s.render.film_transparent = transparent
    s.view_settings.view_transform = "Standard"; s.view_settings.look = "None"
    s.render.image_settings.file_format = "PNG"; s.render.image_settings.color_mode = "RGBA" if transparent else "RGB"
    s.render.image_settings.color_depth = "8"; s.render.filepath = out
    bpy.ops.render.render(write_still=True)

if __name__ == "__main__":
    names, kind, px, samples, out = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), sys.argv[5]
    for pose in (POSES if names == "all" else names.split(",")):
        clear(); root = build(POSES[pose], kind); light()
        if kind == "avatar": camera(1.12, (0, 0.0))
        else: camera({"figure": 1.48, "icon": 1.46, "round": 1.62}[kind], (0, -0.045))
        render(px, samples, out.replace("{}", pose))
