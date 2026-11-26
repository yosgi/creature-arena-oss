#!/usr/bin/env python3
"""Synthesize the original mono combat cues. Requires oggenc to encode Vorbis."""

import math
import random
import struct
import subprocess
import tempfile
import wave
import zlib
from pathlib import Path

RATE = 32_000
OUTPUT = Path(__file__).resolve().parents[2] / "assets" / "audio" / "combat"


def envelope(time, duration, attack, decay):
    fade = min(0.022, duration * 0.27)
    return min(1.0, time / attack, (duration - time) / fade) * math.exp(-decay * time)


class Cue:
    def __init__(self, name, duration):
        self.name = name
        self.samples = [0.0] * round(duration * RATE)
        self.rng = random.Random(name)

    def tone(self, start, duration, start_hz, end_hz, gain, attack=0.003, decay=16.0):
        phase = 0.0
        offset = round(start * RATE)
        for i in range(min(round(duration * RATE), len(self.samples) - offset)):
            time = i / RATE
            frequency = start_hz * (end_hz / start_hz) ** (time / duration)
            phase += math.tau * frequency / RATE
            self.samples[offset + i] += gain * math.sin(phase) * envelope(time, duration, attack, decay)

    def noise(self, start, duration, low, high, gain, attack=0.003, decay=16.0):
        offset = round(start * RATE)
        slow = fast = band = 0.0
        slow_weight = 1.0 - math.exp(-math.tau * low / RATE)
        fast_weight = 1.0 - math.exp(-math.tau * high / RATE)
        for i in range(min(round(duration * RATE), len(self.samples) - offset)):
            white = self.rng.uniform(-1, 1)
            slow += slow_weight * (white - slow)
            fast += fast_weight * (white - fast)
            band += fast_weight * (fast - slow - band)
            self.samples[offset + i] += gain * band * envelope(i / RATE, duration, attack, decay)

    def encode(self, folder):
        # Soft peak shaping leaves headroom for other combat layers and the music.
        peak = max(abs(sample) for sample in self.samples)
        samples = [round(25_500 * math.tanh(1.24 * sample / peak)) for sample in self.samples]
        wav = folder / "cue.wav"
        with wave.open(str(wav), "wb") as stream:
            stream.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
            stream.writeframes(struct.pack(f"<{len(samples)}h", *samples))
        serial = zlib.crc32(self.name.encode()) & 0x7FFFFFFF
        subprocess.run(["oggenc", "-Q", "-q", "3", "-s", str(serial), "-o", str(OUTPUT / f"{self.name}.ogg"), str(wav)], check=True)


