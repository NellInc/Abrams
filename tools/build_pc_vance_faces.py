#!/usr/bin/env python3
"""Draw the faces of the VANCE portraits: every mouth, brow and eyelid, for every man in every mood.

A painter model (LivePortrait) moves a few of its 21 key points on a face and paints the face again. It starts from a
plate, or from the lips of one of the older mouth drawings laid on that plate, because it cannot invent clean teeth. chart() says
which points move. All nine steps of a mouth, from nearly shut to wide open, come from one drawing, so nothing in it changes but
how far it is open, and the jaws in pc_vance_jaws.json make every man open by the same steps. The chin hangs on the same point as
the lower lip, and `build` sets it down as far as the step says. It also lays the plate's own brushwork back over the painting,
along the way the paint moved, and packs each face into one sheet for godot/scripts/pc_vance_engine.gd.

  list   the drawings wanted, one a line: pack|portrait|mood|older drawing|key points
  paint  draw the missing ones into WORK/paint         (needs torch, onnxruntime and MODELS; a GPU helps)
  level  measure how far they open and set the jaws anew; then paint again, until it finds nothing to change
  build  write <pack>/faces/*.webp and <pack>/faces.json, and stop if a mouth skips a step, its chin does not follow or an M has no lower lip

MODELS is a folder with a checkout of github.com/antgroup/ditto-talkinghead (Apache 2.0) called "ditto", and beside it
the PyTorch weights of LivePortrait (MIT) that huggingface.co/digital-avatar/ditto-talkinghead publishes. No InsightFace
part is used. The drawings are numbered as in pc_vance_sheet.gd (mouths) and pc_vance_acting.gd (brows and lids).
"""
from __future__ import annotations

import argparse
import hashlib
import importlib
import json
import os
import sys
import time
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

from tools.source_guard import inside_source

ROOT = Path(__file__).resolve().parents[1]
PACKS = {"modern": ROOT / "local-art/pc-vance-modern-v1", "legacy": ROOT / "local-art/pc-vance-v1"}
TACTICAL = ROOT / "local-art/pc-tactical-art-v1"
CROP = 512                               # the painter's square picture of a face; lengths below are in its pixels
GROUND = (70, 74, 66)                    # what a cut-out figure is painted on
COLUMNS, MOUTH_ROWS, BROW_ROWS = 7, 7, 4
WIDE, MOUTH_BOX, BROW_BOX = 126, (-80, 146), (-88, 62)   # half width; mouth drawings from the lips up and down; brow ones from the eyes
SCALE = {"crew": 1.0, "wilson": 1.2}     # sheet pixels to a crop pixel: what a Retina screen shows of each
WEIGHTS = ("appearance_extractor.pth", "motion_extractor.pth", "warp_network.pth", "decoder.pth", "landmark203.onnx")
JAWS = Path(__file__).with_name("pc_vance_jaws.json")    # face -> mouth -> the jaw of its nine steps, and those of the HELD ones; `level` writes it

# ---------------------------------------------------------------- the chart

LEVELS = [.06, .14, .24, .35, .47, .60, .74, .88, 1.0]   # how far the jaw is down at each step, as a part of the widest
SPREAD = [.26, .31, .36, .42, .50, .61, .74, .88, 1.0]    # the lips of a smile show the teeth before the jaw goes down; other lips part with it
DROP = .17                                                # the widest: how far down the chin is, in distances between the eyes
# Mouths of one drawing each, and how far the lips part in them: F and V, S and Z, SH and CH, and a grin.
HELD = {"bite": .13, "bite_open": .17, "hiss": .24, "hiss_wide": .28, "hiss_round": .24, "grin": .42}
MOUTHS = ["rest", "seal", "seal_round", *list(HELD)[:5]] + [f"{lips}{i}" for lips in ("easy", "spread", "half", "round") for i in range(9)] + ["grin"]
BROWS = ["", "half", "shut", "lift", "raise", "raise half", "raise shut", "press", "knit", "knit half", "knit shut", "doubt", "doubt half", "doubt shut",
         "squint", "squint half", "squint shut", "beam", "beam half", "beam shut", "wide", "wide half", "wide shut", "left", "right"]


def _between(x: float, xs: list, ys: list) -> float:
    return float(np.interp(x, xs, ys))


# Plates painted with the mouth open. A shut mouth starts from this older drawing there, with the jaw that much further up.
OPEN = {("modern", "crew:driver", "alarmed"): (0, -22), ("modern", "crew:commander", "alarmed"): (0, -14), **{("legacy", f"wilson:{man}:1", ""): (1, 0) for man in ("classic", "ega")},
        **{("legacy", f"wilson:{man}:5", mood): (36, up) for man, up in (("classic", -48), ("ega", -40)) for mood in ("", "proud")}}
# So dark a plate that its lips come out as dark as the opening between them, and the painter mixes the two. It is painted with the lips of
# his neutral face, which have the same drawings, and they get its tint afterwards. Its jaws are the neutral ones too: nothing can measure it.
DARK = {("modern", "wilson:ega:0", "stern")}
# Plates with a lower lip as thin as a line and as pale as the skin: all of the commander's and White Wilson's, and these of Black Wilson.
THIN = {("legacy", "wilson:ega:0", "stern"), ("legacy", "wilson:ega:1", ""), ("legacy", "wilson:ega:4", "stern")}
_JAWS: dict = {}


def smiles(key: str, mood: str) -> bool: return mood == "proud" or key.endswith(":5")
def thin(pack: str, key: str, mood: str) -> bool: return key == "crew:commander" or key.startswith("wilson:classic") or (pack, key, mood) in THIN


def jaws(pack: str, key: str, mood: str) -> dict:
    """Mouth -> the jaw of its nine steps, for this face. A face that has not been measured yet gets the usual ones."""
    if not _JAWS: _JAWS.update(json.loads(JAWS.read_text()))
    if (pack, key, mood) in DARK: mood = ""
    return _JAWS.get(f"{pack}|{key}|{mood or 'neutral'}", _JAWS["usual"])


def starts(pack: str, key: str, mood: str) -> dict:
    """The older drawing each mouth starts from: the one whose lips stay clean on this face from nearly shut to wide open."""
    wilson, inked, laughing = key.startswith("wilson"), pack == "legacy", key.endswith(":5")
    if mood == "proud" or laughing:      # the same mouths, spoken through a smile
        s = {"easy": 36, "spread": 3 if wilson or inked else 19, "half": 36, "round": 11, "bite": 36}
        if laughing or (pack, key) == ("modern", "wilson:ega:0"): s["spread"] = 37      # others bring a second moustache, or the grey lips of another light
        elif wilson: s |= {"easy": 4, "half": 28} if inked else {"easy": 35, "half": 35}
    else:
        s = {"easy": 4, "spread": 3 if wilson or inked else 25, "half": 28, "round": 7, "bite": 36 if wilson and inked else 2}
        if inked and key == "crew:commander": s["easy"] = 30
    s["hiss"] = s["spread"]
    if inked and not has_moustache(key): s |= {"spread": 2, "hiss": 2 if key == "crew:driver" else 3}
    return s


# What shapes the lips besides the jaw, by mouth and by the drawing it starts from. x is how far the mouth is open.
SHAPES = {("spread", 25): lambda x: f"14y={_between(x, [.24, .6], [-.005, 0]):.4f}",
          ("half", 28): lambda x: f"20z={_between(x, [.47, 1], [0, .010]):.4f} 14y={_between(x, [.47, 1], [0, .009]):.4f}",
          ("round", 7): lambda x: f"20z=.012 14y={_between(x, [.06, .47, 1], [0, .010, .012]):.4f}",
          ("round", 11): lambda x: f"20z={_between(x, [.06, 1], [.012, .016]):.4f} 14y={_between(x, [.06, .2, 1], [0, .003, .016]):.4f}",
          **{("half", smile): lambda x: f"20z=.014 14y={_between(x, [.06, .5, 1], [.005, .010, .014]):.4f}" for smile in (35, 36)}}


def chart(pack: str, key: str, mood: str) -> dict:
    """Mouth name -> (older drawing to start from, key points). "jaw" is points 19 and 17 together: chin and lower lip.
    All steps of a mouth start from the same drawing. For an M, a B or a P a man shuts his own lips. Where the lower one is thin it was gone then,
    between two sounds that show it, so he shuts the half-round lips, a little wider and with the lower one forward. Those made a pout of a smile:
    there it is his own again, with the lower one further forward, as far as it stays clean. Before a round mouth it is that one, shut."""
    s, jaw, own = starts(pack, key, mood), jaws(pack, key, mood), shut(pack, key, mood)
    c = {f"{lips}{i}": (s[lips], SHAPES.get((lips, s[lips]), lambda x: "")(LEVELS[i]), jaw[lips][i]) for lips in ("easy", "spread", "half", "round") for i in range(9)}
    held = {name: (s["bite"], bitten(pack, key, s["bite"], name)) for name in ("bite", "bite_open")} | {"hiss": (s["hiss"], ""),
            "hiss_wide": (s["hiss"], "14y=-.006"), "hiss_round": (s["half"], SHAPES.get(("half", s["half"]), lambda x: "")(HELD["hiss_round"])), "grin": (9, "")}
    c |= {name: (*held[name], down) for name, down in zip(HELD, jaw["held"]) if name != "grin" or mood == "proud"}
    c |= {"seal": (s["half"], "20z=-.010 14y=-.006 17z=-.010", jaw["half"][0] - 18), "seal_round": (s["round"], "", jaw["round"][0] - 18)}
    c = {name: (drawing, f"jaw={down} {words}".strip()) for name, (drawing, words, down) in c.items()}
    if not thin(pack, key, mood): c["seal"] = own
    elif smiles(key, mood): c["seal"] = own[0], own[1] + (" 17z=-.040" if key in ("wilson:classic:0", "wilson:classic:1") else " 17z=-.025")
    return c


def shut(pack: str, key: str, mood: str) -> tuple[int, str]:
    """His own lips, shut and pressed only a little: more would turn their corners down, and he would look sulky with every M, B and P."""
    drawing, up = OPEN.get((pack, key, mood), (0, 0))
    return drawing, f"jaw={up} 19y=-.008"


def bitten(pack: str, key: str, drawing: int, name: str) -> str:
    """What brings the upper teeth down onto the lower lip for F and V: the lower lip goes up to them, or the upper one makes room."""
    if pack == "legacy" and key.startswith("wilson"): return "14y=-.014 20y=-.010 17z=.006"
    if pack == "modern" and drawing == 2: return "14y=-.010 20y=-.006"
    return "20y=-.010 17z=.006" if drawing == 36 and name == "bite_open" else "20y=-.008 17z=.006"


def opened(name: str) -> float:
    """How far the lips of this mouth should be apart, as a part of the widest."""
    return HELD[name] if name in HELD else (SPREAD if name.startswith("spread") else LEVELS)[int(name[-1])]


def lowered(name: str) -> float:
    """How far down the chin belongs on this mouth, in distances between the eyes. A hiss and shut lips hold the jaw up a little."""
    return DROP * LEVELS[int(name[-1])] if name[-1].isdigit() else {"rest": 0., "bite": .005, "bite_open": .02}.get(name, -.015)


# What the brows and eyes do. Points 1 and 2 move the brows, 11 and 15 the upper lids and the gaze, 13 and 16 the lower lids, 3 and 7 the cheeks.
LOOKS = {"": {}, "lift": {"1y": .010, "2y": -.009, "11y": -.002, "15y": -.002}, "raise": {"1y": .020, "2y": -.018, "11y": -.004, "15y": -.004},
         "press": {"1y": -.007, "2y": .010, "11y": .0015, "15y": .0015}, "knit": {"1y": -.014, "2y": .020, "11y": .003, "15y": .003},
         "squint": {"13y": -.004, "16y": -.004, "3y": -.005, "7y": -.005}, "beam": {"1y": .007, "2y": -.005, "13y": -.007, "16y": -.007, "3y": -.010, "7y": -.010},
         "wide": {"1y": .016, "2y": -.012, "11y": -.008, "15y": -.008}, "left": {"11x": -.012, "15x": -.012}, "right": {"11x": .012, "15x": .012}}
LIDS = {"half": {"11y": .010, "15y": .010}, "shut": {"11y": .022, "15y": .022, "13y": -.004, "16y": -.004}}


def looks(eyes: bool, mood: str) -> dict:
    """Brow name -> key points. "doubt" is missing: one brow alone is not to be had, so build() joins two halves."""
    out = {}
    for name, points in LOOKS.items():
        if name == "beam" and mood == "proud": points = {**points, "13y": -.003, "16y": -.003}   # those eyes smile already: more would shut them
        if name in ("left", "right") and not eyes: continue
        if name: out[name] = dict(points)
        if eyes and name not in ("lift", "press", "left", "right"):
            for lid, move in LIDS.items():
                both = {k: 0. if k in ("11y", "15y") else v for k, v in points.items()}   # the blink decides where the upper lid goes
                for k, v in move.items(): both[k] = both.get(k, 0) + v
                out[f"{name} {lid}".strip()] = both
    return {name: " ".join(f"{k}={v:.4f}" for k, v in points.items()) for name, points in out.items()}


# ---------------------------------------------------------------- the plates

_CATALOGS: dict = {}


def catalog(pack: str) -> dict:
    if pack not in _CATALOGS: _CATALOGS[pack] = json.loads((PACKS[pack] / "catalog.json").read_text())["portraits"]
    return _CATALOGS[pack]


def faces(pack: str) -> list[tuple[str, str]]:
    """Every face that can talk. The painted Wilson wears his first pose's face in all the others (HEADS in the engine)."""
    return [(key, mood) for key, e in catalog(pack).items() if e.get("mouth_rect") and not e.get("face_occluded")
            and not (pack == "modern" and key.startswith("wilson") and not key.endswith(":0")) for mood in ["", *e.get("expressions", {})]]


def has_moustache(key: str) -> bool: return key == "crew:commander" or key.startswith("wilson")
def shows_eyes(key: str) -> bool: return key != "crew:commander"


def plate_path(pack: str, key: str, mood: str) -> Path:
    entry = catalog(pack)[key]
    if mood: return PACKS[pack] / entry["expressions"][mood]
    painted = TACTICAL / (key.replace("crew:", "crew_").replace(":", "_") + ".png")
    return painted if pack == "modern" and painted.exists() else ROOT / entry["source_file"]


# A contrast filter lay over these two paintings of him. In the light his skin is what it is on his neutral plate, in the shade it is up to 35
# levels darker, and so he went a quarter darker when he turned stern. No other man changes colour with his mood. The painter starts from
# the paintings as they came, kept in paintings/. The game gets both, plate and drawings, without that filter.
FILTERED = {("modern", "wilson:ega:0", "stern"), ("modern", "wilson:ega:0", "proud")}


