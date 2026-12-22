"""Adds the switch recordings of https://github.com/tplai/kbsim (MIT) to the app.

    git clone https://github.com/tplai/kbsim /tmp/kbsim
    python3 scripts/kbsim.py /tmp/kbsim

Needs ffmpeg, numpy and Pillow. Writes Resources/audio/kbs-*.wav, the preview picture,
the license copy and the catalog entries. Safe to run again.
"""
import json, os, shutil, subprocess, sys, wave
import numpy as np
from PIL import Image, ImageDraw

RATE, SLICE, USED = 44100, 4410, 4233  # the player reads 96 of each 100 ms
LEAD = 44  # 1 ms kept before the click
SWITCHES = [  # folder, name, type, color
    ("cream", "NovelKeys Cream", "Linear", "#e9dcb8"),
    ("holypanda", "Holy Panda", "Tactile", "#d9774a"),
    ("alpaca", "Alpaca", "Linear", "#f0a9bd"),
    ("turquoise", "Turquoise Tealios", "Linear", "#35b8b0"),
    ("blackink", "Gateron Black Ink", "Linear black", "#4a4a52"),
    ("redink", "Gateron Red Ink", "Linear red", "#c93a3a"),
    ("mxblack", "Cherry MX Black", "Linear black", "#333338"),
    ("mxbrown", "Cherry MX Brown", "Tactile brown", "#8a5a36"),
    ("mxblue", "Cherry MX Blue", "Clicky blue", "#2f7fd0"),
    ("boxnavy", "Kailh Box Navy", "Clicky navy", "#2b3f73"),
    ("buckling", "Buckling Spring", "Clicky", "#9a978c"),
    ("bluealps", "SKCM Blue Alps", "Clicky blue", "#4b8fc4"),
    ("topre", "Topre", "Electro-capacitive", "#77747f"),
]
# Slices: 8 ordinary presses, 4 releases, 2 wide keys, 2 space bars.
PRESS = ["GENERIC_R0", "GENERIC_R1", "GENERIC_R2", "GENERIC_R3", "GENERIC_R4", "GENERIC_R1", "GENERIC_R2", "GENERIC_R3"]
RELEASE = ["GENERIC", "ENTER", "GENERIC", "BACKSPACE"]
WIDE = ["ENTER", "BACKSPACE"]
SPACE = ["SPACE", "SPACE"]


def clip(folder, name, fallback):
    path = f"{folder}/{name}.mp3"
    if not os.path.exists(path):
        path = f"{folder}/{fallback}.mp3"
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"],
                         check=True, capture_output=True).stdout
    a = np.frombuffer(raw, np.float32).copy()
    first = int(np.argmax(np.abs(a) > np.abs(a).max() * 0.05))
    a = a[max(0, first - LEAD):]
    lost = float((a[USED:] ** 2).sum() / (a ** 2).sum())
    a = a[:USED]
    n = min(LEAD, first)
    a[:n] *= np.linspace(0, 1, n)
    a[-441:] *= np.linspace(1, 0, min(441, len(a)))
    return np.pad(a, (0, SLICE - len(a))), lost


rms = lambda a: float(np.sqrt((a ** 2).mean()))



def limit(a, knee=0.55, top=0.85):
    """Rounds off peaks above the knee, so sharp clicks can be as loud as the other sets."""
    m = np.abs(a)
    return np.where(m > knee, np.sign(a) * (knee + (top - knee) * np.tanh((m - knee) / (top - knee))), a)