def combat_cues():
    cue = Cue("light_impact", 0.108)
    cue.noise(0, 0.051, 440, 5400, 0.94, decay=48)
    cue.tone(0.001, 0.105, 430, 167, 0.43, decay=34)
    yield cue

    cue = Cue("heavy_impact", 0.286)
    cue.noise(0, 0.078, 180, 4800, 1.13, decay=29)
    cue.tone(0.001, 0.245, 220, 76, 0.62, decay=17)
    cue.tone(0.013, 0.215, 460, 104, 0.21, decay=26)
    cue.noise(0.034, 0.252, 70, 940, 0.54, attack=0.021, decay=13)
    yield cue

    cue = Cue("ultimate_impact", 0.48)
    cue.noise(0, 0.095, 260, 6100, 1.05, decay=25)
    cue.tone(0.002, 0.37, 190, 54, 0.67, decay=12)
    cue.tone(0.018, 0.28, 383, 108, 0.28, decay=18)
    cue.noise(0.038, 0.442, 35, 830, 0.85, attack=0.03, decay=6)
    yield cue

    cue = Cue("swing", 0.113)
    cue.noise(0, 0.112, 1150, 6300, 1.0, attack=0.018, decay=18)
    cue.tone(0.006, 0.075, 610, 245, 0.08, attack=0.016, decay=22)
    yield cue

    cue = Cue("combo_tap", 0.094)
    cue.noise(0, 0.091, 1450, 6200, 1.0, attack=0.012, decay=25)
    cue.tone(0.012, 0.047, 1140, 560, 0.14, decay=38)
    yield cue

    cue = Cue("combo_finish", 0.158)
    cue.noise(0, 0.154, 680, 7400, 0.84, attack=0.014, decay=15)
    cue.tone(0.012, 0.133, 1380, 490, 0.19, attack=0.008, decay=25)
    cue.tone(0.023, 0.106, 410, 162, 0.15, attack=0.014, decay=24)
    yield cue

    cue = Cue("burst_shot", 0.072)
    cue.tone(0, 0.069, 760, 275, 0.72, decay=40)
    cue.noise(0, 0.055, 650, 5200, 0.79, decay=43)
    yield cue

    cue = Cue("fan_shot", 0.142)
    cue.noise(0, 0.13, 440, 6300, 0.89, decay=19)
    for delay, frequency in ((0.0, 770), (0.012, 1020), (0.025, 1340)):
        cue.tone(delay, 0.094, frequency, frequency * 0.44, 0.27, decay=24)
    yield cue

    cue = Cue("blade_lock", 0.28)
    for frequency, gain in ((1080, 0.34), (2720, 0.20), (4320, 0.08)):
        cue.tone(0, 0.19, frequency, frequency * 0.986, gain, decay=18)
    cue.noise(0, 0.051, 1300, 7600, 0.83, decay=35)
    cue.noise(0.039, 0.112, 990, 6200, 0.46, attack=0.023, decay=4)
    cue.tone(0.154, 0.125, 1660, 1320, 0.29, decay=26)
    cue.noise(0.154, 0.082, 1100, 6800, 0.68, decay=28)
    yield cue

    cue = Cue("projectile_collision", 0.089)
    cue.noise(0, 0.082, 800, 6300, 0.86, decay=48)
    cue.tone(0.002, 0.071, 1430, 550, 0.27, decay=35)
    yield cue

    cue = Cue("projectile_cut", 0.127)
    cue.noise(0, 0.106, 1550, 6900, 0.9, attack=0.006, decay=22)
    cue.tone(0.007, 0.119, 2660, 740, 0.30, decay=31)
    yield cue

    cue = Cue("projectile_return", 0.224)
    cue.noise(0, 0.064, 1050, 6400, 0.84, decay=34)
    cue.tone(0, 0.123, 1080, 620, 0.45, decay=26)
    cue.tone(0.030, 0.171, 460, 1550, 0.33, attack=0.024, decay=10)
    cue.tone(0.041, 0.152, 720, 2120, 0.095, attack=0.025, decay=12)
    yield cue

    cue = Cue("beam_release", 0.255)
    cue.noise(0, 0.25, 210, 4350, 0.91, attack=0.011, decay=13)
    cue.tone(0, 0.24, 580, 176, 0.37, attack=0.008, decay=12)
    cue.tone(0.012, 0.214, 1490, 520, 0.15, attack=0.012, decay=16)
    yield cue

    for name, hold in (("beam_pressure", 0.42), ("beam_pressure_long", 0.95)):
        cue = Cue(name, hold + 0.085)
        cue.noise(0, 0.078, 650, 6800, 0.85, decay=29)
        cue.tone(0, hold, 175, 122, 0.29, attack=0.029, decay=1.0)
        cue.tone(0.013, hold - 0.02, 279, 196, 0.17, attack=0.075, decay=1.1)
        cue.noise(0.022, hold - 0.04, 235, 2940, 0.53, attack=0.031, decay=1.2)
        for i in range(1, round(hold / 0.11)):
            cue.noise(0.105 * i, 0.057, 1400, 5650, 0.29, attack=0.006, decay=22)
        cue.noise(hold - 0.018, 0.103, 580, 4950, 0.63, decay=22)
        cue.tone(hold - 0.006, 0.09, 340, 115, 0.33, decay=29)
        yield cue

    cue = Cue("shield_contact", 0.196)
    cue.tone(0, 0.138, 344, 164, 0.50, decay=19)
    cue.noise(0, 0.083, 490, 3950, 0.66, decay=34)
    cue.tone(0.005, 0.19, 1270, 1070, 0.31, decay=16)
    yield cue

    cue = Cue("shield_break", 0.265)
    cue.noise(0, 0.082, 1020, 7700, 1.14, decay=27)
    cue.tone(0, 0.142, 1180, 400, 0.36, decay=19)
    for start, frequency in ((0.031, 3020), (0.071, 2200), (0.116, 2760)):
        cue.noise(start, 0.084, 1400, 7200, 0.43, decay=27)
        cue.tone(start, 0.146, frequency, frequency * 0.8, 0.16, decay=29)
    yield cue

    cue = Cue("dodge", 0.154)
    cue.noise(0, 0.151, 940, 6800, 0.87, attack=0.025, decay=14)
    cue.tone(0.014, 0.111, 1180, 280, 0.18, attack=0.018, decay=17)
    yield cue


