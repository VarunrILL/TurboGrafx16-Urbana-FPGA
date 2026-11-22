#!/usr/bin/env python3
"""Turn the sound written by sim/tb_psg_wav.sv into a .wav file.

Usage:  python txt_to_wav.py psg_out.txt psg_out.wav

The first line of the text file is the sample rate in Hz, then one line per
sample: "left right", each a signed 16-bit number.
"""
import struct
import sys
import wave


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    src, dst = sys.argv[1], sys.argv[2]

    with open(src) as f:
        rate = int(f.readline())
        frames = bytearray()
        count = 0
        peak = 0
        for line in f:
            parts = line.split()
            if len(parts) != 2:
                continue
            left = max(-32768, min(32767, int(parts[0])))
            right = max(-32768, min(32767, int(parts[1])))
            frames += struct.pack("<hh", left, right)
            peak = max(peak, abs(left), abs(right))
            count += 1

    with wave.open(dst, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(bytes(frames))

    print("%s: %d samples, %.2f s at %d Hz, loudest %d" % (dst, count, count / rate, rate, peak))


if __name__ == "__main__":
    main()
