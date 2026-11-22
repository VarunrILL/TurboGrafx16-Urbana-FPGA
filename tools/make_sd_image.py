#!/usr/bin/env python3
"""Build the raw SD card image for tg16_game_top.

Usage:  python make_sd_image.py [--mem] out.img game0.pce [game1.pce ... game7.pce]

Each game gets a 1 MB slot: slot 0 at byte 0, slot 1 at 1 MB, and so on.
A 512 byte copier header is removed, then the game is mirrored to fill
banks $00 to $7F with the HuCard rules, so the hardware never needs to know
its size. With --mem a 1 MB .mem file is also written next to the image for
each game, for tb_game_ddr and tb_game_video.

Write out.img to the card raw (Win32 Disk Imager or dd), never as a file.
"""
import os
import sys

MB = 1024 * 1024
BANK_BLOCK = 128 * 1024
MAX_SLOTS = 8

# which 128 KB part of the rom shows in each 128 KB block of banks $00 to $7F
# (from Mesen 2, PceMemoryManager.cpp), other powers of 2 just repeat
ODD_SIZES = {
    384 * 1024: [0, 1, 0, 1, 2, 2, 2, 2],
    512 * 1024: [0, 1, 2, 3, 2, 3, 2, 3],
    768 * 1024: [0, 1, 2, 3, 4, 5, 4, 5],
}


def mirror(rom):
    size = len(rom)
    if size in ODD_SIZES:
        out = bytearray()
        for part in ODD_SIZES[size]:
            out += rom[part * BANK_BLOCK:(part + 1) * BANK_BLOCK]
        return bytes(out), "special"
    if size & (size - 1) == 0:
        return rom * (MB // size), "x%d" % (MB // size)
    # anything else: pad with $FF to the next power of 2, then repeat
    padded = 8192
    while padded < size:
        padded *= 2
    rom = rom + bytes([0xFF]) * (padded - size)
    return rom * (MB // padded), "padded to %d KB, x%d" % (padded // 1024, MB // padded)


def reset_vector(img):
    return img[0x1FFE] | (img[0x1FFF] << 8)


def bit_reverse(data):
    table = bytes(int("{:08b}".format(i)[::-1], 2) for i in range(256))
    return data.translate(table)


def load_game(path):
    rom = open(path, "rb").read()
    notes = []
    if len(rom) % 8192 == 512:
        rom = rom[512:]
        notes.append("512 byte header removed")
    if len(rom) == 0:
        sys.exit("%s: empty file" % path)
    if len(rom) > MB:
        sys.exit("%s: %d KB, only HuCards up to 1 MB fit a slot" % (path, len(rom) // 1024))

    img, how = mirror(rom)
    vec = reset_vector(img)
    if not 0xE000 <= vec <= 0xFFFF:
        fixed = bit_reverse(rom)
        fimg, how = mirror(fixed)
        fvec = reset_vector(fimg)
        if 0xE000 <= fvec <= 0xFFFF:
            img, vec = fimg, fvec
            notes.append("bit order fixed (US card dump)")
        else:
            sys.exit("%s: reset vector $%04X is not in $E000 to $FFFF, bad dump or not a HuCard"
                     % (path, vec))
    return img, len(rom), how, vec, notes


def write_mem(path, img):
    with open(path, "w") as f:
        for b in img:
            f.write("%02X\n" % b)


def main():
    args = sys.argv[1:]
    want_mem = "--mem" in args
    args = [a for a in args if a != "--mem"]
    if len(args) < 2:
        sys.exit(__doc__)
    out, games = args[0], args[1:]
    if len(games) > MAX_SLOTS:
        sys.exit("at most %d games (SW[4:2] picks the slot)" % MAX_SLOTS)
    if not out.lower().endswith(".img"):
        sys.exit("the output name must end in .img (this script only writes a file, never a drive)")

    image = bytearray()
    for slot, path in enumerate(games):
        img, size, how, vec, notes = load_game(path)
        image += img
        name = os.path.basename(path)
        line = "slot %d  %-20s %4d KB  mirrored %-6s reset vector $%04X" % (slot, name, size // 1024, how, vec)
        if notes:
            line += "  (" + ", ".join(notes) + ")"
        print(line)
        if want_mem:
            mem = os.path.join(os.path.dirname(out) or ".", os.path.splitext(name)[0] + ".mem")
            write_mem(mem, img)
            print("        %s written (1 MB, for simulation)" % mem)

    with open(out, "wb") as f:
        f.write(image)
    print("%s: %d slots, %d bytes" % (out, len(games), len(image)))


if __name__ == "__main__":
    main()
