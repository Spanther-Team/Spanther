#!/usr/bin/env python3
"""The team's own Wink Beat songs: three groovy electronic tracks written as notes, rendered and mixed here.

    apt-get install fluidsynth fluid-soundfont-gm      # FluidR3_GM, the General MIDI sound font (MIT licence)
    pip install mido numpy scipy soundfile
    python3 compose_tracks.py --out /tmp/tracks        # writes <id>.wav and <id>.json (bpm, first beat) per song

Every note sits on a 16th of an exact tempo, and the first downbeat is at `LEAD_IN` seconds, so a map made with
`make_map.py --bpm <bpm> --first <first>` puts every wink on the beat. Drums are synthesised here (kick, clap,
snare, hats, shaker, cymbal, riser); bass, chords, pads and leads are General MIDI instruments played by
FluidSynth. Bass and chords duck under the kick (sidechain) for the pump. Mastering is plain gain and a soft clip,
so nothing shifts the timing. The songs are SPANTHER's own (CC0 inside the app).
"""
import argparse, json, os, subprocess, tempfile
import numpy as np
import soundfile as sf
from scipy.signal import butter, sosfilt

SR = 44100
LEAD_IN = 0.25          # s of silence before the first downbeat
SF2 = "/usr/share/sounds/sf2/FluidR3_GM.sf2"
rng = np.random.default_rng(7)


# ---------- drums ----------

def bp(x, lo, hi, order=2):
    return sosfilt(butter(order, [lo, hi], btype="band", fs=SR, output="sos"), x)


def hp(x, f, order=2):
    return sosfilt(butter(order, f, btype="high", fs=SR, output="sos"), x)


def lp(x, f, order=2):
    return sosfilt(butter(order, f, btype="low", fs=SR, output="sos"), x)


def env(n, decay, attack=0.001):
    t = np.arange(n) / SR
    a = np.minimum(1, t / attack) if attack > 0 else 1
    return a * np.exp(-t / decay)


def kick(punch=1.0):
    n = int(0.42 * SR)
    t = np.arange(n) / SR
    f = 52 + 140 * np.exp(-t / 0.028)
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.13) * np.minimum(1, t / 0.0015)
    click = hp(rng.standard_normal(n), 2500) * env(n, 0.005) * 0.5 * punch
    return hp(np.tanh(1.8 * (body + click)), 38) * 0.95


def clap():
    n = int(0.32 * SR)
    noise = rng.standard_normal(n)
    e = np.zeros(n)
    for k, d in enumerate([0.0, 0.009, 0.018]):
        i = int(d * SR)
        e[i:] += env(n - i, 0.006) * (0.8 + 0.1 * k)
    i = int(0.024 * SR)
    e[i:] += env(n - i, 0.11) * 0.75
    return bp(noise, 900, 3200) * e * 0.9


def snare():
    n = int(0.3 * SR)
    t = np.arange(n) / SR
    tone = (np.sin(2 * np.pi * 185 * t) + 0.5 * np.sin(2 * np.pi * 330 * t)) * env(n, 0.06)
    noise = bp(rng.standard_normal(n), 1500, 9000) * env(n, 0.13)
    return np.tanh(1.3 * (0.55 * tone + 0.8 * noise)) * 0.85


def hat(open_=False):
    n = int((0.35 if open_ else 0.07) * SR)
    t = np.arange(n) / SR
    metal = sum(np.sign(np.sin(2 * np.pi * f * t)) for f in (205.3, 304.4, 369.6, 522.7, 540.0, 800.0))
    x = hp(0.6 * metal / 6 + 0.6 * rng.standard_normal(n), 7000, 4)
    return x * env(n, 0.16 if open_ else 0.022) * (0.42 if open_ else 0.38)


def shaker():
    n = int(0.09 * SR)
    t = np.arange(n) / SR
    e = np.minimum(1, t / 0.012) * np.exp(-t / 0.03)
    return bp(rng.standard_normal(n), 4500, 11000) * e * 0.3


