`timescale 1ns / 1ps

module tg16_vce #(
    parameter int H_START     = 85,
    parameter int V_START     = 20,
    parameter bit USE_PATTERN = 1'b0
) (
    input  logic        clk,
    input  logic        reset,

    //cpu bus
    input  logic        cs,
    input  logic        rd,
    input  logic        we,
    input  logic        stb,
    input  logic [2:0]  addr,
    input  logic [7:0]  din,
    output logic [7:0]  dout,

    //timing for the vdc
    output logic        dot_en,
    output logic        hsync_n,
    output logic        vsync_n,

    //pixel index from the vdc
    input  logic [8:0]  vdc_pixel,

    //frame buffer write port
    output logic        fb_we,
    output logic [16:0] fb_addr,
    output logic [8:0]  fb_data,
    output logic [1:0]  fb_mode
);

    logic [1:0]  dot_mode;
    logic        grey;
    logic [8:0]  pix_index, pix_color;
    logic        win_we;
    logic [8:0]  win_x;
    logic [7:0]  win_y;
    logic [16:0] win_addr;
    logic [8:0]  index, pat_index;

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

    //test chart from the vce stage, kept for tb_video_system
    vce_test_pattern pattern (
        .fb_x  (win_x[7:0]),
        .fb_y  (win_y),
        .index (pat_index)
    );

    //the vdc pixel lags its dot by one dot, H_START = 84 + 1 makes up for it
    assign index = USE_PATTERN ? pat_index : vdc_pixel;

    //dot clock of each saved line, so the hdmi side knows how wide its dots are
    assign fb_mode = dot_mode;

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