def painting(pack: str, key: str, mood: str) -> Path:
    path = plate_path(pack, key, mood)
    return PACKS[pack] / "paintings" / path.name if (pack, key, mood) in FILTERED else path


def filter_on(pack: str, key: str, mood: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """That filter, read off against his neutral plate point by point: the value that was there for each of the 256 of every colour, how much of
    the filter lies where, 0..1, and how black the neutral plate is there. It covers his head, is weaker on his neck and ends at the collar."""
    now, was = (np.asarray(Image.open(painting(pack, key, m)).convert("RGBA")).astype(np.float32) for m in (mood, ""))
    e, (h, w) = catalog(pack)[key], now.shape[:2]
    left, right = (np.float32(e[eye][:2]) * (w, h) for eye in ("eye_l", "eye_r"))
    d, (x, y) = float(np.linalg.norm(right - left)), (left + right) / 2
    v, u = np.mgrid[0:h, 0:w].astype(np.float32)
    u, v, (light, red, yellow) = np.abs(u - x) / d, (v - y) / d, np.moveaxis(as_lab(was[..., :3]), -1, 0)
    figure = (was[..., 3] > 250) & (now[..., 3] > 250)
    skin = figure & (u < 1.6) & (v < 3.1) & (light > 5) & (red > 9) & (yellow > 4) & (red + yellow > .42 * light)
    skin = cv2.morphologyEx(cv2.morphologyEx(skin.astype(np.uint8), cv2.MORPH_CLOSE, disc(.22 * d)), cv2.MORPH_OPEN, disc(.10 * d))
    head = figure & (largest(skin > 0) | ((u < 1.6) & (v < 1)))                  # above his mouth there is nothing but head
    curve, steps = np.zeros((256, 3), np.float32), [0, 1, 3, 6, 10, 15, *range(21, 256, 9), 256]
    for c in range(3):
        mine, his = (a[head & (v < 1.9)][:, c] for a in (now, was))
        found = [(mine[s].mean(), np.median(his[s])) for a, b in zip(steps, steps[1:]) if (s := (mine >= a) & (mine < b)).sum() > 120]
        at, value = np.float32([*found, (255, 255)]).T
        line = np.interp(np.arange(256), at, np.maximum.accumulate(value))
        curve[:, c] = cv2.GaussianBlur(np.pad(line, 20, mode="reflect", reflect_type="odd")[:, None], (1, 25), 0, sigmaY=5)[20:-20, 0]
    gain, change = through(now[..., :3], curve) - now[..., :3], was[..., :3] - now[..., :3]
    much = blur((change * gain).sum(-1) * head, .45 * d) / np.maximum(blur((gain ** 2).sum(-1) * head, .45 * d), 1e-3)
    edge = blur(head, .025 * d) / np.maximum(blur(was[..., 3] / 255, .025 * d), .02)                 # it fades at the collar and not at his own outline
    return curve, np.clip(much, 0, 1) * np.clip(edge, 0, 1), blur(cv2.erode(was[..., :3], disc(.008 * d)), .015 * d)


def through(a: np.ndarray, curve: np.ndarray) -> np.ndarray:
    return np.stack([np.interp(a[..., c], np.arange(256), curve[:, c]) for c in range(3)], -1).astype(np.float32)


def unfiltered(a: np.ndarray, curve: np.ndarray, much: np.ndarray, ink: np.ndarray) -> np.ndarray:
    """A picture in colours 0..255 without the filter. It had made shade and ink the same black: where the neutral plate has ink, black stays black."""
    new = through(a, curve)
    new += (np.minimum(ink, new) - new) * (1 - smooth(0, 14, a @ np.float32([.2126, .7152, .0722])))[..., None]
    return a + (new - a) * much[..., None]


# A spot painted wrong on a plate, put right as the engine does it (MENDS in pc_vance_engine.gd): x, y, w, h and the skin at its corners.
MENDS = {("modern", "crew:commander", "proud"): ((486, 766, 62, 52), (196, 117, 72), (190, 103, 56), (212, 132, 88), (206, 108, 55))}
# The engine keeps these men's neutral nose in every inked mood (NOSES and STRAY_EDGES there).
NOSES = {("legacy", "crew:commander"): (.526, .533, .112, .073), ("legacy", "crew:gunner"): (.616, .447, .120, .112),
         ("legacy", "crew:driver"): (.648, .536, .120, .083), ("legacy", "crew:loader"): (.354, .447, .120, .113)}
STRAY_EDGES = {("legacy", "crew:driver")}


def smooth(a: float, b: float, x):
    t = np.clip((np.asarray(x, np.float32) - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mend(a: np.ndarray, spot: tuple) -> None:
    (x, y, w, h), *corners = spot
    v, u = np.mgrid[0:h, 0:w].astype(np.float32)
    u, v = (u / (w - 1))[..., None], (v / (h - 1))[..., None]
    tl, tr, bl, br = (np.float32(c) / 255 for c in corners)
    skin = (tl + (tr - tl) * u) * (1 - v) + (bl + (br - bl) * u) * v
    paint, lum = a[y:y + h, x:x + w].astype(np.float32) / 255, np.float32([.2126, .7152, .0722])
    light = (paint @ lum) / (skin @ lum)
    cover = smooth(.60, .88, light) * (1 - smooth(.62, 1, np.hypot(u[..., 0] * 2 - 1, v[..., 0] * 2 - 1)))
    a[y:y + h, x:x + w] = np.clip((paint + (skin * (1 + .6 * np.clip(light - 1, -.4, .2))[..., None] - paint) * cover[..., None]) * 255 + .5, 0, 255).astype(np.uint8)


# A plate that grins under knitted brows, which is a threat and no smile. The other set has the same drawing with his brows at rest.
CALM = {("modern", "wilson:ega:0", "proud"): "legacy"}


def relaxed(a: np.ndarray, other: np.ndarray, e: dict) -> np.ndarray:
    """The plate with the brows and the lower forehead of the other one, in its own light. Lengths are in distances between the eyes."""
    h, w = a.shape[:2]
    left, right = (np.float32(e[eye][:2]) * (w, h) for eye in ("eye_l", "eye_r"))
    d, (x, y) = float(np.linalg.norm(right - left)), (left + right) / 2
    v, u = np.mgrid[0:h, 0:w].astype(np.float32)
    u, v = np.abs(u - x) / d, (v - y) / d
    mine, new = (cv2.cvtColor(p.astype(np.float32) / 255, cv2.COLOR_RGB2LAB) for p in (a, other))
    skin = (u < .72) & (v > -.80) & (v < -.12) & (np.minimum(mine[..., 0], new[..., 0]) > 28) & (np.minimum(mine[..., 1], new[..., 1]) > 8)

    def light(p): return cv2.GaussianBlur(p * skin[..., None], (0, 0), .22 * d) / np.maximum(cv2.GaussianBlur(skin.astype(np.float32), (0, 0), .22 * d), .001)[..., None]
    deep = min(1.25, float(mine[skin][:, 0].std() / new[skin][:, 0].std()))
    new = light(mine) + (new - light(new)) * np.float32([deep, 1, 1])
    there = (smooth(-.74, -.58, v) * (1 - smooth(-.20, -.15, v)) * (1 - smooth(.70, .80, u))).astype(np.float32)[..., None]
    return np.where(there > 0, cv2.cvtColor(mine + (new - mine) * there, cv2.COLOR_LAB2RGB).clip(0, 1) * 255, a).round().astype(np.uint8)


def plate(pack: str, key: str, mood: str) -> tuple[np.ndarray, np.ndarray]:
    """The plate as painted, on flat ground, and its alpha."""
    im = Image.open(painting(pack, key, mood)).convert("RGBA")
    ground = Image.new("RGBA", im.size, GROUND + (255,))
    ground.alpha_composite(im)
    a = np.asarray(ground.convert("RGB")).copy()
    if (pack, key, mood) in MENDS: mend(a, MENDS[pack, key, mood])
    if (pack, key, mood) in CALM: a = relaxed(a, plate(CALM[pack, key, mood], key, mood)[0], catalog(pack)[key])
    return a, np.asarray(im)[..., 3].astype(np.float32) / 255


def face_mask(pack: str, key: str) -> tuple[np.ndarray, np.ndarray]:
    """The engine's face mask with its small holes closed, and the figure, both 0..255."""
    m = np.asarray(Image.open(PACKS[pack] / catalog(pack)[key]["pbr_packed"]).convert("RGBA")).astype(np.int32)
    face, figure = m[..., 1].copy(), m[..., 3]
    n, label, stat, _ = cv2.connectedComponentsWithStats((face * 250 < np.maximum(figure, 1)).astype(np.uint8), connectivity=4)
    ys, xs = np.where(face > 1)
    x0, y0, x1, y1 = xs.min() - 8, ys.min() - 8, xs.max() + 8, ys.max() + 8
    small = (stat[:, 4] <= 400) & (stat[:, 0] >= x0) & (stat[:, 1] >= y0) & (stat[:, 0] + stat[:, 2] <= x1) & (stat[:, 1] + stat[:, 3] <= y1)
    small[0] = False
    hole = small[label]
    face[hole] = figure[hole]
    return face.astype(np.float32), figure.astype(np.float32)


def shown(pack: str, key: str, mood: str) -> tuple[np.ndarray, np.ndarray]:
    """The face as the game shows it, and the figure's outline. A crewman's mood plate counts only inside his face mask."""
    a, alpha = plate(pack, key, mood)
    if not key.startswith("crew"): return a.astype(np.float32), alpha
    h, w = a.shape[:2]
    face, figure = (cv2.resize(m, (w, h), interpolation=cv2.INTER_LINEAR) for m in face_mask(pack, key))
    if not mood: return a.astype(np.float32), figure / 255
    neutral = plate(pack, key, "")[0]
    if neutral.shape != a.shape: neutral = cv2.resize(neutral, (w, h), interpolation=cv2.INTER_AREA)
    keep = (face / np.maximum(figure, 2) > .004).astype(np.float32)
    if (pack, key) in NOSES:
        cx, cy, rx, ry = NOSES[pack, key]
        u, v = np.meshgrid((np.arange(w) + .5) / w, (np.arange(h) + .5) / h)
        keep *= smooth(.66, 1, np.hypot((u - cx) / rx, (v - cy) / ry))
        if (pack, key) in STRAY_EDGES:
            soft = [cv2.GaussianBlur(m, (0, 0), 4.6 * w / m.shape[1]) for m in (face, figure)]
            keep *= smooth(.80, .97, soft[0] / np.maximum(soft[1], 2.55))
    return neutral + (a.astype(np.float32) - neutral) * keep[..., None], figure / 255


# ---------------------------------------------------------------- an older drawing laid on a plate

# The skin those drawings were painted with, for the painted Wilson. His stern plate borrows the neutral ones, tinted.
SKIN = {"classic": {"": (.761, .459, .310), "proud": (.785, .471, .341), "stern tint": (.995, .974, 1.025)},
        "ega": {"": (.494, .251, .169), "proud": (.447, .204, .134), "stern tint": (.794, .578, .535)}}


def tinted(c: np.ndarray, tint: np.ndarray) -> np.ndarray:
    """Colours 0..1 in another light. Teeth, the dark between them and grey hair have no colour to change."""
    top = c.max(-1, keepdims=True)
    return c * (1 + (tint - 1) * smooth(.25, .55, (top - c.min(-1, keepdims=True)) / np.maximum(top, .001)))


def lay(a: np.ndarray, pack: str, key: str, mood: str, drawing: int) -> None:
    """One of the 160 pixel mouths of the older atlases, over its rectangle of the plate."""
    e, (H, W) = catalog(pack)[key], a.shape[:2]
    x, y, w, h = e["mouth_rect"]
    X, Y, tw, th = int(round(x * W)), int(round(y * H)), int(round(w * W)), int(round(h * H))
    atlas = Image.open(PACKS[pack] / e["comic_atlas"]).convert("RGBA")
    cx, cy = (drawing - 1) % 16 * 160, (drawing - 1) // 16 * 160
    t = np.asarray(atlas.crop((cx, cy, cx + 160, cy + 160))).astype(np.float32) / 255
    t[..., :3] *= t[..., 3:]
    t = np.clip(cv2.resize(t, (tw, th), interpolation=cv2.INTER_AREA if tw < 160 else cv2.INTER_CUBIC), 0, 1)
    rgb, cover = a[Y:Y + th, X:X + tw].astype(np.float32) / 255, t[..., 3:]
    c = np.where(cover > .002, np.clip(t[..., :3] / np.maximum(cover, .002), 0, 1), rgb)
    if pack == "modern" and key.startswith("wilson"):   # its soft rim was clipped to its coverage: light it from his skin again
        skin = SKIN[key.split(":")[1]]
        film = -np.log(1 - np.array(skin.get(mood, skin[""]) if mood == "proud" else skin[""], np.float32))
        tint = np.array(skin.get(mood + " tint", (1, 1, 1)), np.float32)
        lost = smooth(0, 1, (c - (cover - .22)) / .14) * (cover <= .985)
        light = (((1 - lost) * -np.log(np.maximum(1 - c, .004))).sum(-1, keepdims=True) + .05 * (-np.log(np.maximum(1 - rgb / tint, .004))).sum(-1, keepdims=True)) / \
                (((1 - lost) * film).sum(-1, keepdims=True) + .05 * film.sum())
        c = c + (np.maximum(c, 1 - np.exp(-film * light)) - c) * lost.max(-1, keepdims=True)
        if (pack, key, mood) not in DARK: c = tinted(c, tint)
    cover = cover[..., 0]
    lips = e.get("expr_lips", {}).get(mood, e.get("lip"))
    if key.startswith("crew") and not has_moustache(key) and isinstance(lips, dict):   # the plate's own lip corners must not show beside it
        half, cy, lean = lips["w_half"], lips["cy"] + lips["corner_dy"], lips["corner_asym"] * .5
        u, v = np.meshgrid(x + (np.arange(tw) + .5) / tw * w, y + (np.arange(th) + .5) / th * h)
        near = [1 - smooth(.55, 1, np.hypot(((u - lips["cx"] - half * side) / half - .17 * side) / .46, ((v - cy - lean * side) / half + .05) / .34)) for side in (-1, 1)]
        cover = np.maximum(cover, np.maximum(*near) * smooth(.02, .30, cover))
    a[Y:Y + th, X:X + tw] = (np.clip(rgb + (c - rgb) * cover[..., None], 0, 1) * 255).astype(np.uint8)


# ---------------------------------------------------------------- the microphones

# A rough outline of each microphone and its boom on the neutral plate, in 1254ths. The colours inside find the true edge.
# In the inked set only the driver has one before his face.
MICROPHONES = {
    "commander": [(250, 740), (290, 768), (340, 794), (380, 814), (420, 824), (452, 828), (466, 813), (505, 812), (552, 818), (574, 848), (570, 882), (545, 900), (510, 900), (470, 892), (452, 872),
                  (450, 866), (410, 858), (370, 848), (330, 830), (290, 812), (250, 790)],
    "driver": [(430, 735), (490, 762), (560, 783), (600, 797), (640, 806), (658, 806), (672, 789), (722, 787), (770, 795), (786, 830), (783, 856), (768, 880), (730, 888), (688, 883), (660, 864),
               (652, 847), (640, 846), (600, 837), (560, 820), (490, 795), (430, 772)],
    "loader": [(518, 800), (526, 775), (545, 757), (585, 751), (625, 754), (641, 766), (670, 768), (700, 773), (740, 768), (780, 755), (820, 741), (880, 715), (880, 750), (820, 782), (780, 794),
               (740, 804), (700, 812), (672, 820), (640, 821), (625, 840), (585, 846), (545, 842), (522, 826)]}


def microphone(pack: str, key: str, mood: str) -> np.ndarray | None:
    """Its soft mask on that plate, 0..1, or None for a man without one."""
    outline = MICROPHONES.get(key.removeprefix("crew:"))
    if outline is None or (pack == "legacy" and key != "crew:driver"): return None
    a = plate(pack, key, mood if pack == "modern" else "")[0]     # the inked moods have it twice, a little apart: the neutral one counts
    h, w = a.shape[:2]
    area = np.zeros((h, w), np.uint8)
    cv2.fillPoly(area, [np.int32([(x * w / 1254, y * w / 1254) for x, y in outline])], 1)
    f = cv2.GaussianBlur(a.astype(np.float32), (0, 0), 1)
    red, lum = f[..., 0] - np.maximum(f[..., 1], f[..., 2]), f @ np.float32([.299, .587, .114])
    m = cv2.morphologyEx(((((red < 26) & (lum < 215)) | (lum < 34)) & (area > 0)).astype(np.uint8), cv2.MORPH_CLOSE, np.ones((9, 9)))
    n, label, stat, _ = cv2.connectedComponentsWithStats(m)
    m = (label == (1 + np.argmax(stat[1:, 4]) if n > 1 else 0)).astype(np.uint8)
    outside = cv2.connectedComponents(cv2.copyMakeBorder(1 - m, 1, 1, 1, 1, cv2.BORDER_CONSTANT, value=1))[1]
    m = cv2.morphologyEx((outside[1:-1, 1:-1] != outside[0, 0]).astype(np.uint8), cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5)))
    return cv2.GaussianBlur(cv2.dilate(m, np.ones((3, 3))).astype(np.float32), (0, 0), 1.2)


# A dark stain beside the microphone on a man's mood plates, as an ellipse in 1254ths. It would slide about with his chin.
STAINS = {("modern", "crew:commander"): (526, 908, 32, 27)}
# The inked driver's mood plates have his microphone twice. How far its second lines lie from the first, in 1254ths. They would slide about too.
TWICE = {("legacy", "crew:driver"): {"stern": [(0, -14), (6, -8)], "alarmed": [(9, 4), (6, 9)], "proud": [(-3, 24), (4, 22), (6, 10)]}}


def second_lines(a: np.ndarray, neutral: np.ndarray, mic: np.ndarray, steps: list) -> np.ndarray:
    """Where they are: beside the microphone, on the way to its second place, where this plate is greyer or darker than the neutral one."""
    h, w = mic.shape
    moved = [cv2.warpAffine(mic, np.float32([[1, 0, x * part * w / 1254], [0, 1, y * part * w / 1254]]), (w, h)) for x, y in steps for part in (.25, .5, .75, 1, 1.15)]
    there = (np.maximum.reduce(moved) > .05) & (mic <= .02)
    change = as_lab(blur(neutral, .8)) - as_lab(blur(a, .8))
    line = cv2.morphologyEx((there & ((change[..., 1] > 4) | (change[..., 0] > 3))).astype(np.uint8), cv2.MORPH_OPEN, np.ones((2, 2)))
    return (cv2.dilate(line, disc(2)) > 0) & there


def bare_skin(a: np.ndarray, pack: str, key: str, mood: str) -> np.ndarray:
    """Where a crewman's plate is plain skin, in the light or in the shade, 0 or 1: no lips and no lines."""
    e, (h, w) = catalog(pack)[key], a.shape[:2]
    lips, d = e["expr_lips"][mood], float(np.linalg.norm((np.float32(e["eye_r"][:2]) - np.float32(e["eye_l"][:2])) * (w, h)))
    light, red, yellow = cv2.split(cv2.cvtColor(cv2.GaussianBlur(a, (0, 0), 1.5).astype(np.float32) / 255, cv2.COLOR_RGB2LAB))
    line = cv2.morphologyEx(light, cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * int(.10 * d) + 1,) * 2)) - light > 10
    v, u = np.mgrid[0:h, 0:w].astype(np.float32)
    mouth = (np.abs(u - lips["cx"] * w) < .50 * d) & (np.abs(v - lips["cy"] * h) < .15 * d)
    skin = (light > 26) & ~line & (red > 12) & (yellow > 22) & (red < 1.1 * yellow) & ~mouth
    return cv2.erode(skin.astype(np.uint8), cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (7, 7))).astype(np.float32)


