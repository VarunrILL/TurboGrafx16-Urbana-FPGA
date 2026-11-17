#!/usr/bin/env python3
"""Convert a raw binary file into a $readmemh text file (one byte per line).

Usage:  python3 bin2mem.py input.bin output.mem [pad_to_size]
"""
import sys

def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    data = open(sys.argv[1], "rb").read()
    if len(sys.argv) > 3:
        size = int(sys.argv[3], 0)
        if len(data) > size:
            sys.exit("input is larger than the requested size")
        data = data + bytes([0xFF]) * (size - len(data))
    with open(sys.argv[2], "w") as f:
        for b in data:
            f.write("%02X\n" % b)
    print("%s: %d bytes" % (sys.argv[2], len(data)))

if __name__ == "__main__":
    main()
