"""Generates OUTFIT '94 v2 look assets: 3D LUT strip, lens dirt, puddle + snow decal textures. Deterministic (seeded)."""
import sys, os
import numpy as np
from PIL import Image, ImageFilter

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
rng = np.random.default_rng(1994)
N = 32


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def grade(c):
    """c: (...,3) display-referred 0..1 (after AgX). 1994 night film stock: milky blue-black toe, gentle S,
    cool mids, warm practical highlights, hue-selective: warm hues keep saturation, cyan/green pulled back."""
    r, g, b = c[..., 0], c[..., 1], c[..., 2]
    L = 0.2126 * r + 0.7152 * g + 0.0722 * b
    # saturation: base 0.9, warm hues (r > b) keep more, greens/cyans lose more
    warm = np.clip((r - b) * 3.0, 0, 1)
    green = np.clip((g - np.maximum(r, b)) * 4.0, 0, 1)
    sat = 0.86 + 0.04 * warm - 0.25 * green
    c = L[..., None] + (c - L[..., None]) * sat[..., None]
    # split tone: cool shadows/mids, warm highlights
    sh = (1 - smoothstep(0.0, 0.55, L))[..., None]
    hi = smoothstep(0.45, 1.0, L)[..., None]
    c = c * np.array([0.94, 0.99, 1.08])  # white balance toward cold night (sodium lamps stay amber, the rest cools)
    c = c * (1 + sh * np.array([-0.10, 0.0, 0.16])) * (1 + hi * np.array([0.06, 0.02, -0.06]))
    # filmic S-curve on each channel (mild)
    c = np.clip(c, 0, 1)
    s = c * c * (3 - 2 * c)
    c = c + (s - c) * 0.32
    # film toe: lifted, blue-black blacks; soft shoulder
    toe = np.array([0.018, 0.022, 0.034])
    c = toe + c * (0.975 - toe)
    return np.clip(c, 0, 1)


# ---- LUT strip 1024x32: x = b*32 + r, y = g
idx = np.arange(N) / (N - 1)
R, G, B = np.meshgrid(idx, idx, idx, indexing="xy")  # R varies along x, G along y, B along z (axis 2)
cube = np.zeros((N, N * N, 3))
for bi in range(N):
    rr, gg = np.meshgrid(idx, idx, indexing="xy")  # (g rows, r cols)
    col = np.stack([rr, gg, np.full_like(rr, idx[bi])], -1)
    cube[:, bi * N:(bi + 1) * N] = grade(col)
Image.fromarray((cube * 255 + 0.5).astype(np.uint8), "RGB").save(os.path.join(out, "lut_1994.png"))

# ---- lens dirt 1024x576: smudges, specks, a few long wipes. Black = clean.
W, H = 1024, 576
dirt = np.zeros((H, W), np.float32)
yy, xx = np.mgrid[0:H, 0:W]
for _ in range(70):  # soft smudges, more toward the edges
    cx, cy = rng.uniform(0, W), rng.uniform(0, H)
    edge = max(abs(cx / W - 0.5), abs(cy / H - 0.5)) * 2
    rad = rng.uniform(20, 90)
    a = rng.uniform(0.05, 0.25) * (0.4 + edge)
    dirt += a * np.exp(-(((xx - cx) ** 2 + (yy - cy) ** 2) / (2 * rad * rad)))
for _ in range(260):  # specks
    cx, cy = rng.uniform(0, W), rng.uniform(0, H)
    rad = rng.uniform(1.5, 6)
    a = rng.uniform(0.2, 0.7)
    dirt += a * np.exp(-(((xx - cx) ** 2 + (yy - cy) ** 2) / (2 * rad * rad)))
