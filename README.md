# TurboGrafx-16 on the Urbana Board (ECE 385 Final Project)

This project is a TurboGrafx-16 (PC Engine) console built in SystemVerilog on the
Urbana board (Spartan-7 XC7S50, Vivado and Vitis 2022.2). Real game ROMs are loaded
from a microSD card into the DDR3, the picture goes out over HDMI, the sound goes
out of the 3.5 mm audio jack, and a USB keyboard is the controller.

## What works

* HuC6280 CPU: the 65C02 core plus all the HuC6280 instructions, the memory mapper,
  timer, interrupt controller and I/O port. It passes Klaus Dormann's 6502 and 65C02
  test programs.
* HuC6270 VDC (video chip): background, sprites, scrolling, raster interrupts and
  both kinds of DMA.
* HuC6260 VCE (color chip): 512 color palette and all three dot clocks
  (5.37 MHz, 7.16 MHz and 10.74 MHz).
* PSG (sound): 6 channels, waveforms, DDA, noise and LFO, through a 1 bit sigma delta
  DAC on each side.
* Game loading: 8 MB from the SD card into DDR3 at power on, 8 game slots of 1 MB,
  and a 4 KB ROM cache in front of the DDR3.
* HDMI output at 640 x 480, with the console picture 512 pixels wide in the middle.
* Volume buttons, mute switch, and debug views on the hex displays.

## Folders

| Folder | What is in it | Where it goes |
| --- | --- | --- |
| `rtl/cpu/` | The HuC6280 CPU chip | Vivado design sources |
| `rtl/video/` | VDC, VCE, frame buffer and HDMI scan out | Vivado design sources |
| `rtl/audio/` | PSG sound chip and the audio DAC | Vivado design sources |
| `rtl/board/` | RAM, ROM, joypad, ROM cache, DDR3 port and the three top levels | Vivado design sources |
| `constraints/` | Pin files: `tg16_game.xdc` for the full console, `tg16_video.xdc` and `tg16_checkpoint.xdc` for the older builds | Vivado constraints (only one enabled at a time) |
| `provided/` | Course files: `hex_driver.sv`, `VGA_controller.sv`, the `hdmi_tx` IP, the USB driver, the block design and the DDR3 SD card loader in `provided/ddr3/` | Vivado and Vitis |
| `sw/` | MicroBlaze C code that reads the USB keyboard and writes the joypad byte | Vitis application `src/` folder |
| `roms/*.mem` | Our own test programs as hex text | Vivado sources (so synthesis and simulation find them) |
| `roms/src/` | Assembly source for the test programs and the build scripts | Repo only |
| `roms/games/` | Game ROMs and the SD card image | Local only, never committed |
| `sim/` | Testbenches and the Klaus test images | Vivado simulation sources |
| `tools/` | Python helpers: `make_sd_image.py`, `txt_to_wav.py`, `bin2mem.py`, `gen_decode.py` | Repo only |

## Modules

### CPU (`rtl/cpu/`)

| File | Job |
| --- | --- |
| `huc6280_pkg.sv` | Shared names (addressing modes, instruction kinds, ALU functions, vectors). Compile it first |
| `huc6280_decode.sv` | Opcode table: kind, operation, addressing mode and cycle count for every opcode |
| `huc6280_alu.sv` | 8 bit ALU, binary and decimal |
| `huc6280_cpu.sv` | Registers and the state machine, one state per bus cycle |
| `huc6280_mmu.sv` | 8 mapping registers, 16 bit logical address to 21 bit physical address |
| `huc6280_timer.sv` | 7 bit timer with a divide by 1024 prescaler |
| `huc6280_irq.sv` | Interrupt mask and pending registers |
| `huc6280_ioport.sv` | I/O port at $1000 (joypad SEL and CLR out, 4 data bits in) |
| `huc6280_ce_gen.sv` | Clock enables for 7.16 MHz and the CPU speed (CSL and CSH) |
| `huc6280.sv` | The whole chip: wires the parts above together and decodes the address |

### Video (`rtl/video/`)

| File | Job |
| --- | --- |
| `tg16_vdc.sv` | The VDC, wires together the parts below |
| `vdc_vram.sv` | 64 KB video RAM, one port for the CPU and one for drawing |
| `vdc_regs.sv` | VDC registers, VRAM access from the CPU, VRAM DMA, status bits and IRQ1 |
| `vdc_timing.sv` | Places the VDC picture inside the line and frame, raster counter |
| `vdc_bg.sv` | Background layer, fetches tiles one tile ahead |
| `vdc_sprite.sv` | Sprite table copy, sprite search for the next line, two line buffers |
| `vdc_mix.sv` | Background and sprite priority |
| `tg16_vce.sv` | The VCE, wires together the parts below |
| `vce_regs.sv` | VCE registers and the 512 color palette |
| `vce_timing.sv` | Line and frame timing, dot clock, frame buffer address |
| `vce_pixel.sv` | Palette lookup and frame buffer write |
| `vce_test_pattern.sv` | Color chart used to test the palette |
| `framebuffer.sv` | 512 x 240 frame buffer in block RAM, written at 43 MHz and read at 25 MHz |
| `hdmi_scan.sv` | Reads the frame buffer for 640 x 480 and stretches each line to the same width |

