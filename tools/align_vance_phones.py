#!/usr/bin/env python3
"""Time every phone in the recorded crew and Wilson lines, for the portraits' mouths and acting.

Each clip is aligned to the words it was recorded from. A phone classifier (Charsiu, a wav2vec2 model, MIT licence)
scores every 10 ms of sound, and the best path through the allowed pronunciations gives the boundaries. The audio is
only read.

  jobs    list the clips, their words and the allowed pronunciations        (needs CMUdict)
  align   run the model, one JSON line a clip; safe to stop and run again   (needs torch and transformers; a GPU helps)
  merge   end every W where the lips part, check the timings and write godot/data/pc_vance_phones.json
  words   write godot/data/pc_vance_words.json, for captions without a recording: every word the game's people say, as it is
          said, and how long each sound lasts in the recordings   (needs CMUdict)

Run it again when a line is recorded again: tests/test_align_vance_phones.py fails while a clip and its timings differ.
A track reads "-:27 0|W:7 IY1:4 V:2 1|B:4 -:24": phones and their length in 10 ms frames, "-" for silence, and "n|"
where word n of the line begins (counting from 0, split on spaces; -1 for a sound that is not in the text).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import wave
from collections import Counter
from pathlib import Path

from tools.source_guard import inside_source

ROOT = Path(__file__).resolve().parents[1]
TIMINGS = ROOT / "local-art/pc-vance-v1/speech_timings.json"
OUTPUT = ROOT / "godot/data/pc_vance_phones.json"
WORDS = ROOT / "godot/data/pc_vance_words.json"
CMUDICT = Path.home() / "nltk_data/corpora/cmudict/cmudict"
MODEL = "charsiu/en_w2v2_fc_10ms"
REVISION = "e9bf8dd314313fc57f6e4d0b5425bde4bbeac80f"
VOCABULARY = ("charsiu/tokenizer_en_cmu", "10507401aedf5e0aba164128535b49225ff95260")      # the phones it knows, in a place of their own
RATE, HOP = 16000, 160
LEAD = 120                      # half a window early, so boundaries fall on whole frames

VOWELS = frozenset("AA AE AH AO AW AY EH ER EY IH IY OW OY UH UW".split())
SOUNDING = VOWELS | {"M", "N", "NG", "L", "R", "W", "Y"}
PHONES = SOUNDING | frozenset("B CH D DH F G HH JH K P S SH T TH V Z ZH".split())

# Lines the actor reads differently from the printed text: [spoken word, position in the text].
SPOKEN = {
    "pc_destroyed_s": [["A", 0], ["ten", 1], ["destroyed", 3]],
    "pc_destroyed_h": [["M", 0], ["one", 1], ["thirteen", 2], ["destroyed", 4]],
}
# Where Wilson laughs, which no text says: a number for every "ha", the spoken words said before it.
LAUGHS = {
    "wilson_classic_072": [16], "wilson_classic_176": [0], "wilson_ega_062": [0, 0, 0], "wilson_ega_068": [13], "wilson_ega_072": [0, 0, 16],
    "wilson_ega_129": [9], "wilson_ega_179": [13, 13], "wilson_ega_181": [3, 18],
}
# Words the dictionary lacks, or gives only in another sense.
EXTRA = {
    "buyin": ["B AY1 IH0 N"], "dischargers": ["D IH0 S CH AA1 R JH ER0 Z"], "resupplied": ["R IY2 S AH0 P L AY1 D"],
    "navels": ["N EY1 V AH0 L Z"], "sagger": ["S AE1 G ER0"], "abrams": ["EY1 B R AH0 M Z"],
    "sabot": ["S EY1 B OW0", "S AE1 B OW0", "S AE1 B AH0 T"], "coax": ["K OW1 AE2 K S"], "com": ["K AA1 M"], "stat": ["S T AE1 T"],
    "comstat": ["K AA1 M S T AE2 T"], "hind": ["HH AY1 N D"], "spigot": ["S P IH1 G AH0 T"], "migs": ["M IH1 G Z"], "mig": ["M IH1 G"],
    "halon": ["HH EY1 L AA2 N", "HH AE1 L AA2 N"], "bonn": ["B AA1 N"], "fulda": ["F UH1 L D AH0"], "zero": ["Z IH1 R OW0", "Z IY1 R OW0"],
    "gonna": ["G AH1 N AH0", "G AO1 N AH0"], "dammit": ["D AE1 M IH0 T"], "em": ["AH0 M"],
}
# Everyday reductions the dictionary leaves out. The sound decides between them.
WEAK = {
    "of": ["AH0"], "them": ["AH0 M"], "him": ["IH0 M"], "his": ["IH0 Z"], "her": ["ER0"], "he": ["IY0"], "have": ["AH0 V"],
    "has": ["AH0 Z"], "had": ["AH0 D"], "and": ["AH0 N", "EH0 N"], "to": ["T IH0"], "for": ["F ER0"], "or": ["ER0"],
    "your": ["Y ER0"], "you": ["Y AH0"], "you're": ["Y ER0"], "can": ["K AH0 N"], "at": ["AH0 T"], "an": ["AH0 N"],
    "that": ["DH AH0 T"], "was": ["W AH0 Z"], "were": ["W ER0"], "are": ["ER0"], "our": ["AA1 R"], "from": ["F R AH0 M"],
    "but": ["B AH0 T"], "as": ["AH0 Z"], "than": ["DH AH0 N"], "because": ["B IH0 K AH0 Z"], "zero": ["OW1"], "ha": ["HH AH1"],
}
# Words nobody leans on.
LIGHT = ("a an the of to in on at by for from with as and or is are was were be been it its this that we our you your he him his "
         "they them their").split()
# In no recording: words on the original's own pages, some of them as it misspells them, and what the men are called.
UNRECORDED = "yourself lets isn't wasn't aren't colonel captain sergeant wilson commander gunner driver loader".split()
MISSPELT = {"communcations": "communications", "compelete": "complete", "recieved": "received", "damnit": "dammit", "ourself": "ourselves"}
MERGED = {"T": "CH", "D": "JH"}  # "got you" -> "gotcha"
YOU = frozenset("you your you're yours yourself you'll you've you'd".split())
LETTERS = dict(zip("abcdefghijklmnopqrstuvwxyz", (
    "EY1;B IY1;S IY1;D IY1;IY1;EH1 F;JH IY1;EY1 CH;AY1;JH EY1;K EY1;EH1 L;EH1 M;EH1 N;OW1;P IY1;K Y UW1;AA1 R;EH1 S;T IY1;"
    "Y UW1;V IY1;D AH1 B AH0 L Y UW0;EH1 K S;W AY1;Z IY1").split(";")))
ONES = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split()
TENS = "- - twenty thirty forty fifty sixty seventy eighty ninety".split()


def wav_for(cue: str) -> Path:
    for style in ("classic", "ega"):
        if cue.startswith(f"wilson_{style}_"):
            return ROOT / f"local-audio/pc-wilson-voices-v1/{style}/wilson_{cue.rsplit('_', 1)[1]}.wav"
    return ROOT / f"godot/assets/audio/voice_{cue}.wav"


# --- words and pronunciations --------------------------------------------------------------------------------------

def number(digits: str) -> list[str]:
    if len(digits) > 2 or (len(digits) > 1 and digits[0] == "0"):
        return [ONES[int(d)] for d in digits]
    n = int(digits)
    return [ONES[n]] if n < 20 else [TENS[n // 10]] + ([ONES[n % 10]] if n % 10 else [])


def tokens(text: str) -> list[list]:
    """Spoken words, each with the position of the printed word it belongs to."""
    out: list[list] = []
    for at, word in enumerate(text.replace("’", "'").split(" ")):
        for part in re.findall(r"[A-Za-z][A-Za-z']*|\d+", re.sub(r"(?<=[A-Za-z])(?=\d)|(?<=\d)(?=[A-Za-z])", " ", word)):
            if part.isdigit():
                out += [[n, at] for n in number(part)]
            elif part.strip("'"):
                out.append([part.strip("'"), at])
    return out


def said_words(cue: str, text: str) -> list[list]:
    """What is heard in a line, its laughs with it, each with its position in the text."""
    out = list(SPOKEN.get(cue) or tokens(text))
    for before in reversed(LAUGHS.get(cue, ())):
        out.insert(before, ["ha", -1])
    return out


def load_cmudict(path: Path) -> dict[str, list[str]]:
    out: dict[str, list[str]] = {}
    for row in path.read_text(encoding="latin-1").splitlines():
        cols = row.split()
        if len(cols) >= 3 and not row.startswith(";;;"):
            out.setdefault(cols[0].lower(), []).append(" ".join(cols[2:] if cols[1].isdigit() else cols[1:]))
    return out


def plural(phones: str) -> str:
    last = phones.split()[-1].rstrip("012")
    return phones + (" IH0 Z" if last in ("S", "Z", "SH", "ZH", "CH", "JH") else " S" if last in ("P", "T", "K", "F", "TH") else " Z")


def ways(word: str, cmu: dict[str, list[str]]) -> list[str]:
    """Every way a word may be said, as strings of stress-marked ARPAbet."""
    low = word.lower().strip("'")
    out = list(EXTRA.get(low, ()))
    if not out and low.endswith("'s") and low not in cmu:
        out = [plural(p) for p in ways(word[:-2], cmu)]
    out += cmu.get(low, []) + WEAK.get(low, [])
    core = word[:-1] if len(word) > 2 and word.endswith("s") and word[:-1].isupper() else word
    if core.isalpha() and core.isupper() and len(core) <= 5:   # initials: "FST", "GPS"
        spelled = " ".join(LETTERS[c] for c in core.lower())
        out.append(plural(spelled) if core != word else spelled)
    return list(dict.fromkeys(out))


def slots_for(words: list[str], cmu: dict[str, list[str]]) -> list[list[str]]:
    """The pronunciations to choose from for each word, with the joins of connected speech."""
    slots: list[list[str]] = []
    for i, word in enumerate(words):
        after = words[i + 1].lower() if i + 1 < len(words) else ""
        said = ways(word, cmu)
        if not said:
            raise SystemExit(f"No pronunciation for {word!r}: add it to EXTRA in {Path(__file__).name}")
        out = list(said)
        for p in said:
            ph = p.split()
            if len(ph) >= 3 and ph[-1] in ("T", "D") and ph[-2] in ("S", "N", "K", "P", "F", "L") and after:
                out.append(" ".join(ph[:-1]))                   # "just the" loses its T
            if ph[-1] in MERGED and after in YOU:
                out.append(" ".join(ph[:-1] + [MERGED[ph[-1]]]))
        if i and word.lower() in YOU and any(p.split()[-1] in MERGED for p in ways(words[i - 1], cmu)):
            out += [p[2:] for p in said if p.startswith("Y ")]
        slots.append(list(dict.fromkeys(out)))
    return slots


def jobs(args: argparse.Namespace) -> int:
    cmu = load_cmudict(args.cmudict)
    out = []
    for cue, row in sorted(json.loads(args.timings.read_text(encoding="utf-8"))["cues"].items()):
        words = said_words(cue, row["text"])
        out.append({"id": cue, "wav": wav_for(cue).relative_to(ROOT).as_posix(), "words": words, "slots": slots_for([w for w, _ in words], cmu)})
    args.out.write_text(json.dumps(out, separators=(",", ":")), encoding="utf-8")
    print(f"{len(out)} clips -> {args.out}")
    return 0


# --- alignment -----------------------------------------------------------------------------------------------------

def read_pcm(path: Path):
    """The clip as mono floats at 16 kHz."""
    import numpy as np
    from math import gcd
    from scipy.signal import resample_poly

    with wave.open(str(path), "rb") as w:
        rate, channels, width, raw = w.getframerate(), w.getnchannels(), w.getsampwidth(), w.readframes(w.getnframes())
    if width != 2:
        raise SystemExit(f"{path}: expected 16-bit sound, found {8 * width}-bit")
    pcm = np.frombuffer(raw, "<i2").astype(np.float32).reshape(-1, channels).mean(1) / 32768
    g = gcd(RATE, rate)
    return pcm if rate == RATE else resample_poly(pcm, RATE // g, rate // g).astype(np.float32)


def loudness(pcm, frames: int):
    """0 to 1 level of each 10 ms frame, against the clip's own loud speech."""
    import numpy as np

    power = np.concatenate([[0.0], np.cumsum(pcm.astype(np.float64) ** 2)])
    mid = np.arange(frames) * HOP + HOP // 2
    lo, hi = np.maximum(mid - 200, 0), np.minimum(mid + 200, len(pcm))
    rms = np.sqrt((power[hi] - power[lo]) / np.maximum(hi - lo, 1))
    return np.clip(rms / max(float(np.percentile(rms, 96)), 1e-4), 0, 1)


