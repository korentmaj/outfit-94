"""Fictional 1994 Chicago street posters + grime stains for wall decals (OUTFIT '94 v2 art pass).
All text, names and venues are invented (Dunleavy = the alderman of the story). Output: assets/look/posters/*.png (RGBA, torn edges, aged paper).
Run: python tools/make_posters.py <repo root>
"""
import os
import random
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = sys.argv[1] if len(sys.argv) > 1 else "."
OUT = os.path.join(ROOT, "assets", "look", "posters")
os.makedirs(OUT, exist_ok=True)
F = "C:/Windows/Fonts/"
W, H = 512, 768


def font(name, size):
    return ImageFont.truetype(F + name, size)


def paper(seed, base=(214, 202, 172)):
    rng = np.random.default_rng(seed)
    n = rng.normal(0, 1, (H // 8, W // 8))
    n = np.array(Image.fromarray(((n - n.min()) / (n.max() - n.min()) * 255).astype(np.uint8)).resize((W, H), Image.BICUBIC)) / 255.0
    fine = rng.normal(0, 1, (H, W)) * 0.04
    stain = np.clip(n * 0.25 + fine, 0, 1)
    img = np.zeros((H, W, 3))
    for i in range(3):
        img[..., i] = base[i] * (0.86 + stain * 0.2) - (1 - n) * 26
    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).convert("RGBA")


def centered(d, y, text, f, fill):
    w = d.textlength(text, font=f)
    d.text(((W - w) / 2, y), text, font=f, fill=fill)


def finish(img, seed, name):
    rng = random.Random(seed)
    # fold creases + wrinkles
    d = ImageDraw.Draw(img)
    for _ in range(3):
        y = rng.randint(120, H - 120)
        d.line([(0, y), (W, y + rng.randint(-8, 8))], fill=(0, 0, 0, 38), width=2)
    x = W // 2 + rng.randint(-10, 10)
    d.line([(x, 0), (x + rng.randint(-6, 6), H)], fill=(0, 0, 0, 30), width=2)
    # weathering: darken + fade with noise
    arr = np.array(img).astype(np.float32)
    nrng = np.random.default_rng(seed)
    blot = nrng.normal(0, 1, (H // 32, W // 32))
    blot = np.array(Image.fromarray(((blot - blot.min()) / (np.ptp(blot) + 1e-6) * 255).astype(np.uint8)).resize((W, H), Image.BICUBIC)) / 255.0
    arr[..., :3] = arr[..., :3] * (0.72 + 0.28 * blot[..., None]) + (1 - blot[..., None]) * 12
    # torn ragged alpha edge + a missing corner
    a = np.full((H, W), 255.0)
    yy, xx = np.mgrid[0:H, 0:W]
    edge = np.minimum(np.minimum(xx, W - 1 - xx), np.minimum(yy, H - 1 - yy)).astype(np.float32)
    rag = nrng.normal(0, 1, (H // 6, W // 6))
    rag = np.array(Image.fromarray(((rag - rag.min()) / (np.ptp(rag) + 1e-6) * 255).astype(np.uint8)).resize((W, H), Image.BICUBIC)) / 255.0
    a[edge < 6 + rag * 18] = 0
    cx, cy = (W, H) if rng.random() < 0.5 else (0, H)
    tear = np.hypot(xx - cx, yy - cy) < rng.randint(60, 140) + rag * 50
    a[tear] = 0
    arr[..., 3] = a
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA").filter(ImageFilter.GaussianBlur(0.6))
    img.save(os.path.join(OUT, name + ".png"))
    print("poster", name)


def fight():
    img = paper(1)
    d = ImageDraw.Draw(img)
    red, blk = (150, 22, 18, 255), (22, 18, 16, 255)
    centered(d, 30, "FRIDAY NIGHT", font("impact.ttf", 58), blk)
    centered(d, 92, "FIGHTS", font("impact.ttf", 150), red)
    d.rectangle([40, 262, W - 40, 268], fill=blk)
    centered(d, 290, "10 ROUNDS - MIDDLEWEIGHT", font("arialbd.ttf", 30), blk)
    centered(d, 345, "KID RUIZ", font("impact.ttf", 84), blk)
    centered(d, 435, "vs.", font("georgiai.ttf", 40), red)
    centered(d, 480, '"IRON" EDDIE DOLAN', font("impact.ttf", 60), blk)
    centered(d, 575, "HALSTED ST. ARENA", font("ROCKB.TTF", 40), red)
    centered(d, 630, "FRI. JAN. 21, 1994 - 8 PM", font("arialbd.ttf", 30), blk)
    centered(d, 680, "TICKETS $12 - $25 AT THE DOOR", font("arialbd.ttf", 24), blk)
    finish(img, 11, "poster_fight")


def band():
    img = paper(2, (40, 38, 44))
    d = ImageDraw.Draw(img)
    yel, wht = (232, 196, 60, 255), (226, 222, 210, 255)
    centered(d, 40, "LIVE ON STAGE", font("arialbd.ttf", 34), wht)
    centered(d, 100, "THE", font("PLAYBILL.TTF", 90), yel)
    centered(d, 180, "RUSTBELT", font("impact.ttf", 120), yel)
    centered(d, 320, "KINGS", font("impact.ttf", 150), yel)
    centered(d, 500, "with special guests", font("georgiai.ttf", 30), wht)
    centered(d, 545, "LOW WATTAGE", font("ROCKB.TTF", 44), wht)
    centered(d, 625, "LAKESHORE BALLROOM", font("arialbd.ttf", 36), yel)
    centered(d, 675, "SAT. FEB. 5  -  DOORS 9 PM", font("arialbd.ttf", 30), wht)
    finish(img, 22, "poster_band")


def alderman():
    img = paper(3, (222, 218, 205))
    d = ImageDraw.Draw(img)
    blu, red = (24, 40, 92, 255), (160, 26, 26, 255)
    d.rectangle([0, 0, W, 150], fill=blu)
    centered(d, 30, "RE-ELECT", font("impact.ttf", 96), (236, 232, 220, 255))
    centered(d, 205, "DUNLEAVY", font("impact.ttf", 116), blu)
    centered(d, 360, "for a safer ward", font("georgiai.ttf", 40), red)
    d.rectangle([60, 460, W - 60, 470], fill=red)
    centered(d, 500, "ALDERMAN", font("ROCKB.TTF", 64), red)
    centered(d, 580, "48th WARD", font("ROCKB.TTF", 54), blu)
    centered(d, 670, "HE WORKS FOR YOU", font("arialbd.ttf", 32), blu)
    finish(img, 33, "poster_alderman")


def polka():
    img = paper(4, (210, 70, 52))
    d = ImageDraw.Draw(img)
    wht, blk = (240, 232, 214, 255), (30, 20, 16, 255)
    centered(d, 50, "EVERY THURSDAY", font("arialbd.ttf", 40), wht)
    centered(d, 120, "POLKA", font("PLAYBILL.TTF", 200), wht)
    centered(d, 330, "NIGHT", font("impact.ttf", 120), blk)
    centered(d, 480, "St. Wenceslas Hall", font("georgiab.ttf", 44), wht)
    centered(d, 545, "Ashland & 18th", font("georgia.ttf", 36), wht)
    centered(d, 620, "LIVE BAND - PIEROGI - BEER", font("arialbd.ttf", 30), blk)
    centered(d, 675, "$3 COVER", font("impact.ttf", 50), wht)
    finish(img, 44, "poster_polka")


def lost_dog():
    img = paper(5, (236, 232, 220))
    d = ImageDraw.Draw(img)
    blk = (20, 20, 20, 255)
    centered(d, 30, "LOST DOG", font("impact.ttf", 120), blk)
    # photocopied photo box (dark mottled rectangle with a dog silhouette)
    d.rectangle([90, 190, W - 90, 480], fill=(70, 68, 64, 255))
    d.ellipse([170, 260, 340, 400], fill=(30, 30, 28, 255))
    d.ellipse([300, 220, 390, 300], fill=(30, 30, 28, 255))
    d.polygon([(330, 225), (350, 190), (360, 230)], fill=(30, 30, 28, 255))
    d.rectangle([185, 380, 205, 450], fill=(30, 30, 28, 255))
    d.rectangle([300, 380, 320, 450], fill=(30, 30, 28, 255))
    centered(d, 500, '"BUSTER" - brown mutt, red collar', font("arialbd.ttf", 28), blk)
    centered(d, 545, "last seen near Grand & Racine", font("arial.ttf", 28), blk)
    centered(d, 610, "REWARD", font("impact.ttf", 70), blk)
    centered(d, 690, "call 312-555-0164", font("courbd.ttf", 34), blk)
    finish(img, 55, "poster_lost_dog")


def grime(seed, name):
    rng = np.random.default_rng(seed)
    n = rng.normal(0, 1, (16, 16))
    n = np.array(Image.fromarray(((n - n.min()) / (np.ptp(n)) * 255).astype(np.uint8)).resize((512, 512), Image.BICUBIC)) / 255.0
    f = rng.normal(0, 1, (128, 128))
    f = np.array(Image.fromarray(((f - f.min()) / (np.ptp(f)) * 255).astype(np.uint8)).resize((512, 512), Image.BICUBIC)) / 255.0
    yy, xx = np.mgrid[0:512, 0:512] / 511.0
    fall = np.clip(1.0 - np.hypot(xx - 0.5, (yy - 0.55) * 1.3) * 1.9, 0, 1)
    drip = np.clip((yy - 0.3) * 1.4, 0, 1) * (0.5 + 0.5 * np.sin(xx * 60 + n * 8)) * 0.3
    a = np.clip((n * 0.65 + f * 0.35 - 0.38) * 2.2 * fall + drip * fall, 0, 1) * 200
    img = np.zeros((512, 512, 4), np.uint8)
    img[..., 0] = 34
    img[..., 1] = 28
    img[..., 2] = 22
    img[..., 3] = a.astype(np.uint8)
    Image.fromarray(img, "RGBA").save(os.path.join(OUT, name + ".png"))
    print("grime", name)


fight()
band()
alderman()
polka()
lost_dog()
grime(7, "grime_a")
grime(8, "grime_b")
