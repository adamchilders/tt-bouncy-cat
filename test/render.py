"""Turn frames.bin (raw uo_out bytes from vga_render_tb.v) into images.

Usage: python render.py frames.bin out_prefix
Writes out_prefix.png (the first frame), out_prefix.gif (all frames) and,
if frames.bin.audio exists, out_prefix.wav (the sound on uio[7]).
"""

import os
import sys
import wave
from PIL import Image

W, H = 640, 480


def decode(byte):
    # Tiny VGA PMOD: {HSYNC, B0, G0, R0, VSYNC, B1, G1, R1}
    r = ((byte >> 0) & 1) << 1 | ((byte >> 4) & 1)
    g = ((byte >> 1) & 1) << 1 | ((byte >> 5) & 1)
    b = ((byte >> 2) & 1) << 1 | ((byte >> 6) & 1)
    return (r * 85, g * 85, b * 85)


def main():
    data = open(sys.argv[1], "rb").read()
    prefix = sys.argv[2]
    lut = [decode(i) for i in range(256)]
    frames = []
    for start in range(0, len(data) - W * H + 1, W * H):
        img = Image.new("RGB", (W, H))
        img.putdata([lut[b] for b in data[start : start + W * H]])
        frames.append(img)
    frames[0].save(prefix + ".png")
    if len(frames) > 1:
        frames[0].save(prefix + ".gif", save_all=True, append_images=frames[1:],
                       duration=1000 // 60 * 2, loop=0)
    print(f"wrote {len(frames)} frame(s) to {prefix}.png/.gif")

    audio_file = sys.argv[1] + ".audio"
    if os.path.exists(audio_file):
        samples = open(audio_file, "rb").read()
        with wave.open(prefix + ".wav", "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(1)  # 8-bit unsigned
            w.setframerate(round(25_000_000 / 1144))
            w.writeframes(samples)
        beeping = sum(1 for b in samples if b == 200)
        print(f"wrote {len(samples) / w.getframerate():.2f}s of audio to {prefix}.wav "
              f"({'has sound' if beeping else 'silent'})")


if __name__ == "__main__":
    main()
