<<<<<<< HEAD
//This file was written manually, the horizontal and vertical 
//counters work the same way as the vga_controller from lab 6

//We had to edit the numbers to match the huc6270 timing 
//registers from the documentation
=======
/*
This file was written manually, modifiying ideas from lecture, as well as timing numbers found online
*/
>>>>>>> b192f0ec9cf8378489935c92890de3185b627e32

`timescale 1ns / 1ps

//vce timing
//makes the dot clock, hsync and vsync for the whole console
//one line = 2730 cpu clocks, one frame = 263 lines
//also makes the frame buffer write address

module vce_timing #(
    parameter LINE_CLKS   = 2730,
    parameter FRAME_LINES = 263,
    parameter HSYNC_CLKS  = 474,
    parameter VSYNC_LINES = 3,
    parameter H_START     = 64,      //first dot saved (in 7.16 MHz dots)
    parameter V_START     = 18       //first line saved
) (
    input  logic        clk,
    input  logic        reset,
    input  logic [1:0]  dot_mode,    //dot clock from control reg

    output logic        dot_en,      //one clock pulse per dot
    output logic        hsync_n,     //active low
    output logic        vsync_n,     //active low
    output logic [9:0]  dot_x,       //dot number in line
    output logic [8:0]  line_y,

    //frame buffer window
    //2048 clocks wide = 256 dots at 5.37 MHz, 341 at 7.16 MHz or 512 at 10.74 MHz
    //240 lines tall
    output logic        fb_we,       //save this dot
    output logic [8:0]  fb_x,
    output logic [7:0]  fb_y,
    output logic [16:0] fb_addr      //{y, x}
);

    localparam WIN_START = H_START * 8;          //clock where saving starts
    localparam WIN_END   = WIN_START + 2048;     //clock where saving stops

    logic [11:0] hcnt;               //clock in the line
    logic [8:0]  vcnt;               //line in the frame
    logic [3:0]  div;                //counts clocks in a dot
    logic [9:0]  dx;                 //dots so far in the line
    logic [8:0]  wx;                 //dots saved so far in the line
    logic [3:0]  period;             //clocks per dot
    logic        in_x;               //inside window left to right
    logic        in_y;               //inside window top to bottom
    logic [8:0]  y_off;              //line - V_START

    //clocks per dot for 5.37 MHz, 7.16 MHz and 10.74 MHz
    always_comb begin
        if (dot_mode == 2'd0)
            period = 4'd8;
        else if (dot_mode == 2'd1)
            period = 4'd6;
        else
            period = 4'd4;
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            hcnt <= 12'd0;
            vcnt <= 9'd0;
            div  <= 4'd0;
            dx   <= 10'd0;
            wx   <= 9'd0;
        end
        else if (hcnt == LINE_CLKS - 1) begin
            //end of line, start the next
            hcnt <= 12'd0;
            div  <= 4'd0;
            dx   <= 10'd0;
            wx   <= 9'd0;
            if (vcnt == FRAME_LINES - 1)
                vcnt <= 9'd0;                    //end of frame
            else
                vcnt <= vcnt + 9'd1;
        end
        else begin
            hcnt <= hcnt + 12'd1;

            //dot divider
            if (div == period - 4'd1)
                div <= 4'd0;
            else
                div <= div + 4'd1;

            //count dots
            if (dot_en)
                dx <= dx + 10'd1;

            //count saved dots, stop at 511
            if (dot_en && in_x && wx != 9'd511)
                wx <= wx + 9'd1;
        end
    end

    assign dot_en  = (div == 4'd0);              //new dot starts
    assign hsync_n = ~(hcnt < HSYNC_CLKS);       //low at start of a line
    assign vsync_n = ~(vcnt < VSYNC_LINES);      //low at start of a frame
    assign dot_x   = dx;
    assign line_y  = vcnt;

    //window is the same amount of time on every line (like a real tv)
    assign in_x = (hcnt >= WIN_START) && (hcnt < WIN_END);
    assign in_y = (vcnt >= V_START) && (vcnt < V_START + 240);

    assign fb_we   = dot_en & in_x & in_y;       //save dots inside the window
    assign fb_x    = wx;
    assign y_off   = vcnt - V_START;
    assign fb_y    = y_off[7:0];
    assign fb_addr = {fb_y, fb_x};

endmodule