### Sound (`rtl/audio/`)

| File | Job |
| --- | --- |
| `tg16_psg.sv` | The PSG: registers $0800 to $0809, 6 channels, noise, LFO and the mixer |
| `psg_dac.sv` | 1 bit sigma delta DAC for one audio pin, with mute and 8 volume levels |

### Board (`rtl/board/`)

| File | Job |
| --- | --- |
| `tg16_ram.sv` | 8 KB work RAM |
| `tg16_rom.sv` | Small ROM in block RAM, loaded from a `.mem` file (test programs) |
| `tg16_joypad.sv` | The standard 2 button pad (the 74HC157 mux in the real pad) |
| `tg16_cpu_system.sv` | CPU chip, RAM, ROM and joypad together. Used by the tops and the testbenches |
| `rom_cache.sv` | 4 KB ROM cache, 256 lines of 16 bytes |
| `ddr3_rom_port.sv` | Reads cache lines out of DDR3 after the loader is done |
| `cdc_sync.sv` | Two flip flop synchronizer |
| `tg16_game_top.sv` | Top level for the full console (use this one) |
| `tg16_video_top.sv` | Older top: video test ROM in block RAM, no DDR3 |
| `tg16_checkpoint_top.sv` | Older top from the mid checkpoint: CPU only |

## How it fits together

* Clocks come from the clock wizard in the MicroBlaze block design: 100 MHz for the
  MicroBlaze, 43.48 MHz for the console (`clk_cpu`), 25 MHz and 125 MHz for HDMI, and
  200 MHz for the MIG reference clock.
* Everything in the console runs on `clk_cpu` and uses enable pulses for slower parts.
  6 clocks make one 7.16 MHz cycle, so the console runs about 1.2 % fast. Nobody can
  tell.
* At power on `sdcard_init` copies 8 MB of the SD card into DDR3. A watchdog restarts
  the copy if nothing is written for 3 s or the card reports an error.
* After that the CPU reads its ROM through `rom_cache`. A miss holds the CPU for a few
  cycles while `ddr3_rom_port` reads the line. The hit rate is about 99.8 % in
  Bomberman.
* The VDC draws into the VCE, the VCE looks up the colors and writes the frame buffer,
  and `hdmi_scan` reads the frame buffer out to the `hdmi_tx` IP.
* The PSG adds up its 6 channels into a left and right sample, and `psg_dac` turns each
  sample into a 1 bit stream. The filter on the board turns that back into sound.

## Building the full console

1. In Vivado, add everything in `rtl/`, `provided/hex_driver.sv`,
   `provided/VGA_controller.sv` and the files in `provided/ddr3/`. Add `huc6280_pkg.sv`
   first if Vivado complains about the package.
2. Set `tg16_game_top` as the top and enable only `constraints/tg16_game.xdc`.
3. The block design needs `clk_cpu`, `clk_pix`, `clk_pix5`, `clk_ref` and `clk_locked`
   made external from the clock wizard (VCO 1000 MHz: divide by 23, 40, 8 and 5).
4. MIG settings: MT41K64M16XX-15E, 16 bit, 2:1, 3000 ps, chip select off, no buffer on
   the reference clock, AXI off, reset active high.
5. Implementation settings: turn on Post-Route Phys Opt Design with the
   `AggressiveExplore` directive. Without it one path inside the MIG misses timing by
   0.024 ns.
6. Generate the bitstream, export the hardware with the bitstream, and build the Vitis
   app from `sw/`.
7. Make the SD card image with `tools/make_sd_image.py` (see `roms/games/README.txt`)
   and write it raw to the card with Win32 Disk Imager.

## Board controls (full console)