def picture(path):
    """A plain 75% board, one key color per switch."""
    k, w, h = 4, 560, 296
    im = Image.new("RGB", (w * k, h * k), "#e9ece8")
    d = ImageDraw.Draw(im)
    box = lambda x, y, X, Y, r, c: d.rounded_rectangle([v * k for v in (x, y, X, Y)], r * k, fill=c)
    box(40, 52, 520, 252, 16, "#c9cec8")
    box(40, 46, 520, 246, 16, "#23262a")
    rows = [[1] * 16, [1] * 13 + [2, 1], [1.5] + [1] * 12 + [1.5, 1], [1.75] + [1] * 11 + [2.25, 1],
            [2.25] + [1] * 10 + [1.75, 1, 1], [1.25, 1.25, 1.25, 6.25] + [1] * 6]
    accents = {(0, 0): 1, (0, 5): 3, (0, 10): 5, (1, 13): 11, (2, 0): 2, (2, 14): 9, (3, 12): 1, (3, 0): 8,
               (4, 0): 3, (4, 12): 5, (5, 3): 0, (5, 7): 7, (5, 8): 2, (5, 9): 11}
    unit, x0, y0 = 28.9, 48.8, 54
    for r, row in enumerate(rows):
        x = x0
        for c, u in enumerate(row):
            y, X = y0 + r * 31, x + u * unit
            color = SWITCHES[accents[r, c]][3] if (r, c) in accents else "#f4f3ee"
            rgb = [int(color[i:i + 2], 16) for i in (1, 3, 5)]
            box(x + 1, y + 1, X - 1, y + 29, 4, tuple(int(v * 0.74) for v in rgb))
            box(x + 3, y + 2, X - 3, y + 24, 4, tuple(rgb))
            x = X
    im.resize((w, h), Image.LANCZOS).save(path, quality=90)


def main(repo):
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources")
    catalog = json.load(open(f"{root}/catalog.json"))
    ids = []
    for folder, name, kind, color in SWITCHES:
        base = f"{repo}/src/assets/audio/{folder}"
        slices, lost = [], []
        for names, part, spare in ((PRESS, "press", "GENERIC_R2"), (RELEASE, "release", "GENERIC"),
                                   (WIDE, "press", "GENERIC_R2"), (SPACE, "press", "GENERIC_R4")):
            for n in names:
                a, l = clip(f"{base}/{part}", n, spare)
                slices.append(a); lost.append(l)
        level = np.mean([rms(a) for a in slices[:8]])
        for i in range(8, 12):  # the player already turns releases down
            slices[i] = slices[i] * min(level / rms(slices[i]), 2 * np.abs(slices[0]).max() / np.abs(slices[i]).max())
        for i in range(12, 16):  # keep big keys bigger, within reason
            slices[i] = slices[i] * np.clip(rms(slices[i]), level * 0.9, level * 1.4) / rms(slices[i])
        a = np.concatenate(slices)
        a = limit(a * 0.05 / level)
        press = a[:8 * SLICE].reshape(8, -1)
        gain = 1
        bank = f"kbs-{folder}"
        with wave.open(f"{root}/audio/{bank}.wav", "wb") as w:
            w.setparams((1, 2, RATE, 0, "NONE", ""))
            w.writeframes((a * 32767).astype("<i2").tobytes())
        ids.append(bank)
        catalog["banks"][bank] = {"name": name, "type": kind, "color": color, "credit": "kbsim by Thomas Lai (MIT)",
                                  "source": "https://github.com/tplai/kbsim", "gain": gain}
        print(f"{bank:15} level {np.mean([rms(p) for p in press]):.3f}  peak {np.abs(a).max():.2f}  most cut off {max(lost):.1%}")
    board = {"id": "kbsim", "brand": "kbsim", "name": "Switch Collection", "color": f"{len(ids)} switches", "size": "75%", "banks": ids}
    boards = [b for b in catalog["boards"] if b["id"] != "kbsim"]
    catalog["boards"] = boards[:1] + [board] + boards[1:]
    with open(f"{root}/catalog.json", "w") as f:
        f.write(json.dumps(catalog, indent=1, ensure_ascii=False))
    os.makedirs(f"{root}/licenses", exist_ok=True)
    shutil.copy(f"{repo}/LICENSE.md", f"{root}/licenses/kbsim.md")
    picture(f"{root}/previews/kbsim.webp")


main(sys.argv[1])