def spread(f: np.ndarray, w: np.ndarray) -> np.ndarray:
    """The colours from where `w` is 1, drawn out smoothly over the rest."""
    small = [(f * w[..., None], w)]
    while min(small[-1][1].shape) > 4: small.append((cv2.pyrDown(small[-1][0]), cv2.pyrDown(small[-1][1])))
    out = small[-1][0] / np.maximum(small[-1][1], 1e-4)[..., None]
    for x, y in small[-2::-1]:
        up, k = cv2.pyrUp(out, dstsize=(y.shape[1], y.shape[0])), np.clip(y, 0, 1)[..., None]
        out = np.where(y[..., None] > 1e-3, x / np.maximum(y, 1e-4)[..., None], up) * k + up * (1 - k)
    return out


def without(a: np.ndarray, soft: np.ndarray) -> np.ndarray:
    """The picture with what the mask covers painted out: colours from its rim, then the grain of the paint."""
    hidden = cv2.dilate((soft > .05).astype(np.uint8), np.ones((9, 9))) > 0
    f = a.astype(np.float32)
    out = spread(f, (~hidden).astype(np.float32))
    fine = f - cv2.GaussianBlur(f, (0, 0), 4)
    pool = fine[~cv2.dilate(hidden.astype(np.uint8), np.ones((9, 9))).astype(bool) & (np.abs(fine).max(-1) < 14)]
    noise = cv2.GaussianBlur(np.random.default_rng(1).normal(size=hidden.shape).astype(np.float32), (0, 0), 1.1)
    grain = (noise / noise.std() * pool.std() * .6)[..., None]
    m = np.where(hidden, 1, cv2.GaussianBlur(hidden.astype(np.float32), (0, 0), 2))[..., None]
    return np.clip(f * (1 - m) + (cv2.GaussianBlur(out, (0, 0), 3) + grain) * m, 0, 255).astype(np.uint8)


def repainted(a: np.ndarray, hole: np.ndarray, skin: np.ndarray, d: float) -> np.ndarray:
    """The picture with a hole in a man's skin painted over, where his chin will show it: the light of the paint right beside it, and real
    brushwork from bare skin nearby, from as many places as it takes. `d` is the distance between his eyes."""
    f = a.astype(np.float32)
    light, red, yellow = cv2.split(as_lab(blur(f, 1.5)))
    near, left, clear = (cv2.dilate(hole.astype(np.uint8), disc(r)) > 0 for r in (3, 2, 6))
    out = blur(spread(f, np.float32(~near & (light > 26) & (red < 1.1 * yellow) & (red > 8))), 2)       # skin in the light or in the shade, but no lips and no lines
    m = np.maximum(hole, blur(left, 1.2))[..., None]
    return np.clip(f * (1 - m) + (out + .85 * brushwork(f - blur(f, 6), left, (skin > 0) & ~clear, d)) * m, 0, 255).astype(np.uint8)


def brushwork(fine: np.ndarray, left: np.ndarray, good: np.ndarray, d: float) -> np.ndarray:
    """The fine strokes of the paint for a hole, copied from good places nearby. `d` is the distance between his eyes."""
    (h, w), far = left.shape, range(-int(.12 * d), int(.12 * d) + 1)
    paint, got = np.zeros_like(fine), np.zeros((h, w), np.float32)
    for _ in range(8):
        y, x = (v[::3] for v in np.nonzero(left))
        if len(y) < 8: break
        _, v, u = max((good[(y + 6 * v).clip(0, h - 1), (x + 6 * u).clip(0, w - 1)].sum() * np.exp(-np.hypot(u, v) * 6 / (.39 * d)), 6 * v, 6 * u) for v in far for u in far)
        move = np.float32([[1, 0, -u], [0, 1, -v]])
        there = cv2.warpAffine(good.astype(np.uint8), move, (w, h)) * left
        if there.sum() < 20: break
        soft = blur(there, 2.5)
        paint, got, left = paint + cv2.warpAffine(fine, move, (w, h)) * soft[..., None], got + soft, left & (there == 0)
    return paint * (np.minimum(got / .5, 1) / np.maximum(got, .5))[..., None]


def source(pack: str, key: str, mood: str, drawing: int = 0) -> np.ndarray:
    """What the painter starts from: the plate, an older mouth on it if asked for, and no microphone in the way."""
    a = plate(pack, key, mood)[0]
    mic = microphone(pack, key, mood)
    if mood in TWICE.get((pack, key), ()):          # before the mouth: that one is cut out along the first microphone already
        e, hole = catalog(pack)[key], (mic > .02) | second_lines(a, plate(pack, key, "")[0], mic, TWICE[pack, key][mood])
        a = repainted(a, hole, bare_skin(a, pack, key, mood), abs(e["eye_r"][0] - e["eye_l"][0]) * a.shape[1])
        if drawing: lay(a, pack, key, mood, drawing)
        return a
    if mood and (pack, key) in STAINS:
        x, y, rx, ry = (v * a.shape[1] / 1254 for v in STAINS[pack, key])
        v, u = np.mgrid[0:a.shape[0], 0:a.shape[1]].astype(np.float32)
        mic = np.maximum(mic, 1 - smooth(.85, 1.1, np.hypot((u - x) / rx, (v - y) / ry)))
    if drawing: lay(a, pack, key, mood, drawing)
    return a if mic is None else without(a, mic)


# ---------------------------------------------------------------- the list, and where a drawing is kept

def line(pack: str, key: str, mood: str, drawing: int, words: str) -> str: return f"{pack}|{key}|{mood or 'neutral'}|{drawing}|{words}"
def kept(work: Path, wanted: str) -> Path:
    since = "v1" if wanted.split("|")[3] == "0" else "v4"          # v4: only the lips of an older drawing, and no corners of his own beside them, see begin()
    return work / "paint" / (hashlib.sha1((since + wanted).encode()).hexdigest()[:16] + ".png")


def wanted(pack: str, key: str, mood: str) -> list[str]:
    c = [*chart(pack, key, mood).values(), rest_of(pack, key, mood) or (0, "jaw=0")]
    out = [line(pack, key, mood, d, "jaw=0") for d in sorted({0, *(d for d, _ in c)})]   # each start, repainted as it is
    out += [line(pack, key, mood, d, words) for d, words in c] + [line(pack, key, mood, 0, words) for words in looks(shows_eyes(key), mood).values()]
    return list(dict.fromkeys(out))


def rest_of(pack: str, key: str, mood: str) -> tuple[int, str] | None:
    """The drawing a face rests on when its plate will not do: the inked set paints Wilson speaking in one pose and laughing in
    another, the painted commander's moods have a stain on the chin, and the inked driver's a second microphone."""
    if OPEN.get((pack, key, mood), (0, 0))[0]: return shut(pack, key, mood)
    return (0, "jaw=0") if mood and ((pack, key) in STAINS or (pack, key) in TWICE) else None


# ---------------------------------------------------------------- the painter

class Painter:
    def __init__(self, models: Path):
        os.environ.setdefault("PYTORCH_ENABLE_MPS_FALLBACK", "1")
        import torch
        self.torch, self.device = torch, "cuda" if torch.cuda.is_available() else "mps" if torch.backends.mps.is_available() else "cpu"
        sys.path.insert(0, str(models / "ditto"))

        def net(module, name, file):
            m = getattr(importlib.import_module("core.models.modules." + module), name)()
            m.load_model(str(models / file))
            return m.to(self.device).eval()
        self.look, self.move = net("appearance_feature_extractor", "AppearanceFeatureExtractor", WEIGHTS[0]), net("motion_extractor", "MotionExtractor", WEIGHTS[1])
        self.warp, self.paint_ = net("warping_network", "WarpingNetwork", WEIGHTS[2]), net("spade_generator", "SPADEDecoder", WEIGHTS[3])
        if self.device == "mps":         # macOS stops a program whose steps hold the screen up, so each part is waited for
            for m in (self.warp, self.paint_):
                for name, part in m.named_modules():
                    if name in ("fc", "up_0", "up_1", "third", "dense_motion_network", "dense_motion_network.hourglass", "dense_motion_network.hourglass.encoder") or \
                            (name.startswith("G_middle_") and name.count("_") == 2 and "." not in name):
                        part.register_forward_hook(lambda *_: torch.mps.synchronize())

    def face(self, picture: np.ndarray) -> dict:
        torch = self.torch
        x = torch.from_numpy(cv2.resize(picture, (256, 256), interpolation=cv2.INTER_AREA).astype(np.float32) / 255).permute(2, 0, 1)[None].to(self.device)
        with torch.no_grad(): features, found = self.look(x).float(), [y.float().cpu().numpy() for y in self.move(x)]
        pitch, yaw, roll, shift, expression, scale, points = found

        def degrees(p):
            e = np.exp(p - p.max(1, keepdims=True))
            return float((e / e.sum(1, keepdims=True) * np.arange(66)).sum(1)[0] * 3 - 97.5)
        (cx, sx), (cy, sy), (cz, sz) = ((np.cos(t), np.sin(t)) for t in np.radians([degrees(p) for p in (pitch, yaw, roll)]))
        turn = (np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]]) @ np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]) @ np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])).T
        return {"features": features, "turned": points.reshape(1, 21, 3) @ turn, "expression": expression.reshape(1, 21, 3), "scale": float(scale.reshape(-1)[0]), "shift": shift.reshape(1, 3)}

    def points(self, face: dict, offsets: np.ndarray):
        p = (face["turned"] + face["expression"] + offsets) * face["scale"]
        p[:, :, :2] += face["shift"][0, :2]
        return self.torch.from_numpy(p.astype(np.float32)).to(self.device)

    def draw(self, face: dict, words: str) -> np.ndarray:
        torch = self.torch
        with torch.no_grad(), torch.autocast(self.device, torch.float16, enabled=self.device != "cpu"):
            y = self.paint_(self.warp(face["features"], self.points(face, np.zeros((1, 21, 3))), self.points(face, offsets(words))))
        return (y.float().clamp(0, 1) * 255).byte().permute(0, 2, 3, 1).cpu().numpy()[0]