| Control | What it does |
| --- | --- |
| BTN0 | Reset the console (also picks up a new game slot) |
| BTN1 / BTN2 | Volume down / up, 8 levels, each 6 dB apart. Starts at level 4 |
| SW0 | Up freezes the CPU |
| SW1 | Up: hex B shows the A register and the flags |
| SW4 to SW2 | Game slot 0 to 7, taken on reset |
| SW5 | Up: debug view of the reset vector (hex A = what the loader wrote, hex B = what the CPU read) |
| SW6 | Up mutes the sound |
| SW15 to SW8 | Joypad buttons without the keyboard: SW8 I, SW9 II, SW10 SELECT, SW11 RUN, SW12 UP, SW13 RIGHT, SW14 DOWN, SW15 LEFT |
| Hex A | While loading: progress, counts up to 8000. After: program counter |
| Hex B | While loading: left digit is the number of loader restarts. After: slot and cache misses last frame. For 2 s after a volume button: the volume level |
| LED 7 to 0 | Joypad byte from the keyboard |
| LED 8 | The loader had to restart at least once |
| LED 9 | SD card error |
| LED 10 | Games are loaded |
| LED 11 | DDR3 is calibrated |
| LED 12 | Toggles on every video interrupt |
| LED 13 | CPU running |
| LED 14 | CPU in fast mode |
| LED 15 | Clocks locked |

Keyboard: arrow keys or W A S D for the directions, X = I, Z = II, Space = SELECT,
Enter = RUN.

## Game slots

| SW4 to SW2 | Slot | Game |
| --- | --- | --- |
| 000 | 0 | Bomberman |
| 001 | 1 | Alien Crush |
| 010 | 2 | Bonk's Adventure |
| 011 | 3 | Blazing Lazers |
| 100 | 4 | Devil's Crush |
| 101 | 5 | Military Madness |
| 110 | 6 | R-Type |
| 111 | 7 | Empty (or the PSG test ROM) |

The game ROMs, `sdcard.img` and the game `.mem` files stay in `roms/games/` and are
never committed.

## Simulation

Set the simulation run time to `all`. The Klaus tests and the game testbenches run for
a long time in the Vivado simulator.

| Top module | Test image | Expected last line |
| --- | --- | --- |
| `tb_klaus_6502` | `klaus_6502_functional_test.mem` | `PASS: ... reached the success trap at $3469 ...` |
| `tb_klaus_65c02` | `klaus_65c02_extended_test.mem` | `PASS: ... reached the success trap at $1a95 ...` |
| `tb_tg16_cpu_system` | `huc_test.mem` | `PASS: all 17 HuC6280 tests passed (1758 instructions).` |
| `tb_checkpoint_demo` | `checkpoint_demo.mem` | `PASS: checkpoint demo program works in simulation.` |
| `tb_vce_regs` | none | `PASS: vce_regs` |
| `tb_video_system` | `vce_test.mem` | `PASS: video system works in simulation.` |
| `tb_vdc_regs` | none | `PASS: vdc_regs` |
| `tb_vdc_timing` | none | `PASS: vdc_timing, 256 x 240 picture at dot 84, line 20` |
| `tb_vdc_bg` | none | `PASS: vdc_bg, 8 cases, 0 mismatches` |
| `tb_vdc_sprite` | none | `PASS: vdc_sprite, 10 cases, 0 mismatches` |
| `tb_vdc_system` | `vdc_test.mem` | `PASS: vdc system works in simulation.` |
| `tb_hdmi_scan` | none | `PASS: hdmi_scan, 307200 pixels checked` |
| `tb_rom_cache` | none | `PASS: rom_cache, 6 tests, 0 mismatches` |
| `tb_game_video` | a game `.mem` | `DONE: 300 frames, pictures every 30 frames` (saves `.ppm` frames) |
| `tb_game_ddr` | a game `.mem` | `cache: ... rom reads, ... misses, hit rate 99.84 %` for Bomberman |
| `tb_psg` | none | `PASS: psg, 9 tests, 0 errors` |
| `tb_psg_wav` | `psg_test.mem` | `DONE: 4200 ms of sound in psg_out.txt, 44192 Hz stereo, loudest sample 7160` |

`tb_vce_timing` still checks the old 256 dot frame buffer, so it prints
`FAIL: frame buffer addresses ran 0000 to deff` since the frame buffer became 512 dots
wide. The rest of its checks pass.

Turn `psg_out.txt` into a sound file with `python tools/txt_to_wav.py psg_out.txt psg_out.wav`.

## Rebuilding the test ROMs

Needs the cc65 tools (`ca65`, `ld65`) and Python 3. From `roms/src/` run
`build_roms.bat` (Windows) or `sh build_roms.sh`.

## Credits

* CPU, video, sound, board files, test ROMs, testbenches and `sw/tg16_*`: written for
  this project from the HuC6280, HuC6270 and HuC6260 documentation, with the MAME
  sources used to check behavior.
* `sim/klaus_*.mem`: Klaus Dormann's 6502 and 65C02 functional tests, GPL 3.0
  (details in `sim/verified_runs.txt`).
* `hex_driver.sv`, `VGA_controller.sv`, the `hdmi_tx` IP, the `lw_usb` USB driver, the
  block design recipe and the DDR3 SD card loader: ECE 385 course staff.
