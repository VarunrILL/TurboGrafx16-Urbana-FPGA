/*
 * tg16_pad_port.c

 */
#include "tg16_pad_port.h"
#include "xparameters.h"

static volatile uint32_t * const pad_gpio_data =
        (volatile uint32_t *)(XPAR_GPIO_USB_KEYCODE_BASEADDR + 0x0);
static volatile uint32_t * const dbg_gpio_data =
        (volatile uint32_t *)(XPAR_GPIO_USB_KEYCODE_BASEADDR + 0x8);

void tg16_pad_write(uint8_t pad)
{
    *pad_gpio_data = (uint32_t)pad;
}

void tg16_debug_write(uint32_t value)
{
    *dbg_gpio_data = value;
}
