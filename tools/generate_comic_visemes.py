#!/usr/bin/env python3
"""Generate complete 11-viseme + blink hand-inked comic mouth/eye plates via Nano Banana 3.

Uses gemini-nano-banana-3 on the approved credit-funded Google AI Ultra account
(aifables-gemini-ultra, named in .runtime/ultra-accounts.json). Saves raw NB3 outputs under
local-art/pc-vance-v1/comic_visemes_raw/ (resumable, preserves existing approved plates).

Full Preston Blair comic phoneme set per actor (6 actors):
  Core speaking (base/stern/alarmed):
    - mbp       (M / B / P: lips pressed firmly together)
    - fv        (F / V: upper comic teeth gently resting on lower lip)
    - ee        (EE / IH / S / Z / T / D: wide horizontal parting showing clean comic teeth)
    - mid       (EH / AE / UH / ER: medium relaxed open speaking mouth) [existing]
    - open      (AA / AO / AW / AY: wide open vowel with dropped chin) [existing]
    - oh        (OH / OW: medium tall rounded oval mouth)
    - round     (OO / UW / W / R: tight pursed forward round lips) [existing]
    - th_l      (TH / L: tongue tip cleanly behind upper comic teeth)
  Proud smiling speaking (edited from proud plate):
    - proud_ee    (smiling horizontal speaking EE / S / T)
    - proud_open  (smiling wide open AA / AH) [existing]
    - proud_round (smiling rounded OH / OO / W)
  Eyes:
    - blink       (clean hand-inked closed eyelids; behind spectacles for Wilson) [existing]
"""
from __future__ import annotations

import argparse
import base64
import concurrent.futures
import io
import json
import subprocess
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

from PIL import Image

try:
    from tools.ultra_accounts import approved
except ImportError:  # run as a script
    from ultra_accounts import approved

ROOT = Path(__file__).resolve().parents[1]
OUT_DIR = ROOT / "local-art/pc-vance-v1/comic_visemes_raw"
MODEL = "gemini-nano-banana-3"
API_URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"


def keychain_secret(service: str, account: str) -> str:
    res = subprocess.run(
        ["security", "find-generic-password", "-s", service, "-a", account, "-w"],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
        timeout=10,
    )
    if res.returncode or not res.stdout.strip():
        raise RuntimeError(f"Keychain credential unavailable for {service}/{account}")
    return res.stdout.strip()


STYLE_LOCK = (
    "Preserve the EXACT 1989 hand-inked comic-book illustration style, bold crisp black ink outlines, "
    "flat-to-cel painted skin shading, exact camera framing, lighting, head position, ears, hairline, "
    "helmet/cap, sunglasses/spectacles frames, collar, uniform, boom microphone, and solid background. "
    "Do NOT add photorealistic 3D teeth, glossy lips, or painterly blur — draw all teeth, tongue, lips, "
    "and eyelids in clean, bold, classic American comic-book ink matching the original illustration 100%."
)


def wilson_head_crop(img_path: Path, out_crop: Path) -> dict:
    im = Image.open(img_path).convert("RGBA")
    bg = Image.new("RGBA", im.size, (152, 152, 152, 255))
    comp = Image.alpha_composite(bg, im).convert("RGB")
    w, h = comp.size
    cx, cy = int(round(w * 0.48)), int(round(h * 0.27))
    half = 256
    box = (cx - half, cy - half, cx + half, cy + half)
    crop = comp.crop(box)
    out_crop.parent.mkdir(parents=True, exist_ok=True)
    crop.save(out_crop)
    return {"box": list(box), "orig_size": [w, h], "crop_size": list(crop.size)}