def lattice(slots: list[list[str]]):
    """Two states a phone (20 ms at least) and an optional silence between words. A state is (phone, word, way, place)."""
    states, before, ends = [("SIL", -1, 0, 0)], [[]], [0]
    first = [0]

    def add(state, preds):
        states.append(state)
        before.append(sorted(set(preds)))
        return len(states) - 1

    for at, said in enumerate(slots):
        after = []
        for way, phones in enumerate(said):
            preds = ends
            for place, phone in enumerate(phones.split()):
                a = add((phone, at, way, place), preds)
                if 0 in preds:
                    first.append(a)
                preds = [add((phone, at, way, place), [a])]
            after += preds
        ends = sorted(set(after))
        ends = ends + [add(("SIL", -1, at + 1, 0), ends)]
    return states, before, first, ends


def best_path(emit, before, first, last):
    """Viterbi: a state may repeat or follow one of its predecessors."""
    import numpy as np

    reach = [[i, *p] for i, p in enumerate(before)]
    flat = np.array([q for r in reach for q in r])
    starts = np.cumsum([0] + [len(r) for r in reach[:-1]])
    score = np.full(emit.shape, -1e9)
    score[0, first] = emit[0, first]
    for t in range(1, len(emit)):
        score[t] = np.maximum.reduceat(score[t - 1][flat], starts) + emit[t]
    path = [max(last, key=lambda i: score[-1, i])]
    total = score[-1, path[0]] / len(emit)
    for t in range(len(emit) - 1, 0, -1):
        path.append(max(reach[path[-1]], key=lambda i: score[t - 1, i]))
    return path[::-1], float(total)