for _ in range(6):  # finger wipes: long thin arcs
    cx, cy = rng.uniform(0, W), rng.uniform(0, H)
    ang = rng.uniform(0, np.pi)
    d = (xx - cx) * np.cos(ang) + (yy - cy) * np.sin(ang)
    p = -(xx - cx) * np.sin(ang) + (yy - cy) * np.cos(ang)
    dirt += 0.12 * np.exp(-(d * d) / (2 * 6 ** 2)) * np.exp(-(p * p) / (2 * 160 ** 2))
noise = Image.fromarray((rng.random((H // 8, W // 8)) * 255).astype(np.uint8)).resize((W, H), Image.BICUBIC)
dirt *= 0.6 + 0.8 * (np.asarray(noise, np.float32) / 255)
dirt = np.clip(dirt, 0, 1)
dirt = 0.42 + 0.58 * dirt  # glow_map multiplies the glow: clean glass keeps 42 %, smudges 100 %
img = Image.fromarray((dirt * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2))
tint = np.stack([np.asarray(img, np.float32) * k for k in (1.0, 0.95, 0.88)], -1)
Image.fromarray(np.clip(tint, 0, 255).astype(np.uint8), "RGB").save(os.path.join(out, "lens_dirt.png"))


def fbm(size, octaves, seed):
    r = np.random.default_rng(seed)
    acc = np.zeros((size, size), np.float32)
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        n = max(2, 4 * 2 ** o)
        layer = Image.fromarray((r.random((n, n)) * 255).astype(np.uint8)).resize((size, size), Image.BICUBIC)
        acc += amp * np.asarray(layer, np.float32) / 255
        tot += amp
        amp *= 0.5
    return acc / tot


# ---- puddle decal 512: albedo RGBA (dark wet tint, alpha = puddle mask), ORM (roughness low)
S = 512
f = fbm(S, 5, 7)
yy, xx = np.mgrid[0:S, 0:S] / (S - 1) * 2 - 1
radial = 1 - np.clip(np.sqrt(xx ** 2 + yy ** 2), 0, 1)
m = smoothstep(0.42, 0.58, f * 0.65 + radial * 0.55)
wet_rim = smoothstep(0.30, 0.48, f * 0.65 + radial * 0.55)  # damp ring around the water
alpha = np.clip(m * 0.95 + (wet_rim - m) * 0.45, 0, 1)
alb = np.zeros((S, S, 4), np.float32)
alb[..., 0], alb[..., 1], alb[..., 2] = 0.05, 0.055, 0.065
alb[..., 3] = alpha
Image.fromarray((alb * 255).astype(np.uint8), "RGBA").save(os.path.join(out, "puddle_albedo.png"))
orm = np.zeros((S, S, 3), np.float32)
orm[..., 0] = 1.0
orm[..., 1] = 0.03 * m + 0.35 * (1 - m)  # mirror water in the middle, damp asphalt on the rim
orm[..., 2] = 0.0
Image.fromarray((orm * 255).astype(np.uint8), "RGB").save(os.path.join(out, "puddle_orm.png"))

# ---- snow cover decal 512: white crust with broken edge, ORM rough, slight normal
f2 = fbm(S, 6, 11)
edge = 1 - np.clip(np.maximum(np.abs(xx), np.abs(yy)), 0, 1)
ms = smoothstep(0.30, 0.42, f2 * 0.7 + edge * 0.6)
sn = np.zeros((S, S, 4), np.float32)
shade = 0.82 + 0.15 * f2
sn[..., 0], sn[..., 1], sn[..., 2] = shade * 0.93, shade * 0.95, shade
sn[..., 3] = ms
Image.fromarray((np.clip(sn, 0, 1) * 255).astype(np.uint8), "RGBA").save(os.path.join(out, "snow_albedo.png"))
gy, gx = np.gradient(f2 * 6.0)
nrm = np.stack([-gx, -gy, np.ones_like(gx)], -1)
nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
Image.fromarray(((nrm * 0.5 + 0.5) * 255).astype(np.uint8), "RGB").save(os.path.join(out, "snow_normal.png"))
print("ok", out)
