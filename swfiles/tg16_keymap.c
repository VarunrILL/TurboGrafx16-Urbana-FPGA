/*
 * tg16_keymap.c
 *      arrow keys or W A S D   ->  UP / LEFT / DOWN / RIGHT
 *      X                       ->  button I
 *      Z                       ->  button II
 *      Space                   ->  SELECT
 *      Enter                   ->  RUN
 */
#include "tg16_keymap.h"

/* USB HID keycodes */
#define KEY_A        4
#define KEY_D        7
#define KEY_S       22
#define KEY_W       26
#define KEY_X       27
#define KEY_Z       29
#define KEY_ENTER   40
#define KEY_SPACE   44
#define KEY_RIGHT   79
#define KEY_LEFT    80
#define KEY_DOWN    81
#define KEY_UP      82

static uint8_t key_to_button(uint8_t keycode)
{
    switch (keycode) {
    case KEY_X:                   return TG16_PAD_I;
    case KEY_Z:                   return TG16_PAD_II;
    case KEY_SPACE:               return TG16_PAD_SELECT;
    case KEY_ENTER:               return TG16_PAD_RUN;
    case KEY_UP:    case KEY_W:   return TG16_PAD_UP;
    case KEY_RIGHT: case KEY_D:   return TG16_PAD_RIGHT;
    case KEY_DOWN:  case KEY_S:   return TG16_PAD_DOWN;
    case KEY_LEFT:  case KEY_A:   return TG16_PAD_LEFT;
    default:                      return 0;     /* any other key, or 0 = no key */
    }
}

uint8_t tg16_keys_to_pad(const uint8_t keycodes[TG16_MAX_KEYS])
{
    uint8_t pad = 0;
    int i;

    for (i = 0; i < TG16_MAX_KEYS; i++)
        pad |= key_to_button(keycodes[i]);

    /* opposite directions cancel */
    if ((pad & TG16_PAD_UP) && (pad & TG16_PAD_DOWN))
        pad &= (uint8_t)~(TG16_PAD_UP | TG16_PAD_DOWN);
    if ((pad & TG16_PAD_LEFT) && (pad & TG16_PAD_RIGHT))
        pad &= (uint8_t)~(TG16_PAD_LEFT | TG16_PAD_RIGHT);

    return pad;
}
