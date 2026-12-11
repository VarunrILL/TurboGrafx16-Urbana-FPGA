/*
This file and the .c counterpart are written manually by hand
assigns each keypad input to a bit, and also deals with the case where either left adn right or 
up and down cannot be pressed at once
 * tg16_keymap.h
 * Joypad byte, 1 = pressed:
 *      bit 0  I          bit 4  UP
 *      bit 1  II         bit 5  RIGHT
 *      bit 2  SELECT     bit 6  DOWN
 *      bit 3  RUN        bit 7  LEFT
 */
#ifndef TG16_KEYMAP_H
#define TG16_KEYMAP_H

#include <stdint.h>

#define TG16_PAD_I        0x01
#define TG16_PAD_II       0x02
#define TG16_PAD_SELECT   0x04
#define TG16_PAD_RUN      0x08
#define TG16_PAD_UP       0x10
#define TG16_PAD_RIGHT    0x20
#define TG16_PAD_DOWN     0x40
#define TG16_PAD_LEFT     0x80

/* A USB boot keyboard reports up to 6 keys at once. */
#define TG16_MAX_KEYS     6

/*
 * keycodes : the 6 keycode bytes from the USB keyboard report (0 = no key)
 * returns  : the joypad byte
 *
 * UP+DOWN or LEFT+RIGHT together cannot happen on a real pad, and some games
 * misbehave if they see it, so opposite directions cancel each other.
 */
uint8_t tg16_keys_to_pad(const uint8_t keycodes[TG16_MAX_KEYS]);

#endif
