@echo off
rem Rebuild the ROM images with the cc65 tools (ca65 + ld65) and Python 3.
rem Run from this folder:   build_roms.bat
for %%n in (huc_test checkpoint_demo vce_test vdc_test psg_test) do (
    ca65 -l %%n.lst %%n.s || exit /b 1
    ld65 %%n.o -o %%n.bin -C tg16_8k.cfg || exit /b 1
    python ..\..\tools\bin2mem.py %%n.bin ..\%%n.mem || exit /b 1
)

rem the psg test also goes on the sd card (slot 7), so keep a .pce copy
copy /y psg_test.bin ..\psg_test.pce >nul || exit /b 1
