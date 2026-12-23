"""Blender 5.3. Run in background on the blank V2 file. X/Z are the front plane."""

import math
import re
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np

args = sys.argv[sys.argv.index("--") + 1 :]
label = args[0].upper()
if not re.fullmatch("[A-Z]{1,2}", label):
    raise ValueError("Expected one or two letters A–Z")
pixels, samples = int(args[1]), int(args[2])
out = Path(args[3]).resolve()
folder = Path(__file__).resolve().parent
out.parent.mkdir(exist_ok=True, parents=True)
height = float(args[4]) if len(args) > 4 else 2.59
center = float(args[5]) if len(args) > 5 else (-1.53 if len(label) == 2 else -1.625)
depth = float(args[6]) if len(args) > 6 else 0.138
toning = float(args[7]) if len(args) > 7 else 0.135
scene = bpy.context.scene
if sys.platform == "darwin":
    devices = bpy.context.preferences.addons["cycles"].preferences
    devices.compute_device_type = "METAL"
    devices.get_devices()
    if any(device.type == "METAL" for device in devices.devices):
        for device in devices.devices:
            device.use = device.type == "METAL"
        scene.cycles.device = "GPU"
scene.cycles.samples = samples
scene.cycles.adaptive_min_samples = min(samples, 24)
scene.render.resolution_x = scene.render.resolution_y = pixels
scene.render.image_settings.color_depth = "16" if pixels > 1024 else "8"
head = next(o for o in scene.objects if "crown" in o.name)
# Keep an editable text master as well as the stamped mesh.
text = bpy.data.curves.new("Type master / Courier Prime Bold", "FONT")
text.font = bpy.data.fonts.load(str(folder / "CourierPrime-Bold.ttf"))
text.font.pack()
text.body = label
text.resolution_u = 12
text.space_character = 1.13 if len(label) == 2 else 1.02
text.fill_mode = "BOTH"
master = bpy.data.objects.new("Stamp  /  " + label, text)
collection = bpy.data.collections.new("04   /   Type master")
scene.collection.children.link(collection)
collection.objects.link(master)
bpy.context.view_layer.update()
evaluated = master.evaluated_get(bpy.context.evaluated_depsgraph_get())
bm = bmesh.new()
bm.from_mesh(evaluated.to_mesh())
evaluated.to_mesh_clear()
bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.000001)
paths = np.array(
    [[(v.co.x, v.co.y) for v in e.verts] for e in bm.edges if e.is_boundary]
)
bm.free()
lo, hi = paths.min(axis=(0, 1)), paths.max(axis=(0, 1))
scale = min(height / (hi[1] - lo[1]), 4.60 / (hi[0] - lo[0]))
origin = np.array([0.0, center]) - (lo + hi) * 0.5 * scale
paths = paths * scale + origin
master.rotation_euler.x = math.pi / 2
master.scale = (scale,) * 3
master.location = (origin[0], -0.2, origin[1])
master.hide_render = True
master.hide_set(True)
low = paths.min(axis=(0, 1))
high = paths.max(axis=(0, 1))
print("STAMP", label, low, high, len(paths), flush=True)
# Only refine the arched surface close to the imprint.
bm = bmesh.new()
bm.from_mesh(head.data)
for margin in (0.32, 0.24, 0.185) if pixels >= 4096 else (0.32, 0.24):
    x0, y0 = low - margin
    x1, y1 = high + margin
    edges = [
        e
        for e in bm.edges
        if all(
            -0.05 + 0.019 * (v.co.x**2 + v.co.z**2) < v.co.y < 0.36
            and x0 < v.co.x < x1
            and y0 < v.co.z < y1
            for v in e.verts
        )
    ]
    bmesh.ops.subdivide_edges(bm, edges=edges, cuts=1, use_grid_fill=True)
for f in bm.faces:
    f.smooth = True
