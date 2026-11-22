`timescale 1ns / 1ps

//tg16 checkpoint top
//top level for the mid checkpoint demo on the urbana board
//usb keyboard goes through the microblaze and becomes the joypad byte
//the cpu runs checkpoint_demo.mem from block ram
//hex A is the program counter
//hex B with SW1 down is the tick count and joypad byte the program writes
//hex B with SW1 up is the A register and the flags
//LED 7 to 0 is the joypad byte from the microblaze
//LED 13 cpu running, LED 14 fast mode, LED 15 clocks locked
//SW0 up freezes the cpu
//SW15 to SW8 are extra joypad buttons so the cpu can be tested without the keyboard
//SW8 I, SW9 II, SW10 select, SW11 run, SW12 up, SW13 right, SW14 down, SW15 left

module tg16_checkpoint_top (
    input  logic        Clk,                 //100 MHz board clock
    input  logic        reset_rtl_0,         //BTN0, active high

    //usb keyboard chip
    input  logic [0:0]  gpio_usb_int_tri_i,
    output logic        gpio_usb_rst_tri_o,
    input  logic        usb_spi_miso,
    output logic        usb_spi_mosi,
    output logic        usb_spi_sclk,
    output logic        usb_spi_ss,

    //uart
    input  logic        uart_rtl_0_rxd,
    output logic        uart_rtl_0_txd,

    //hex displays
    output logic [7:0]  hex_segA,
    output logic [3:0]  hex_gridA,
    output logic [7:0]  hex_segB,
    output logic [3:0]  hex_gridB,

    //switches and leds
    input  logic [15:0] SW,
    output logic [15:0] LED
);

    logic reset_ah;                          //reset, active high
    assign reset_ah = reset_rtl_0;

    //clk_cpu is about 43 MHz and comes from the clock wizard in mb_block
    //the board clock pin can only feed one clock buffer so it can not have its own wizard
    logic clk_cpu;
    logic locked;                            //clock is stable

    //hold the console in reset until the clock is stable
    logic [7:0] rst_pipe = 8'hFF;            //starts in reset
    logic       cpu_reset;

    always_ff @(posedge clk_cpu) begin
        rst_pipe <= {rst_pipe[6:0], (reset_ah | ~locked)};   //shift in the reset
    end

    assign cpu_reset = rst_pipe[7];          //reset stays on 8 clocks after

    //microblaze block design from lab 6.2
    //the c program writes the joypad byte to bits 7:0 of the keycode gpio
    logic [31:0] keycode0_gpio;
    logic [31:0] keycode1_gpio;

    mb_block mb_block_i (
        .clk_100MHz               (Clk),
        .gpio_usb_int_tri_i       (gpio_usb_int_tri_i),
        .gpio_usb_keycode_0_tri_o (keycode0_gpio),
        .gpio_usb_keycode_1_tri_o (keycode1_gpio),
        .gpio_usb_rst_tri_o       (gpio_usb_rst_tri_o),
        .reset_rtl_0              (~reset_ah),       //block design reset is active low
        .uart_rtl_0_rxd           (uart_rtl_0_rxd),
        .uart_rtl_0_txd           (uart_rtl_0_txd),
        .usb_spi_miso             (usb_spi_miso),
        .usb_spi_mosi             (usb_spi_mosi),
        .usb_spi_sclk             (usb_spi_sclk),
        .usb_spi_ss               (usb_spi_ss),
        .clk_cpu                  (clk_cpu),         //clk_wiz_1 clk_out2
        .clk_locked               (locked)           //clk_wiz_1 locked
    );

    //bring the switches and the joypad byte into clk_cpu
    logic [7:0] pad_usb;                     //from the keyboard
    logic [7:0] pad_sw;                      //from SW[15:8]
    logic [7:0] pad;                         //both together
    logic [1:0] sw_sync;                     //SW[1:0]

    cdc_sync #(.WIDTH(8))  u_sync_pad (.clk(clk_cpu), .d(keycode0_gpio[7:0]), .q(pad_usb));
    cdc_sync #(.WIDTH(10)) u_sync_sw  (.clk(clk_cpu), .d({SW[15:8], SW[1:0]}), .q({pad_sw, sw_sync}));

    assign pad = pad_usb | pad_sw;           //keyboard or switches

    //cpu system
    logic [15:0] pc;
    logic [7:0]  reg_a, reg_p;
    logic [7:0]  port0, port1;               //debug ports the program writes
    logic        speed_hi;

    tg16_cpu_system #(
        .ROM_FILE   ("checkpoint_demo.mem"),
        .ROM_ADDR_W (13),
        .CLK_DIV    (6)
    ) u_system (
        .clk       (clk_cpu),
        .reset     (cpu_reset),
        .run       (~sw_sync[0]),            //SW0 up freezes the cpu
        .pad       (pad),
        .bus_addr  (),
        .bus_dout  (),
        .bus_rd    (),
        .bus_we    (),
        .bus_stb   (),
        .cs_vdc    (),
        .cs_vce    (),
        .cs_psg    (),
        .ext_din   (8'hFF),                  //no video chips yet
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

    //what hex B shows
    logic [15:0] hex_b_value;

    always_comb begin
        if (sw_sync[1])
            hex_b_value = {reg_a, reg_p};    //A and the flags
        else
            hex_b_value = {port1, port0};    //tick count and joypad byte
    end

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

    //leds
    assign LED[7:0]  = keycode0_gpio[7:0];   //joypad byte
    assign LED[12:8] = 5'b00000;             //not used
    assign LED[13]   = ~sw_sync[0];          //cpu running
    assign LED[14]   = speed_hi;             //fast mode
    assign LED[15]   = locked;               //clock locked

endmodule