def phoneme_prompts(note: str, under_moustache: bool = False) -> list[tuple[str, str, str]]:
    """Return list of (suffix, src_key, prompt) for all comic mouth visemes."""
    where = "the mouth below his moustache" if under_moustache else "the mouth"
    return [
        ("mbp", "base", (
            f"Edit ONLY {where} in this comic-book portrait so his lips are pressed firmly shut on an 'M' / 'B' / 'P' bilabial consonant: "
            f"lips rolled slightly inward and pressed tightly together in a crisp horizontal black comic ink seal, slight chin tension, ZERO teeth visible. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("fv", "base", (
            f"Edit ONLY {where} in this comic-book portrait so he is pronouncing an 'F' or 'V' consonant (like 'five' or 'very'): "
            f"lower lip tucked slightly upward beneath a crisp hand-inked edge of upper comic teeth, narrow clean articulation. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("ee", "base", (
            f"Edit ONLY {where} in this comic-book portrait so he is pronouncing an 'EE' / 'IH' / 'S' / 'T' sound (like 'really' or 'tread'): "
            f"mouth corners pulled slightly wider horizontally with a clean narrow opening showing crisp simplified comic upper and lower teeth nearly meeting. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("mid", "base", (
            f"Edit ONLY {where} of this comic-book portrait so he is speaking a mid-open syllable (like 'eh' or 'uh'): "
            f"lips slightly parted with a clean crisp dark comic interior and a subtle stylized comic upper tooth edge, jaw dropped just slightly. "
            f"Everything else on the face stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("open", "base", (
            f"Edit ONLY {where} and lower jaw of this comic-book portrait so he is speaking an open vowel (like 'ah' or 'aw'): "
            f"mouth clearly open in a clean hand-inked comic shape with dark interior, crisp simplified comic upper teeth and subtle dark tongue, "
            f"natural slightly lowered chin. Do NOT make teeth oversized or photorealistic. Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("oh", "base", (
            f"Edit ONLY {where} and lower jaw of this comic-book portrait so he is pronouncing an 'OH' / 'OW' vowel (like 'smoke' or 'road'): "
            f"medium-open tall rounded oval comic mouth, lips rounded outward with clean dark comic interior and subtle hint of upper teeth. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("round", "base", (
            f"Edit ONLY {where} of this comic-book portrait so his lips are pursed forward in a tight rounded 'oo' / 'w' speaking shape: "
            f"clean hand-inked comic rounded lips with a small dark circular opening. Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("th_l", "base", (
            f"Edit ONLY {where} of this comic-book portrait so he is pronouncing a 'TH' or 'L' sound (like 'the' or 'all'): "
            f"lips parted moderately with a clean hand-inked comic tongue tip touching just behind the crisp simplified comic upper teeth. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("sh_ch", "base", (
            f"Edit ONLY {where} of this comic-book portrait so he is pronouncing an 'SH', 'CH', or 'R' sound (like 'shot', 'shell', or 'right'): "
            f"lips flared and pushed slightly forward into a crisp compact square-oval comic shape with a clean narrow opening showing clenched comic upper and lower teeth nearly touching. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("wide_aa", "base", (
            f"Edit ONLY {where} and lower jaw of this comic-book portrait so he is shouting an emphatic loud wide-open 'AA' / 'AW' vowel (like 'FIRE!' or 'BAD!'): "
            f"jaw dropped noticeably wider than normal speech, bold clean dark comic mouth interior, crisp simplified comic upper teeth and subtle dark tongue, cleanly lowered chin outline. "
            f"Do NOT make teeth oversized or photorealistic. Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("ae_smile", "base", (
            f"Edit ONLY {where} and lower jaw of this comic-book portrait so he is pronouncing a wide stretched 'AE' / 'AY' vowel (like 'bad', 'tank', or 'that'): "
            f"mouth corners stretched wide horizontally while jaw opens moderately, showing crisp clean simplified comic upper teeth and dark interior, energetic crisp articulation. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("k_g_n", "base", (
            f"Edit ONLY {where} of this comic-book portrait so he is pronouncing a 'K', 'G', or 'NG' consonant (like 'target', 'getting', or 'smoke'): "
            f"relaxed slightly parted comic lips with a narrow dark gap and minimal teeth hint, completely relaxed corners. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("proud_ee", "proud", (
            f"Edit ONLY {where} of this smiling comic-book portrait so he is speaking happily on an 'EE' / 'S' / 'T' syllable: "
            f"upturned smiling corners with a clean narrow happy parting showing crisp stylized comic teeth, keeping his exact warm smile and raised cheeks. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("proud_mid", "proud", (
            f"Edit ONLY {where} of this smiling comic-book portrait so he is speaking cheerfully on a mid-open 'EH' / 'UH' syllable: "
            f"upturned smiling corners with mouth moderately parted, clean dark comic interior and subtle upper comic teeth, half-way between a smile and a wide open happy mouth. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("proud_open", "proud", (
            f"Edit ONLY {where} of this smiling comic-book portrait so he is speaking happily on an open vowel ('ah'): "
            f"upturned smiling corners with mouth naturally open, clean hand-inked comic upper teeth and dark mouth interior, keeping his exact warm smile and raised cheeks. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("proud_round", "proud", (
            f"Edit ONLY {where} of this smiling comic-book portrait so he is speaking warmly on a rounded 'OH' / 'OO' / 'W' syllable: "
            f"warm cheerful expression with rounded pursed comic lips and small clean dark opening, keeping his exact raised smiling cheeks. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("proud_mbp", "proud", (
            f"Edit ONLY {where} of this smiling comic-book portrait so he is closing his lips on an 'M', 'B', or 'P' consonant WHILE STILL SMILING: "
            f"lips pressed gently together with upturned smiling mouth corners and raised warm cheeks, ZERO teeth visible, keeping his cheerful smile intact. "
            + ("CRITICAL: keep his FULL, thick dark moustache 100% intact and untouched above the closed lips — do NOT thin, fade, or erase any moustache hair! " if under_moustache else "")
            + f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("proud_fv", "proud", (
            f"Edit ONLY {where} of this smiling comic-book portrait so he is pronouncing an 'F' or 'V' consonant WHILE STILL SMILING: "
            f"lower lip tucked gently beneath crisp simplified comic upper teeth with upturned smiling mouth corners and warm raised cheeks. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("proud_th_l", "proud", (
            f"Edit ONLY {where} of this smiling comic-book portrait so he is pronouncing a 'TH' or 'L' sound WHILE STILL SMILING: "
            f"upturned smiling mouth parted moderately with a clean comic tongue tip touching just behind crisp upper comic teeth, keeping his warm smile. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("grit_ee", "base", (
            f"Edit ONLY {where} of this comic-book portrait so he is speaking a firm, tense, resolute military 'EE' / 'S' / 'T' syllable: "
            f"lips drawn slightly taut and flat with a narrow restrained crisp opening showing just a clean modest edge of clenched simplified comic teeth (NO exaggerated cartoon snarl, NO oversized teeth). "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("alarmed_aa", "base", (
            f"Edit ONLY {where} and lower jaw of this comic-book portrait so he is calling out an urgent, alarmed open vowel ('AA' / 'EH' / 'BAD!'): "
            f"mouth open clearly with outer mouth corners pulled slightly downward in tense urgency and alarm (NO smile), clean dark comic interior, crisp simplified comic upper teeth and subtly dropped chin. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("tight_oo", "base", (
            f"Edit ONLY {where} of this comic-book portrait so his lips are pursed tightly forward into a very small, narrow circular 'OO' / 'UW' / 'W' protrusion (like 'move', 'two', or 'fuel'): "
            f"crisp hand-inked protruding rounded comic lips with a tight small dark circular center and ZERO visible teeth. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        # v12 Fluid Half-Way Key Plates (18 new intermediate shapes per actor for zero-staccato 10x interstitials!)
        ("part_1", "base", (
            f"Edit ONLY {where} of this comic-book portrait into a barely-parted speaking transition (12% open, just beginning to speak): "
            f"lips relaxed and separated by a very thin dark comic shadow slit (~2-3mm), ZERO visible teeth, completely natural neutral jaw. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("part_2", "base", (
            f"Edit ONLY {where} of this comic-book portrait into a relaxed quarter-open conversational speaking shape (30% open): "
            f"lips parted softly with a clean narrow dark comic interior and only the subtlest hint of the upper tooth edge, natural unforced jaw. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("open_mid", "base", (
            f"Edit ONLY {where} and lower jaw of this comic-book portrait into a three-quarter open conversational vowel (68% open, half-way between mid and wide open): "
            f"clean dark comic mouth interior, crisp simplified comic upper teeth edge and subtle lower lip drop, restrained natural comic proportions. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("mid_wide", "base", (
            f"Edit ONLY {where} of this comic-book portrait into a relaxed half-wide front vowel ('IH' / 'EH', halfway between 'ee' and 'mid'): "
            f"mouth corners gently wide with a modest relaxed opening showing a clean subtle simplified comic upper tooth edge and dark interior. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("mid_round", "base", (
            f"Edit ONLY {where} of this comic-book portrait into a soft half-rounded conversational vowel ('UH' / 'ER' / 'AO', halfway between 'mid' and 'oh'): "
            f"lips gently drawn inward into a relaxed soft rounded oval with a moderate dark comic opening, minimal teeth visible. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("oh_open", "base", (
            f"Edit ONLY {where} and lower jaw of this comic-book portrait into a tall open rounded vowel ('AW' / 'O', halfway between 'open' and 'oh'): "
            f"tall vertical-oval comic mouth with gently rounded lips, clean dark interior, subtle simplified upper tooth edge, slightly lowered jaw. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("oo_mid", "base", (
            f"Edit ONLY {where} of this comic-book portrait into a medium rounded lip shape (halfway between 'oh' and 'round'): "
            f"lips moderately rounded forward around a compact clean dark oval opening, ZERO visible teeth. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("mbp_release", "base", (
            f"Edit ONLY {where} of this comic-book portrait at the exact instant a 'B' or 'P' consonant releases into a vowel: "
            f"lips just barely separating at the center with slight forward puff, tiny narrow dark slit at the center while corners stay closed, ZERO teeth. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("fv_open", "base", (
            f"Edit ONLY {where} of this comic-book portrait as an 'F' or 'V' consonant softly releases into speech: "
            f"lower lip relaxing slightly down from beneath a clean crisp edge of simplified comic upper teeth, narrow clean gap. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("th_open", "base", (
            f"Edit ONLY {where} of this comic-book portrait as a 'TH' or 'L' sound softly transitions into a vowel: "
            f"lips comfortably parted with a subtle comic tongue tip just pulling back behind the clean upper comic teeth. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("stern_part", "base", (
            f"Edit ONLY {where} of this comic-book portrait into a barely-parted stern, resolute speaking transition (15% open): "
            f"firm flat horizontal lips separated by a narrow dark comic slit, resolute composed military jaw, NO smile, ZERO teeth. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("stern_mid", "base", (
            f"Edit ONLY {where} and lower jaw of this comic-book portrait into a firm medium-open commanding stern mouth (50% open): "
            f"taut resolute jaw with clean dark comic interior and subtle simplified upper teeth edge, flat commanding mouth corners (NO smile). "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("alarmed_part", "base", (
            f"Edit ONLY {where} of this comic-book portrait into a barely-parted tense, worried transition (18% open): "
            f"lips slightly parted with outer corners subtly turned downward in tense concern (NO smile), narrow dark slit, minimal teeth. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("alarmed_mid", "base", (
            f"Edit ONLY {where} and lower jaw of this comic-book portrait into a medium-open urgent alarmed mouth (58% open, halfway to wide alarmed shout): "
            f"outer mouth corners pulled slightly downward in tense concern (NO smile), clean dark comic interior and crisp simplified upper tooth edge. "
            f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("proud_part_1", "proud", (
            f"Edit ONLY {where} of this smiling comic-book portrait into a barely-parted warm smiling speaking transition (14% open): "
            f"upturned smiling corners with lips just barely parted in a thin warm shadow slit, minimal teeth edge, keeping his warm raised cheeks intact. "
            + ("CRITICAL: keep his FULL thick dark moustache 100% intact above the lips! " if under_moustache else "")
            + f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("proud_part_2", "proud", (
            f"Edit ONLY {where} of this smiling comic-book portrait into a cheerful quarter-open speaking mouth (32% open): "
            f"upturned smiling corners with mouth softly parted showing clean modest comic upper teeth and warm dark interior, keeping his warm smile. "
            + ("CRITICAL: keep his FULL thick dark moustache 100% intact above the lips! " if under_moustache else "")
            + f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("proud_oh", "proud", (
            f"Edit ONLY {where} of this smiling comic-book portrait into a warm cheerful medium-rounded 'OH' / 'AW' vowel (halfway between proud_open and proud_round): "
            f"raised smiling cheeks with softly rounded tall oval comic lips and clean dark interior. "
            + ("CRITICAL: keep his FULL thick dark moustache 100% intact above the lips! " if under_moustache else "")
            + f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
        ("proud_wide", "proud", (
            f"Edit ONLY {where} and lower jaw of this smiling comic-book portrait into a cheerful stretched 'AE' / 'AY' speaking smile (between proud_ee and proud_open): "
            f"upturned wide smiling corners with moderate joyful opening showing clean simplified comic upper teeth and dark interior. "
            + ("CRITICAL: keep his FULL thick dark moustache 100% intact above the lips! " if under_moustache else "")
            + f"Everything above the mouth stays pixel-identical. {note} {STYLE_LOCK}"
        )),
    ]


def build_jobs(crop_dir: Path) -> list[dict]:
    jobs = []

    crew_specs = [
        {
            "actor": "crew_commander",
            "base": ROOT / "local-art/genesis/remastered/crew-v1/commander-v1.png",
            "proud": ROOT / "local-art/pc-vance-v1/expressions/crew_commander_proud.png",
            "note": "He wears an olive peaked officer cap, opaque black sunglasses, and a neat dark moustache. Keep the cap, sunglasses, moustache shape, and blue background 100% untouched.",
            "moust": True,
            "blink": False,
        },
        {
            "actor": "crew_gunner",
            "base": ROOT / "local-art/pc-vance-v1/expressions/crew_gunner_stern.png",
            "proud": ROOT / "local-art/pc-vance-v1/expressions/crew_gunner_proud.png",
            "note": "He wears a dark olive CVC tank helmet with ear cups and boom mic along his cheek. Keep the helmet, eyes, nose, eyebrows, and blue background 100% untouched.",
            "moust": False,
            "blink": True,
            "blink_src": ROOT / "local-art/genesis/remastered/crew-v1/gunner-v2.png",
        },
        {
            "actor": "crew_driver",
            "base": ROOT / "local-art/genesis/remastered/crew-v1/driver-v2.png",
            "proud": ROOT / "local-art/pc-vance-v1/expressions/crew_driver_proud.png",
            "note": "He wears a dark olive CVC tank helmet, dark aviator sunglasses, and a black foam boom microphone near the left corner of his mouth. Keep the helmet, aviator glasses, boom microphone in front of the mouth, and blue background 100% untouched.",
            "moust": False,
            "blink": False,
        },
        {
            "actor": "crew_loader",
            "base": ROOT / "local-art/genesis/remastered/crew-v1/loader-v1.png",
            "proud": ROOT / "local-art/pc-vance-v1/expressions/crew_loader_proud.png",
            "note": "He wears a dark olive CVC tank helmet. Keep the helmet, eyebrows, eyes, nose, chin cleft, and blue background 100% untouched.",
            "moust": False,
            "blink": True,
            "blink_src": ROOT / "local-art/genesis/remastered/crew-v1/loader-v1.png",
        },
    ]

    for c in crew_specs:
        actor = c["actor"]
        for suffix, src_key, prompt in phoneme_prompts(c["note"], under_moustache=c["moust"]):
            jobs.append({"id": f"{actor}_{suffix}", "src": c[src_key], "prompt": prompt})
        if c["blink"]:
            jobs.append({
                "id": f"{actor}_blink",
                "src": c["blink_src"],
                "prompt": (
                    f"Edit ONLY the eyes of this comic-book portrait so both eyes are cleanly closed in a natural blink: "
                    f"crisp hand-inked closed upper eyelids and clean black comic lash crease, natural skin tone matching his face. "
                    f"Keep eyebrows, nose, mouth, helmet, and background 100% pixel-identical. {c['note']} {STYLE_LOCK}"
                ),
            })
            jobs.append({
                "id": f"{actor}_half_blink",
                "src": c["blink_src"],
                "prompt": (
                    f"Edit ONLY the eyes of this comic-book portrait so both upper eyelids are lowered HALF-WAY down in a mid-blink in-between frame: "
                    f"crisp hand-inked heavy half-closed upper eyelids covering the upper half of each iris, clean black comic lash line. "
                    f"Keep eyebrows, nose, mouth, helmet, and background 100% pixel-identical. {c['note']} {STYLE_LOCK}"
                ),
            })
            jobs.append({
                "id": f"{actor}_brow_up",
                "src": c["base"],
                "prompt": (
                    f"Edit ONLY the eyebrows and forehead of this comic-book portrait so both eyebrows are raised expressively in an alert, attentive questioning lift: "
                    f"crisp raised arched comic eyebrows with subtle classic black-ink forehead expression lines above them, eyes open and focused. "
                    f"Keep nose, mouth, chin, helmet, and blue background 100% pixel-identical. {c['note']} {STYLE_LOCK}"
                ),
            })
            jobs.append({
                "id": f"{actor}_squint",
                "src": c["base"],
                "prompt": (
                    f"Edit ONLY the eyes and outer eye corners of this comic-book portrait so his lower eyelids lift slightly in an expressive focused squint / subtle eye-crinkle: "
                    f"crisp hand-inked narrowed alert eyes with subtle comic crow's-feet expression lines at the outer corners. "
                    f"Keep nose, mouth, chin, helmet, and blue background 100% pixel-identical. {c['note']} {STYLE_LOCK}"
                ),
            })
            jobs.append({
                "id": f"{actor}_glare",
                "src": c["base"],
                "prompt": (
                    f"Edit ONLY the eyebrows, brow bridge, and eyes of this comic-book portrait into an intense stern/angry focused glare: "
                    f"eyebrows knitted sharply downward and inward with bold black-ink vertical furrow lines between the brows and fierce focused eyes. "
                    f"Keep nose, mouth, chin, helmet, and blue background 100% pixel-identical. {c['note']} {STYLE_LOCK}"
                ),
            })
        elif actor == "crew_commander":
            jobs.append({
                "id": f"{actor}_cheek_grit",
                "src": c["base"],
                "prompt": (
                    f"Edit ONLY the mid-face cheeks, nose bridge, and nasolabial folds directly beneath his dark sunglasses in this comic-book portrait: "
                    f"subtle intense commanding grit with slightly tensed raised lower cheekbones and crisp comic nose-bridge/cheek expression lines, keeping his sunglasses, olive officer cap, moustache, mouth, and blue background 100% pixel-identical. {c['note']} {STYLE_LOCK}"
                ),
            })
        elif actor == "crew_driver":
            jobs.append({
                "id": f"{actor}_brow_up",
                "src": c["base"],
                "prompt": (
                    f"Edit ONLY the eyebrows and forehead ABOVE his dark aviator sunglasses in this comic-book portrait so both eyebrows are raised clearly in a surprised/emphatic lift with subtle comic forehead lines: "
                    f"keep his aviator sunglasses frames and lenses, helmet, boom microphone, nose, mouth, and blue background 100% pixel-identical. {c['note']} {STYLE_LOCK}"
                ),
            })
            jobs.append({
                "id": f"{actor}_glare",
                "src": c["base"],
                "prompt": (
                    f"Edit ONLY the eyebrows and forehead ABOVE his dark aviator sunglasses in this comic-book portrait so both eyebrows are knitted sharply downward in a stern intense scowl with bold vertical furrow lines between the brows: "
                    f"keep his aviator sunglasses frames and lenses, helmet, boom microphone, nose, mouth, and blue background 100% pixel-identical. {c['note']} {STYLE_LOCK}"
                ),
            })

    wilson_specs = [
        (
            "wilson_classic",
            ROOT / "local-art/genesis/remastered/wilson-v1.png",
            ROOT / "local-art/pc-vance-v1/expressions/wilson_classic_0_proud.png",
            "He is a bald white late-50s U.S. Army Colonel with clear rectangular black-rimmed glasses and a thick salt-and-pepper moustache.",
        ),
        (
            "wilson_ega",
            ROOT / "local-art/genesis/remastered/wilson-black-v1/wilson-v1.png",
            ROOT / "local-art/pc-vance-v1/expressions/wilson_ega_0_proud.png",
            "He is a bald Black late-50s U.S. Army Colonel with clear rectangular black-rimmed glasses and a thick salt-and-pepper moustache.",
        ),
    ]
    crop_meta = {}
    for w_id, base_p, proud_p, desc in wilson_specs:
        base_crop = crop_dir / f"{w_id}_base_crop.png"
        proud_crop = crop_dir / f"{w_id}_proud_crop.png"
        crop_meta[w_id] = {
            "base": wilson_head_crop(base_p, base_crop),
            "proud": wilson_head_crop(proud_p, proud_crop),
        }
        srcs = {"base": base_crop, "proud": proud_crop}
        note = f"{desc} Keep his bald head outline, ears, black spectacle frames, glass lenses, moustache fullness, olive collar, and neutral gray background 100% pixel-identical."
        for suffix, src_key, prompt in phoneme_prompts(note, under_moustache=True):
            jobs.append({"id": f"{w_id}_{suffix}", "src": srcs[src_key], "prompt": prompt})
        jobs.append({
            "id": f"{w_id}_blink",
            "src": base_crop,
            "prompt": (
                f"Edit ONLY the eyes BEHIND his clear black-rimmed spectacles in this comic-book portrait so both eyes are cleanly closed in a natural blink: "
                f"crisp hand-inked closed upper eyelids and clean black comic lash crease visible through the clear glass lenses. "
                f"Keep the black spectacle frames, glass highlights, eyebrows, nose, moustache, mouth, skull, ears, and background 100% pixel-identical. {note} {STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"{w_id}_half_blink",
            "src": base_crop,
            "prompt": (
                f"Edit ONLY the eyes BEHIND his clear black-rimmed spectacles in this comic-book portrait so both upper eyelids are lowered HALF-WAY down in a mid-blink in-between frame: "
                f"crisp hand-inked half-closed upper eyelids covering the upper half of each iris, clearly visible through the glass lenses. "
                f"Keep the black spectacle frames, glass highlights, eyebrows, nose, moustache, mouth, skull, ears, and background 100% pixel-identical. {note} {STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"{w_id}_brow_up",
            "src": base_crop,
            "prompt": (
                f"Edit ONLY the eyebrows and forehead ABOVE his black-rimmed spectacles in this comic-book portrait so both eyebrows are raised clearly in an authoritative emphatic/questioning lift: "
                f"crisp raised bushy comic eyebrows with classic hand-inked horizontal forehead creases above them. "
                f"Keep the black spectacle frames, eyes, nose, moustache, mouth, ears, bald skull outline, and neutral gray background 100% pixel-identical. {note} {STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"{w_id}_squint",
            "src": base_crop,
            "prompt": (
                f"Edit ONLY the eyes BEHIND his clear black-rimmed spectacles and the outer eye corners in this comic-book portrait so his lower eyelids raise gently in an expressive commanding squint / warm eye-crinkle: "
                f"crisp hand-inked slightly narrowed eyes visible cleanly through the clear lenses with subtle comic crow's-feet lines at the outer corners. "
                f"Keep the black spectacle frames, glass highlights, nose, moustache, mouth, ears, bald skull outline, and neutral gray background 100% pixel-identical. {note} {STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"{w_id}_glare",
            "src": base_crop,
            "prompt": (
                f"Edit ONLY the eyebrows, brow bridge, and eyes BEHIND his clear black-rimmed spectacles in this comic-book portrait into a fierce stern commanding glare: "
                f"thick salt-and-pepper eyebrows knitted sharply downward and inward with bold hand-inked vertical frown furrows between the brows and piercing narrowed eyes behind the clear lenses. "
                f"Keep the black spectacle frames, glass highlights, nose, moustache, mouth, ears, bald skull outline, and neutral gray background 100% pixel-identical. {note} {STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"{w_id}_skeptical_brow",
            "src": base_crop,
            "prompt": (
                f"Edit ONLY the eyebrows and forehead ABOVE his black-rimmed spectacles in this comic-book portrait into a dry, sarcastic asymmetric skeptical look: "
                f"his LEFT eyebrow (on the viewer's right) is arched noticeably high with subtle classic black-ink forehead creases above it, while his RIGHT eyebrow (on the viewer's left) stays lowered and flat above his glasses rim. "
                f"Keep the black spectacle frames, eyes, nose, moustache, mouth, ears, bald skull outline, and neutral gray background 100% pixel-identical. {note} {STYLE_LOCK}"
            ),
        })

    # Bespoke 1989 comic-book M1 Abrams crew station cockpit backgrounds (text-to-image, NO people!)
    bg_style = (
        "1989 classic American military comic-book illustration style matching Dynamix / EA M1 Abrams tank game art, "
        "bold crisp hand-inked black outlines, muted dark olive-drab steel and subtle warm amber/emerald instrument lighting, "
        "clean composition with darker uncluttered center so a brightly lit crew portrait in the foreground pops cleanly with strong contrast. "
        "STRICTLY EMPTY TANK INTERIOR BACKGROUND ONLY — NO PERSON, NO CHARACTER, NO FACE, NO HELMET, NO TEXT, NO WATERMARK."
    )
    bg_dir = ROOT / "local-art/pc-vance-v1/backgrounds"
    crew_bgs = [
        ("bg_commander", (
            f"Empty interior background of a 1989 M1 Abrams main battle tank Commander's turret cupola station: "
            f"dark olive-drab armored steel curved bulkhead walls, a ring of recessed armored glass vision periscope blocks across the upper edge, "
            f"heavy steel hatch locking handle on the left, military tactical radio/intercom box with tiny muted green LED indicator lamps on the right, "
            f"soft cool overhead cupola light and subtle warm console glow. {bg_style}"
        )),
        ("bg_gunner", (
            f"Empty interior background of a 1989 M1 Abrams main battle tank Gunner's primary sight station inside the turret: "
            f"dark olive-drab angled steel armor bulkhead, heavy cast-metal Gunner's Primary Sight (GPS) thermal/day optical housing and rubber brow pad on the side edge, "
            f"ballistic fire-control computer panel with muted red and amber indicator switches, coiled black intercom cables, steel turret ring rivets. {bg_style}"
        )),
        ("bg_driver", (
            f"Empty interior background of a 1989 M1 Abrams main battle tank Driver's reclined hull compartment: "
            f"cramped sloped olive-drab armored steel glacis bulkhead, three narrow horizontal armored driver vision periscope slits near the top showing a thin strip of cool overcast European sky, "
            f"compact dark steel instrument panel along the side with warm amber-lit analog gauges and toggle switches. {bg_style}"
        )),
        ("bg_loader", (
            f"Empty interior background of a 1989 M1 Abrams main battle tank Loader's left-side turret bay: "
            f"dark olive-drab armored bustle sliding blast door behind with clean comic-inked circular 120mm ready-rack ammunition stowage tube caps, "
            f"heavy olive steel main-gun breech guard rail on the side edge, and a soft warm recessed dome lamp glow from above. {bg_style}"
        )),
    ]
    for bg_id, bg_prompt in crew_bgs:
        jobs.append({"id": bg_id, "src": None, "dst": bg_dir / f"{bg_id}.png", "prompt": bg_prompt})

    (crop_dir / "wilson_crops.json").write_text(json.dumps(crop_meta, indent=2) + "\n")
    return jobs


def call_nb3(api_key: str, src_path: Path | None, prompt: str) -> bytes:
    parts = []
    if src_path is not None:
        src_bytes = src_path.read_bytes()
        b64 = base64.b64encode(src_bytes).decode("ascii")
        parts.append({"inlineData": {"mimeType": "image/png", "data": b64}})
    parts.append({"text": prompt})
    body = {
        "contents": [{"parts": parts}],
        "generationConfig": {
            "responseModalities": ["IMAGE"],
            "imageConfig": {"aspectRatio": "1:1", "imageSize": "1K"},
        },
    }
    payload = json.dumps(body).encode("utf-8")
    last_err = None
    for attempt in range(4):
        req = urllib.request.Request(
            API_URL,
            data=payload,
            headers={"Content-Type": "application/json", "x-goog-api-key": api_key},
        )
        try:
            with urllib.request.urlopen(req, timeout=180) as resp:
                data = json.load(resp)
            cands = data.get("candidates", [])
            if not cands:
                raise ValueError("No candidates returned")
            for p in cands[0].get("content", {}).get("parts", []):
                if "inlineData" in p:
                    return base64.b64decode(p["inlineData"]["data"], validate=True)
            raise ValueError("No image part returned")
        except urllib.error.HTTPError as e:
            msg = ""
            try:
                msg = e.read(500).decode("utf-8", "replace")
            except OSError:
                pass
            last_err = RuntimeError(f"HTTP {e.code}: {msg}")
            if e.code in (400, 401, 402, 403):
                raise last_err
            time.sleep(min(15.0, 2.0 * (2 ** attempt)))
        except Exception as e:
            last_err = e
            time.sleep(min(10.0, 1.5 * (2 ** attempt)))
    raise RuntimeError(f"NB3 failed: {last_err}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--only", nargs="*", default=[])
    parser.add_argument("--keychain-service", default="aifables-gemini-ultra")
    parser.add_argument("--keychain-account", default=approved("api"))
    args = parser.parse_args()

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    jobs = build_jobs(OUT_DIR / "_crops")
    if args.only:
        jobs = [j for j in jobs if any(tok in j["id"] for tok in args.only)]

    todo = []
    for j in jobs:
        dst = j.get("dst") or (OUT_DIR / f"{j['id']}.png")
        if dst.is_file() and not args.force:
            continue
        todo.append(j)

    print(f"NB3 Comic Phonemes: {len(todo)}/{len(jobs)} to generate (workers={args.workers})", flush=True)
    if not todo:
        return 0

    api_key = keychain_secret(args.keychain_service, args.keychain_account)
    lock = threading.Lock()
    done = 0
    errors = []

    def run_one(j):
        nonlocal done
        raw = call_nb3(api_key, j["src"], j["prompt"])
        im = Image.open(io.BytesIO(raw)).convert("RGB")
        if j["src"] is not None:
            src_sz = Image.open(j["src"]).size
            if im.size != src_sz:
                im = im.resize(src_sz, Image.LANCZOS)
        dst = j.get("dst") or (OUT_DIR / f"{j['id']}.png")
        dst.parent.mkdir(parents=True, exist_ok=True)
        tmp = dst.with_suffix(".tmp.png")
        im.save(tmp)
        tmp.replace(dst)
        with lock:
            done += 1
            print(f"  [{done}/{len(todo)}] {j['id']} -> {im.size}", flush=True)

    with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as ex:
        futs = [ex.submit(run_one, j) for j in todo]
        for f, j in zip(futs, todo):
            try:
                f.result()
            except Exception as e:
                errors.append((j["id"], str(e)))
                print(f"  ERROR {j['id']}: {e}", flush=True)

    print(f"Done: {done}/{len(todo)} generated, {len(errors)} errors.", flush=True)
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
