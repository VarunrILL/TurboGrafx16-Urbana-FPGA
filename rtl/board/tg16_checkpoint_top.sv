//------------------------------------------------------------------------------
// tg16_checkpoint_top.sv
//
// Board top level for the mid-checkpoint demo on the Urbana board.
//
//   USB keyboard -> MAX3421E -> MicroBlaze (C code) -> GPIO -> joypad byte
//   joypad byte  -> HuC6280 CPU system running checkpoint_demo.mem from block RAM
//
//   hex display A (left)  : CPU program counter
//   hex display B (right) : SW[1] = 0 : { timer tick count, joypad byte } as written by
//                                       the CPU program to its debug ports
//                           SW[1] = 1 : { A register, P register }
//   LED[7:0]              : joypad byte straight from the MicroBlaze (before the CPU)
//   LED[13]               : CPU is running (SW[0] = 0)
//   LED[14]               : CPU is in high-speed mode (the program ran CSH)
//   LED[15]               : clock wizard locked
//   SW[0]                 : 1 = freeze the CPU (the PC on the display stops)
//   SW[15:8]              : extra joypad buttons, ORed with the keyboard, so the CPU
//                           side can be tested before the MicroBlaze software runs.
//                           SW8 = I, SW9 = II, SW10 = SELECT, SW11 = RUN,
//                           SW12 = UP, SW13 = RIGHT, SW14 = DOWN, SW15 = LEFT
//
// The port names and the mb_block instance below are the same as in the Lab 6.2
// top level (mb_usb_hdmi_top.sv) and match mb_block_wrapper.v from that lab.
// Pins: constraints/tg16_checkpoint.xdc.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module tg16_checkpoint_top (
    input  logic        Clk,                    // 100 MHz board clock
    input  logic        reset_rtl_0,            // push button, active high

    // USB (MAX3421E)
    input  logic [0:0]  gpio_usb_int_tri_i,
    output logic        gpio_usb_rst_tri_o,
    input  logic        usb_spi_miso,
    output logic        usb_spi_mosi,
    output logic        usb_spi_sclk,
    output logic        usb_spi_ss,

    // UART
    input  logic        uart_rtl_0_rxd,
    output logic        uart_rtl_0_txd,

    // hex displays
    output logic [7:0]  hex_segA,
    output logic [3:0]  hex_gridA,
    output logic [7:0]  hex_segB,
    output logic [3:0]  hex_gridB,

    // switches and LEDs
    input  logic [15:0] SW,
    output logic [15:0] LED
);

    logic reset_ah;
    assign reset_ah = reset_rtl_0;

    //--------------------------------------------------------------------------
    // Clock for the console logic: about 42.95 MHz (6 x 7.16 MHz).  It is the
    // second output (clk_out2) of the Clocking Wizard inside mb_block, brought
    // out as the port clk_cpu.  The board clock pin can feed only one input
    // buffer, so a separate Clocking Wizard on Clk does not place.
    //--------------------------------------------------------------------------
    logic clk_cpu, locked;

    // Hold the console in reset until the clock is stable, release it
    // synchronously to clk_cpu.
    logic [7:0] rst_pipe = 8'hFF;
    logic       cpu_reset;

    always_ff @(posedge clk_cpu) begin
        rst_pipe <= {rst_pipe[6:0], (reset_ah | ~locked)};
    end
    assign cpu_reset = rst_pipe[7];

    //--------------------------------------------------------------------------
    // MicroBlaze block design (same one as Lab 6.2).
    // The C program writes the joypad byte to bits 7:0 of keycode GPIO channel 1.
    //--------------------------------------------------------------------------
    logic [31:0] keycode0_gpio, keycode1_gpio;

    mb_block mb_block_i (
        .clk_100MHz               (Clk),
        .gpio_usb_int_tri_i       (gpio_usb_int_tri_i),
        .gpio_usb_keycode_0_tri_o (keycode0_gpio),
        .gpio_usb_keycode_1_tri_o (keycode1_gpio),
        .gpio_usb_rst_tri_o       (gpio_usb_rst_tri_o),
        .reset_rtl_0              (~reset_ah),          // the block design reset is active low
        .uart_rtl_0_rxd           (uart_rtl_0_rxd),
        .uart_rtl_0_txd           (uart_rtl_0_txd),
        .usb_spi_miso             (usb_spi_miso),
        .usb_spi_mosi             (usb_spi_mosi),
        .usb_spi_sclk             (usb_spi_sclk),
        .usb_spi_ss               (usb_spi_ss),
        .clk_cpu                  (clk_cpu),            // clk_wiz_1 clk_out2, made external
        .clk_locked               (locked)              // clk_wiz_1 locked, made external
    );

    //--------------------------------------------------------------------------
    // Bring the slow inputs into the clk_cpu domain
    //--------------------------------------------------------------------------
    logic [7:0] pad_usb, pad_sw, pad;
    logic [1:0] sw_sync;

    cdc_sync #(.WIDTH(8))  u_sync_pad (.clk(clk_cpu), .d(keycode0_gpio[7:0]), .q(pad_usb));
    cdc_sync #(.WIDTH(10)) u_sync_sw  (.clk(clk_cpu), .d({SW[15:8], SW[1:0]}), .q({pad_sw, sw_sync}));

    // keyboard (through the MicroBlaze) OR the slide switches
    assign pad = pad_usb | pad_sw;

    //--------------------------------------------------------------------------
    // The console's CPU side
    //--------------------------------------------------------------------------
    logic [15:0] pc;
    logic [7:0]  reg_a, reg_p, port0, port1;
    logic        speed_hi;

    tg16_cpu_system #(
        .ROM_FILE   ("checkpoint_demo.mem"),
        .ROM_ADDR_W (13),
        .CLK_DIV    (6)
    ) u_system (
        .clk       (clk_cpu),
        .reset     (cpu_reset),
        .run       (~sw_sync[0]),
        .pad       (pad),
        .bus_addr  (),
        .bus_dout  (),
        .bus_rd    (),
        .bus_we    (),
        .bus_stb   (),
        .cs_vdc    (),
        .cs_vce    (),
        .cs_psg    (),
        .ext_din   (8'hFF),             // no video chips yet
        .irq1      (1'b0),
        .ce_7m     (),
        .cpu_en    (),
        .sync      (),
        .speed_hi  (speed_hi),
        .dbg_pc    (pc),
        .dbg_a     (reg_a),
        .dbg_x     (),
        .dbg_y     (),
        .dbg_s     (),
        .dbg_p     (reg_p),
        .dbg_ir    (),
        .dbg_mpr   (),
        .io_out    (),
        .dbg_port0 (port0),
        .dbg_port1 (port1)
    );

    //--------------------------------------------------------------------------
    // Displays
    //--------------------------------------------------------------------------
    logic [15:0] hex_b_value;
    assign hex_b_value = sw_sync[1] ? {reg_a, reg_p} : {port1, port0};

    hex_driver hex_a (
        .clk      (clk_cpu),
        .reset    (cpu_reset),
        .in       ({pc[15:12], pc[11:8], pc[7:4], pc[3:0]}),
        .hex_seg  (hex_segA),
        .hex_grid (hex_gridA)
    );

    hex_driver hex_b (
        .clk      (clk_cpu),
        .reset    (cpu_reset),
        .in       ({hex_b_value[15:12], hex_b_value[11:8], hex_b_value[7:4], hex_b_value[3:0]}),
        .hex_seg  (hex_segB),
        .hex_grid (hex_gridB)
    );

    assign LED[7:0]  = keycode0_gpio[7:0];
    assign LED[12:8] = 5'b00000;
    assign LED[13]   = ~sw_sync[0];
    assign LED[14]   = speed_hi;
    assign LED[15]   = locked;

endmodule