def offsets(words: str) -> np.ndarray:
    d = np.zeros((1, 21, 3))
    for word in words.split():
        name, value = word.split("=")
        if name == "jaw": d[0, 19, 1] += float(value) * .001; d[0, 19, 2] += float(value) * .0001; d[0, 17, 1] -= float(value) * .0001
        else: d[0, int(name[:-1]), "xyz".index(name[-1])] += float(value)
    return d


def square(a: np.ndarray, centre, side: float, d: int, how=None) -> np.ndarray:
    s = d / side
    m = np.array([[s, 0, d / 2 - s * centre[0]], [0, s, d / 2 - s * centre[1]]], np.float32)
    return cv2.warpAffine(a, m, (d, d), flags=how if how is not None else (cv2.INTER_AREA if s < 1 else cv2.INTER_LINEAR), borderMode=cv2.BORDER_REPLICATE)


_NETS: dict = {}


def landmarks(models: Path, picture: np.ndarray) -> np.ndarray:
    """The 203 points the landmark model finds on a face, in a picture of 224 by 224; each is a part of its side."""
    if models not in _NETS:
        import onnxruntime
        options = onnxruntime.SessionOptions()
        options.intra_op_num_threads = 2
        _NETS[models] = onnxruntime.InferenceSession(str(models / WEIGHTS[4]), options, providers=["CPUExecutionProvider"])
    return _NETS[models].run(None, {"input": (picture.astype(np.float32) / 255).transpose(2, 0, 1)[None]})[2][0].reshape(-1, 2)


def marks_on(models: Path, y: np.ndarray) -> np.ndarray:
    """The landmark model's points on a painting, in the painter's square: 48 to 83 go round the lips, 84 to 107 round what is between them."""
    side, middle = CROP / 1.18, (CROP / 2, CROP * .535)
    return (landmarks(models, square(cv2.GaussianBlur(y, (0, 0), .45 * side / 224), middle, side, 224)) - .5) * side + middle


def parted(models: Path, y: np.ndarray, e: float) -> tuple[float, float]:
    """How far apart the lips of a painting stand, in distances between the eyes, and where the lower one ends."""
    marks = marks_on(models, y)
    return float(np.linalg.norm(marks[90] - marks[102])) / e, float(marks[48:84, 1].max())


def lower_lip(models: Path, y: np.ndarray, e: float) -> float:
    """How high the lower lip of a painting is in the middle, in distances between the eyes. The corners of a stern mouth hang lower than that."""
    marks = marks_on(models, y)
    lips, inner = marks[48:84], marks[84:108, 0]
    middle = abs(lips[:, 0] - (inner.min() + inner.max()) / 2) < .15 * np.ptp(lips[:, 0])
    return float(lips[middle, 1].max() - marks[102, 1]) / e


def remember(path: Path, name: str, value) -> None:
    """Keep one more measurement in a file that several painters may write at once: it is read again just before, and put in place whole."""
    known, part = json.loads(path.read_text()) if path.exists() else {}, path.with_suffix(f".{os.getpid()}.part")
    part.write_text(json.dumps({**known, name: value}))
    part.replace(path)


def crop_of(work: Path, models: Path | None, pack: str, key: str, mood: str) -> dict:
    """Where the painter's square lies on this plate, with the lips and the chin in it. Found once, by the landmark model, and kept."""
    path, name = work / "crops.json", f"{pack}|{key}|{mood or 'neutral'}"
    known = json.loads(path.read_text()) if path.exists() else {}
    if name in known: return known[name]
    if models is None: raise SystemExit(f"{path} has no {name}: run paint first")
    a, e = source(pack, key, mood), catalog(pack)[key]
    h, w = a.shape[:2]
    lips = e.get("expr_lips", {}).get(mood) or e["lip"]
    left, right = np.array(e["eye_l"][:2]) * (w, h), np.array(e["eye_r"][:2]) * (w, h)
    apart = float(np.linalg.norm(right - left))
    side = 2.15 * apart * 1.5
    centre = (left + right) / 2 + (0, .75 * apart - .1 * side / 1.5)
    marks = (landmarks(models, square(a, centre, side, 224)) - .5) * side + centre
    low, high = marks.min(0), marks.max(0)
    side = float(max(high - low)) * 2.3
    centre = (low + high) / 2 + (0, -.125 * side)
    k = CROP / side
    known[name] = {"c": [float(v) for v in centre], "s": side, "e": apart * k, "lip": [float((lips[f] * size - c) * k + CROP / 2) for f, size, c in (("cx", w, centre[0]), ("cy", h, centre[1]))],
                   "size": [w, h], "chin": float((marks[:, 1].max() - centre[1]) * k + CROP / 2)}
    remember(path, name, known[name])
    return known[name]


def lips_of(work: Path, models: Path | None, pack: str, key: str, mood: str, drawing: int) -> np.ndarray:
    """The outline of the lips on a start, 36 points in the painter's square. Found once, by the landmark model, and kept."""
    path, name = work / "lips.json", line(pack, key, mood, drawing, "lips")
    known = json.loads(path.read_text()) if path.exists() else {}
    if name not in known:
        if models is None: raise SystemExit(f"{path} has no {name}: run paint first")
        g = crop_of(work, models, pack, key, mood)
        marks = landmarks(models, square(source(pack, key, mood, drawing), (g["c"][0], g["c"][1] + .035 * g["s"]), g["s"] / 1.18, 224))[48:84]
        known[name] = np.round((marks - .5) * CROP / 1.18 + (CROP / 2, CROP * .535), 1).tolist()
        remember(path, name, known[name])
    return np.float32(known[name])


def area(outline: np.ndarray) -> np.ndarray: return cv2.fillPoly(np.zeros((CROP, CROP), np.uint8), [np.round(outline).astype(np.int32)], 1)
def grown(m: np.ndarray, by: float, blur: float) -> np.ndarray:
    return cv2.GaussianBlur(cv2.dilate(m, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * int(by) + 1,) * 2)).astype(np.float32), (0, 0), blur)


def around(outlines: list, e: float) -> np.ndarray:
    """A soft mask of the painter's square: all of these lips, a little more round their corners."""
    lips = np.zeros((CROP, CROP), np.uint8)
    for o in outlines:
        lips |= area(o)
        for corner in (o[:, 0].argmin(), o[:, 0].argmax()): cv2.circle(lips, [int(round(float(v))) for v in o[corner]], int(.11 * e), 1, -1)
    return grown(lips, .07 * e, .035 * e)


# Older mouths that bring hair of their own: one whose moustache hangs lower than his, and the rounded ones of the painted Black Wilson, with a
# paler tuft at the right end. Beside their lips the plate shows instead. Some of that hair also lies on the right corner of the lips, so that
# corner is the left one mirrored.
HANGING = {("modern", "wilson:classic:0", "proud", 35), *(("modern", "wilson:ega:0", mood, drawing) for mood in ("", "stern") for drawing in (7, 28))}


def beside(a: np.ndarray, his: np.ndarray, older: np.ndarray, e: float, hair) -> np.ndarray:
    """An older mouth that is narrower than his own lets the corners of his smile show beside it, like two dimples. There, what is darker than
    the skin around it is brought up to that skin, except in his moustache. All lengths are in the pixels of the picture `a`, 0..255."""
    size, (spot, broad) = a.shape[1::-1], np.zeros((2, *a.shape[:2]), np.uint8)
    for side, end in ((-1, np.argmin), (1, np.argmax)):
        near, far = older[end(older[:, 0])], his[end(his[:, 0])]
        if (far[0] - near[0]) * side <= .03 * e: continue
        cv2.line(spot, *([int(round(float(v))) for v in at] for at in (near + (side * .08 * e, 0), far + (side * .05 * e, 0))), 1, int(.24 * e))
        cv2.rectangle(broad, *([int(round(float(v))) for v in at] for at in (near + (side * .04 * e, -.22 * e), far + (side * .13 * e, .22 * e))), 1, -1)
    if not spot.any(): return a
    lips = cv2.fillPoly(np.zeros(size[::-1], np.uint8), [np.round(older).astype(np.int32)], 1)
    there = grown(spot, 1, .03 * e) * (1 - grown(lips, .03 * e, .012 * e)) * (1 - hair)
    lab = as_lab(a)
    light = lab[..., 0].copy()
    skin = np.where((grown(lips, .02 * e, .01 * e) > .3) | (hair > .3), 0, light).astype(np.float32)
    lit = blur(cv2.morphologyEx(skin, cv2.MORPH_CLOSE, disc(.12 * e)), .03 * e)
    dark = blur(smooth(5, 12, lit - light), .008 * e) * there
    clean = ((lit - light < 9) & (skin > 0)).astype(np.float32)[..., None]

    def tones(x, y): return cv2.GaussianBlur(lab * clean, (0, 0), x * e, sigmaY=y * e) / np.maximum(cv2.GaussianBlur(clean, (0, 0), x * e, sigmaY=y * e)[..., None], .001)
    around_it = tones(.07, .07)
    lab[..., 0] = light + np.maximum(np.minimum(lit, around_it[..., 0]) - light, 0) * dark
    lab[..., 1:] += (around_it[..., 1:] - lab[..., 1:]) * dark[..., None]
    # Where the lip ended there is an edge as well, stubble above it and none below. Those broad tones run into each other now, up and down; the lines of his cheek stay.
    near, far = tones(.025, .025), tones(.06, .22)
    wider = grown(broad, 1, .05 * e) * (1 - grown(lips, .03 * e, .02 * e)) * (1 - hair)
    lab += (far - near) * (wider * blur(clean[..., 0], .02 * e))[..., None]
    # And what was painted over gets the strokes of the skin beside it.
    flat, fine = dark > .3, a - blur(a, .025 * e)
    good = cv2.erode(((clean[..., 0] > 0) & (lit - light < 5) & (dark < .05) & (light > 26)).astype(np.uint8), disc(.02 * e)) > 0
    out = as_rgb(lab)
    over = blur(cv2.dilate(flat.astype(np.uint8), disc(.01 * e)), .01 * e)[..., None] * (there[..., None] > .01)
    if flat.any(): out += (.9 * brushwork(fine, cv2.dilate(flat.astype(np.uint8), disc(.03 * e)) > 0, good, e) - (out - blur(out, .025 * e))) * over
    return a + (out - a) * (np.maximum(dark, wider) > .001)[..., None]


def mirrored(a: np.ndarray, older: np.ndarray, e: float) -> np.ndarray:
    """The right corner of an older mouth painted as its left one is, in the light of its own side. Lengths as in beside()."""
    v, u = np.mgrid[:a.shape[0], :a.shape[1]].astype(np.float32)
    flip = cv2.remap(a, older[:, 0].min() + older[:, 0].max() - u, v, cv2.INTER_LINEAR)
    corner = older[older[:, 0].argmax()]
    x, y = (u - corner[0]) / e, (v - corner[1]) / e
    there = smooth(-.18, -.08, x) * (1 - smooth(.04, .14, x)) * smooth(-.23, -.17, y) * (1 - smooth(.04, .12, y))
    light = cv2.GaussianBlur(a, (0, 0), .25 * e) / np.maximum(cv2.GaussianBlur(flip, (0, 0), .25 * e), 1)
    return a + (flip * light - a) * there[..., None]


def begin(work: Path, models: Path | None, pack: str, key: str, mood: str, drawing: int, cut) -> np.ndarray:
    """What a drawing starts from, in the painter's square, which cut() takes out of a picture. An older mouth brings a chin of its
    own, flat and without the light on it, and the chin would blink with every shut mouth. So only its lips are kept: around them
    it is the plate's own paint, and so is the moustache wherever those lips do not cover it."""
    own = cut(source(pack, key, mood))
    if not drawing: return own
    e, own, size = crop_of(work, models, pack, key, mood)["e"], own.astype(np.float32), own.shape[1::-1]

    def soft(m, by, blur): return cv2.resize(grown(m, by * e, blur * e), size, interpolation=cv2.INTER_LINEAR)
    outlines = [lips_of(work, models, pack, key, mood, d) for d in (0, drawing)]
    his, older = (area(o) for o in outlines)
    lips, k, near_hair = cv2.resize(around(outlines, e), size, interpolation=cv2.INTER_LINEAR), size[0] / CROP, 0
    old = cut(source(pack, key, mood, drawing)).astype(np.float32)
    if has_moustache(key):
        def grey(a):                                                       # grey or black, where skin and lips are red
            lab = cv2.cvtColor(cv2.GaussianBlur(a, (0, 0), .012 * e * k) / 255, cv2.COLOR_RGB2LAB)
            return 1 - smooth(14, 24, np.hypot(lab[..., 1], lab[..., 2]))
        hair = grey(own)
        near_hair = grown((hair > .2).astype(np.uint8), .06 * e * k, .015 * e * k)
        hair *= 1 - soft(np.maximum.accumulate(his), 0, .012)              # but the dark between his lips and under them is no hair
        if (pack, key, mood, drawing) in HANGING: hair = np.maximum(hair, grey(old) * (1 - soft(np.maximum.accumulate(older), 0, .012)))
        lips *= 1 - hair * (1 - soft(older, .015, .012))
    a = beside(own + (old - own) * lips[..., None], *(o * k for o in outlines), e * k, near_hair)
    return mirrored(a, outlines[1] * k, e * k) if (pack, key, mood, drawing) in HANGING else a


def paint(work: Path, models: Path, packs: list[str], only: str) -> None:
    painter, missing, start = None, [w for pack in packs for f in faces(pack) for w in wanted(pack, *f) if only in w and not kept(work, w).exists()], time.time()
    (work / "paint").mkdir(parents=True, exist_ok=True)
    ready: dict[str, dict] = {}
    for n, job in enumerate(missing):
        pack, key, mood, drawing, words = job.split("|")
        mood = "" if mood == "neutral" else mood
        where = job.rsplit("|", 1)[0]
        if where not in ready:
            painter = painter or Painter(models)
            g = crop_of(work, models, pack, key, mood)
            if len(ready) > 12: ready.clear()
            ready[where] = painter.face(begin(work, models, pack, key, mood, int(drawing), lambda a: square(a, g["c"], g["s"], CROP)).round().astype(np.uint8))
        a = painter.draw(ready[where], words)
        if a.std() < 4: raise SystemExit(f"the GPU gave back an empty picture for {job}: run paint again to go on")
        path = kept(work, job)
        cv2.imwrite(str(path) + ".part.png", a[..., ::-1])
        os.replace(str(path) + ".part.png", path)
        if n % 20 == 19: print(f"{n + 1} of {len(missing)}, {time.time() - start:.0f} s", flush=True)
    print(f"drew {len(missing)}")


