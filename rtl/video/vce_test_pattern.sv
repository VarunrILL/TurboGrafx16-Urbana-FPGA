`timescale 1ns / 1ps

//vce test pattern
//32 by 16 grid of boxes, one box for each palette color
//used to test the palette before the vdc worked

module vce_test_pattern (
    input  logic [7:0] fb_x,     //x on the screen
    input  logic [7:0] fb_y,     //y on the screen
    output logic [8:0] index     //palette color for this spot
);

    logic [4:0] col;             //box column 0 to 31
    logic [7:0] row;             //box row

    assign col   = fb_x[7:3];            //8 dots wide
    assign row   = fb_y / 8'd15;         //15 lines tall
    assign index = {row[3:0], col};      //row and column make the color number

endmodule