def cymbal():
    n = int(1.6 * SR)
    t = np.arange(n) / SR
    metal = sum(np.sign(np.sin(2 * np.pi * f * 1.7 * t)) for f in (205.3, 304.4, 369.6, 522.7, 540.0, 800.0))
    x = hp(0.5 * metal / 6 + 0.7 * rng.standard_normal(n), 5000, 4)
    return x * env(n, 0.55) * 0.32


def riser(sec):
    n = int(sec * SR)
    x = rng.standard_normal(n)
    out = np.zeros(n)
    seg = 2048
    for i in range(0, n, seg):
        frac = i / n
        f = 400 + 9000 * frac ** 2
        out[i:i + seg] = bp(x[i:i + seg], f, min(f * 2.2, 18000), 1)
    return out * np.linspace(0, 1, n) ** 2 * 0.22


SOUNDS = {}


def drum(name, **kw):
    key = (name, tuple(sorted(kw.items())))
    if key not in SOUNDS:
        SOUNDS[key] = {"kick": kick, "clap": clap, "snare": snare, "hat": hat, "shaker": shaker,
                       "cymbal": cymbal}[name](**kw)
    return SOUNDS[key]


# ---------- notes ----------

class Song:
    def __init__(self, sid, title, bpm):
        self.id, self.title, self.bpm = sid, title, bpm
        self.T = 60.0 / bpm               # one beat (s)
        self.S = self.T / 4               # one 16th (s)
        self.bars = 0
        self.notes = {}                   # stem -> list of (start16, len16, channel, program, pitch, vel)
        self.hits = []                    # (time s, sound name, kwargs, gain)
        self.kicks = []                   # kick times for the sidechain
        self.risers = []                  # (start s, sec)

    def t(self, bar, step=0.0):
        return LEAD_IN + (bar * 16 + step) * self.S

    def note(self, stem, bar, step, length, ch, prog, pitch, vel):
        self.notes.setdefault(stem, []).append((bar * 16 + step, length, ch, prog, pitch, vel))

    def hit(self, bar, step, name, gain=1.0, **kw):
        tm = self.t(bar, step)
        self.hits.append((tm, name, kw, gain))
        if name == "kick":
            self.kicks.append(tm)

    def chord(self, stem, bar, step, length, ch, prog, pitches, vel):
        for p in pitches:
            self.note(stem, bar, step, length, ch, prog, p, vel)


