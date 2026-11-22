`timescale 1ns / 1ps

//tg16 vce
//the color chip
//it makes the video timing, turns the vdc palette numbers into colors
//and writes the colors into the frame buffer

module tg16_vce #(
    parameter H_START     = 85,      //first dot saved
    parameter V_START     = 20,      //first line saved
    parameter USE_PATTERN = 1'b0     //1 shows the test pattern instead of the vdc
) (
    input  logic        clk,         //cpu clock
    input  logic        reset,       //reset

    //cpu bus
    input  logic        cs,          //cpu is talking to the vce
    input  logic        rd,          //read
    input  logic        we,          //write
    input  logic        stb,         //one clock strobe
    input  logic [2:0]  addr,        //register number
    input  logic [7:0]  din,         //data from the cpu
    output logic [7:0]  dout,        //data to the cpu

    //timing for the vdc
    output logic        dot_en,      //one pulse per dot
    output logic        hsync_n,     //hsync
    output logic        vsync_n,     //vsync

    //palette number from the vdc
    input  logic [8:0]  vdc_pixel,

    //frame buffer write port
    output logic        fb_we,       //write
    output logic [16:0] fb_addr,     //address
    output logic [8:0]  fb_data,     //color
    output logic [1:0]  fb_mode      //dot clock of the line
);

    logic [1:0]  dot_mode;           //dot clock from the control register
    logic        grey;               //black and white bit, not used
    logic [8:0]  pix_index;          //palette number to look up
    logic [8:0]  pix_color;          //color from the palette
    logic        win_we;             //dot is inside the window
    logic [8:0]  win_x;              //x in the window
    logic [7:0]  win_y;              //y in the window
    logic [16:0] win_addr;           //frame buffer address
    logic [8:0]  index;              //palette number used
    logic [8:0]  pat_index;          //palette number from the test pattern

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

    //test pattern from the vce stage, tb_video_system still uses it
    vce_test_pattern pattern (
        .fb_x  (win_x[7:0]),
        .fb_y  (win_y),
        .index (pat_index)
    );

    //pick the vdc or the test pattern
    //the vdc dot is one dot late, H_START is 84 + 1 to make up for it
    always_comb begin
        if (USE_PATTERN)
            index = pat_index;
        else
            index = vdc_pixel;
    end

    //save the dot clock with each line so the hdmi side knows the dot width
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
