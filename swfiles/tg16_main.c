/*
This file was written with a combination of both manual input and AI generated output, where AI was used to add all the debugging portions
of the code. The original was written by hand and then polished by AI.


 * tg16_main.c
 *
 * MicroBlaze program for the TurboGrafx-16 project.
 *
 * Serial console (115200 baud) prints the USB state and every change of the
 * joypad byte.
 */
#include <stdio.h>
#include "platform.h"

#include "lw_usb/GenericMacros.h"
#include "lw_usb/GenericTypeDefs.h"
#include "lw_usb/MAX3421E.h"
#include "lw_usb/USB.h"
#include "lw_usb/usb_ch9.h"
#include "lw_usb/transfer.h"
#include "lw_usb/HID.h"

#include "xparameters.h"
#include "xil_printf.h"

#include "tg16_keymap.h"
#include "tg16_pad_port.h"

/* device classes reported by the USB driver (same order as in Lab 6.2) */
#define DEVCLASS_KEYBOARD   1

static const char * const devclasses[] = {
    " Uninitialized", " HID Keyboard", " HID Mouse", " Mass storage"
};

/*
 * Called once when the USB state machine reaches USB_STATE_RUNNING.
 * Returns the class of the attached device (1 = keyboard), 0xFF if none.
 */
static BYTE find_device(void)
{
    BYTE i;
    BYTE device = 0xFF;
    DEV_RECORD *tpl_ptr;

    xil_printf("Reached USB_STATE_RUNNING (0x40)\n");
    for (i = 1; i < USB_NUMDEVICES; i++) {
        tpl_ptr = GetDevtable(i);
        if (tpl_ptr->epinfo != NULL) {
            xil_printf("Device: %d", i);
            xil_printf("%s \n", devclasses[tpl_ptr->devclass]);
            device = tpl_ptr->devclass;
        }
    }
    return device;
}

static void print_pad(uint8_t pad)
{
    xil_printf("pad %02x :%s%s%s%s%s%s%s%s\n", pad,
               (pad & TG16_PAD_UP)     ? " UP"     : "",
               (pad & TG16_PAD_DOWN)   ? " DOWN"   : "",
               (pad & TG16_PAD_LEFT)   ? " LEFT"   : "",
               (pad & TG16_PAD_RIGHT)  ? " RIGHT"  : "",
               (pad & TG16_PAD_I)      ? " I"      : "",
               (pad & TG16_PAD_II)     ? " II"     : "",
               (pad & TG16_PAD_SELECT) ? " SELECT" : "",
               (pad & TG16_PAD_RUN)    ? " RUN"    : "");
}

int main()
{
    BYTE rcode;
    BOOT_KBD_REPORT kbdbuf;

    BYTE running = 0;       /* set once we have reached USB_STATE_RUNNING */
    BYTE errorflag = 0;     /* so the error message is printed only once */
    BYTE device = 0xFF;
    uint8_t pad = 0;
    uint8_t last_pad = 0;
    uint8_t keys[TG16_MAX_KEYS];
    int i;

    init_platform();

    tg16_pad_write(0);      /* no buttons pressed until a keyboard says so */
    tg16_debug_write(0);

    xil_printf("\nTurboGrafx-16 controller bridge\n");
    xil_printf("initializing MAX3421E...\n");
    MAX3421E_init();
    xil_printf("initializing USB...\n");
    USB_init();

    while (1) {
        MAX3421E_Task();
        USB_Task();

        if (GetUsbTaskState() == USB_STATE_RUNNING) {
            if (!running) {
                running = 1;
                errorflag = 0;
                device = find_device();
                if (device != DEVCLASS_KEYBOARD)
                    xil_printf("Plug in a USB keyboard (this device is not one).\n");
            } else if (device == DEVCLASS_KEYBOARD) {
                rcode = kbdPoll(&kbdbuf);
                if (rcode == hrNAK) {
                    continue;                   /* NAK = nothing changed */
                } else if (rcode) {
                    xil_printf("kbdPoll error: %x\n", rcode);
                    continue;
                }

                for (i = 0; i < TG16_MAX_KEYS; i++)
                    keys[i] = (uint8_t)kbdbuf.keycode[i];

                pad = tg16_keys_to_pad(keys);
                tg16_pad_write(pad);
                tg16_debug_write((uint32_t)keys[0]        | ((uint32_t)keys[1] << 8) |
                                 ((uint32_t)keys[2] << 16) | ((uint32_t)keys[3] << 24));

                if (pad != last_pad) {
                    last_pad = pad;
                    print_pad(pad);
                }
            }
        } else if (GetUsbTaskState() == USB_STATE_ERROR) {
            if (!errorflag) {
                errorflag = 1;
                xil_printf("USB error state\n");
            }
            tg16_pad_write(0);
        } else {
            /* not running: */
            if (running) {
                /* the keyboard was unplugged: release every button and restart USB */
                running = 0;
                device = 0xFF;
                pad = 0;
                last_pad = 0;
                tg16_pad_write(0);
                tg16_debug_write(0);
                xil_printf("USB device removed\n");
                MAX3421E_init();
                USB_init();
            }
            errorflag = 0;
        }
    }

    cleanup_platform();
    return 0;
}
