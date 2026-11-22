#!/bin/sh
# Rebuild the ROM images with the cc65 tools (ca65 + ld65) and Python 3.
# Run from this folder:   sh build_roms.sh
set -e
for name in huc_test checkpoint_demo vce_test vdc_test psg_test; do
    ca65 -l "$name.lst" "$name.s"
    ld65 "$name.o" -o "$name.bin" -C tg16_8k.cfg
    python3 ../../tools/bin2mem.py "$name.bin" "../$name.mem"
done

# the psg test also goes on the sd card (slot 7), so keep a .pce copy
cp psg_test.bin ../psg_test.pce
