/*
Top level file and all submodules for the vce are written manually
*/

`timescale 1ns / 1ps

//tg16 vce
//the color chip (huc6260)
//makes the video timing, turns vdc palette numbers into colors
//and writes them into the frame buffer

module tg16_vce #(
    parameter H_START     = 85,      //first dot saved
    parameter V_START     = 20,      //first line saved
    parameter USE_PATTERN = 1'b0     //1 shows test pattern instead of vdc
) (
    input  logic        clk,
    input  logic        reset,

    //cpu bus
    input  logic        cs,
    input  logic        rd,
    input  logic        we,
    input  logic        stb,
    input  logic [2:0]  addr,        //register number
    input  logic [7:0]  din,
    output logic [7:0]  dout,

    //timing for vdc
    output logic        dot_en,      //one pulse per dot
    output logic        hsync_n,
    output logic        vsync_n,

    //palette number from vdc
    input  logic [8:0]  vdc_pixel,

    //frame buffer write port
    output logic        fb_we,
    output logic [16:0] fb_addr,
    output logic [8:0]  fb_data,
    output logic [1:0]  fb_mode      //dot clock of the line
);

    logic [1:0]  dot_mode;           //dot clock from control reg
    logic        grey;               //black and white bit (not used)
    logic [8:0]  pix_index;
    logic [8:0]  pix_color;
    logic        win_we;             //dot is inside window
    logic [8:0]  win_x;
    logic [7:0]  win_y;
    logic [16:0] win_addr;
    logic [8:0]  index;              //palette number thats used
    logic [8:0]  pat_index;

    //registers and palette
    vce_regs regs (
        .clk       (clk),
        .reset     (reset),
        .cs        (cs),
        .rd        (rd),
        .we        (we),
        .stb       (stb),
        .addr      (addr),
        .din       (din),
        .dout      (dout),
        .dot_mode  (dot_mode),
        .grey      (grey),
        .pix_index (pix_index),
        .pix_color (pix_color)
    );

    //video timing
    vce_timing #(
        .H_START (H_START),
        .V_START (V_START)
    ) timing (
        .clk      (clk),
        .reset    (reset),
        .dot_mode (dot_mode),
        .dot_en   (dot_en),
        .hsync_n  (hsync_n),
        .vsync_n  (vsync_n),
        .dot_x    (),
        .line_y   (),
        .fb_we    (win_we),
        .fb_x     (win_x),
        .fb_y     (win_y),
        .fb_addr  (win_addr)
    );

    //test pattern from the vce stage (tb_video_system still uses it)
    vce_test_pattern pattern (
        .fb_x  (win_x[7:0]),
        .fb_y  (win_y),
        .index (pat_index)
    );

    //pick vdc or test pattern
    //vdc dot is one dot late so H_START is 84 + 1 to make up for it
    always_comb begin
        if (USE_PATTERN)
            index = pat_index;
        else
            index = vdc_pixel;
    end

    //save dot clock with each line so the hdmi side knows dot width
    assign fb_mode = dot_mode;

    //palette lookup and frame buffer write
    vce_pixel pixel (
        .clk       (clk),
        .reset     (reset),
        .we_in     (win_we),
        .addr_in   (win_addr),
        .index_in  (index),
        .pix_index (pix_index),
        .pix_color (pix_color),
        .fb_we     (fb_we),
        .fb_addr   (fb_addr),
        .fb_data   (fb_data)
    );

endmodule
