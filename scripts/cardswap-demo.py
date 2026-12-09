#!/usr/bin/env python3
"""Prøv kortskiftet (ios/RePhoto/Model/CardSwap.swift) på et foto uden iPhone.

cardswap-demo.py foto.jpg "x,y x,y x,y x,y" KS ud.jpg   (eller "auto": find kortet selv)
Hjørnerne i fotoets pixels: øverst v, øverst h, nederst h, nederst v. Kræver swiftc, numpy, Pillow.
"""
import os, subprocess, sys, tempfile
import numpy as np
from PIL import Image, ImageOps

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
photo, quad, card, out = sys.argv[1:5]
swiftc = os.environ.get("SWIFTC", "swiftc")
tmp = tempfile.mkdtemp()
exe = os.path.join(tmp, "demo")
model = [os.path.join(root, "ios/RePhoto/Model", f) for f in ("CardSwap.swift", "CardFinder.swift", "CardMatch.swift", "Homography.swift", "Quad.swift")]
subprocess.check_call([swiftc, "-O", *model, os.path.join(root, "ios/Tests/Demo/main.swift"), "-o", exe,
                       "-module-cache-path", os.path.join(tmp, "mc")], stderr=subprocess.DEVNULL)
im = np.array(ImageOps.exif_transpose(Image.open(photo)).convert("RGBA"))
art = np.array(Image.open(os.path.join(root, "ios/RePhoto/Resources/Cards", card + ".png")).convert("RGBA"))
if quad == "match":
    cd = os.path.join(tmp, "cards"); os.makedirs(cd)
    for f in sorted(os.listdir(os.path.join(root, "ios/RePhoto/Resources/Cards"))):
        if not f.endswith(".png") or "back" in f.lower(): continue
        a = np.array(Image.open(os.path.join(root, "ios/RePhoto/Resources/Cards", f)).convert("RGBA"))
        a.tofile(os.path.join(cd, "%s_%d_%d.rgba" % (f[:-4], a.shape[1], a.shape[0])))
    os.environ["MATCHDIR"] = cd
im.tofile(os.path.join(tmp, "p.rgba")); art.tofile(os.path.join(tmp, "a.rgba"))
r = subprocess.run([exe, os.path.join(tmp, "p.rgba"), str(im.shape[1]), str(im.shape[0]), quad,
                    os.path.join(tmp, "a.rgba"), str(art.shape[1]), str(art.shape[0]), os.path.join(tmp, "o.rgba"),
                    os.path.join(tmp, "m.rgba")], capture_output=True, text=True)
print(r.stdout, r.stderr)
o = np.fromfile(os.path.join(tmp, "o.rgba"), np.uint8).reshape(im.shape)
Image.fromarray(o[..., :3]).save(out, quality=93)
mw, mh = [int(v) for v in r.stdout.split("mask")[1].split()[:2]]
m = np.fromfile(os.path.join(tmp, "m.rgba"), np.uint8).reshape(mh, mw, 4)
Image.fromarray(m[..., :3]).save(out.rsplit(".", 1)[0] + "-maske.png")