def align_one(logp, loud, slots: list[list[str]], vocab: dict[str, int]) -> dict:
    """{"score", "segs": [[phone, start, end, word], ...]}: frames of 10 ms, word -1 for silence."""
    import numpy as np

    states, before, first, last = lattice(slots)
    emit = logp[:, [vocab["[SIL]" if s[0] == "SIL" else s[0].rstrip("012")] for s in states]].astype(np.float64)
    # The classifier calls a soft word ending silence. The level says otherwise, and says when a vowel or a nasal
    # cannot still be sounding.
    kind = np.array([0 if s[0] == "SIL" else 1 if s[0].rstrip("012") in SOUNDING else 2 for s in states])
    emit[:, kind == 0] -= 4.0 * np.clip((loud - 0.08) / 0.12, 0, 1)[:, None]
    emit[:, kind == 1] -= 3.0 * np.clip((0.03 - loud) / 0.02, 0, 1)[:, None]
    path, score = best_path(emit, before, first, last)
    segs: list[list] = []
    seen = None
    for t, i in enumerate(path):
        if states[i] != seen:
            seen = states[i]
            segs.append([seen[0], t, t, seen[1]])
        segs[-1][2] = t + 1
    return {"score": round(score, 3), "segs": segs}


def load_model(folder: Path | None, device: str):
    import torch
    from transformers import Wav2Vec2Config, Wav2Vec2Model

    names = ("config.json", "vocab.json", "pytorch_model.bin")
    if folder:
        files = {n: folder / n for n in names}
    else:
        from huggingface_hub import hf_hub_download
        files = {n: Path(hf_hub_download(repo, n, revision=revision)) for n in names
                 for repo, revision in [VOCABULARY if n == "vocab.json" else (MODEL, REVISION)]}
    vocab = json.loads(files["vocab.json"].read_text())
    config = Wav2Vec2Config(**{k: v for k, v in json.loads(files["config.json"].read_text()).items()
                               if k not in ("architectures", "transformers_version", "model_type", "gradient_checkpointing") and not k.startswith("_")})
    config.apply_spec_augment = False
    saved = torch.load(files["pytorch_model.bin"], map_location="cpu", weights_only=True)

    class Classifier(torch.nn.Module):
        def __init__(self):
            super().__init__()
            self.wav2vec2 = Wav2Vec2Model(config)
            self.lm_head = torch.nn.Linear(config.hidden_size, saved["lm_head.weight"].shape[0])

        def forward(self, x):
            return torch.log_softmax(self.lm_head(self.wav2vec2(x).last_hidden_state).float(), -1)

    def plain(name: str) -> str:                               # the two ways torch names a normalised weight
        return name.replace("parametrizations.weight.original0", "weight_g").replace("parametrizations.weight.original1", "weight_v")

    model, by_name = Classifier(), {plain(k): v for k, v in saved.items()}
    missing = [k for k in model.state_dict() if plain(k) not in by_name and "masked_spec_embed" not in k]
    if missing:
        raise SystemExit(f"model weights missing: {missing[:5]}")
    model.load_state_dict({k: by_name[plain(k)] for k in model.state_dict() if plain(k) in by_name}, strict=False)
    return model.eval().to(device), vocab