def level(work: Path, models: Path, packs: list[str], only: str) -> None:
    """Set the jaws of every face so that its lips part by the steps they should, from what the drawings painted so far show."""
    table, changed = json.loads(JAWS.read_text()), 0
    for pack, (key, mood) in [(pack, f) for pack in packs for f in faces(pack)]:
        name = f"{pack}|{key}|{mood or 'neutral'}"
        if only not in name or (pack, key, mood) in DARK: continue
        old, table[name] = jaws(pack, key, mood), levelled(work, models, pack, key, mood)[0]
        changed += sum(a != b for lips in old for a, b in zip(old[lips], table[name][lips]))
    keep(table)
    print(f"{changed} jaws changed" if changed else "every mouth opens as it should")


def keep(table: dict) -> None:
    JAWS.write_text("{\n" + ",\n".join(f' "{name}": {json.dumps(row)}' for name, row in table.items()) + "\n}\n")
    _JAWS.clear()


def levelled(work: Path, models: Path, pack: str, key: str, mood: str) -> tuple[dict, dict]:
    """This face's jaws set anew, and how far each mouth opened with the old ones, as a part of his widest."""
    c, e, old, wide = chart(pack, key, mood), crop_of(work, None, pack, key, mood)["e"], jaws(pack, key, mood), {}
    held = [name for name in HELD if name in c]
    for name in [f"{lips}{i}" for lips in old if lips != "held" for i in range(9)] + held:
        a = cv2.imread(str(kept(work, line(pack, key, mood, *c[name]))))
        if a is None: raise SystemExit(f"{pack}|{key}|{mood or 'neutral'} {name} is not drawn yet: run paint first")
        wide[name] = parted(models, a[..., ::-1], e)[0]
    wide = {name: v / wide["easy8"] for name, v in wide.items()}
    new = {lips: even(row, [wide[f"{lips}{i}"] for i in range(9)], [opened(f"{lips}{i}") for i in range(9)]) for lips, row in old.items() if lips != "held"}
    new["held"] = [nearer(jaw, wide[name], opened(name)) for name, jaw in zip(held, old["held"])]
    return new, wide


NEAR, LOW, HIGH = .045, -48, 122         # what is near enough, and how far the jaw may go


def nearer(jaw: int, wide: float, want: float) -> int:
    """A new jaw for one mouth that opened `wide` with this one and should open as `want`."""
    return jaw if abs(wide - want) <= NEAR else int(round(min(max(jaw + (want - wide) / .010, LOW), HIGH)))


def even(jaw: list[int], wide: list[float], want: list[float]) -> list[int]:
    """New jaws for nine steps that opened `wide` with these jaws and should open as `want`. What is near enough stays as it is. Lips that
    cannot open that far share out what they can reach."""
    x, y = np.float64(jaw), np.maximum.accumulate(np.float64(wide) + np.arange(9) * 1e-4)
    slope = min(max((y[-1] - y[-4]) / max(1., x[-1] - x[-4]), .004), .010)

    def at(v): return x[0] - (y[0] - v) / slope if v < y[0] else x[-1] + (v - y[-1]) / slope if v > y[-1] else float(np.interp(v, y, x))
    top = y[-1] + (HIGH - x[-1]) * slope
    if top < want[-1]: want = [v if v <= want[4] else want[4] + (v - want[4]) * (top - want[4]) / (want[-1] - want[4]) for v in want]
    out = [a if abs(b - v) <= NEAR else int(round(min(max(at(v), LOW), HIGH))) for a, b, v in zip(jaw, wide, want)]
    for i in range(1, 9): out[i] = max(out[i], out[i - 1] + 3)          # the jaw goes down with every step
    return out


# ---------------------------------------------------------------- what is behind the lips

# The painter moves lips well and teeth badly: as the jaw goes down they stretch into a white slab, blur, or go. So behind the lips of an open mouth
# every man has the same teeth and the same tongue. An older drawing that shows them all gives their place and the tongue; the teeth themselves are drawn,
# one by one, because no older drawing has a whole row that stays whole in another mouth. The upper teeth hang from the upper lip, the lower ones stand on
# the lower lip, the tongue lies behind those, and the rest is dark. As in a head, nothing changes from one mouth to the next but how much of it shows.
FINE = 3                                 # it is cut out and laid at three times the size of the sheet
TOOTH = {"modern": (77, 4, 17), "legacy": (79, 3, 13)}      # the colour of the teeth in the older drawings, CIELAB: the inked ones are whiter
# Half a row, from the middle outwards: how wide each tooth is seen from the front, how much shorter than the first, both in distances between the eyes, and how
# pointed. An upper front tooth is 8.5 mm wide and the eyes are 63 mm apart; a lower one is 5.3 mm. Further back the row turns away, and they look narrower.
TEETH = {True: ((.135, 0, 0), (.105, .007, 0), (.105, .001, 1), (.080, .009, .6), (.065, .014, .5), (.060, .018, .3)),
         False: ((.084, 0, 0), (.092, .001, 0), (.092, -.002, 1), (.076, .004, .6), (.062, .008, .5), (.060, .010, .3))}
TONGUE = 40                              # and how light the lightest of the tongue is at least: White Wilson's was a brown shadow, Black Wilson's pink
# By mouth: the first step that gets it (what the painter leaves in the smaller ones is good), how much it bares of the upper and of the lower teeth,
# and how much light the lips let in. For an F or a V the upper teeth rest on the lower lip. In a smile, an S or a Z both rows show, and meet.
BARED = {"easy": (0, 1, .7, 1), "spread": (0, .8, .7, 1), "hiss": (0, .8, .7, 1), "half": (1, .75, .4, .8), "round": (3, .5, 0, .5), "bite": (0, 1, 0, 1), "grin": (0, 1.25, .8, 1)}


def bares(name: str, dark: bool = False) -> tuple | None:
    """That row of BARED, for a mouth that has one. On a dark plate a small round mouth needs it too: its opening is no darker than its lips."""
    kind, step = (name[:-1], int(name[-1])) if name[-1].isdigit() else ({"bite_open": "bite", "hiss_wide": "hiss", "hiss_round": "hiss"}.get(name, name), 0)
    return BARED[kind][1:] if kind in BARED and step >= (min(BARED[kind][0], 1) if dark else BARED[kind][0]) else None


def complete(pack: str, key: str) -> tuple[str, int, int]:
    """Whose older drawing shows a man's teeth and tongue, and which; and the one with his own widest upper teeth, for lips that are drawn wide.
    The microphone hides half of the driver's mouth, so he has got the gunner's."""
    return "crew:gunner" if key == "crew:driver" else key, 21 if (pack, key) == ("modern", "wilson:classic:0") else 5, 14 if pack == "legacy" else 10


def as_lab(a: np.ndarray) -> np.ndarray: return cv2.cvtColor(np.clip(a / 255, 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)
def as_rgb(l: np.ndarray) -> np.ndarray: return np.clip(cv2.cvtColor(l, cv2.COLOR_LAB2RGB), 0, 1) * 255
def disc(r: float) -> np.ndarray: return cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * int(round(r)) + 1,) * 2)
def blur(a: np.ndarray, r: float) -> np.ndarray: return cv2.GaussianBlur(np.asarray(a, np.float32), (0, 0), r)


def largest(part: np.ndarray) -> np.ndarray:
    """The largest piece of a mask."""
    n, label, stat, _ = cv2.connectedComponentsWithStats(part.astype(np.uint8))
    return label == 1 + int(np.argmax(stat[1:, 4])) if n > 1 else np.zeros(part.shape, bool)


def solid(hole: np.ndarray) -> float:
    """How much of the shape spanned by its outermost points an opening fills, 0 to 1."""
    points = cv2.findNonZero(hole)
    return hole.sum() / cv2.fillConvexPoly(np.zeros_like(hole), cv2.convexHull(points), 1).sum() if points is not None else 0


def between(a: np.ndarray, inner: np.ndarray, outer: np.ndarray, e: float, older: bool = False, shade: float = .30, bite: bool = False) -> tuple[np.ndarray, np.ndarray]:
    """What lies between the lips in a picture of a mouth, and which of it is tooth. `inner` and `outer` are the landmark model's lines round the opening
    and round the lips. The first runs through the lower teeth, or even above them, so further down it is whatever is dark or tooth, until the lip begins.
    In the older drawings, wide open, both are further off: the first crosses the tongue and the second runs along the lower teeth. There the opening
    reaches down to that row of teeth. `shade` is where dark ends, between the darkest of the opening, 0, and the lower lip, 1.
    In a `bite`, an F, the first line may run through the upper teeth, and what stood above it stayed there as a second row."""
    m, lips = (cv2.fillPoly(np.zeros(a.shape[:2], np.uint8), [np.round(o).astype(np.int32)], 1) for o in (inner, outer))
    light, red, _ = cv2.split(as_lab(a))
    y, half, cool, dark = np.arange(len(a))[:, None], (inner[6, 1] + inner[18, 1]) / 2, red < 15, np.percentile(light[m > 0], 10)

    def brightest(part):
        part = (m > 0) & cool & part
        return max(np.percentile(light[part], 97) if part.sum() > 50 else 60, dark + 20)
    lower = (lips > 0) & (m == 0) & (y > inner[18, 1]) & (red > 18)
    lip, bright = np.percentile(light[lower], (50, 75)) if lower.sum() > 50 else (50, 50)
    # each row against its own light: the upper one lies in the shadow of the lip, and the side teeth in the shade of the cheek
    tooth = cool & (light > dark + np.where(y < half, .40 * (brightest(y < half) - dark), .34 * (brightest(y >= half) - dark)))
    more = (y > half) & tooth | (y <= half) & (light > max(44, lip)) & (red < 12) & (cv2.dilate(m, disc(.07 * e)) > 0)
    near, row = cv2.dilate(lips, disc(.05 * e)) > 0, (tooth & (y > half) & (older | (y < inner[18, 1] + .13 * e))).astype(np.uint8)       # further down it is the shadow under the lip
    if older: rows, lips = [largest(cv2.morphologyEx(row * near, cv2.MORPH_OPEN, disc(.018 * e)))], near
    else:
        row = cv2.morphologyEx(row * near, cv2.MORPH_CLOSE, np.ones((1, 2 * int(.05 * e) + 1), np.uint8))
        n, label = cv2.connectedComponents(cv2.morphologyEx(row, cv2.MORPH_OPEN, disc(.009 * e)))
        rows, lips = [label == k for k in range(1, n)], cv2.erode(lips, disc(.035 * e)) > 0
    for row in rows:
        across = np.flatnonzero(row.any(0))
        if not len(across) or not older and (len(across) < .2 * e or abs(across.mean() - inner[18, 0]) > .2 * e): continue
        end = len(a) - row[::-1].argmax(0)
        end = np.where(row.any(0), end if older else steady(end, row.any(0), .16 * e), 0)
        down = (y > half) & (y < end)
        # in a painted mouth that may be a light on the lower lip instead: then what lies above it is as light as what lies below
        above, below = down & (row == 0) & (m == 0), (y >= end + .02 * e) & (y < end + .12 * e) & (end > 0)
        if older or not above.any() or np.median(light[above]) < .7 * np.median(light[below]): more, lips = more | down, lips | down
        if older: lips &= (end == 0) | (y < end + .02 * e)            # and no further: below them one has a light on the lip
    if bite:
        top, seen = m.argmax(0), m.any(0)
        head = np.where(seen, np.maximum(len(a) - (~tooth & (y < top))[::-1].argmax(0), top - .06 * e), 0)
        m[(y >= steady(head, seen, .05 * e)) & (y < top) & seen] = 1

    def opening(limit):
        both = cv2.morphologyEx(((m > 0) | ((more | (y > half) & (light < limit)) & lips)).astype(np.uint8), cv2.MORPH_CLOSE, disc(.012 * e))
        label = cv2.connectedComponents(both, connectivity=4)[1]
        hole = (np.isin(label, np.unique(label[m > 0])) & (both > 0)).astype(np.uint8)
        whole = cv2.morphologyEx(hole, cv2.MORPH_CLOSE, disc(.04 * e))
        hole = cv2.morphologyEx(whole, cv2.MORPH_OPEN, disc(.02 * e))
        if hole.any(0).sum() < .7 * whole.any(0).sum():              # lips that hardly part
            hole = cv2.morphologyEx(cv2.morphologyEx(whole, cv2.MORPH_OPEN, disc(.008 * e)), cv2.MORPH_CLOSE, np.ones((1, 2 * int(.06 * e) + 1), np.uint8))
            hole[:, hole.sum(0) < .4 * hole.sum(0).max()] = 0
        hole = largest(hole).astype(np.uint8)
        if older: hole = cv2.fillConvexPoly(hole, cv2.convexHull(cv2.findNonZero(hole)), 1)          # those are wide open
        elif hole.any(): hole[y > steady(len(a) - hole[::-1].argmax(0), hole.any(0), .1 * e) + .006 * e] = 0      # a light on the lip that touches the teeth
        return hole
    hole = opening(dark + shade * (lip - dark))
    if not older:                    # a tongue in the light, with no row of teeth below it that could be seen
        wider, middle = opening(dark + .42 * (bright - dark)), np.s_[:, int(inner[18, 0] - .12 * e):int(inner[18, 0] + .12 * e)]
        if np.median(wider[middle].sum(0)) > 1.35 * np.median(hole[middle].sum(0)) and solid(wider) > solid(hole) - .05: hole = wider      # and not a slot down a dark lip
    return hole, tooth & (hole > 0)


def curve(y: np.ndarray, seen: np.ndarray, corner: np.ndarray, step: int, bend: float, off: float) -> np.ndarray:
    """A smooth line through heights. It forgets those that lie `off` it by more than so much. At every `step`, `seen` says how sure a height is, and `corner` which are certain."""
    nodes, weight = np.arange(0, len(y), step), seen + corner
    stiff = np.diff(np.eye(len(nodes)), 2, axis=0)
    stiff = (bend / step) ** 4 * stiff.T @ stiff
    for _ in range(10):
        line = np.linalg.solve(np.diag(weight) + stiff, weight * y[::step])
        weight = seen / (1 + ((y[::step] - line) / off) ** 2) ** 2 + 1e-6 + corner
    return np.interp(np.arange(len(y)), nodes, line)