def ultimate_cues():
    cue = Cue("water_charge", 0.48)
    cue.noise(0, 0.48, 260, 2070, 0.58, attack=0.19, decay=1.1)
    for delay, pitch in ((0.03, 270), (0.16, 380), (0.29, 570)):
        cue.tone(delay, 0.16, pitch * 0.8, pitch, 0.25, attack=0.03, decay=3)
    yield cue

    cue = Cue("water_twin", 0.86)
    for delay in (0.0, 0.052):
        cue.noise(delay, 0.17, 140, 6900, 0.82, attack=0.009, decay=19)
        cue.tone(delay, 0.24, 265, 92, 0.40, attack=0.012, decay=11)
    cue.noise(0.02, 0.84, 230, 4550, 0.84, attack=0.05, decay=2.9)
    yield cue

    cue = Cue("water_sweep", 0.63)
    cue.noise(0, 0.62, 280, 4500, 0.92, attack=0.031, decay=3.8)
    cue.tone(0.014, 0.36, 480, 133, 0.27, attack=0.022, decay=7)
    cue.noise(0.31, 0.28, 1380, 7200, 0.33, attack=0.09, decay=4.4)
    yield cue

    cue = Cue("electric_charge", 0.52)
    cue.tone(0, 0.51, 177, 420, 0.44, attack=0.13, decay=1.8)
    for delay in (0.04, 0.12, 0.23, 0.30, 0.42):
        cue.noise(delay, 0.07, 660, 7500, 0.72, attack=0.005, decay=32)
    yield cue

    cue = Cue("thunder_strike", 0.37)
    cue.noise(0, 0.14, 600, 7400, 0.98, decay=29)
    cue.noise(0.032, 0.332, 110, 1450, 0.72, attack=0.029, decay=7)
    cue.tone(0.019, 0.31, 229, 57, 0.54, decay=13)
    cue.noise(0.061, 0.072, 1700, 7800, 0.64, decay=27)
    yield cue

    cue = Cue("electric_launch", 0.41)
    cue.tone(0, 0.34, 920, 160, 0.44, attack=0.009, decay=9)
    cue.tone(0.013, 0.38, 350, 93, 0.36, decay=11)
    for delay in (0.0, 0.043, 0.098):
        cue.noise(delay, 0.10, 1300, 7400, 0.74, decay=26)
    yield cue

    cue = Cue("ice_charge", 0.50)
    for delay, pitch in ((0.01, 890), (0.095, 1230), (0.21, 1730)):
        cue.tone(delay, 0.275, pitch * 0.99, pitch, 0.28, attack=0.035, decay=7)
    cue.noise(0.068, 0.43, 1900, 6400, 0.48, attack=0.17, decay=1.8)
    yield cue

    cue = Cue("ice_sweep", 0.79)
    cue.noise(0, 0.78, 690, 6500, 0.85, attack=0.023, decay=2.9)
    cue.tone(0, 0.15, 2770, 1340, 0.23, decay=27)
    for delay, pitch in ((0.09, 2140), (0.23, 1630), (0.39, 1950), (0.57, 1450)):
        cue.tone(delay, 0.19, pitch, pitch * 0.81, 0.12, attack=0.018, decay=7)
    yield cue

    cue = Cue("ice_fracture", 0.29)
    cue.noise(0, 0.145, 1320, 7900, 0.93, decay=19)
    for delay, pitch in ((0.0, 2780), (0.037, 1670), (0.088, 2340)):
        cue.tone(delay, 0.19, pitch, pitch * 0.94, 0.28, decay=19)
    yield cue

    cue = Cue("ground_charge", 0.52)
    cue.noise(0, 0.514, 90, 1150, 0.74, attack=0.22, decay=1.7)
    cue.tone(0, 0.51, 111, 170, 0.38, attack=0.14, decay=1.1)
    cue.tone(0.081, 0.43, 210, 249, 0.14, attack=0.13, decay=1.4)
    yield cue

    cue = Cue("quake_step", 0.39)
    cue.tone(0, 0.35, 166, 63, 0.60, decay=13)
    cue.noise(0, 0.12, 190, 4500, 0.79, decay=24)
    cue.noise(0.036, 0.34, 80, 1800, 0.88, attack=0.024, decay=7)
    cue.noise(0.084, 0.25, 430, 2400, 0.42, attack=0.02, decay=9)
    yield cue

    cue = Cue("ultimate_lift", 0.36)
    cue.noise(0, 0.36, 620, 5800, 0.74, attack=0.047, decay=7.3)
    cue.tone(0.03, 0.29, 174, 608, 0.43, attack=0.041, decay=8.0)
    yield cue

    cue = Cue("ultimate_slam", 0.49)
    cue.noise(0, 0.14, 370, 5200, 0.88, decay=24)
    cue.tone(0.003, 0.424, 179, 57, 0.75, decay=11)
    cue.tone(0.016, 0.31, 321, 94, 0.24, decay=14)
    cue.noise(0.051, 0.436, 71, 1060, 0.69, attack=0.021, decay=7.3)
    yield cue

    cue = Cue("fire_surge", 0.52)
    cue.noise(0, 0.51, 245, 3650, 1.0, attack=0.024, decay=4.9)
    cue.tone(0.006, 0.33, 225, 81, 0.44, attack=0.017, decay=11)
    for delay in (0.036, 0.057, 0.121, 0.226):
        cue.noise(delay, 0.061, 1540, 6600, 0.50, decay=38)
    yield cue

    cue = Cue("plant_break", 0.28)
    cue.noise(0, 0.22, 210, 4800, 0.92, attack=0.005, decay=14)
    for delay, pitch in ((0.008, 212), (0.031, 298), (0.055, 378)):
        cue.tone(delay, 0.13, pitch, pitch * 0.64, 0.28, decay=25)
    cue.noise(0.052, 0.22, 900, 6900, 0.49, attack=0.04, decay=11)
    yield cue

    cue = Cue("mind_charge", 0.52)
    for pitch, gain in ((209, 0.43), (337, 0.27), (491, 0.14)):
        cue.tone(0, 0.52, pitch * 1.22, pitch, gain, attack=0.21, decay=1.0)
    yield cue

    cue = Cue("mind_impact", 0.36)
    cue.tone(0, 0.31, 572, 116, 0.64, decay=12)
    cue.tone(0.006, 0.32, 1019, 211, 0.33, decay=12)
    cue.noise(0.017, 0.23, 430, 3800, 0.61, attack=0.02, decay=9)
    yield cue

    cue = Cue("utility_chime", 0.56)
    for delay, pitch in ((0.0, 330), (0.102, 495), (0.21, 660)):
        cue.tone(delay, 0.34, pitch, pitch, 0.38, attack=0.02, decay=8)
        cue.tone(delay, 0.19, pitch * 2.01, pitch * 2.01, 0.095, attack=0.01, decay=13)
    yield cue

    cue = Cue("feral_roar", 0.57)
    for harmonic, gain in ((1, 0.45), (2, 0.25), (3, 0.15), (5, 0.07)):
        cue.tone(0, 0.53, 121 * harmonic, 72 * harmonic, gain, attack=0.09, decay=4)
    cue.noise(0.025, 0.54, 140, 2600, 1.13, attack=0.09, decay=3.8)
    yield cue

    cue = Cue("cross_cut", 0.25)
    for delay, pitch in ((0.0, 1980), (0.044, 2450)):
        cue.noise(delay, 0.15, 760, 7600, 0.86, attack=0.012, decay=18)
        cue.tone(delay + 0.004, 0.15, pitch, pitch * 0.46, 0.27, decay=16)
    yield cue


if __name__ == "__main__":
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as temporary:
        for batch in (combat_cues(), ultimate_cues()):
            for sound in batch:
                sound.encode(Path(temporary))