def render_stem(song, notes, reverb):
    import mido
    tpb = 480
    mid = mido.MidiFile(ticks_per_beat=tpb)
    tr = mido.MidiTrack()
    mid.tracks.append(tr)
    tr.append(mido.MetaMessage("set_tempo", tempo=int(round(song.T * 1e6)), time=0))
    progs = {}
    for _, _, ch, prog, _, _ in notes:
        progs[ch] = prog
    events = []
    for ch, prog in progs.items():
        events.append((0, 0, mido.Message("program_change", channel=ch, program=prog)))
        events.append((0, 0, mido.Message("control_change", channel=ch, control=91, value=70 if reverb else 0)))
        events.append((0, 0, mido.Message("control_change", channel=ch, control=93, value=25 if reverb else 0)))
    for start, length, ch, prog, pitch, vel in notes:
        on = int(round(start * tpb / 4))
        off = int(round((start + length) * tpb / 4)) - 8
        events.append((on, 2, mido.Message("note_on", channel=ch, note=int(pitch), velocity=int(vel))))
        events.append((max(off, on + 1), 1, mido.Message("note_off", channel=ch, note=int(pitch), velocity=0)))
    events.sort(key=lambda e: (e[0], e[1]))
    now = 0
    for tick, _, msg in events:
        msg.time = tick - now
        now = tick
        tr.append(msg)
    with tempfile.TemporaryDirectory() as d:
        mp, wp = os.path.join(d, "s.mid"), os.path.join(d, "s.wav")
        mid.save(mp)
        args = ["fluidsynth", "-ni", "-q", "-r", str(SR), "-g", "0.3", "-F", wp]
        if not reverb:
            args += ["-R", "0", "-C", "0"]
        subprocess.run(args + [SF2, mp], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        y, sr = sf.read(wp, always_2d=True)
    assert sr == SR
    return y


def place(buf, x, t, gain=1.0, pan=0.0):
    i = int(round(t * SR))
    if i >= len(buf):
        return
    x = x[: len(buf) - i]
    left, right = np.cos((pan + 1) * np.pi / 4), np.sin((pan + 1) * np.pi / 4)
    buf[i:i + len(x), 0] += x * gain * left * 1.414
    buf[i:i + len(x), 1] += x * gain * right * 1.414


def normalised(y, to_db=-20.0):
    """`y` scaled so its RMS over the 50 ms windows where it plays is `to_db` dBFS."""
    m = np.abs(y).mean(axis=1) if y.ndim == 2 else np.abs(y)
    w = int(0.05 * SR)
    frames = m[: len(m) // w * w].reshape(-1, w)
    r = np.sqrt((frames ** 2).mean(1))
    on = r > r.max() * 0.03
    rms = np.sqrt((r[on] ** 2).mean()) if on.any() else 1.0
    return y * (10 ** (to_db / 20) / max(rms, 1e-9))


def mixdown(song):
    total = song.t(song.bars) + 2.5
    n = int(total * SR)
    drums = np.zeros((n, 2))
    for tm, name, kw, gain in song.hits:
        pan = {"hat": 0.25, "shaker": -0.3, "cymbal": 0.15}.get(name, 0.0)
        place(drums, drum(name, **kw), tm, gain, pan)
    for start, sec in song.risers:
        r = riser(sec)
        place(drums, r, start, 1.0, 0.0)
    stems = {}
    for stem, notes in song.notes.items():
        y = render_stem(song, notes, reverb=(stem != "bass"))
        y = np.pad(y, ((int(round(LEAD_IN * SR)), 0), (0, 0)))[:n]
        stems[stem] = np.pad(y, ((0, n - len(y)), (0, 0)))
    # Sidechain: everything but the drums dips at each kick and comes back over 180 ms.
    sc = np.ones(n)
    for tm in song.kicks:
        i = int(round(tm * SR))
        m = int(0.22 * SR)
        k = np.arange(min(m, n - i)) / SR
        sc[i:i + len(k)] = np.minimum(sc[i:i + len(k)], 1 - 0.4 * np.exp(-k / 0.07))
    sc = sc[:, None]
    # Each part to the same loudness where it plays, then to its place in the mix (dB under the drums).
    level = {"bass": -3.5, "chords": -7, "pad": -13, "lead": -6.5, "arp": -12, "brass": -9}
    mix = normalised(drums)
    for stem, y in stems.items():
        if stem == "bass":
            y = hp(lp(y, 1100), 38)
        else:
            y = hp(y, 160)
        mix += normalised(y) * 10 ** (level.get(stem, -10) / 20) * sc
    # Master: to about -11 dBFS RMS where the song plays, then a soft clip that never passes 0.95.
    body = mix[int(song.t(4) * SR): int(song.t(song.bars - 4) * SR)]
    rms = np.sqrt(np.mean(body ** 2)) or 1
    mix *= 10 ** (-11.0 / 20) / rms
    mix = 0.95 * np.tanh(mix / 0.95)
    fade = int(1.5 * SR)
    mix[-fade:] *= np.linspace(1, 0, fade)[:, None]
    return mix.astype(np.float32)


# ---------- the songs ----------

def four_floor(s, bar, kick=True, clap=True, offhat=True, hats16=False, shake=False, snare_=False):
    for b in range(4):
        if kick:
            s.hit(bar, b * 4, "kick", 1.0)
        if offhat:
            s.hit(bar, b * 4 + 2, "hat", 0.8, open_=True)
        if hats16:
            for k in (1, 3):
                s.hit(bar, b * 4 + k, "hat", 0.45 + 0.1 * (k == 3))
        if shake:
            for k in range(4):
                s.hit(bar, b * 4 + k, "shaker", 0.55 + 0.35 * (k == 2))
    if clap:
        for st in (4, 12):
            s.hit(bar, st, "snare" if snare_ else "clap", 0.95)


def pulse():
    """«Пульс»: funky house in A minor, 122 BPM. Rolling off-beat bass, Rhodes stabs, a saw hook."""
    s = Song("pulse", "Пульс", 122)
    chords = [[60, 64, 67, 71], [60, 64, 66, 69], [57, 60, 64, 67], [56, 62, 67, 71]]   # Am9 D9 Fmaj9 E7#9
    roots = [33, 38, 29, 28]
    stabs = [(0, 2, 92), (3, 1, 70), (6, 2, 88), (10, 2, 84), (13, 1, 66)]
    bassline = [(2, 0, 1), (3, 12, 1), (6, 0, 1), (7, 12, 1), (10, 0, 1), (11, 10, 1), (14, 7, 1), (15, 12, 1)]
    hook = [  # (bar of 4, step, pitch, len)
        (0, 0, 76, 3), (0, 3, 79, 1), (0, 4, 81, 2), (0, 6, 79, 2), (0, 8, 76, 2), (0, 10, 74, 2), (0, 12, 76, 4),
        (1, 0, 72, 2), (1, 2, 74, 2), (1, 4, 76, 3), (1, 8, 72, 4), (1, 14, 71, 2),
        (2, 0, 76, 3), (2, 3, 79, 1), (2, 4, 81, 2), (2, 6, 84, 2), (2, 8, 81, 2), (2, 10, 79, 2), (2, 12, 76, 4),
        (3, 0, 74, 2), (3, 2, 76, 2), (3, 4, 71, 4), (3, 8, 68, 6),
    ]
    plan = ["intro"] * 4 + ["a"] * 8 + ["a2"] * 8 + ["break"] * 4 + ["drop"] * 16 + ["b2"] * 8 + ["outro"] * 4
    s.bars = len(plan)
    for bar, part in enumerate(plan):
        c = bar % 4
        first = bar == 0 or plan[bar - 1] != part
        if part == "intro":
            four_floor(s, bar, clap=bar >= 2, offhat=bar >= 2, hats16=True)
            s.chord("pad", bar, 0, 16, 1, 89, chords[c], 64)
        elif part in ("a", "a2", "drop", "b2"):
            four_floor(s, bar, hats16=True, shake=part in ("a2", "drop"))
            for st, ln, v in stabs:
                s.chord("chords", bar, st, ln, 2, 4, chords[c], v)
            for st, off, ln in bassline:
                s.note("bass", bar, st, ln, 0, 38, roots[c] + off, 104 if off == 0 else 88)
            if part in ("drop", "b2"):
                s.chord("pad", bar, 0, 16, 1, 89, chords[c], 50)
            if part == "drop":
                for b4, st, p, ln in hook:
                    if b4 == c:
                        s.note("lead", bar, st, ln, 3, 81, p, 96)
            if part == "b2":
                for st in (0, 10):
                    s.chord("brass", bar, st, 3, 4, 62, [p + 12 for p in chords[c][1:]], 82)
        elif part == "break":
            s.chord("pad", bar, 0, 16, 1, 89, chords[c], 76)
            s.chord("chords", bar, 0, 8, 2, 4, chords[c], 70)
            s.chord("chords", bar, 8, 8, 2, 4, chords[c], 58)
            if bar == plan.index("break") + 2:
                s.risers.append((s.t(bar), 2 * 4 * s.T))
        elif part == "outro":
            four_floor(s, bar, clap=bar < s.bars - 2, offhat=True, hats16=bar < s.bars - 1)
            s.chord("pad", bar, 0, 16, 1, 89, chords[c], 60)
        if first and part in ("a", "drop", "b2"):
            s.hit(bar, 0, "cymbal", 0.9)
    s.hit(s.bars, 0, "kick", 1.0)
    s.hit(s.bars, 0, "cymbal", 0.8)
    s.chord("pad", s.bars, 0, 8, 1, 89, [57, 60, 64, 67], 60)
    return s


def neon_funk():
    """«Неоновый фанк»: electro-funk in E dorian, 110 BPM. Slap bass, clavinet chops, brass, a voice lead."""
    s = Song("neonfunk", "Неоновый фанк", 110)
    chords = [[55, 59, 62, 64], [55, 59, 61, 66], [55, 59, 62, 64], [55, 59, 61, 66],
              [55, 59, 62, 64], [55, 59, 61, 66], [55, 59, 60, 64], [57, 59, 63, 66]]   # Em7 A13 ... Cmaj7 B7
    roots = [40, 45, 40, 45, 40, 45, 36, 35]
    bass = [(0, 0, 1, 112), (2, 0, 1, 60), (3, 12, 1, 100), (6, 3, 1, 96), (7, 5, 1, 90), (8, 0, 1, 104),
            (10, 7, 1, 92), (11, 12, 1, 104), (13, 10, 1, 90), (14, 0, 2, 100)]
    clav = [(2, 1, 84), (5, 1, 70), (7, 1, 88), (10, 1, 80), (13, 1, 72), (15, 1, 64)]
    kick_steps = [0, 6, 10]
    lead = [  # (bar of 2, step, pitch, len) in E dorian
        (0, 0, 71, 2), (0, 2, 74, 2), (0, 4, 76, 4), (0, 10, 74, 2), (0, 12, 71, 2), (0, 14, 69, 2),
        (1, 0, 67, 3), (1, 3, 69, 1), (1, 4, 71, 4), (1, 10, 64, 2), (1, 12, 67, 4),
    ]
    plan = ["intro"] * 4 + ["a"] * 8 + ["b"] * 8 + ["break"] * 4 + ["a"] * 8 + ["b"] * 12 + ["outro"] * 4
    s.bars = len(plan)
    for bar, part in enumerate(plan):
        c = bar % 8
        first = bar == 0 or plan[bar - 1] != part
        if part in ("intro", "a", "b", "outro"):
            full = part in ("a", "b")
            for st in kick_steps + ([14] if bar % 2 == 1 and full else []):
                s.hit(bar, st, "kick", 1.0 if st == 0 else 0.85)
            if part != "intro" or bar >= 2:
                for st in (4, 12):
                    s.hit(bar, st, "snare", 1.0)
                    s.hit(bar, st, "clap", 0.5)
            if full:
                for st in (7, 9):
                    s.hit(bar, st, "snare", 0.18)
            for st in range(16):
                if st == 14:
                    s.hit(bar, st, "hat", 0.7, open_=True)
                elif part != "outro" or bar < s.bars - 1:
                    s.hit(bar, st, "hat", 0.62 if st % 2 == 0 else 0.34)
            if part != "intro" or bar >= 2:
                for st, ln, v in clav:
                    s.chord("chords", bar, st, ln, 2, 7, chords[c], v)
            if full or part == "outro":
                for st, off, ln, v in bass:
                    s.note("bass", bar, st, ln, 0, 36, roots[c] + off, v)
            if part == "b":
                for b2, st, p, ln in lead:
                    if b2 == bar % 2:
                        s.note("lead", bar, st, ln, 3, 85, p, 100)
                if bar % 2 == 0:
                    s.chord("brass", bar, 0, 2, 4, 61, [p + 12 for p in chords[c][1:]], 92)
                    s.chord("brass", bar, 10, 2, 4, 61, [p + 12 for p in chords[c][1:]], 84)
        elif part == "break":
            s.chord("pad", bar, 0, 16, 1, 90, chords[c], 78)
            s.note("bass", bar, 0, 12, 0, 36, roots[c], 70)
            if bar == plan.index("break") + 2:
                s.risers.append((s.t(bar), 2 * 4 * s.T))
        if first and part in ("a", "b"):
            s.hit(bar, 0, "cymbal", 0.9)
    s.hit(s.bars, 0, "kick", 1.0)
    s.hit(s.bars, 0, "cymbal", 0.8)
    s.chord("chords", s.bars, 0, 4, 2, 7, chords[0], 90)
    s.note("bass", s.bars, 0, 4, 0, 36, 40, 110)
    return s


def night_drive():
    """«Ночной драйв»: nu-disco in D minor, 116 BPM. Octave disco bass, strings, a saw arpeggio, a square hook."""
    s = Song("nightdrive", "Ночной драйв", 116)
    chords = [[60, 64, 65, 69], [58, 62, 65, 69], [58, 62, 65, 69], [57, 61, 64, 67]]   # Dm9 Bbmaj7 Gm9 A7
    roots = [38, 34, 31, 33]
    hook = [  # (bar of 4, step, pitch, len) in D minor
        (0, 0, 74, 2), (0, 2, 77, 2), (0, 4, 76, 2), (0, 6, 74, 2), (0, 8, 72, 4), (0, 12, 69, 4),
        (1, 0, 70, 2), (1, 2, 72, 2), (1, 4, 74, 6), (1, 12, 77, 4),
        (2, 0, 79, 2), (2, 2, 77, 2), (2, 4, 74, 2), (2, 6, 72, 2), (2, 8, 74, 4), (2, 12, 70, 4),
        (3, 0, 69, 4), (3, 4, 73, 4), (3, 8, 76, 8),
    ]
    plan = ["intro"] * 4 + ["a"] * 8 + ["b"] * 8 + ["break"] * 4 + ["c"] * 16 + ["b"] * 8 + ["outro"] * 4
    s.bars = len(plan)
    for bar, part in enumerate(plan):
        c = bar % 4
        first = bar == 0 or plan[bar - 1] != part
        if part in ("intro", "a", "b", "c", "outro"):
            four_floor(s, bar, clap=part != "intro" or bar >= 2, offhat=part != "intro",
                       hats16=part in ("b", "c"), shake=part != "outro")
            if part != "intro":
                for k in range(8):
                    oct_ = 12 if k % 2 == 1 else 0
                    s.note("bass", bar, k * 2, 2, 0, 38, roots[c] + oct_, 100 if k % 2 == 0 else 86)
            s.chord("pad", bar, 0, 16, 1, 50, chords[c], 58 if part != "intro" else 70)
            if part in ("b", "c"):
                tones = sorted(chords[c]) + [chords[c][0] + 12]
                for k in range(16):
                    s.note("arp", bar, k, 1, 5, 81, tones[[0, 1, 2, 3, 4, 3, 2, 1][k % 8]] + 12, 66 if k % 4 else 82)
            if part in ("a", "c"):
                for st, ln, v in ((2, 2, 80), (6, 2, 74), (10, 2, 80), (14, 2, 70)):
                    s.chord("chords", bar, st, ln, 2, 5, chords[c], v)
            if part == "c":
                for b4, st, p, ln in hook:
                    if b4 == c:
                        s.note("lead", bar, st, ln, 3, 80, p, 92)
        elif part == "break":
            s.chord("pad", bar, 0, 16, 1, 50, chords[c], 84)
            s.chord("chords", bar, 0, 16, 2, 5, chords[c], 64)
            if bar == plan.index("break") + 2:
                s.risers.append((s.t(bar), 2 * 4 * s.T))
        if first and part in ("a", "b", "c"):
            s.hit(bar, 0, "cymbal", 0.9)
    s.hit(s.bars, 0, "kick", 1.0)
    s.hit(s.bars, 0, "cymbal", 0.8)
    s.chord("pad", s.bars, 0, 8, 1, 50, [62, 65, 69, 74], 70)
    return s


SONGS = {"pulse": pulse, "neonfunk": neon_funk, "nightdrive": night_drive}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--only", choices=sorted(SONGS))
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    for sid, make in SONGS.items():
        if a.only and sid != a.only:
            continue
        s = make()
        mix = mixdown(s)
        sf.write(os.path.join(a.out, f"{sid}.wav"), mix, SR, subtype="PCM_16")
        meta = dict(id=sid, title=s.title, bpm=s.bpm, first=LEAD_IN, bars=s.bars, seconds=len(mix) / SR)
        with open(os.path.join(a.out, f"{sid}.json"), "w") as f:
            json.dump(meta, f, ensure_ascii=False)
        print(json.dumps(meta, ensure_ascii=False))


if __name__ == "__main__":
    main()
