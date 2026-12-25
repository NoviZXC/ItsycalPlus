#!/usr/bin/env python3
"""Make the app's sounds from scratch: the timer's alarm and the hourly beep.

Usage: Design/make-sounds.py (writes Itsycal/Sounds, needs macOS's afconvert)
"""
import math, pathlib, struct, subprocess, tempfile, wave

RATE = 44100
FOLDER = pathlib.Path(__file__).resolve().parent.parent / "Itsycal/Sounds"


def bell(frequency, seconds, partials):
    """A struck bar: partials that fade, the higher ones faster."""
    samples = []
    for n in range(int(seconds * RATE)):
        t = n / RATE
        attack = min(t / 0.004, 1)
        samples.append(attack * sum(level * math.exp(-t * fade) * math.sin(2 * math.pi * frequency * ratio * t)
                                    for ratio, level, fade in partials))
    return samples


def write(name, length, notes):
    """Mix notes, as (start, frequency, level), and save them as AAC."""
    mix = [0.0] * int(length * RATE)
    for start, frequency, level, partials in notes:
        offset = int(start * RATE)
        for n, sample in enumerate(bell(frequency, length - start, partials)):
            if offset + n < len(mix):
                mix[offset + n] += level * sample
    fade = int(0.05 * RATE)
    for n in range(fade):
        mix[-1 - n] *= n / fade
    peak = max(map(abs, mix))
    data = b"".join(struct.pack("<h", int(sample / peak * 0.8 * 32767)) for sample in mix)
    with tempfile.TemporaryDirectory() as folder:
        path = f"{folder}/{name}.wav"
        with wave.open(path, "wb") as file:
            file.setnchannels(1)
            file.setsampwidth(2)
            file.setframerate(RATE)
            file.writeframes(data)
        subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "-b", "96000", path, str(FOLDER / f"{name}.m4a")], check=True)


MARIMBA = [(1, 1, 5), (3.93, 0.35, 14), (9.2, 0.1, 30)]
SOFT = [(1, 1, 16), (2, 0.2, 26)]

# E, G#, B and high E, twice.
chime = [(0.00, 659.26), (0.14, 830.61), (0.28, 987.77), (0.42, 1318.51)]
write("alarm", 3.0, [(start + again, note, 1, MARIMBA) for again in (0, 1.3) for start, note in chime])
write("beep", 0.55, [(0, 1174.66, 1, SOFT), (0.17, 1174.66, 1, SOFT)])
