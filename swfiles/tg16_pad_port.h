/*
 * tg16_pad_port.h
 *
 * The hardware/software interface between the MicroBlaze and the console:
 * one AXI GPIO, the dual-channel "gpio_usb_keycode" from the course's USB
 * block design.
 *
 *      channel 1 (offset 0x0), bits 7..0  : joypad byte, read by the HuC6280
 *                                           through tg16_joypad.sv
 *      channel 1, bits 31..8              : not used by the hardware (0)
 *      channel 2 (offset 0x8)             : raw USB keycodes 0..3, for debugging
 */
#ifndef TG16_PAD_PORT_H
#define TG16_PAD_PORT_H

#include <stdint.h>

/* Give the console a joypad byte */
void tg16_pad_write(uint8_t pad);

/* Show raw keycodes */
void tg16_debug_write(uint32_t value);

#endif
