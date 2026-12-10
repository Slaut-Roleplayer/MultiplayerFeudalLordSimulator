# Battle sounds, synthesised (our own, so free to ship): python3 make_sounds.py OUTDIR
import sys, numpy as np
from scipy.io import wavfile
from scipy.signal import butter, lfilter
SR = 22050
out = sys.argv[1]
rng = np.random.default_rng(7)

def bp(x, lo, hi):
    b, a = butter(2, [lo / (SR / 2), hi / (SR / 2)], btype="band")
    return lfilter(b, a, x)

def lp(x, f):
    b, a = butter(2, f / (SR / 2), btype="low")
    return lfilter(b, a, x)

def env(n, attack, decay):
    t = np.arange(n) / SR
    e = np.minimum(1.0, t / max(attack, 1e-4)) * np.exp(-t / decay)
    return e

def save(name, x, gain=0.8):
    x = x / (np.max(np.abs(x)) + 1e-9) * gain
    wavfile.write(f"{out}/{name}.wav", SR, (x * 32767).astype(np.int16))

def clash(seed):
    r = np.random.default_rng(seed)
    n = int(SR * 0.45)
    t = np.arange(n) / SR
    ring = sum(np.sin(2 * np.pi * f * t + r.uniform(0, 6)) * a for f, a in
               [(r.uniform(1800, 2600), 1.0), (r.uniform(3100, 4200), 0.6), (r.uniform(5200, 6500), 0.35), (r.uniform(900, 1300), 0.3)])
    hit = bp(r.standard_normal(n), 1500, 7000) * env(n, 0.0005, 0.02)
    return ring * env(n, 0.001, 0.09) * 0.6 + hit

def thud(seed):
    r = np.random.default_rng(seed)
    n = int(SR * 0.3)
    t = np.arange(n) / SR
    body = np.sin(2 * np.pi * r.uniform(90, 140) * t) * env(n, 0.002, 0.06)
    wood = bp(r.standard_normal(n), 200, 1800) * env(n, 0.001, 0.035)
    return body + wood * 0.8

def volley():
    n = int(SR * 0.7)
    x = np.zeros(n)
    for k in range(14):  # many strings let go, not all at once
        s = int(rng.uniform(0, 0.25) * SR)
        m = int(SR * 0.18)
        t = np.arange(m) / SR
        tw = np.sin(2 * np.pi * rng.uniform(110, 190) * t) * env(m, 0.001, 0.03)
        tw += bp(rng.standard_normal(m), 600, 3000) * env(m, 0.0005, 0.01) * 0.5
        x[s:s + m] += tw[: n - s]
    return x

def whistle():
    n = int(SR * 0.9)
    t = np.arange(n) / SR
    x = np.zeros(n)
    for k in range(8):
        s = int(rng.uniform(0, 0.3) * SR)
        m = n - s
        tt = np.arange(m) / SR
        f = np.linspace(rng.uniform(2200, 2800), rng.uniform(1200, 1600), m)
        noise = rng.standard_normal(m)
        tone = bp(noise, 900, 3500) * (np.sin(2 * np.pi * np.cumsum(f) / SR) * 0.5 + 0.5)
        e = np.sin(np.pi * np.clip(tt / (m / SR), 0, 1)) ** 2
        x[s:] += tone * e * 0.4
    # thunks as they land
    for k in range(6):
        s = int(rng.uniform(0.55, 0.85) * SR)
        m = int(SR * 0.05)
        if s + m < n:
            x[s:s + m] += bp(rng.standard_normal(m), 150, 900) * env(m, 0.0005, 0.012) * 1.2
    return x

def hooves():
    n = int(SR * 2.0)
    x = np.zeros(n)
    for k in range(70):  # a crowd of horses at the gallop
        s = int(rng.uniform(0, 1.9) * SR)
        m = int(SR * 0.08)
        t = np.arange(m) / SR
        h = np.sin(2 * np.pi * rng.uniform(60, 110) * t) * env(m, 0.001, 0.02)
        h += bp(rng.standard_normal(m), 100, 700) * env(m, 0.001, 0.012) * 0.7
        x[s:s + m] += h[: n - s]
    x = lp(x, 900)
    fade = np.minimum(1, np.arange(n) / (0.3 * SR)) * np.minimum(1, (n - np.arange(n)) / (0.4 * SR))
    return x * fade

def cry():
    # many voices roaring: detuned saw-ish formants with noise
    n = int(SR * 1.6)
    t = np.arange(n) / SR
    x = np.zeros(n)
    for k in range(24):
        f0 = rng.uniform(95, 190)
        vib = 1 + 0.03 * np.sin(2 * np.pi * rng.uniform(4, 7) * t)
        ph = 2 * np.pi * np.cumsum(f0 * vib * (1 + 0.15 * np.minimum(t / 0.4, 1))) / SR
        v = sum(np.sin(ph * h) / h for h in range(1, 10))
        s = rng.uniform(0, 0.25)
        e = np.clip((t - s) / 0.15, 0, 1) * np.clip((1.5 - t) / 0.4, 0, 1)
        x += v * e
    x = bp(x, 250, 2600) + bp(rng.standard_normal(n), 400, 3000) * 0.15 * np.clip((1.5 - t) / 0.4, 0, 1)
    return x

for i in range(3):
    save(f"clash_{i}", clash(10 + i), 0.7)
    save(f"thud_{i}", thud(20 + i), 0.8)
save("volley", volley(), 0.7)
save("arrows", whistle(), 0.6)
save("hooves", hooves(), 0.8)
save("cry", cry(), 0.6)
print("ok")