def lipped(hole: np.ndarray, inner: np.ndarray, e: float, bite: bool = False) -> np.ndarray:
    """A narrow opening as two lips leave it: between two smooth lines that meet in the corners of the mouth. What juts out of them is a light on the lip, or a lip as
    dark as the opening. Where it was too thin to be found it goes on as the landmark model's line does, or the teeth would end there like a cut block.
    In a `bite` the lower lip is drawn in under the teeth in one long curve. A wide open mouth is found as it is, but for the lower lip, which has no steps either."""
    found, tall = hole.any(0), hole.sum(0)[hole.any(0)]
    if not len(tall): return hole
    height, end, step, lines = max(tall), int(.02 * len(tall)), max(int(.01 * e), 1), []
    if np.percentile(tall, 80) > (.45 if max(tall[end], tall[-end - 1]) > .3 * height else .3) * len(tall):       # not its greatest height: a light on the lip adds to that
        x, whole = np.flatnonzero(found), hole.copy()
        x = np.arange(x[0], x[-1] + 1)
        top, low = (np.interp(x, np.flatnonzero(found), y[found]) for y in (hole.argmax(0), len(hole) - hole[::-1].argmax(0)))
        line = curve(low, np.ones(len(x[::step])), np.zeros(len(x[::step])), step, .05 * e, .02 * e)
        low += (blur(np.clip(low, line - .006 * e, line + .006 * e)[None], .012 * e)[0] - low) * smooth(.05 * e, .16 * e, np.minimum(x - x[0], x[-1] - x))       # the corners stay
        y = np.arange(len(hole))[:, None] + .5
        whole[:, x] = (y > top) & (y < low)
        return whole
    model = cv2.fillPoly(np.zeros_like(hole), [np.round(inner).astype(np.int32)], 1)
    at = np.flatnonzero(found | model.any(0))
    x = np.arange(at[0], at[-1] + 1)
    nodes = x[::step]
    heights = [np.interp(x, at, np.where(found, edge(hole), edge(model))[at]) for edge in (lambda part: part.argmax(0), lambda part: len(part) - part[::-1].argmax(0))]
    seen, corner = np.where(found[nodes], 1, .5), np.zeros(len(nodes))
    if bite:
        corner[[0, -1]] = 100
        for end in (0, step * (len(nodes) - 1)): heights[0][end] = heights[1][end] = (heights[0][end] + heights[1][end]) / 2
    for y in heights:
        line, give = curve(y, seen, corner, step, (.12 if bite else .05) * e, (.03 if bite else .01) * e), .006 * e + .03 * np.percentile(tall, 80)
        lines.append(blur(np.pad(np.clip(y, line - give, line + give), 40, mode="edge")[None], .012 * e)[0, 40:-40])
    height = min(height, 1.25 * np.percentile(tall, 80))
    middle, half = sum(lines) / 2, np.minimum((lines[1] - lines[0]) / 2, .62 * height * np.sqrt(1 - np.linspace(-1, 1, len(x)) ** 2))
    y, whole = np.arange(len(hole))[:, None], np.zeros_like(hole)
    whole[:, x] = (abs(y + .5 - middle) < half) & (half > .003 * e)
    return largest(whole).astype(np.uint8)


