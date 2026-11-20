/*
 * tg16_pad_port.c
 *
 * Writes the joypad byte to the gpio_usb_keycode AXI GPIO.
 *
 * The GPIO is accessed through a volatile pointer to its data registers, the
 * same way mb_blink.c drives the LED in the "Introduction to MicroBlaze"
 * document.  From the Xilinx AXI GPIO register map:
 *      base + 0x0 : GPIO_DATA   (channel 1)
 *      base + 0x8 : GPIO2_DATA  (channel 2)
 * Both channels are configured "All Outputs" in the block design, so the
 * direction (tri-state) registers do not need to be written.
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