bm.to_mesh(head.data)
bm.free()
mesh = head.data
mesh.update()
coords = np.empty((len(mesh.vertices), 3), np.float32)
mesh.vertices.foreach_get("co", coords.ravel())
x, y, z = coords.T
sel = (
    (y < 0.35)
    & (x > low[0] - 0.16)
    & (x < high[0] + 0.16)
    & (z > low[1] - 0.16)
    & (z < high[1] + 0.16)
)
# Signed outline distance sampled in millimeters. Negative outside.
step = 0.005
x0, y0 = low - 0.20
U, V = np.meshgrid(
    np.arange(x0, high[0] + 0.22, step), np.arange(y0, high[1] + 0.22, step)
)
dist = np.full(U.shape, 0.22**2)
inside = np.zeros(U.shape, bool)
for (ax, ay), (bx, by) in paths:
    dx = bx - ax
    dy = by - ay
    if dx * dx + dy * dy < 1e-14:
        continue
    rows = slice(
        max(0, int((min(ay, by) - y0 - 0.23) / step)),
        int((max(ay, by) - y0 + 0.23) / step) + 1,
    )
    cols = slice(
        max(0, int((min(ax, bx) - x0 - 0.23) / step)),
        int((max(ax, bx) - x0 + 0.23) / step) + 1,
    )
    if abs(dy) > 1e-10:
        q = V[rows]
        inside[rows] ^= ((q > ay) != (q > by)) & (U[rows] < ax + (q - ay) * dx / dy)
    u = U[rows, cols] - ax
    v = V[rows, cols] - ay
    t = np.clip((dx * u + dy * v) / (dx * dx + dy * dy), 0.0, 1.0)
    d2 = (u - t * dx) ** 2 + (v - t * dy) ** 2
    dist[rows, cols] = np.minimum(dist[rows, cols], d2)
signed = np.where(inside, 1.0, -1.0) * np.sqrt(dist)


def smooth(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def sample(a):
    px = (x[sel] - x0) / step
    py = (z[sel] - y0) / step
    i = px.astype(int)
    j = py.astype(int)
    h = px - i
    k = py - j
    return (1 - k) * ((1 - h) * a[j, i] + h * a[j, i + 1]) + k * (
        (1 - h) * a[j + 1, i] + h * a[j + 1, i + 1]
    )


def soften(a, sigma):
    v = np.arange(-18, 19) * step
    kernel = np.exp(-0.5 * (v / sigma) ** 2)
    kernel /= kernel.sum()
    for axis in (0, 1):
        a = np.apply_along_axis(lambda u: np.convolve(u, kernel, "same"), axis, a)
    return a


relief = sample(soften(smooth((signed + 0.074) / 0.19), 0.025))
shade = sample(soften(smooth((signed + 0.017) / 0.083), 0.018))
weights = np.zeros(len(coords), np.float32)
weights[sel] = shade
# Restore the exact crown curvature under the stamp before displacing.
r2 = x[sel] ** 2 + z[sel] ** 2
y[sel] = y[sel] + (0.019 * r2 - y[sel]) * sample(smooth((signed + 0.147) / 0.052))
mesh.vertices.foreach_set("co", coords.ravel())
mesh.update()
head.shape_key_add(name="Blank")
imprint = head.shape_key_add(name="Impression  /  " + label)
y[sel] += depth * relief
imprint.data.foreach_set("co", coords.ravel())
imprint.value = 1
mesh.attributes.new(name="Cavity", type="FLOAT", domain="POINT").data.foreach_set(
    "value", weights
)
mat = mesh.materials[0].copy()
mat.name = "Polished silver   /   Stamped"
mesh.materials[0] = mat
nt = mat.node_tree
surf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
attr = nt.nodes.new("ShaderNodeAttribute")
attr.attribute_name = "Cavity"
attr.location = (-1100, 380)
strength = nt.nodes.new("ShaderNodeMath")
strength.operation = "MULTIPLY"
strength.location = (-840, 380)
strength.label = "Impression strength"
nt.links.new(attr.outputs["Fac"], strength.inputs[0])
strength.inputs[1].default_value = 1.0
driver = strength.inputs[1].driver_add("default_value").driver
driver.type = "AVERAGE"
var = driver.variables.new()
var.name = "depth"
var.type = "SINGLE_PROP"
var.targets[0].id_type = "KEY"
var.targets[0].id = mesh.shape_keys
var.targets[0].data_path = imprint.path_from_id("value")
for k, port, base, target in [
    (
        0,
        "Base Color",
        (0.78, 0.768, 0.75, 1),
        (toning, toning * 0.99, toning * 0.97, 1),
    ),
    (1, "Roughness", (0.095,) * 4, (0.35,) * 4),
]:
    mix = nt.nodes.new("ShaderNodeMixRGB")
    mix.location = (-570, 370 - k * 300)
    mix.label = "Recess / " + port
    mix.inputs[1].default_value = base
    mix.inputs[2].default_value = target
    nt.links.new(strength.outputs[0], mix.inputs[0])
    nt.links.new(mix.outputs[0], surf.inputs[port])
head["Stamp"] = label
head["Depth (mm)"] = depth
scene.render.filepath = "//" + out.name + ".png"
bpy.context.preferences.filepaths.save_version = 0
if pixels >= 4096:
    bpy.ops.wm.save_as_mainfile(
        filepath=str(out.with_suffix(".blend")), compress=True, relative_remap=False
    )
scene.render.filepath = str(out.with_suffix(".png"))
bpy.ops.render.render(write_still=True)