def align(args: argparse.Namespace) -> int:
    import numpy as np
    import torch

    todo = json.loads(args.jobs.read_text(encoding="utf-8"))
    if args.only:
        todo = [j for j in todo if j["id"] in args.only]
    done = {json.loads(row)["id"] for row in args.out.read_text().splitlines()} if args.out.is_file() else set()
    todo = [j for j in todo if j["id"] not in done]
    device = "cuda" if torch.cuda.is_available() else "mps" if torch.backends.mps.is_available() else "cpu"
    model, vocab = load_model(args.model, device)
    print(f"{device}: {len(todo)} clips to align, {len(done)} done before", flush=True)
    with args.out.open("a", encoding="utf-8") as out:
        for n, job in enumerate(todo, 1):
            pcm = read_pcm(ROOT / job["wav"])
            x = np.zeros((1, LEAD + len(pcm) + 400), np.float32)
            x[0, LEAD:LEAD + len(pcm)] = (pcm - pcm.mean()) / np.sqrt(pcm.var() + 1e-7)
            with torch.no_grad():
                logp = model(torch.from_numpy(x).to(device))[0].cpu().numpy()
            frames = max(2, min(len(logp), len(pcm) // HOP))
            row = {"id": job["id"], "frames": frames, **align_one(logp[:frames], loudness(pcm, frames), job["slots"], vocab)}
            out.write(json.dumps(row, separators=(",", ":")) + "\n")
            out.flush()
            if n % 50 == 0:
                print(n, "of", len(todo), flush=True)
    return 0


# --- merge ---------------------------------------------------------------------------------------------------------

def trim(segs: list[list], loud) -> list[list]:
    """End a word where its sound ends: a final "t" is often held into the silence after it."""
    out: list[list] = []
    for i, (phone, a, b, word, *_) in enumerate(segs):
        end = b
        if phone != "SIL" and (i + 1 == len(segs) or segs[i + 1][0] == "SIL"):
            while end - a > 4 and loud[min(end, len(loud)) - 1] < 0.02:
                end -= 1
        if out and out[-1][0] == phone == "SIL":
            out[-1][2] = end
        else:
            out.append([phone, a, end, word])
        if end < b:
            out.append(["SIL", end, b, -1])
    return [[p, out[i - 1][2] if i and p == "SIL" else a, b, w] for i, (p, a, b, w) in enumerate(out)]


def turns(pcm, a: int, b: int, end: int) -> int:
    """The frame in which a W from a to b has turned half way into the vowel after it, which ends at `end`. The classifier hears a W until
    the vowel stands, and the lips have parted by then. Every 2.5 ms the spectrum is laid on the line from the W's own to the vowel's."""
    import numpy as np

    mel = 700 * (10 ** (np.linspace(150.5, 2363.5, 26) / 2595) - 1)       # 24 bands from 100 to 5000 Hz
    hz = np.fft.rfftfreq(1024, 1 / RATE)[:, None]
    bank = np.clip(np.minimum((hz - mel[:-2]) / np.diff(mel)[:-1], (mel[2:] - hz) / np.diff(mel)[1:]), 0, 1)
    at = np.arange(a * HOP, end * HOP + 1, HOP // 4)
    pieces = np.pad(pcm, (HOP, 2 * HOP))[at[:, None] + np.arange(2 * HOP)] * np.hanning(2 * HOP)
    sound = 10 * np.log10(np.abs(np.fft.rfft(pieces, 1024)) ** 2 @ bank + 1e-6)
    level = sound.max(1)
    sound = np.maximum(sound, level.max() - 60)
    sound = np.stack([np.convolve(np.pad(band, 2, "edge"), np.full(5, 0.2), "valid") for band in sound.T], 1)
    t = at / HOP
    begins = t[np.argmax(level > level.max() - 30)]                         # a W after a pause starts before the voice does
    own = (t >= begins) & (t <= max(begins + 2, (begins + b) / 2))
    vowel = (t >= b + 0.25 * (end - b)) & (t <= max(b + 0.75 * (end - b), b + 1))
    if begins >= b or not own.any() or not vowel.any():
        return b
    start, way = sound[own].mean(0), sound[vowel].mean(0) - sound[own].mean(0)
    done = (sound - start) @ way / max(float(way @ way), 1e-9)
    before = np.flatnonzero((t >= begins) & (t <= (b + end) / 2) & (done < 0.5))
    return min(b, max(a + 2, round(float(t[before[-1]])))) if len(before) else b


def part_lips(segs: list[list], pcm) -> list[list]:
    """End every W where the sound turns into the vowel."""
    out = [list(seg) for seg in segs]
    for w, after in zip(out, out[1:]):
        if w[0] == "W" and after[0].rstrip("012") in VOWELS:
            w[2] = after[1] = turns(pcm, w[1], w[2], after[2])
    return out


def problems(segs: list[list], words: list[list], frames: int) -> list[str]:
    """What is wrong with one clip's timings; empty when they can be used."""
    out = []
    at, word = 0, -1
    spoken = []
    for phone, a, b, w in segs:
        if a != at or b <= a:
            out.append(f"gap or overlap at frame {at}")
        at = b
        if phone == "SIL":
            continue
        if phone.rstrip("012") not in PHONES:
            out.append(f"unknown phone {phone}")
        if b - a > 120:
            out.append(f"{phone} lasts {b - a} frames")
        if w != word:
            if w != word + 1:
                out.append(f"word {w} follows word {word}")
            word = w
            spoken.append(w)
    if at != frames:
        out.append(f"ends at frame {at} of {frames}")
    if len(spoken) != len(words):
        out.append(f"{len(spoken)} words timed of {len(words)}")
    return out


def encode(segs: list[list], words: list[list]) -> str:
    out, last = [], None
    for phone, a, b, w in segs:
        if phone == "SIL":
            out.append(f"-:{b - a}")
            continue
        at = words[w][1]
        # A spoken word opens with its printed word's number, except where one printed word is said as several.
        out.append(f"{'' if at == last else f'{at}|'}{phone}:{b - a}")
        last = at
    return " ".join(out)


def merge(args: argparse.Namespace) -> int:
    if inside_source(args.output):
        raise SystemExit(f"refusing to write inside the original game files: {args.output}")
    wanted = {j["id"]: j for j in json.loads(args.jobs.read_text(encoding="utf-8"))}
    rows = {}
    for path in args.phones:                                   # a later file replaces a clip timed in an earlier one
        rows.update((r["id"], r) for r in map(json.loads, path.read_text(encoding="utf-8").splitlines()) if r["id"] in wanted)
    cues, bad = {}, {}
    for cue, job in sorted(wanted.items()):
        if cue not in rows:
            bad[cue] = ["not aligned"]
            continue
        path, row = ROOT / job["wav"], rows[cue]
        pcm = read_pcm(path)
        segs = part_lips(trim(row["segs"], loudness(pcm, row["frames"])), pcm)
        wrong = problems(segs, job["words"], len(pcm) // HOP)
        if wrong:
            bad[cue] = wrong
            continue
        cues[cue] = {"wav": hashlib.sha256(path.read_bytes()).hexdigest()[:16], "phones": encode(segs, job["words"])}
    for cue, wrong in bad.items():
        print(f"{cue}: {'; '.join(wrong)}", file=sys.stderr)
    if len(bad) > 0.02 * len(wanted):
        raise SystemExit(f"{len(bad)} of {len(wanted)} clips failed: nothing written")
    head = f'{{"schema":1,"model":"{MODEL}@{REVISION}","frame_ms":10,"cues":{{\n'
    body = ",\n".join(f"{json.dumps(cue)}:{json.dumps(entry, separators=(',', ':'))}" for cue, entry in cues.items())
    args.output.write_text(head + body + "\n}}\n", encoding="utf-8")
    print(f"{len(cues)} clips -> {args.output}, {len(bad)} left out")
    return 0


# --- words without a recording --------------------------------------------------------------------------------------

def heard(lines: dict[str, dict], cues: dict[str, dict]) -> Counter:
    """How often the actors say a word in each way: (word, phones) -> times."""
    out: Counter = Counter()
    for cue, row in lines.items():
        said: dict[int, list[str]] = {}
        at = -1
        for part in cues[cue]["phones"].split() if cue in cues else ():
            if "|" in part:
                at = int(part.split("|")[0])
            if not part.startswith("-"):
                said.setdefault(at, []).append(part.split("|")[-1].split(":")[0])
        printed = said_words(cue, row["text"])
        for word, at in printed:
            if [a for _, a in printed].count(at) == 1:
                out[word.lower(), " ".join(said.get(at, []))] += 1
    return out


def spoken(word: str, cmu: dict[str, list[str]], often: Counter) -> str:
    """One pronunciation for a word that stands alone: of the dictionary's, the actors' favourite. A light word bears no stress."""
    said = list(dict.fromkeys([*EXTRA.get(word, ()), *cmu.get(word, ())])) or ways(MISSPELT.get(word, word), cmu) or ways(word.upper(), cmu)
    if not said:
        raise SystemExit(f"No pronunciation for {word!r}: add it to EXTRA in {Path(__file__).name}")
    if word in LIGHT:
        return next((p for p in said if "1" not in p and "2" not in p), said[0].replace("1", "0").replace("2", "0"))
    return max(said, key=lambda p: often[word, p])


def lengths(cues: dict[str, dict]) -> dict[str, float]:
    """Seconds a sound lasts inside a phrase, with the stress it bears. The bearing calls are left out: they are one line 360 times."""
    held: dict[str, list[int]] = {}
    for cue, entry in cues.items():
        if cue.startswith("pc_hit_"):
            continue
        parts = [part.split("|")[-1].split(":") for part in entry["phones"].split()]
        for (phone, n), (after, _) in zip(parts, parts[1:]):
            if "-" not in (phone, after):
                held.setdefault(phone.replace("2", "1"), []).append(int(n))
    for vowel in VOWELS:                                       # too few of some to tell
        full = held[vowel + "1"]
        if len(held.get(vowel + "0", ())) < 40:
            held[vowel + "0"] = [0.75 * n for n in full]
    return {phone: round(sum(n) / len(n) / 100, 3) for phone, n in sorted(held.items())}


def words(args: argparse.Namespace) -> int:
    if inside_source(args.output):
        raise SystemExit(f"refusing to write inside the original game files: {args.output}")
    cmu, lines, cues = load_cmudict(args.cmudict), *(json.loads(p.read_text(encoding="utf-8"))["cues"] for p in (args.timings, OUTPUT))
    often = heard(lines, cues)
    said = {word.lower() for row in lines.values() for word, _ in tokens(row["text"])}
    said |= {*LIGHT, *UNRECORDED, *MISSPELT, *ONES, *TENS[2:], *EXTRA}
    table = {word: spoken(word, cmu, often) for word in sorted(said)}
    head = {"schema": 1, "source": "the CMU Pronouncing Dictionary, and EXTRA in tools/align_vance_phones.py", "light": LIGHT,
            "seconds": lengths(cues)}
    body = ",\n".join(f"{json.dumps(word)}:{json.dumps(phones)}" for word, phones in table.items())
    args.output.write_text(json.dumps(head, separators=(",", ":"))[:-1] + ',"words":{\n' + body + "\n}}\n", encoding="utf-8")
    print(f"{len(table)} words -> {args.output}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("jobs")
    p.add_argument("--timings", type=Path, default=TIMINGS)
    p.add_argument("--cmudict", type=Path, default=CMUDICT)
    p.add_argument("--out", type=Path, required=True)
    p.set_defaults(run=jobs)
    p = sub.add_parser("align")
    p.add_argument("--jobs", type=Path, required=True)
    p.add_argument("--model", type=Path, help="folder holding the model's three files; without it they are downloaded")
    p.add_argument("--only", nargs="+", help="just these clips")
    p.add_argument("--out", type=Path, required=True)
    p.set_defaults(run=align)
    p = sub.add_parser("merge")
    p.add_argument("--jobs", type=Path, required=True)
    p.add_argument("--phones", type=Path, nargs="+", required=True)
    p.add_argument("--output", type=Path, default=OUTPUT)
    p.set_defaults(run=merge)
    p = sub.add_parser("words")
    p.add_argument("--timings", type=Path, default=TIMINGS)
    p.add_argument("--cmudict", type=Path, default=CMUDICT)
    p.add_argument("--output", type=Path, default=WORDS)
    p.set_defaults(run=words)
    args = parser.parse_args(argv)
    return args.run(args)


if __name__ == "__main__":
    raise SystemExit(main())
