`timescale 1ns / 1ps

//vce timing
//makes the dot clock, hsync and vsync for the whole console
//one line is 2730 cpu clocks and one frame is 263 lines
//also makes the frame buffer write address

module vce_timing #(
    parameter LINE_CLKS   = 2730,    //clocks per line
    parameter FRAME_LINES = 263,     //lines per frame
    parameter HSYNC_CLKS  = 474,     //hsync length
    parameter VSYNC_LINES = 3,       //vsync length
    parameter H_START     = 64,      //first dot saved, in 7.16 MHz dots
    parameter V_START     = 18       //first line saved
) (
    input  logic        clk,         //cpu clock
    input  logic        reset,       //reset
    input  logic [1:0]  dot_mode,    //dot clock from the control register

    output logic        dot_en,      //one clock pulse per dot
    output logic        hsync_n,     //hsync, active low
    output logic        vsync_n,     //vsync, active low
    output logic [9:0]  dot_x,       //dot number in the line
    output logic [8:0]  line_y,      //line number

    //frame buffer window
    //2048 clocks wide which is 256 dots at 5.37 MHz, 341 at 7.16 MHz or 512 at 10.74 MHz
    //240 lines tall
    output logic        fb_we,       //save this dot
    output logic [8:0]  fb_x,        //x in the frame buffer
    output logic [7:0]  fb_y,        //y in the frame buffer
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
    logic        in_x;               //inside the window left to right
    logic        in_y;               //inside the window top to bottom
    logic [8:0]  y_off;              //line minus V_START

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
            //end of the line, start the next one
            hcnt <= 12'd0;
            div  <= 4'd0;
            dx   <= 10'd0;
            wx   <= 9'd0;
            if (vcnt == FRAME_LINES - 1)
                vcnt <= 9'd0;                    //end of the frame
            else
                vcnt <= vcnt + 9'd1;             //next line
        end
        else begin
            hcnt <= hcnt + 12'd1;                //next clock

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

    assign dot_en  = (div == 4'd0);              //a new dot starts
    assign hsync_n = ~(hcnt < HSYNC_CLKS);       //low at the start of a line
    assign vsync_n = ~(vcnt < VSYNC_LINES);      //low at the start of a frame
    assign dot_x   = dx;
    assign line_y  = vcnt;

    //the window is the same amount of time on every line like a real tv
    assign in_x = (hcnt >= WIN_START) && (hcnt < WIN_END);
    assign in_y = (vcnt >= V_START) && (vcnt < V_START + 240);

    assign fb_we   = dot_en & in_x & in_y;       //save dots inside the window
    assign fb_x    = wx;
    assign y_off   = vcnt - V_START;
    assign fb_y    = y_off[7:0];
    assign fb_addr = {fb_y, fb_x};

endmodule
