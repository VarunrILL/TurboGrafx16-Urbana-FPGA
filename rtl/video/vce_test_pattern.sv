/*
This file was written manually, modifiying ideas from lecture and lab 6/7
*/

`timescale 1ns / 1ps

//vce test pattern
//32 x 16 grid of boxes, one for each palette color
//used to test the pallete before the vdc worked

module vce_test_pattern (
    input  logic [7:0] fb_x,
    input  logic [7:0] fb_y,
    output logic [8:0] index     //palette color for this spot
);

    logic [4:0] col;             //box column 0 to 31
    logic [7:0] row;

    assign col   = fb_x[7:3];            //8 dots wide
    assign row   = fb_y / 8'd15;         //15 lines tall
    assign index = {row[3:0], col};      //row and column make the color number

endmodule
