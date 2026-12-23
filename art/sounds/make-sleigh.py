"""Builds the sleigh's 19-second soundtrack from single shakes of real sleigh bells.
Usage: make-sleigh.py <out.wav> <sleigh recordings...>  (needs ffmpeg)"""
import array, math, random, subprocess, sys, wave
SR, LEN, HALF = 44100, 19.0, 0.32  # HALF: half a gallop, as in Santa.swift
random.seed(12)
def pcm(f, rate=1.0):
    af = f'highpass=f=700,asetrate={int(44100 * rate)},aresample={SR}'
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', f, '-ac', '1', '-ar', '44100', '-af', af, '-f', 's16le', '-'], capture_output=True).stdout
    return [v / 32768 for v in array.array('h', raw)]
def shakes(x):
    w = 220; e = [math.sqrt(sum(v * v for v in x[i:i + w]) / w) for i in range(0, len(x) - w, w)]
    out, last = [], -99
    for i in range(3, len(e) - 4):
        if e[i] == max(e[i - 3:i + 4]) and e[i] > 0.35 * max(e) and i - last > 22:
            s = max(0, i * w - 500); g = x[s:s + int(0.42 * SR)]
            if len(g) < int(0.2 * SR): continue
            top = max(abs(v) for v in g); n = len(g)
            out.append([v / top * min(1, k / 120) * min(1, (n - k) / (0.22 * SR)) ** 1.5 for k, v in enumerate(g)]); last = i
    return out
grains = [s for f in sys.argv[2:] for r in (1.0, 1.09) for s in shakes(pcm(f, r))]
print(len(grains), 'shakes'); assert len(grains) >= 6
mono = [0.0] * int(LEN * SR)
t, k = 0.0, 0
while t < LEN - 0.5:
    for lag, level in ((0, 1.0 if k % 2 == 0 else 0.62), (0.045, 0.45), (0.10, 0.28)):  # many reindeer, not quite together
        g, at, lv = random.choice(grains), int((t + lag + random.uniform(-0.012, 0.012)) * SR), level * random.uniform(0.8, 1.1)
        for i, v in enumerate(g):
            if 0 <= at + i < len(mono): mono[at + i] += v * lv
    t += HALF; k += 1
left, right, low = [], [], 0.0
for i, v in enumerate(mono):
    u = i / len(mono); x = 1.30 - 1.50 * u                    # where the team is: right of the screen, then across to the left
    near = math.exp(-((x - 0.5) / 0.46) ** 2)
    low += (v - low) * (0.30 + 0.62 * near); v = low          # distance dulls the sparkle
    g = (0.05 + 0.95 * near) * min(1, u / 0.05) * min(1, (1 - u) / 0.06); p = max(0, min(1, x)) * 0.8 + 0.1
    left.append(v * g * math.cos(p * math.pi / 2)); right.append(v * g * math.sin(p * math.pi / 2))
for d, m in ((0.071, 0.16), (0.113, 0.11), (0.167, 0.07)):    # a little open air
    n = int(d * SR)
    for i in range(len(left) - 1, n - 1, -1): left[i] += right[i - n] * m; right[i] += left[i - n] * m
top = max(max(map(abs, left)), max(map(abs, right)))
out = array.array('h', (int(max(-1, min(1, v / top * 0.84)) * 32767) for pair in zip(left, right) for v in pair))
with wave.open(sys.argv[1], 'wb') as f: f.setnchannels(2); f.setsampwidth(2); f.setframerate(SR); f.writeframes(out.tobytes())
