/*
 * tg16_pad_port.h
 *
This file and its .c counterpart are written by hand,
created based on lab 6 fundamentals
 */
#ifndef TG16_PAD_PORT_H
#define TG16_PAD_PORT_H

#include <stdint.h>

/* Give the console a joypad byte */
void tg16_pad_write(uint8_t pad);

/* Show raw keycodes */
void tg16_debug_write(uint32_t value);

#endif