def steady(line: np.ndarray, seen: np.ndarray, r: float) -> np.ndarray:
    """A height for every column, from those where it was seen, without its jumps."""
    at, k = np.flatnonzero(seen), 2 * int(r) + 1
    line = np.pad(np.interp(np.arange(len(line)), at, line[at]), k // 2, mode="edge")
    return blur(np.median(np.lib.stride_tricks.sliding_window_view(line, k), axis=-1)[None], r / 3)[0]


class Inside:
    """A man's teeth, his tongue and the dark behind them, for the mouths of one sheet. Its pictures show the surroundings of his mouth, enlarged."""

    def __init__(self, sheet: "Sheet", man: str, drawing: int, widest: int):
        """All of it out of one older drawing of that man, and the widest upper teeth out of another of his own."""
        e, x, y = (v * sheet.k for v in (sheet.g["e"], *sheet.g["lip"]))
        self.sheet, self.k, self.x, self.y, self.w, self.h, self.e = sheet, sheet.k, int(x - .95 * e), int(y - .55 * e), int(1.9 * e), int(1.5 * e), e * FINE
        self.wide = self.rows(sheet.id[1], widest, .012)[0]
        self.upper, self.lower, a, hole, tooth, above, under = self.rows(man, drawing)
        if self.wide is None or self.upper is None or self.lower is None: raise SystemExit(f"{sheet.id}: the older drawings {drawing} and {widest} do not show his teeth")
        # the tongue and the dark, between the rows
        e, y, middle = self.e, np.arange(len(a))[:, None].astype(np.float32), self.middle
        self.start, self.end = float(above[middle]) + .02 * e, float(under[middle]) - .015 * e
        inner, light = cv2.erode(hole, disc(.03 * e)) > 0, as_lab(a)[..., 0]
        self.dark = np.float32([1.3, .85, .72]) * (6 if sheet.id in DARK else max(np.median(a[inner & (light < np.percentile(light[inner], 20))], 0).mean(), 16))
        first, last = above + .025 * e, np.maximum(under - .015 * e, above + .03 * e)
        seen = (y >= first) & (y <= last) & inner
        room = (seen.sum(0) > .08 * e) & ~tooth[np.clip(last, 0, len(a) - 1).astype(int), np.arange(a.shape[1])]                 # and not where a side tooth stands before it
        there = blur(largest(cv2.morphologyEx(room[None].astype(np.uint8), cv2.MORPH_CLOSE, np.ones((1, int(.02 * e)), np.uint8))), .025 * e)
        there = (np.where(y > last, 1, blur(seen, .02 * e)) * there)[..., None]
        l = as_lab(self.drawn(a, np.clip(y, first, last)))
        bright = np.percentile(l[int(self.start):int(self.end), int(middle - .16 * e):int(middle + .16 * e), 0], 97)
        l *= 1 + smooth(.25 * bright, .75 * bright, l[..., 0])[..., None] * max(TONGUE / bright - 1, 0)
        l[..., 0] *= (.4 + .6 * smooth(10, 32, l[..., 0])) * (.2 + .8 * smooth(6, 14, l[..., 1]))       # what is neither tongue nor teeth is dark, not grey, and nor is the rest of a side tooth
        warm = 1 - smooth(12, 34, l[..., 0])
        for c, want in ((1, 7), (2, 6)): l[..., c] += (want - l[..., c]) * warm
        self.tongue = np.maximum(as_rgb(l) * there + self.dark * (1 - there), self.dark)

    def rows(self, man: str, drawing: int, least: float = .004) -> tuple:
        """Both rows of teeth in an older drawing, laid on the lips of this sheet: a picture of each, how much of it covers what is behind, where its lip was, and the line of its edge. Or None,
        if no tooth is higher than twice `least`, in distances between the eyes. Behind the lip the teeth go on. Then the drawing itself, what lies between its lips, which of it is tooth, and the edges of the rows as lines."""
        sheet, e, size, (pack, own, mood) = self.sheet, self.e, (self.w * FINE, self.h * FINE), self.sheet.id
        his = (pack, man, mood if man == own else "")
        g, picture = sheet.g if man == own else crop_of(sheet.work, None, *his), source(*his, drawing)
        marks, z = marks_on(sheet.models, square(picture, g["c"], g["s"], CROP)), sheet.g["e"] / g["e"]
        k, shift = CROP / g["s"] * z * self.k, ((CROP / 2 - np.float32(g["lip"])) * z + sheet.g["lip"]) * self.k - (self.x, self.y)
        marks = (marks - g["lip"]) * z + sheet.g["lip"]
        where = np.float32([[k * FINE, 0, (shift[0] - g["c"][0] * k + .5) * FINE - .5], [0, k * FINE, (shift[1] - g["c"][1] * k + .5) * FINE - .5]])
        a = np.clip(cv2.warpAffine(picture.astype(np.float32), where, size, flags=cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE), 0, 255)
        hole, tooth = between(a, self.points(marks[84:108]), self.points(marks[48:84]), e, True)
        middle, x, y = int(self.points(marks[90:91])[0, 0]), np.arange(size[0]), np.arange(size[1])[:, None].astype(np.float32)
        if sheet.mic is not None and man == own:         # behind the microphone it is the other half of his mouth
            mic, other = cv2.dilate((self.cut(sheet.mic[..., 0]) > .05).astype(np.uint8), disc(.05 * e)) > 0, np.clip(2 * middle - x, 0, size[0] - 1)
            over = np.flatnonzero((mic & (hole > 0)).any(0)) - middle
            if len(over) and abs(over).min() < .2 * e: mic |= ((x - middle) * over.mean() > 0) & (y > sum(self.lips(hole, middle)) / 2)
            a, hole, tooth = np.where(mic[..., None], a[:, other], a), np.where(mic, hole[:, other], hole).astype(np.uint8), np.where(mic, tooth[:, other], tooth)
        top, bottom = self.lips(hole, middle)
        self.middle, layers, lines = middle, [], [np.full(size[0], top), np.full(size[0], bottom)]
        for upper, part, lip in ((True, tooth & (y < (top + bottom) / 2), top), (False, tooth & (y > (top + bottom) / 2), bottom)):
            edge = self.row(part, upper, least)
            if edge is None: layers.append(None); continue
            lines[not upper] = steady(edge, edge > 0, (.03 if upper else .06) * e)
            arc = .15 * np.minimum(np.abs(x - middle), .45 * e) ** 2 / e            # the row ends in one gentle arc
            line = np.median((edge + arc)[abs(x - middle) < .19 * e]) - arc
            layers.append((*self.crowns(line, upper), lip, line))
        return *layers, a, hole, tooth, *lines

    def crowns(self, line: np.ndarray, upper: bool) -> tuple[np.ndarray, np.ndarray]:
        """A row of teeth that ends in that line, and how much of it covers what is behind. Each tooth is round from side to side, with rounded corners, a fine dark line to the next
        one and a light on it, and it is darker towards the gum. Behind the lip they go on."""
        off, y = np.arange(len(line)) - self.middle, np.arange(self.h * FINE)[:, None].astype(np.float32)
        far, (wide, short, point) = np.abs(off) / self.e, np.float32(TEETH[upper]).T
        ends = np.r_[0, np.cumsum(wide)]
        tooth = np.clip(np.searchsorted(ends, far, "right") - 1, 0, len(wide) - 1)
        side = np.clip(2 * (far - ends[tooth]) / wide[tooth] - 1, -1, 1)                                  # -1 where it meets the one before, 1 where it meets the next
        dip = short[tooth] + .013 * np.abs(side) ** 5 + .012 * point[tooth] * np.abs(side) ** 1.5
        deep = ((line - y if upper else y - line) / self.e - dip)                                         # how far from its edge
        light, red, yellow = TOOTH[self.sheet.id[0]]
        gap = np.abs(far[:, None] - ends[None]).min(1)
        l = light - (0 if upper else 4) + np.float32([1, -1.5, .5, -1, 0, -.5])[(tooth + (off < 0)) % 6] - 7 * np.abs(side) ** 3 - 26 * np.exp(-(gap / .0065) ** 2)
        l = l - 5 * np.exp(-np.maximum(deep, 0) / .006) - 9 * smooth(.05, .15, deep) + 7 * np.exp(-((side * np.sign(off) - .2) / .4) ** 2 - ((deep - .035) / .022) ** 2)
        row = np.dstack([l, np.full_like(l, red) + 3 * smooth(.05, .15, deep), np.full_like(l, yellow) + 4 * smooth(.05, .15, deep)]).astype(np.float32)
        return as_rgb(row) * (1 - .8 * smooth(.26, .56, far))[None, :, None], np.clip(deep * self.e / 2.4 + .5, 0, 1)

    @staticmethod
    def drawn(a: np.ndarray, heights: np.ndarray, columns: np.ndarray | None = None) -> np.ndarray:
        """The picture with every pixel taken from another height of its column, or of another column."""
        x = np.repeat((np.arange(a.shape[1]) if columns is None else columns)[None].astype(np.float32), len(a), 0)
        return cv2.remap(np.float32(a), x, np.broadcast_to(heights, x.shape).astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)

    def cut(self, a: np.ndarray) -> np.ndarray:
        return cv2.resize(a[self.y:self.y + self.h, self.x:self.x + self.w].astype(np.float32), (self.w * FINE, self.h * FINE), interpolation=cv2.INTER_CUBIC)

    def points(self, marks: np.ndarray) -> np.ndarray: return (np.float32(marks) * self.k - (self.x, self.y) + .5) * FINE - .5

    @staticmethod
    def lips(hole: np.ndarray, middle: int) -> tuple[float, float]:
        """Where the upper lip ends and the lower one begins, in the middle of the mouth."""
        part = hole[:, middle - 6:middle + 7]
        return float(np.median(part.argmax(0))), float(np.median(len(hole) - part[::-1].argmax(0)))

    def row(self, tooth: np.ndarray, upper: bool, least: float) -> np.ndarray | None:
        """The line of the edge of one row of teeth in the older drawing. None if there is none to speak of."""
        part = cv2.morphologyEx(tooth.astype(np.uint8), cv2.MORPH_OPEN, disc(least * self.e))
        part = largest(cv2.morphologyEx(part, cv2.MORPH_CLOSE, np.ones((1, int(.10 * self.e)), np.uint8)))
        seen, head, foot = part.sum(0) > 1.7 * least * self.e, part.argmax(0), len(part) - part[::-1].argmax(0)
        if seen.sum() < .2 * self.e: return None
        return steady(foot if upper else np.maximum(head, np.median(head[seen]) - .012 * self.e), seen, .012 * self.e)     # no side tooth stands up like a fang

    def pressed(self, a: np.ndarray, hole: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        """Round lips open in a round. The painter leaves the corners of the pucker he started from; they stay pressed together, and a soft crease shows there."""
        rounded = ((blur(hole, .17 * min(hole.sum(0).max(), hole.sum(1).max())) > .5) & (hole > 0)).astype(np.uint8)
        return self.covered(a, hole, (hole > 0) & (rounded == 0), .7, 1 - .55 * blur(rounded, .03 * self.e)), rounded

    def covered(self, a: np.ndarray, hole: np.ndarray, part: np.ndarray, much: float = 1, light: np.ndarray | float = 1) -> np.ndarray:
        """That part of an opening painted over with the lips around it."""
        if not part.any(): return a
        lips = cv2.inpaint(np.clip(a, 0, 255).astype(np.uint8), cv2.dilate(hole, disc(.015 * self.e)), 3, cv2.INPAINT_TELEA) * np.broadcast_to(light, hole.shape)[..., None]
        return a + (lips - a) * blur(cv2.dilate(part.astype(np.uint8), disc(.008 * self.e)), .015 * self.e)[..., None] * much

    def lay(self, out: np.ndarray, marks: np.ndarray, name: str) -> np.ndarray:
        """That mouth with all of it behind the lips."""
        (up, low, light), e, was = bares(name, True), self.e, self.cut(out)
        a, inner = was, self.points(marks[84:108])
        hole, tooth = between(a, inner, self.points(marks[48:84]), e, shade=.18 if self.sheet.id in DARK else .30, bite=name.startswith("bite"))
        if name.startswith("round"): a, hole = self.pressed(a, hole)
        else:
            whole, hole = hole, lipped(hole, inner, e, name.startswith("bite"))
            a = self.covered(a, whole, tooth & (hole == 0))
        top, bottom = self.lips(hole, int(np.clip(inner[6, 0], 8, hole.shape[1] - 9)))
        smile = name.startswith(("spread", "hiss", "grin"))
        (teeth, cover, lip, tips), (others, hidden, foot, rim) = self.wide if smile or name.startswith("bite") else self.upper, self.lower
        edge, rim = (float(np.median(line[self.middle - int(.1 * e):self.middle + int(.1 * e)])) for line in (tips, rim))
        up *= .6 + .4 * float(smooth(.05 * e, .30 * e, bottom - top))                    # a mouth that is nearly shut bares less of them
        if name.startswith("round"): up *= float(smooth(.18 * e, .5 * e, bottom - top))
        down, below = top - lip - (1 - up) * (edge - lip), bottom - foot + (1 - low) * (foot - rim)
        if name.startswith("bite"): down = bottom + .004 * e - edge
        elif not smile: down = min(down, .3 * top + .7 * bottom - edge)                   # and there they do not touch the lower lip
        if smile and (over := edge + down + .012 * e - rim - below) > 0:                 # rows that would pass each other meet, with a fine line between them
            share = up * (edge - lip) / (up * (edge - lip) + low * (foot - rim))
            down, below = down - over * share, below + over * (1 - share)
        y = np.arange(len(hole))[:, None].astype(np.float32)
        # The tongue stays with the lower teeth and grows less than the mouth does; what the jaw opens above it is dark. `part` is 0 at the lower teeth, 1 at the upper ones.
        head, end = edge + .02 * e + down, self.end + .01 * e + below
        tall, own = max(end - head, 1.), self.end - self.start
        part, slow = (end - y) / tall, min((tall / own) ** .5, 1.9)
        b = self.drawn(self.tongue, self.end - own * np.where(part < 1, slow * part + (1 - slow) * part * np.abs(part), 1 + (part - 1) * (2 - slow)))
        room = float(smooth(0, .08 * e, end - head)) * np.clip((end - y) / (.01 * e) + 1.5, 0, 1)[..., None]
        b = self.dark + (b - self.dark) * room
        free = 0 if name.startswith("bite") else 1 if smile else float(smooth(-.035 * e, .02 * e, end - head))     # where the upper teeth come down over the lower ones, those go
        if name.startswith("bite"): down = np.where(hole.any(0), len(hole) - hole[::-1].argmax(0), bottom) + .004 * e - tips        # they rest on the lip all along
        for paint, over, by in ((others, hidden * free, below), (teeth, cover, down)):
            over = self.drawn(over, y - by)[..., None]
            b = b * (1 - over) + self.drawn(paint, y - by) * over
        b = b * light + self.dark * (1 - light) * .6
        across = np.flatnonzero(hole.any(0))
        if len(across): b *= .4 + .6 * smooth(0, .15 * e, np.minimum(np.arange(hole.shape[1]) - across[0], across[-1] - np.arange(hole.shape[1])))[None, :, None]     # the corners lie in the shade of the lips
        if not name.startswith("bite"):       # and where the lower teeth go down behind the lip there is a fine dark line
            foot = blur(np.where(hole.any(0), len(hole) - hole[::-1].argmax(0), 0)[None], 3)
            b *= (1 - .5 * np.exp(-np.maximum(foot - y, 0) / (.008 * e)))[..., None]
        rim = blur(np.where(hole.any(0), hole.argmax(0), 0)[None], 3)
        deep, far = (.6, .045) if name.startswith("bite") else (.35, .03)
        b = b * (1 - deep * np.exp(-np.maximum(y - rim, 0) / (far * e)))[..., None]       # the shadow of the upper lip
        soft = blur(hole, 1.6)[..., None]
        new, mask, change = (cv2.resize(p.astype(np.float32), (self.w, self.h), interpolation=cv2.INTER_AREA) for p in (b * soft + a * (1 - soft), soft, a - was))
        out, box = out.copy(), np.s_[self.y:self.y + self.h, self.x:self.x + self.w]
        out[box] = np.where(mask[..., None] > .004, new, out[box] + change)               # what is painted over goes on beside the opening
        return out


# ---------------------------------------------------------------- the sheets

def shrink(a: np.ndarray, g: dict, d: int) -> np.ndarray:
    k = d / g["s"]
    return square(cv2.GaussianBlur(a, (0, 0), .45 / k), g["c"], g["s"], d, cv2.INTER_LINEAR) if k < .75 else square(a, g["c"], g["s"], d, cv2.INTER_AREA if k < 1 else cv2.INTER_CUBIC)


class Sheet:
    """One face in one mood: its drawings at the size of the sheet, finished with the plate's own paint."""
    filter: tuple | None = None

    def __init__(self, work: Path, models: Path, pack: str, key: str, mood: str):
        self.work, self.models, self.id, self.g = work, models, (pack, key, mood), crop_of(work, None, pack, key, mood)
        self.k = SCALE[key.split(":")[0]]
        self.d = int(round(CROP * self.k))
        self.flow = cv2.DISOpticalFlow_create(cv2.DISOPTICAL_FLOW_PRESET_MEDIUM)
        self.flow.setFinestScale(0)
        face, figure = shown(pack, key, mood)
        raw = plate(pack, key, mood)[0]
        self.face, self.figure = shrink(face, self.g, self.d), shrink(figure, self.g, self.d)
        kept = (source(pack, key, mood) == raw).all(-1)                              # and not what is painted out before he is drawn
        if mood in TWICE.get((pack, key), ()): kept = cv2.erode(kept.astype(np.uint8), disc(.03 * raw.shape[1])) > 0       # nor the end of those lines
        self.stray = shrink((face - raw) * kept[..., None], self.g, self.d)                     # where the game shows something else than this plate
        self.mic = None
        if (mine := microphone(pack, key, mood)) is not None:
            other = microphone(pack, key, "")
            if other.shape != mine.shape: other = cv2.resize(other, mine.shape[::-1])
            self.mic = shrink(np.maximum(mine, other), self.g, self.d)[..., None]
        self.starts: dict[int, tuple] = {}
        self.reds: dict[int, np.ndarray] = {}
        self.inside: Inside | None = None
        if self.id in FILTERED:
            curve, much, ink = filter_on(*self.id)
            self.filter = curve, shrink(much, self.g, self.d), shrink(ink, self.g, self.d)
        self.own = begin(work, None, pack, key, mood, 0, lambda a: shrink(a.astype(np.float32), self.g, self.d))

    def painted(self, drawing: int, words: str) -> np.ndarray:
        path = kept(self.work, line(*self.id, drawing, words))
        a = cv2.imread(str(path))
        if a is None: raise SystemExit(f"not drawn yet: {line(*self.id, drawing, words)}")
        return a[..., ::-1]

    def start(self, drawing: int) -> tuple:
        if drawing not in self.starts:
            r = self.painted(drawing, "jaw=0")
            self.starts[drawing] = r, begin(self.work, None, *self.id, drawing, lambda a: shrink(a.astype(np.float32), self.g, self.d)) - self.up(r)
        return self.starts[drawing]

    def red(self, drawing: int) -> np.ndarray:
        """How red and how yellow the lower lip is in an older drawing as it lies on this plate; 0 is the plate's own. Not a number, if it is too thin to say."""
        if drawing not in self.reds:
            e, o = self.g["e"], lips_of(self.work, self.models, *self.id, drawing)
            lips, ends = area(o), (o[o[:, 0].argmin(), 1] + o[o[:, 0].argmax(), 1]) / 2
            rim = (lips > cv2.erode(lips, disc(.07 * e))) & (np.arange(CROP)[:, None] > ends + .02 * e)         # its lower edge, without teeth or tongue
            colours = as_lab(self.start(drawing)[0])[rim][:, 1:]
            colours = colours[colours[:, 0] > 14]
            self.reds[drawing] = np.median(colours, 0) if len(colours) > 40 else np.full(2, np.nan)
        return self.reds[drawing]

    def evened(self, out: np.ndarray, drawing: int, lips: np.ndarray, inner: np.ndarray) -> np.ndarray:
        """The older drawings were painted in many lights, and his lips would change their colour from one sound to the next. They all come near the usual one."""
        change = np.nanmedian([self.red(d) for d in {shut(*self.id)[0], *(d for d, _ in chart(*self.id).values())}], 0) - self.red(drawing)
        if np.isnan(change).any(): return out
        lab, there = as_lab(out), self.up(grown(area(lips) & (area(inner) == 0), 0, .02 * self.g["e"]))
        there = (there * smooth(12, 22, lab[..., 1]))[..., None]
        lab[..., 1:] += np.clip(.8 * change, -8, 8) * there
        return np.where(there > .004, as_rgb(lab), out)

    def fleckless(self, out: np.ndarray, lips: np.ndarray, inner: np.ndarray) -> np.ndarray:
        """Without the light flecks, a pixel or two wide, that the painter leaves on an upper lip when it presses the lips together."""
        e, light = self.g["e"], as_lab(out)[..., 0]
        there = area(lips) & (np.arange(CROP)[:, None] < (inner[6, 1] + inner[18, 1]) / 2) & (area(inner) == 0)
        fleck = blur(smooth(3, 9, light - cv2.morphologyEx(light, cv2.MORPH_OPEN, disc(.018 * e * self.k))), .7) * self.up(grown(there, .03 * e, .015 * e))
        return out + (cv2.medianBlur(np.clip(out, 0, 255).astype(np.uint8), 2 * int(.025 * e * self.k) + 1) - out) * np.clip(1.5 * fleck, 0, 1)[..., None]

    def up(self, a: np.ndarray) -> np.ndarray: return cv2.resize(a, (self.d, self.d), interpolation=cv2.INTER_CUBIC).astype(np.float32)

    def flown(self, a: np.ndarray, b: np.ndarray) -> np.ndarray:
        return self.flow.calc(cv2.cvtColor(a, cv2.COLOR_RGB2GRAY), cv2.cvtColor(b, cv2.COLOR_RGB2GRAY), None)

    @staticmethod
    def carry(a: np.ndarray, f: np.ndarray) -> np.ndarray:
        y, x = np.mgrid[0:f.shape[0], 0:f.shape[1]].astype(np.float32)
        return cv2.remap(a, x + f[..., 0], y + f[..., 1], cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)

    def edge(self, outline: np.ndarray) -> np.ndarray:
        """Where the lower lip ends, column by column of the sheet's square."""
        lips = cv2.fillPoly(np.zeros((self.d, self.d), np.uint8), [np.round(outline * self.k).astype(np.int32)], 1)
        across, end = np.flatnonzero(lips.any(0)), self.d - 1 - lips[::-1].argmax(0)
        return cv2.GaussianBlur(np.interp(np.arange(self.d), across, end[across]).astype(np.float32)[None], (0, 0), .04 * self.g["e"] * self.k)[0]

    def below(self, out: np.ndarray, y: np.ndarray, lips: np.ndarray, wide: float) -> np.ndarray:
        """Below the lower lip an older mouth gets the plate's own paint, with the shadow under his lip and the light on his chin. It goes down
        with the lip and with the chin, pressed together between them. An older drawing is flat there, and both would blink with every shut mouth.
        The wider the mouth, the flatter the skin below the lip, and the lighter the shadow there. It fades out past the corners of the mouth,
        where the plate's bare skin would begin in a ledge under the stubble."""
        e, x, chin = (v * self.k for v in (self.g["e"], self.g["lip"][0], self.g["chin"]))
        low, lower, end = self.edge(lips_of(self.work, self.models, *self.id, 0)), self.edge(lips), chin + self.chin(y) * self.k
        down, along = np.mgrid[0:self.d, 0:self.d].astype(np.float32)
        part = (down - lower) / np.maximum(end - lower, .1 * e)            # 0 at the lip, 1 at the end of the chin
        own = cv2.remap(self.own, along, np.where(part < 1, low + part * (chin - low), down - end + chin).astype(np.float32), cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)
        past = np.maximum(lips[:, 0].min() * self.k - along, along - lips[:, 0].max() * self.k)
        there = smooth(0, .04 * e, down - lower) * (1 - smooth(.85, 1.05, part)) * (1 - smooth(.28 * e, .58 * e, np.abs(along - x))) * (1 - smooth(0, .2 * e, past))
        change = own - out
        return out + there[..., None].astype(np.float32) * np.where(change < 0, change * (1 - .65 * wide), change)

    def finish(self, y: np.ndarray, drawing: int, name: str = "") -> np.ndarray:
        """The painting with the brushwork it lost, as far as the paint can be followed. Straight colour and the figure's outline, 0..255.
        `name` is the mouth. Without it this is a drawing of brows and lids, and the mouth in it is never shown."""
        r, lost = self.start(drawing)
        f, back = self.flown(y, r), self.flown(r, y)
        slip = np.linalg.norm(f + self.carry(back, f), axis=-1)
        wrong = cv2.GaussianBlur(np.abs(y.astype(np.float32) - self.carry(r, f).astype(np.float32)).max(-1), (0, 0), 1.5)
        sure = cv2.GaussianBlur((np.exp(-(wrong / 16) ** 2) * np.exp(-(slip / 1.6) ** 2)).astype(np.float32), (0, 0), 1.2)
        F, sure = self.up(f) * self.k, cv2.resize(sure, (self.d, self.d), interpolation=cv2.INTER_LINEAR)[..., None]
        out, stray = self.up(y) + self.carry(lost, F) * sure, self.stray * sure * np.exp(-(np.linalg.norm(F, axis=-1, keepdims=True) / 1.5) ** 2)
        if name:
            marks = marks_on(self.models, y)
            lips, rest = marks[48:84], lips_of(self.work, self.models, *self.id, 0)
            stray = stray * (1 - self.up(around([rest, lips], self.g["e"]))[..., None])          # the lips are this plate's: those of another shone through as a pale edge
            out = self.teeth(self.fleckless(out + stray, lips, marks[84:108]), marks[84:108])
            if bares(name, self.id in DARK):
                self.inside = self.inside or Inside(self, *complete(*self.id[:2]))
                out = self.inside.lay(out, marks, name)
            elif name.startswith(("round", "half")): out = self.warmed(out, marks[84:108])
            if drawing and self.id in DARK:       # after the teeth: a yellow one would be taken for skin, and go dark with it
                tone = tinted(out / 255, np.float32(SKIN[self.id[1].split(":")[1]][self.id[2] + " tint"])) * 255
                out = out + (tone - out) * self.up(around([rest, lips], self.g["e"]))[..., None]
            elif drawing: out = self.evened(out, drawing, lips, marks[84:108])
            if drawing: out = self.below(out, y, lips, LEVELS[int(name[-1])] if name[-1].isdigit() else 0)
        else: out = out + stray
        if self.mic is not None: out = out * (1 - self.mic) + self.face * self.mic
        outline = np.clip(self.carry(self.figure, F), 0, 1)[..., None]
        if not self.id[1].startswith("crew"):    # a cut-out figure: take the flat ground out of its soft edge
            out = np.clip(out - (1 - outline) * np.float32(GROUND), 0, 255 * outline) / np.maximum(outline, 1 / 255)
        if self.filter:                          # it lay on his skin. The teeth and the dark behind them were never under it
            curve, much, ink = self.filter
            if name: much = much * (1 - self.up(cv2.GaussianBlur(area(marks[84:108]).astype(np.float32), (0, 0), .01 * self.g["e"])))
            out = unfiltered(np.clip(out, 0, 255).astype(np.float32), curve, np.clip(much, 0, 1), ink)
        return np.dstack([np.clip(out, 0, 255), outline * 255])

    def teeth(self, a: np.ndarray, opening: np.ndarray) -> np.ndarray:
        """Clean teeth. In the opening between the lips, pale paint that is yellower than white teeth in a warm light is brought back to
        them, and what is dark between two teeth stays a fine line."""
        e, inside = self.g["e"] * self.k, np.zeros((self.d, self.d), np.uint8)
        cv2.fillPoly(inside, [np.round(opening * self.k).astype(np.int32)], 1)
        inside = cv2.GaussianBlur(cv2.dilate(inside, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * int(.04 * e) + 1,) * 2)).astype(np.float32), (0, 0), .012 * e)
        lab = cv2.cvtColor(np.clip(a / 255, 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)
        light, red, yellow = lab[..., 0], lab[..., 1], lab[..., 2]
        def paint(light): return (inside * smooth(34, 48, light) * (1 - smooth(11, 17, red))).astype(np.float32)
        pale = paint(light)
        w = cv2.GaussianBlur(pale, (0, 0), .6)
        lab[..., 2] = yellow - .8 * w * np.maximum(yellow - 14, 0)
        lab[..., 1] = red - .4 * w * np.maximum(red - 4, 0)
        row = np.ones((1, 2 * int(.03 * e) + 1), np.uint8)                 # only across: the dark between the upper and the lower teeth stays
        light = light + cv2.morphologyEx(pale, cv2.MORPH_CLOSE, row) * np.maximum(cv2.morphologyEx(light, cv2.MORPH_CLOSE, row) - 12 - light, 0)
        n, label, stat, _ = cv2.connectedComponentsWithStats((paint(light) < .5).astype(np.uint8), connectivity=4)
        hole = np.r_[False, stat[1:, 4] < (.06 * e) ** 2][label]            # and a dark speck with teeth all round it goes
        whole = cv2.morphologyEx(light, cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * int(.05 * e) + 1,) * 2))
        lab[..., 0] = light + cv2.GaussianBlur((hole * np.maximum(whole - 6 - light, 0)).astype(np.float32), (0, 0), .5)
        return np.clip(cv2.cvtColor(lab, cv2.COLOR_LAB2RGB) * 255, 0, 255)

    def warmed(self, a: np.ndarray, opening: np.ndarray) -> np.ndarray:
        """A small round opening as warm a dark as the wider ones. The painter leaves it black, or in an orange light nearly green."""
        e, lab = self.g["e"], as_lab(a)
        there = self.up(grown(area(opening), .02 * e, .01 * e)) * (1 - smooth(8, 22, lab[..., 0]))
        lab[..., 1] += there * np.maximum(6 - lab[..., 1], 0)
        lab[..., 2] += there * np.minimum(5 - lab[..., 2], 0)
        return np.where(there[..., None] > .004, as_rgb(lab), a)

    def chin(self, y: np.ndarray) -> float:
        """How far down the chin has gone from the resting face, in crop pixels: where its outline fits best.
        The gunner's strap lies right under his chin and stays where it is, so what is compared of him ends above it. Both pictures are
        blurred first: their fine paint fits equally well in two places a few pixels apart, and the chin would hop between them."""
        e, x, low = self.g["e"], self.g["lip"][0], self.g["chin"]
        end = int(low + (.02 if self.id[1] == "crew:gunner" else .10) * e)
        rest, now = (cv2.GaussianBlur(cv2.cvtColor(a, cv2.COLOR_RGB2GRAY), (0, 0), 3).astype(np.float32) for a in (self.painted(0, "jaw=0"), y))
        top, left = int(low - .24 * e), int(x - .34 * e)
        fit = cv2.matchTemplate(now[top - 12:end + 46, left - 5:int(x + .34 * e) + 5], rest[top:end, left:int(x + .34 * e)], cv2.TM_CCOEFF_NORMED)
        row, column = np.unravel_index(fit.argmax(), fit.shape)
        line = fit[:, column]
        between = .5 * (line[row - 1] - line[row + 1]) / (line[row - 1] - 2 * line[row] + line[row + 1]) if 0 < row < len(line) - 1 else 0
        return float(row - 12 + between)

    def seated(self, name: str, drawing: int, words: str) -> tuple[np.ndarray, float, float]:
        """A mouth with its chin as far down as the jaw of this step is, how far its lips are apart, and where the chin has come. The painter
        moves both at once, so a mouth that starts from open lips has its chin too high, and one from shut lips too low."""
        y, (x, _), e = self.painted(drawing, words), self.g["lip"], self.g["e"]
        (wide, lip), was = parted(self.models, y, e), self.chin(y)
        if self.id in DARK:                # there it is read from his neutral face, which has the same drawings and the same jaws
            twin = (*self.id[:2], "")
            wide = parted(self.models, cv2.imread(str(kept(self.work, line(*twin, drawing, words))))[..., ::-1], crop_of(self.work, None, *twin)["e"])[0]
        move = lowered(name) * e - was
        if abs(move) > (.007 if name[-1].isdigit() else .02) * e:
            now = self.g["chin"] + was + move              # the skin below the lower lip gives, the chin goes along, and the neck takes it up
            down, along = np.mgrid[0:CROP, 0:CROP].astype(np.float32)
            share = smooth(lip + .03 * e, max(now - .06 * e, lip + .15 * e), down) * (1 - smooth(now + .08 * e, now + .5 * e, down)) * (1 - smooth(.45 * e, 1.15 * e, np.abs(along - x)))
            y = cv2.remap(y, along, down - (move * share).astype(np.float32), cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)
        return y, wide, round(self.chin(y), 1)

    def box(self, x: float, y: float, span: tuple) -> tuple[int, int, int, int]:
        return int(round((x - WIDE) * self.k)), int(round((y + span[0]) * self.k)), int(round(2 * WIDE * self.k)), int(round((span[1] - span[0]) * self.k))

    def rect(self, box: tuple) -> list[float]:
        """That box on the plate: x, y, width, height as parts of the picture."""
        s, (w, h) = self.g["s"] / self.d, self.g["size"]
        x, y = ((box[i] - .5 - self.d / 2) * s + self.g["c"][i] + .5 for i in (0, 1))
        return [round(v, 6) for v in (x / w, y / h, box[2] * s / w, box[3] * s / h)]

    def build(self) -> tuple[Image.Image, dict]:
        pack, key, mood = self.id
        e, (w, h) = catalog(pack)[key], self.g["size"]
        eyes = [((e["eye_l"][i] + e["eye_r"][i]) / 2 * size - self.g["c"][i]) * CROP / self.g["s"] + CROP / 2 for i, size in ((0, w), (1, h))]
        low, top = self.box(*self.g["lip"], MOUTH_BOX), self.box(*eyes, BROW_BOX)
        sheet = np.zeros((low[3] * MOUTH_ROWS + top[3] * BROW_ROWS, low[2] * COLUMNS, 4), np.uint8)

        def put(a, box, number, first):
            x, y = number % COLUMNS * box[2], number // COLUMNS * box[3] + first
            sheet[y:y + box[3], x:x + box[2]] = self.window(a, box)
        c, chins, wide = chart(pack, key, mood), {}, {}
        rest = rest_of(pack, key, mood)
        if rest: put(self.finish(self.seated("rest", *rest)[0], rest[0], "rest"), low, 0, 0)
        for name, (drawing, words) in c.items():
            y, wide[name], chins[name] = self.seated(name, drawing, words)
            put(self.finish(y, drawing, name), low, MOUTHS.index(name), 0)
        points = looks(shows_eyes(key), mood)
        middle = 1 / (1 + np.exp(-(np.arange(CROP) - eyes[0]) / 4))[None, :, None]        # left half to right half, across the bridge of the nose
        for number, name in enumerate(BROWS):
            if name.startswith("doubt"):
                lid = name[5:].strip()
                if lid and not shows_eyes(key): continue
                halves = [self.painted(0, points.get(n, "jaw=0")) for n in (lid, f"raise {lid}".strip())]
                y = (halves[0] * (1 - middle) + halves[1] * middle).round().astype(np.uint8)
            elif name in points: y = self.painted(0, points[name])
            elif not name and self.id in CALM: y = self.painted(0, "jaw=0")
            else: continue
            put(self.finish(y, 0), top, number, low[3] * MOUTH_ROWS)
        wide = {name: round(v / wide["easy8"], 2) for name, v in wide.items()}
        self.follows(chins, wide, 1 if self.id in DARK else lower_lip(self.models, self.painted(*c["seal"]), self.g["e"]))
        return Image.fromarray(sheet), {"cell": [low[2], low[3], top[3]], "mouth": self.rect(low), "brow": self.rect(top), "rest": rest is not None, "calm": self.id in CALM, "eyes": shows_eyes(key), "open": wide, "chin": chins}

    def window(self, a: np.ndarray, box: tuple) -> np.ndarray:
        x, y, w, h = box
        a = cv2.copyMakeBorder(a, 64, 64, 64, 64, cv2.BORDER_REPLICATE)
        return a[y + 64:y + h + 64, x + 64:x + w + 64].round().astype(np.uint8)

    def follows(self, chins: dict, wide: dict, lip: float) -> None:
        """The lips part a little further with every step, none is skipped, and the chin goes down with them. For an F or an S they part alike on
        every man. `lip` is how high the lower one is on an M: where it was under .07, there was only a pale line."""
        for lips in ("easy", "spread", "half", "round"):
            down, apart = ([part[f"{lips}{i}"] for i in range(9)] for part in (chins, wide))
            if min(b - a for a, b in zip(down, down[1:])) < -1 or max(abs(a - DROP * v * self.g["e"]) for a, v in zip(down, LEVELS)) > 3.5: raise SystemExit(f"{self.id} {lips}: the chin does not follow the mouth: {down}")
            steps = [b - a for a, b in zip(apart, apart[1:])]
            if min(steps) < -.03 or max(steps) > .26 or apart[-1] < .7: raise SystemExit(f"{self.id} {lips}: the mouth does not open by even steps: {apart}")
        for name, v in wide.items():
            if name in HELD and abs(v - opened(name)) > .12: raise SystemExit(f"{self.id} {name}: the lips do not part as they should: {v}")
        if lip < .07: raise SystemExit(f"{self.id}: the lower lip is gone on an M: {lip:.3f}")


def digest(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while block := f.read(1 << 20): h.update(block)
    return h.hexdigest()


def build(work: Path, packs: list[str], only: str, quality: int, models: Path, elsewhere: Path | None) -> None:
    cv2.setNumThreads(2)
    for pack in packs:
        home = elsewhere / pack if elsewhere else PACKS[pack]
        out, index = home / "faces", home / "faces.json"
        if inside_source(out): raise SystemExit("refusing to write among the original files")
        out.mkdir(parents=True, exist_ok=True)
        data = json.loads(index.read_text()) if index.exists() else {"schema": 1, "faces": {}}
        data["painter"] = {"code": "github.com/antgroup/ditto-talkinghead@c3e47eee2e626500017a0556b470d6d4182f85e8 (Apache-2.0)", "model": "LivePortrait (MIT)",
                           "weights": "huggingface.co/digital-avatar/ditto-talkinghead", "sha256": {n: digest(models / n) for n in WEIGHTS}}     # what painted them, for the record
        index.write_text(json.dumps(data, indent=1) + "\n")
        for key, mood in faces(pack):
            name = f"{key}|{mood}"
            if only not in f"{pack}|{key}|{mood or 'neutral'}": continue
            start = time.time()
            sheet, record = Sheet(work, models, pack, key, mood).build()
            path = out / f"{key.replace(':', '_')}_{mood or 'neutral'}.webp"
            sheet.save(path, quality=quality, method=4, exact=True, alpha_quality=100)
            plate_file = plate_path(pack, key, mood)
            if (pack, key, mood) in FILTERED:
                plate_file = home / plate_file.relative_to(PACKS[pack])
                plate_file.parent.mkdir(parents=True, exist_ok=True)
                was = np.asarray(Image.open(painting(pack, key, mood)).convert("RGBA"))
                Image.fromarray(np.dstack([unfiltered(was[..., :3].astype(np.float32), *filter_on(pack, key, mood)).clip(0, 255).round().astype(np.uint8), was[..., 3]])).save(plate_file, optimize=True)
            data["faces"][name] = {"file": f"faces/{path.name}", "sha256": digest(path), "plate": digest(plate_file), **record}
            index.write_text(json.dumps(data, indent=1) + "\n")
            print(f"{pack} {name}: {sheet.size[0]}x{sheet.size[1]}, {path.stat().st_size // 1024} KB, {time.time() - start:.0f} s", flush=True)


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("do", choices=("list", "paint", "level", "build"))
    p.add_argument("--work", type=Path, default=ROOT / "artifacts/vance-faces", help="folder for the painter's drawings")
    p.add_argument("--models", type=Path, help="folder with the painter")
    p.add_argument("--pack", choices=PACKS, action="append", help="one set only")
    p.add_argument("--only", default="", help="only lines or faces that contain this, such as 'crew:gunner|proud'")
    p.add_argument("--quality", type=int, default=92)
    p.add_argument("--out", type=Path, help="build into OUT/<pack> instead of the pack itself")
    a = p.parse_args()
    packs = a.pack or list(PACKS)
    if a.do == "list": print("\n".join(w for pack in packs for f in faces(pack) for w in wanted(pack, *f) if a.only in w))
    elif not a.models: p.error(f"{a.do} needs --models")
    elif a.do == "paint": paint(a.work, a.models, packs, a.only)
    elif a.do == "level": level(a.work, a.models, packs, a.only)
    else: build(a.work, packs, a.only, a.quality, a.models, a.out)


if __name__ == "__main__":
    main()
